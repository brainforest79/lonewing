import Foundation
import Observation
import QuartzCore
import SwiftUI
import UIKit

/// The version of the Versus messages. A phone refuses a joiner with another version.
let versusProtocolVersion = 4
/// The most players in one race.
let versusMaxPlayers = 8

enum VersusState: Equatable {
    case closed, searching, waitingRoom
    /// The host has tapped START: the course is made on every phone.
    case preparing
    /// A network race. The scene shows it; Versus shows nothing on top.
    case racing
    /// The player's own run is over (or the player does not fly): the results page.
    case results
}

struct VersusPlayer: Codable, Identifiable, Equatable {
    /// A random UUID for each session. Never saved. It is also the peer id of the transport.
    let id: UUID
    var name: String
    /// The raw value of the ship.
    var ship: String
    /// 0...7. The first host has 0; a slot (and its color) never changes when the host changes.
    var slot: Int
    /// What the transport of another phone needs to find this phone (the session does not read it).
    var contact: String = ""
}

enum VersusRefusal: String, Codable {
    case full, started, version

    var text: String {
        switch self {
        case .full: "RACE IS FULL"
        case .started: "RACE HAS STARTED"
        case .version: "UPDATE THE GAME"
        }
    }
}

/// Everything that goes between the phones.
///
/// The host leads the waiting room and starts the race (room, prepare, ready, excluded, go). After the start all
/// phones are equal: each one sends its own position, crash and finish directly to all the others, and each one
/// works out the table itself. The `table` message makes the tables the same.
enum VersusMessage: Codable {
    /// Joiner to host, first message. The id of the joiner is the id of the connection, never in the message.
    case hello(version: Int, name: String, ship: String, contact: String)
    /// Host to joiner: you are in, this is your slot.
    case welcome(slot: Int)
    case refused(VersusRefusal)
    /// Host to all: the whole list of players, the level (raw value), the players that are connected to all the
    /// others, and the id of the host (it must be the sender).
    case room(players: [VersusPlayer], level: String, connected: [UUID], hostID: UUID)
    /// Guest to host, with the time of the guest (CACurrentMediaTime).
    case ping(sent: Double)
    /// Host to guest: the time of the guest that came back, and the time of the host.
    case pong(sent: Double, host: Double)
    /// To all: this phone leaves.
    case leave
    /// Guest to host: the guest picked another ship (raw value) in the waiting room.
    case ship(String)
    /// Guest to host: the phones this guest is connected to, each time this changes.
    case links([UUID])
    /// To all: still here (2 s in the waiting room, 1 s in a race and on the results page).
    case alive
    /// To a phone that says it is the host: no, this one is (a phone that still had its host).
    case hostIs(UUID)
    /// To the host: this phone is back in the waiting room after a race.
    case inRoom

    // The race. Every one has the race id; a message with another race id is ignored.
    /// Host to all: the seed is a string (a JSON number can lose digits), the level, and the players.
    case prepare(raceID: UUID, seed: String, level: String, players: [VersusPlayer])
    /// Guest to host: the course is made; the fingerprint is a decimal string.
    case ready(raceID: UUID, fingerprint: String)
    /// Host to a guest that does not fly in this race.
    case excluded(raceID: UUID, reason: VersusExclusion)
    /// Host to all phones in the room, and then once from each phone that gets it to all the others: the start
    /// on the clock of `hostID` (the host that started the race), and the slots that fly.
    case go(raceID: UUID, hostID: UUID, startAt: Double, flying: [Int])
    /// To all, 20 times each second (.latest): the own position. The slot is the one of the connection.
    case position(raceID: UUID, runTime: Double, y: Double, hits: Int)
    /// A crash and the finish go from the player to all (reliable).
    case out(raceID: UUID, meters: Int, hits: Int)
    case finished(raceID: UUID, hits: Int)
    /// To all, when nobody flies any more in the own table (and when a table from another phone changed it):
    /// the rows that are not flying.
    case table(raceID: UUID, rows: [VersusResultRow])
    /// Host to all: back to the waiting room (RACE AGAIN, or the race did not start).
    case backToRoom(VersusRoomNotice?)
}

/// The state of Versus. It talks only to a `VersusTransport`, so no other file knows about Wi-Fi.
@Observable @MainActor
final class VersusSession {
    // MARK: What the screens read

    private(set) var state: VersusState = .closed
    /// The races near the phone (the list of a phone that does not host).
    private(set) var races: [VersusRace] = []
    /// A message for the list page ("CONNECTION LOST", "THE HOST LEFT", ...).
    private(set) var notice: String?
    private(set) var localNetworkDenied = false
    private(set) var isJoining = false
    private(set) var players: [VersusPlayer] = []
    private(set) var level: GameMode = .adrift
    /// The player that leads the waiting room. nil when there is none (yet, or any more).
    private(set) var hostID: UUID?
    var isHost: Bool { hostID == myID }
    private(set) var playerName = ""
    private(set) var mySlot = 0
    /// The id of this phone in this session (it is the peer id on all the other phones).
    let myID = UUID()
    /// The players that are connected to all the others (the host works it out from the links).
    private(set) var connectedIDs: Set<UUID> = []
    /// The connections of this phone to the other players, and how many it needs (shown in DEBUG).
    private(set) var linkCount = 0
    var linkTarget: Int { max(players.count - 1, 0) }

    // The race
    /// The scene that shows the race (the session tells it what happens).
    @ObservationIgnored weak var display: VersusRaceDisplay?
    /// The players that fly in this race (and the level), as the host told at the start.
    private(set) var racePlayers: [VersusPlayer] = []
    private(set) var raceLevel: GameMode = .adrift
    /// The table of the race and whether nobody flies any more.
    private(set) var rows: [VersusResultRow] = []
    private(set) var raceOver = false
    /// Why this phone does not fly ("TOO LATE", "NOT READY", ...), shown on the results page.
    private(set) var raceNotice: String?
    /// The ship this phone won in the race that just ended (new only; nil otherwise).
    private(set) var wonShip: Ship?
    /// A message in the waiting room (the race did not start, the host left, ...).
    private(set) var roomNotice: String?

    // MARK: Internals

    @ObservationIgnored private let makeTransport: @MainActor (UUID) -> any VersusTransport
    @ObservationIgnored private var transport: (any VersusTransport)?
    @ObservationIgnored private var tick: Task<Void, Never>?
    /// False while the network is stopped on purpose (the app is in the background).
    @ObservationIgnored private var isSuspended = false
    /// The host asked for after the permission came back.
    @ObservationIgnored private var wantsHosting = false
    @ObservationIgnored private var retryTask: Task<Void, Never>?

    // Race internals
    @ObservationIgnored private var raceID: UUID?
    @ObservationIgnored private var course: VersusCourse?
    @ObservationIgnored private var courseTask: Task<Void, Never>?
    @ObservationIgnored private var raceSceneActive = false
    @ObservationIgnored private var raceMeters = 0
    /// `go` has arrived for this race (the first time). From now on all phones are equal.
    @ObservationIgnored private var raceStarted = false
    /// What this phone knows of each player that flies, by slot.
    @ObservationIgnored private var entries: [Int: VersusRaceEntry] = [:]
    // Host, while the race is prepared
    @ObservationIgnored private var hostFingerprint: UInt64?
    @ObservationIgnored private var readyFrom: [VersusPeerID: UInt64] = [:]
    @ObservationIgnored private var prepareDeadline = 0.0
    static let prepareTime = 5.0
    static let startDelay = 4.0
    static let minimumStartTime = 1.5
    static let raceSilence = 5.0

    /// When each other phone was heard last (any message from a player).
    @ObservationIgnored private var lastHeard: [VersusPeerID: Double] = [:]
    /// Host: what each guest says it is connected to.
    @ObservationIgnored private var guestLinks: [UUID: Set<UUID>] = [:]
    /// Connected phones that are not the host and not in the player list yet, and since when.
    @ObservationIgnored private var unknownSince: [VersusPeerID: Double] = [:]
    @ObservationIgnored private var nextAlive = 0.0
    @ObservationIgnored private var lastSentLinks: Set<UUID>?

    // The host
    /// When the host that this phone had went away (nil if there is a host, or none is wanted).
    @ObservationIgnored private var hostGoneAt: Double?
    /// When this phone made itself the host after the host left.
    @ObservationIgnored private var tookOverAt: Double?
    /// Until this time a claim of a player with a lower slot is taken over the host that was accepted just now.
    @ObservationIgnored private var claimWindowEnd = 0.0
    /// Players that say they are the host while this phone still has one, and the room that they sent.
    @ObservationIgnored private var claims: [UUID: Claim] = [:]
    /// Host: the players that have not told yet that they are back in the waiting room after a race.
    @ObservationIgnored private var awaitingBack: Set<UUID> = []
    @ObservationIgnored private var awaitingDeadline = 0.0
    @ObservationIgnored private var roomNoticeUntil: Double?

    private struct Claim {
        var since: Double
        var players: [VersusPlayer]
        var level: GameMode
        var connected: [UUID]

        /// The slot that the claimer has in the room it sent.
        func slot(of id: UUID) -> Int { players.first { $0.id == id }?.slot ?? Int.max }
    }

    // The clock: the time of each host (CACurrentMediaTime of that host) minus the own time.
    @ObservationIgnored private var hasWelcome = false
    @ObservationIgnored private var lastHostMessage = 0.0
    @ObservationIgnored private var pingsSent = 0
    @ObservationIgnored private var nextPing = 0.0
    @ObservationIgnored private var samples: [(roundTrip: Double, offset: Double)] = []
    /// By host. The offset for a host stays until Versus closes, so a race can use it when the host has changed.
    @ObservationIgnored private var clockOffsets: [UUID: Double] = [:]

    static let timeout = 6.0
    /// A phone that has no new host after this time has lost the group.
    static let newHostTime = 8.0
    private static let maxSamples = 20

    init(transportFactory: @escaping @MainActor (UUID) -> any VersusTransport = VersusTransports.makeDefault) {
        makeTransport = transportFactory
    }

    // MARK: - Names

    static let nameLimit = 10
    private static let nameKey = "versus.name"

    /// Capital letters, digits and spaces; at most 10 characters.
    static func cleanName(_ text: String) -> String {
        String(text.uppercased().filter { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == " " }.prefix(nameLimit))
    }

    /// The name that is sent: trimmed, and never empty.
    private var sendName: String {
        let trimmed = playerName.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "PILOT" : trimmed
    }

    /// Called while the player types.
    func setName(_ text: String) {
        playerName = Self.cleanName(text)
        UserDefaults.standard.set(playerName, forKey: Self.nameKey)
    }

    private func loadName() {
        if let saved = UserDefaults.standard.string(forKey: Self.nameKey) {
            playerName = Self.cleanName(saved)
        } else {
            playerName = "PILOT \(Int.random(in: 10...99))"
            UserDefaults.standard.set(playerName, forKey: Self.nameKey)
        }
    }

    // MARK: - Open and close

    /// The Versus page opens: the search for races starts (the first time, iOS asks about the local network now).
    func open() {
        guard state == .closed else { return }
        loadName()
        notice = nil
        localNetworkDenied = false
        isSuspended = false
        setState(.searching)
        startNetwork()
    }

    /// Versus closes: the others are told, and the whole network stops.
    func close() {
        guard state != .closed else { return }
        sayGoodbye()
        stopNetwork()
        endRaceScene()
        resetRoom()
        races = []
        notice = nil
        localNetworkDenied = false
        isJoining = false
        wantsHosting = false
        isSuspended = false
        setState(.closed)
    }

    private func setState(_ new: VersusState) {
        state = new
        UIApplication.shared.isIdleTimerDisabled = (new == .waitingRoom || new == .preparing
                                                    || new == .racing || new == .results)
    }

    /// In the waiting room, or in a race (all the states of page 2 and later).
    private var inRoomOrRace: Bool {
        state == .waitingRoom || state == .preparing || state == .racing || state == .results
    }

    // MARK: - App lifecycle

    /// The app goes to the background: the race is left (the others are told) and the network stops.
    func appDidEnterBackground() {
        guard state != .closed else { return }
        if inRoomOrRace || isJoining {
            sayGoodbye()
            returnToList(notice: nil, restart: false)
        } else {
            stopNetwork()
        }
        isSuspended = true
    }

    /// The app is back: the search starts again, also after the player has allowed the local network.
    func appBecameActive() {
        guard state == .searching, isSuspended || localNetworkDenied else { return }
        isSuspended = false
        localNetworkDenied = false
        stopNetwork()
        startNetwork()
        if wantsHosting { host() }
    }

    // MARK: - Network

    /// A new transport that searches for races.
    private func startNetwork() {
        stopNetwork()
        let transport = makeTransport(myID)
        transport.onEvent = { [weak self] event in self?.handle(event) }
        self.transport = transport
        transport.startBrowsing()
    }

    private func stopNetwork() {
        retryTask?.cancel()
        retryTask = nil
        tick?.cancel()
        tick = nil
        transport?.close()
        transport = nil
        lastHeard = [:]
        guestLinks = [:]
        unknownSince = [:]
        claims = [:]
        lastSentLinks = nil
        hostGoneAt = nil
        tookOverAt = nil
        awaitingBack = []
    }

    /// Back to the list (page 1), with a message if there is one.
    private func returnToList(notice: String?, restart: Bool = true) {
        stopNetwork()
        endRaceScene()
        resetRoom()
        isJoining = false
        races = []
        self.notice = notice
        setState(.searching)
        if restart { startNetwork() }
    }

    private func resetRoom() {
        resetRace()
        roomNotice = nil
        roomNoticeUntil = nil
        players = []
        hostID = nil
        mySlot = 0
        hasWelcome = false
        pingsSent = 0
        samples = []
        clockOffsets = [:]
        wantsHosting = false
        connectedIDs = []
        linkCount = 0
    }

    /// Tells all the others that this phone leaves. The transport sends it before it closes.
    private func sayGoodbye() {
        guard inRoomOrRace || isJoining else { return }
        send(.leave, toAll: true)
    }

    private func startTick() {
        tick?.cancel()
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled { return }
                self?.onTick()
            }
        }
    }

    // MARK: - Actions of the player

    /// HOST: this phone makes a race.
    func host() {
        guard state == .searching, let transport else { return }
        notice = nil
        wantsHosting = true
        hostID = myID
        clockOffsets[myID] = 0   // a host has no offset to itself
        mySlot = 0
        level = .adrift
        players = [VersusPlayer(id: myID, name: sendName, ship: Ship.selected.rawValue, slot: 0,
                                contact: Self.cleanContact(transport.localContact))]
        connectedIDs = [myID]
        transport.startHosting(advert)
    }

    /// Joins a race of the list.
    func join(_ race: VersusRace) {
        guard state == .searching, !isJoining, !wantsHosting, canJoin(race), let transport else { return }
        beginJoin()
        transport.join(raceID: race.id)
    }

    #if DEBUG
    /// DEBUG: joins the host on this Mac without a search.
    func joinDirect(address: String) {
        guard state == .searching, !isJoining else { return }
        if wantsHosting {   // a race that waits for the permission is given up
            wantsHosting = false
            hostID = nil
            startNetwork()
        }
        guard let transport else { return }
        beginJoin()
        transport.joinDirect(address: address)
    }
    #endif

    private func beginJoin() {
        notice = nil
        isJoining = true
        hostID = nil
        hasWelcome = false
        lastHostMessage = CACurrentMediaTime()   // the 6 seconds for the connection start now
        startTick()
    }

    /// A race that is full or racing cannot be joined, nor one with another version.
    func canJoin(_ race: VersusRace) -> Bool {
        race.version == versusProtocolVersion && race.state == .waiting && race.players < versusMaxPlayers && GameMode.levels.contains { $0.rawValue == race.level }
    }

    /// The host picks a level. Only levels that are open on this phone.
    func selectLevel(_ new: GameMode) {
        guard isHost, state == .waitingRoom, new.isLevel, new.isUnlocked, new != level else { return }
        level = new
        roomChanged()
    }

    /// The player picks a ship in the waiting room. It is the same setting as the ships screen.
    func selectShip(_ ship: Ship) {
        guard state == .waitingRoom, ship.isUnlocked,   // a locked ship cannot be chosen
              let index = players.firstIndex(where: { $0.id == myID }) else { return }
        Ship.selected = ship
        display?.applyShip()
        players[index].ship = ship.rawValue
        if isHost {
            roomChanged()
        } else if let hostID {
            send(.ship(ship.rawValue), to: hostID)
        }
    }

    /// LEAVE: back to the list. The others are told; if this phone is the host, another player becomes the host.
    func leave() {
        guard inRoomOrRace || isJoining else { return }
        sayGoodbye()
        returnToList(notice: nil)
    }

    // MARK: - The room (the host)

    private var advert: VersusAdvert {
        // The race is "racing" until all players are back in the waiting room.
        let busy = state == .preparing || state == .racing || state == .results || !awaitingBack.isEmpty
        return VersusAdvert(hostName: sendName, level: level.rawValue, players: players.count,
                            state: busy ? .racing : .waiting, version: versusProtocolVersion)
    }

    /// Host: the list of players or the level changed: tell the others and the phones near.
    private func roomChanged() {
        guard isHost else { return }
        connectedIDs = computeConnected()
        transport?.updateAdvert(advert)
        send(.room(players: players, level: level.rawValue, connected: Array(connectedIDs), hostID: myID), toAll: true)
        connectToPlayers()
        refreshLinkCount()
    }

    /// Every phone keeps a direct connection to all the players in the list (the transport skips the ones it has).
    private func connectToPlayers() {
        transport?.connect(to: players.filter { $0.id != myID }.map { VersusContact(id: $0.id, contact: $0.contact) })
    }

    private func refreshLinkCount() {
        let connected = Set(transport?.peers ?? [])
        linkCount = players.filter { $0.id != myID && connected.contains($0.id) }.count
    }

    private func isPlayer(_ peer: VersusPeerID) -> Bool { players.contains { $0.id == peer } }

    /// Host: are these two players connected? The host knows its own connections; the guests tell theirs in `links`.
    private func linked(_ a: UUID, _ b: UUID) -> Bool {
        if a == myID || b == myID {
            return transport?.peers.contains(a == myID ? b : a) ?? false
        }
        return guestLinks[a]?.contains(b) == true && guestLinks[b]?.contains(a) == true
    }

    private func computeConnected() -> Set<UUID> {
        Set(players.filter { p in players.allSatisfy { $0.id == p.id || linked(p.id, $0.id) } }.map(\.id))
    }

    /// The links changed: the host tells everybody if the waiting room looks different now.
    private func linksChanged() {
        refreshLinkCount()
        guard isHost, state == .waitingRoom || state == .preparing else { return }
        if computeConnected() != connectedIDs { roomChanged() }
        if state == .preparing { checkPrepare(now: CACurrentMediaTime()) }
    }

    /// A guest tells the host which phones it is connected to (only when it changed).
    private func sendLinks() {
        guard !isHost, hasWelcome, let hostID, let transport else { return }
        let now = Set(transport.peers)
        guard now != lastSentLinks else { return }
        lastSentLinks = now
        send(.links(Array(now)), to: hostID)
    }

    /// The slot of a player that flies in this race.
    private func raceSlot(of peer: VersusPeerID) -> Int? {
        racePlayers.first { $0.id == peer }?.slot
    }

    /// Host: a player is out of the list.
    private func removePlayer(of peer: VersusPeerID) {
        guestLinks[peer] = nil
        readyFrom[peer] = nil
        awaitingBack.remove(peer)
        guard isPlayer(peer) else { return }
        players.removeAll { $0.id == peer }
        roomChanged()
    }

    private func dropGuest(_ peer: VersusPeerID) {
        transport?.disconnect(peer)
        lastHeard[peer] = nil
        removePlayer(of: peer)
    }

    private func refuse(_ peer: VersusPeerID, _ reason: VersusRefusal) {
        send(.refused(reason), to: peer)
        transport?.disconnect(peer)
        lastHeard[peer] = nil
        unknownSince[peer] = nil
    }

    // MARK: - Events

    private func handle(_ event: VersusTransportEvent) {
        switch event {
        case .racesChanged(let list):
            races = list
        case .browsingReady:
            localNetworkDenied = false
        case .hostingReady:
            // Only the first host waits for this. A new host (after the host left) is already in the room.
            guard state == .searching, isHost else { return }
            localNetworkDenied = false
            setState(.waitingRoom)
            startTick()
        case .failed(let failure):
            handleFailure(failure)
        case .peerConnected(let peer):
            let now = CACurrentMediaTime()
            lastHeard[peer] = now
            if hostID == nil, isJoining {
                // The first phone that connects is the host (this phone made this connection to the race).
                hostID = peer
                lastHostMessage = now
                send(.hello(version: versusProtocolVersion, name: sendName, ship: Ship.selected.rawValue,
                            contact: Self.cleanContact(transport?.localContact ?? "")), to: peer)
            }
            // A phone that is not the host and not in the list yet has 6 seconds to be in it.
            if peer != hostID, !isPlayer(peer) { unknownSince[peer] = now }
            linksChanged()
            sendLinks()
        case .peerDisconnected(let peer):
            unknownSince[peer] = nil
            peerLost(peer, .disconnected)
        case .received(let data, let peer):
            guard let message = try? JSONDecoder().decode(VersusMessage.self, from: data) else {
                transport?.disconnect(peer)   // data that cannot be read
                unknownSince[peer] = nil
                peerLost(peer, .disconnected)
                return
            }
            let now = CACurrentMediaTime()
            // Data is accepted from the host and from the players in the list. Only a hello may come from anybody,
            // and only the host reads it.
            guard isPlayer(peer) || peer == hostID else {
                if isHost, case .hello(let version, let name, let ship, let contact) = message {
                    lastHeard[peer] = now
                    handleHello(from: peer, version: version, name: name, ship: ship, contact: contact)
                }
                return
            }
            lastHeard[peer] = now
            process(message, from: peer)
        }
    }

    private func handleFailure(_ failure: VersusFailure) {
        switch failure {
        case .localNetworkDenied:
            // Stay on the list page. When the permission comes, the search works by itself or on the next
            // time the app is active.
            if state == .searching { isJoining = false; tick?.cancel(); tick = nil }
            localNetworkDenied = true
        case .other:
            if state == .searching, !isHost, !isJoining {
                // The search failed: try again in 3 seconds.
                stopNetwork()
                races = []
                notice = "NETWORK ERROR"
                retryTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard let self, !Task.isCancelled, self.state == .searching, self.transport == nil,
                          !self.isSuspended else { return }
                    self.startNetwork()
                }
            } else if state == .searching {
                returnToList(notice: "COULD NOT CONNECT")
            }
            // In a room or a race the players stay connected to each other. If only the advert failed, the room
            // goes on; new players just cannot find it.
        }
    }

    // MARK: - A player is gone

    private enum Loss { case left, disconnected, silent }

    /// A phone left (`leave`), lost its connection, or sent nothing for too long. The same rule for everybody:
    /// in a race its ship is marked as gone at the last distance; the rest of the room is the host's business.
    private func peerLost(_ peer: VersusPeerID, _ loss: Loss) {
        lastHeard[peer] = nil
        claims[peer] = nil
        if raceStarted, let slot = raceSlot(of: peer), markGone(slot: slot) { updateTable() }
        if peer == hostID, !isHost {
            hostDisappeared(peer, loss)
        } else if isHost {
            if loss != .disconnected { transport?.disconnect(peer) }
            removePlayer(of: peer)
            linksChanged()
        } else {
            if loss == .silent { transport?.disconnect(peer) }   // in the waiting room the transport tries again
            linksChanged()
            sendLinks()
        }
    }

    // MARK: - The host is gone

    /// The host of this phone is gone. The connected player with the lowest slot becomes the host. If no other
    /// player is connected, there is no host any more.
    private func hostDisappeared(_ old: UUID, _ loss: Loss) {
        guard hostID == old, !isHost else { return }
        guard hasWelcome else {
            returnToList(notice: loss == .left ? "THE HOST LEFT" : "COULD NOT CONNECT")
            return
        }
        let now = CACurrentMediaTime()
        hostID = nil
        hostGoneAt = now
        // A race that has not started is forgotten: everybody goes back to the waiting room of the new host.
        if raceID != nil, !raceStarted { returnToRoom(notice: nil) }
        let connected = Set(transport?.peers ?? [])
        let others = players.filter { $0.id != old && $0.id != myID && connected.contains($0.id) }
        guard !others.isEmpty else {
            hostGoneAt = nil
            if !raceStarted { returnToList(notice: "THE HOST LEFT") }   // in a race: fly to the end, then LEAVE
            return
        }
        if state == .waitingRoom {
            roomNotice = "THE HOST LEFT"
            roomNoticeUntil = now + 3
        }
        let candidates = others + players.filter { $0.id == myID }
        if candidates.min(by: { $0.slot < $1.slot })?.id == myID {
            takeOver(replacing: old)
        } else {
            adoptClaim()
        }
    }

    /// This phone is the new host: the old host and the players that are not connected to this phone leave the
    /// list, the room is sent with this id, and the race is advertised again on the same transport (the
    /// connections between the players stay open).
    private func takeOver(replacing old: UUID?) {
        let connected = Set(transport?.peers ?? [])
        hostID = myID
        hostGoneAt = nil
        tookOverAt = CACurrentMediaTime()
        clockOffsets[myID] = 0
        claims = [:]
        players.removeAll { $0.id != myID && ($0.id == old || !connected.contains($0.id)) }
        guestLinks = [:]
        readyFrom = [:]
        lastSentLinks = nil
        if state == .waitingRoom {
            roomNotice = "YOU ARE THE HOST NOW"
            roomNoticeUntil = nil
        }
        roomChanged()
        transport?.startHosting(advert)   // if this fails, the room goes on without new players
    }

    /// A phone that was told it is not the host: it has lost the group.
    private func lostGroup() {
        tookOverAt = nil
        hostGoneAt = nil
        transport?.stopHosting()
        hostID = nil
        if raceStarted && (state == .racing || state == .results) { return }   // fly to the end, then LEAVE
        returnToList(notice: "CONNECTION LOST")
    }

    /// The room of a player that says it is the host. A phone takes a new host only from the connection of that
    /// player. If this phone has no host, it takes it (and with two players the lowest slot wins). If its own host
    /// is still connected, it waits 6 seconds: after that the claim gets `hostIs` and is ignored.
    private func handleRoom(from peer: UUID, list: [VersusPlayer], levelRaw: String, connected: [UUID], claimed: UUID) {
        guard claimed == peer, hasWelcome || isHost, let newLevel = GameMode(rawValue: levelRaw), newLevel.isLevel,
              let clean = Self.validated(list), clean.contains(where: { $0.id == myID }),
              let claimSlot = clean.first(where: { $0.id == peer })?.slot else { return }
        let now = CACurrentMediaTime()
        if hostID == peer {
            applyRoom(from: peer, clean, newLevel, connected)
        } else if isHost {
            // Two players say that they are the host: the lowest slot wins. The other one is not in the way.
            guard claimSlot < mySlot else { return }
            applyRoom(from: peer, clean, newLevel, connected)
        } else if hostID == nil {
            if let other = claims.min(by: { $0.value.slot(of: $0.key) < $1.value.slot(of: $1.key) }),
               other.value.slot(of: other.key) < claimSlot {
                return   // a claim with a lower slot is waiting already
            }
            applyRoom(from: peer, clean, newLevel, connected)
        } else if let current = hostID, now < claimWindowEnd,
                  let currentSlot = players.first(where: { $0.id == current })?.slot, claimSlot < currentSlot {
            applyRoom(from: peer, clean, newLevel, connected)   // a host that was taken a moment ago: lowest slot wins
        } else {
            claims[peer] = Claim(since: claims[peer]?.since ?? now, players: clean, level: newLevel, connected: connected)
        }
    }

    /// Takes the room of the host (the same host as before, or a new one).
    private func applyRoom(from peer: UUID, _ clean: [VersusPlayer], _ newLevel: GameMode, _ connected: [UUID]) {
        guard let me = clean.first(where: { $0.id == myID }) else { return }
        let changed = hostID != peer
        if isHost {   // this phone was a host and gives it up
            tookOverAt = nil
            transport?.stopHosting()
        }
        hostID = peer
        hostGoneAt = nil
        claims[peer] = nil
        if changed {
            claimWindowEnd = CACurrentMediaTime() + Self.newHostTime
            // The clock of the new host: new samples, 10 new pings.
            samples = []
            pingsSent = 0
            nextPing = 0
            guestLinks = [:]
            lastSentLinks = nil
            if raceID != nil, !raceStarted { returnToRoom(notice: nil) }
        }
        mySlot = me.slot
        players = clean
        connectedIDs = Set(connected.filter { id in clean.contains { $0.id == id } })
        for player in clean { unknownSince[player.id] = nil }
        connectToPlayers()
        refreshLinkCount()
        if state == .searching || state == .waitingRoom { level = newLevel }
        if changed, state == .waitingRoom, roomNotice == nil { roomNotice = "THE HOST LEFT"; roomNoticeUntil = CACurrentMediaTime() + 3 }
        isJoining = false
        if state == .searching { setState(.waitingRoom) }
        sendLinks()
    }

    /// The host is gone and claims have come: the one with the lowest slot is the new host.
    private func adoptClaim() {
        guard hostID == nil, let best = claims.min(by: { $0.value.slot(of: $0.key) < $1.value.slot(of: $1.key) }) else { return }
        claims[best.key] = nil
        applyRoom(from: best.key, best.value.players, best.value.level, best.value.connected)
    }

    /// A claim that waited 6 seconds: if the own host is still there, the claimer gets `hostIs`.
    private func resolveClaims(now: Double) {
        for (peer, claim) in claims where now - claim.since > Self.timeout {
            if hostID == nil {
                adoptClaim()
            } else if let current = hostID, current != peer, transport?.peers.contains(current) == true {
                claims[peer] = nil
                send(.hostIs(current), to: peer)
            }
        }
    }

    // MARK: - Messages

    /// The host reads a hello: a new player, or a refusal.
    private func handleHello(from peer: VersusPeerID, version: Int, name: String, ship: String, contact: String) {
        guard peer != myID, !isPlayer(peer) else { return }
        guard version == versusProtocolVersion else { return refuse(peer, .version) }
        guard state == .waitingRoom else { return refuse(peer, .started) }
        guard players.count < versusMaxPlayers,
              let slot = (0..<versusMaxPlayers).first(where: { s in !players.contains { $0.slot == s } })
        else { return refuse(peer, .full) }
        // The player is the peer: the id comes from the connection, never from the message.
        players.append(VersusPlayer(id: peer, name: Self.cleanName(name).trimmingCharacters(in: .whitespaces).nonEmpty ?? "PILOT",
                                    ship: Ship(rawValue: ship)?.rawValue ?? Ship.manta.rawValue, slot: slot,
                                    contact: Self.cleanContact(contact)))
        unknownSince[peer] = nil
        send(.welcome(slot: slot), to: peer)
        roomChanged()
    }

    /// A message from the host or from a player in the list (the sender always comes from the connection).
    private func process(_ message: VersusMessage, from peer: VersusPeerID) {
        switch message {
        // Room
        case .hello:
            break   // only from a phone that is not in the list
        case .welcome(let slot):
            guard peer == hostID, !hasWelcome, (0..<versusMaxPlayers).contains(slot) else { return }
            mySlot = slot
            hasWelcome = true
            pingsSent = 0
            nextPing = 0
            lastSentLinks = nil
            sendLinks()
        case .refused(let reason):
            guard peer == hostID, !hasWelcome else { return }
            returnToList(notice: reason.text)
        case .room(let list, let levelRaw, let connected, let claimed):
            guard connected.count <= versusMaxPlayers else { return }
            handleRoom(from: peer, list: list, levelRaw: levelRaw, connected: connected, claimed: claimed)
        case .ping(let sent):
            guard isHost, sent.isFinite else { return }
            send(.pong(sent: sent, host: CACurrentMediaTime()), to: peer)
        case .pong(let sent, let host):
            guard peer == hostID, !isHost, sent.isFinite, host.isFinite else { return }
            let received = CACurrentMediaTime()
            let roundTrip = received - sent
            guard roundTrip >= 0, roundTrip < 10 else { return }
            samples.append((roundTrip, host - (sent + received) / 2))
            if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
            if let best = samples.min(by: { $0.roundTrip < $1.roundTrip }) { clockOffsets[peer] = best.offset }
        case .leave:
            transport?.disconnect(peer)
            peerLost(peer, .left)
        case .ship(let raw):
            // The player comes from the connection, never from the message. Unknown ships are ignored.
            guard isHost, state == .waitingRoom || state == .preparing, let ship = Ship(rawValue: raw),
                  let index = players.firstIndex(where: { $0.id == peer }) else { return }
            players[index].ship = ship.rawValue
            roomChanged()
        case .links(let list):
            guard isHost, list.count <= 16 else { return }
            guestLinks[peer] = Set(list)
            linksChanged()
        case .alive:
            break   // the time of the message is what counts
        case .hostIs:
            // A phone that took over the host (and is not told it is wrong) has lost the group.
            guard isHost, let took = tookOverAt, CACurrentMediaTime() - took < 30 else { return }
            lostGroup()
        case .inRoom:
            guard isHost else { return }
            awaitingBack.remove(peer)
            if awaitingBack.isEmpty { transport?.updateAdvert(advert) }
        case .backToRoom(let notice):
            guard peer == hostID, raceID != nil else { return }
            returnToRoom(notice: notice)

        // The start
        case .prepare(let id, let seed, let levelRaw, let list):
            guard peer == hostID else { return }
            guestPrepare(raceID: id, seed: seed, levelRaw: levelRaw, list: list)
        case .ready(let id, let fingerprint):
            guard isHost, id == raceID, state == .preparing, let value = UInt64(fingerprint) else { return }
            readyFrom[peer] = value
            checkPrepare(now: CACurrentMediaTime())
        case .excluded(let id, let reason):
            guard peer == hostID, id == raceID, state == .preparing || (state == .results && raceNotice == nil) else { return }
            raceNotice = reason.text
            if state == .preparing { setState(.results) }
        case .go(let id, let gid, let startAt, let flying):
            // From the host, or one time from any player that got it: the start must not depend on the host.
            applyGo(raceID: id, hostID: gid, startAt: startAt, flying: flying, relay: true)

        // The race: every phone is equal
        case .position(let id, let runTime, let y, let hits):
            guard id == raceID, raceStarted, let slot = raceSlot(of: peer), var entry = entries[slot],
                  entry.status == .flying, Self.valid(runTime: runTime, y: y, hits: hits) else { return }
            entry.lastRunTime = runTime
            entry.lastY = y
            entry.hits = hits
            entry.hasSample = true
            entries[slot] = entry
            display?.opponentSample(slot: slot, runTime: runTime, y: y)
        case .out(let id, let meters, let hits):
            guard id == raceID, raceStarted, let slot = raceSlot(of: peer), slot != mySlot,
                  (0...raceMeters).contains(meters), (0...100_000).contains(hits) else { return }
            if markDone(slot: slot, status: .out, meters: meters, hits: hits) { updateTable() }
        case .finished(let id, let hits):
            guard id == raceID, raceStarted, let slot = raceSlot(of: peer), slot != mySlot,
                  (0...100_000).contains(hits) else { return }
            if markDone(slot: slot, status: .finished, meters: raceMeters, hits: hits) { updateTable() }
        case .table(let id, let list):
            guard id == raceID, raceStarted, list.count <= versusMaxPlayers else { return }
            mergeTable(list)
        }
    }

    /// A run time, height and number of hits from the network: finite and in a sensible range.
    private static func valid(runTime: Double, y: Double, hits: Int) -> Bool {
        runTime.isFinite && y.isFinite && (-30...3000).contains(runTime) && (-500...1000).contains(y)
            && (0...100_000).contains(hits)
    }

    /// The player list of the host, checked: at most 8, slots 0...7 and different, ids different, names and ships clean.
    private static func validated(_ list: [VersusPlayer]) -> [VersusPlayer]? {
        guard !list.isEmpty, list.count <= versusMaxPlayers,
              Set(list.map(\.slot)).count == list.count, Set(list.map(\.id)).count == list.count,
              list.allSatisfy({ (0..<versusMaxPlayers).contains($0.slot) }) else { return nil }
        return list.map { player in
            VersusPlayer(id: player.id, name: cleanName(player.name).nonEmpty ?? "PILOT",
                         ship: Ship(rawValue: player.ship)?.rawValue ?? Ship.manta.rawValue, slot: player.slot,
                         contact: cleanContact(player.contact))
        }.sorted { $0.slot < $1.slot }
    }

    /// A contact from the network: no control characters, at most 64 characters. The session never reads it.
    static func cleanContact(_ text: String) -> String {
        String(text.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }.prefix(64))
    }

    // MARK: - Timers

    /// Every 0.1 s while a race is joined or hosted: the silence rules, the pings and `alive`.
    private func onTick() {
        let now = CACurrentMediaTime()
        guard transport != nil else { return }
        if let until = roomNoticeUntil, now >= until {
            roomNoticeUntil = nil
            roomNotice = nil
        }
        // A phone that is connected but not in the list after 6 seconds is closed.
        for (peer, since) in unknownSince {
            if peer == hostID || isPlayer(peer) {
                unknownSince[peer] = nil
            } else if now - since > Self.timeout {
                unknownSince[peer] = nil
                lastHeard[peer] = nil
                transport?.disconnect(peer)
            }
        }
        // Joining: no welcome in 6 seconds.
        if isJoining, !hasWelcome, now - lastHostMessage > Self.timeout {
            returnToList(notice: "COULD NOT CONNECT")
            return
        }
        // No data: in a race 5 seconds, otherwise 6. `alive` keeps a player that does not fly any more.
        let limit = raceStarted ? Self.raceSilence : Self.timeout
        for (peer, heard) in lastHeard where now - heard > limit && (peer == hostID || isPlayer(peer)) {
            peerLost(peer, .silent)
            if transport == nil { return }
        }
        // No new host in 8 seconds: this phone has lost the group.
        if hostID == nil, let gone = hostGoneAt {
            if !claims.isEmpty { adoptClaim() }
            if hostID == nil, now - gone > Self.newHostTime {
                hostGoneAt = nil
                if !(raceStarted && (state == .racing || state == .results)) {
                    returnToList(notice: "CONNECTION LOST")
                    return
                }
            }
        }
        resolveClaims(now: now)
        if !awaitingBack.isEmpty, now > awaitingDeadline {
            awaitingBack = []
            if isHost { transport?.updateAdvert(advert) }
        }
        if isHost {
            if state == .preparing { checkPrepare(now: now) }
        } else if hasWelcome, let hostID, now >= nextPing {
            // 10 pings 0.1 s apart, then one every 2 s.
            send(.ping(sent: now), to: hostID)
            pingsSent += 1
            nextPing = now + (pingsSent < 10 ? 0.1 : 2.0)
        }
        // `alive` to all, also from players that do not fly any more.
        if (isHost || hasWelcome), now >= nextAlive {
            nextAlive = now + (state == .racing || state == .results ? 1.0 : 2.0)
            send(.alive, toAll: true)
        }
    }

    // MARK: - The race: prepare and start

    /// START (the host): the seed and the race id are made, the course is made on every phone, and when all have
    /// answered (5 s at most) the race starts 4 s later.
    func startRace() {
        guard isHost, state == .waitingRoom, players.count >= 2, display != nil, transport != nil else { return }
        resetRace()
        roomNotice = nil
        let id = UUID()
        let seed = UInt64.random(in: 0...UInt64.max)
        raceID = id
        raceLevel = level
        racePlayers = players
        prepareDeadline = CACurrentMediaTime() + Self.prepareTime
        setState(.preparing)
        transport?.updateAdvert(advert)   // the advert says racing
        send(.prepare(raceID: id, seed: String(seed), level: level.rawValue, players: players), toAll: true)
        buildCourse(seed: seed, level: level, raceID: id) { [weak self] course in
            guard let self else { return }
            self.course = course
            self.raceMeters = course.raceMeters
            self.hostFingerprint = course.fingerprint
            self.checkPrepare(now: CACurrentMediaTime())
        }
    }

    /// Makes the course in the background (not on the main actor).
    private func buildCourse(seed: UInt64, level: GameMode, raceID: UUID,
                             completion: @escaping @MainActor (VersusCourse) -> Void) {
        courseTask?.cancel()
        courseTask = Task { [weak self] in
            let course = await Task.detached(priority: .userInitiated) {
                VersusCourse.make(seed: seed, level: level, tuning: LevelTuning.forMode(level),
                                  raceMeters: VersusCourse.raceMeters(for: level))
            }.value
            guard let self, !Task.isCancelled, self.raceID == raceID else { return }
            completion(course)
        }
    }

    /// Host: everybody has answered and is connected to the others, or the time is up.
    private func checkPrepare(now: Double) {
        guard isHost, state == .preparing else { return }
        let guests = players.filter { $0.id != myID }
        let allAnswered = hostFingerprint != nil && guests.allSatisfy { readyFrom[$0.id] != nil }
        let allLinked = players.allSatisfy { p in players.allSatisfy { $0.id == p.id || linked(p.id, $0.id) } }
        if (allAnswered && allLinked) || now >= prepareDeadline { finishPrepare() }
    }

    private func finishPrepare() {
        guard isHost, state == .preparing, let raceID, course != nil, let fingerprint = hostFingerprint,
              let me = players.first(where: { $0.id == myID }) else {
            returnToRoom(notice: .notEnoughPlayers, tell: true)   // the course of the host is not ready
            return
        }
        // Who flies: the host, and the guests with the same fingerprint. The others see the reason.
        var flying = [me]
        var excluded: [(VersusPeerID, VersusExclusion)] = []
        for player in players where player.id != myID {
            if let answer = readyFrom[player.id] {
                if answer == fingerprint { flying.append(player) } else { excluded.append((player.id, .version)) }
            } else {
                excluded.append((player.id, .notReady))
            }
        }
        // Players that are not connected to all the others are taken out: first the guest with the most missing
        // connections, with the same number the highest slot. Never the host.
        func missing(_ p: VersusPlayer) -> Int {
            flying.filter { $0.id != p.id && !linked(p.id, $0.id) }.count
        }
        while let worst = flying.filter({ $0.id != myID && missing($0) > 0 })
            .max(by: { (missing($0), $0.slot) < (missing($1), $1.slot) }) {
            flying.removeAll { $0.id == worst.id }
            excluded.append((worst.id, .notConnected))
        }
        guard flying.count >= 2 else {
            returnToRoom(notice: .notEnoughPlayers, tell: true)
            return
        }
        for (peer, reason) in excluded { send(.excluded(raceID: raceID, reason: reason), to: peer) }
        let slots = flying.map(\.slot).sorted()
        let startAt = CACurrentMediaTime() + Self.startDelay
        // To all phones in the room, also the ones that do not fly (they show the results). Then the host starts
        // like every other phone; from here on the host has no special task.
        send(.go(raceID: raceID, hostID: myID, startAt: startAt, flying: slots), toAll: true)
        applyGo(raceID: raceID, hostID: myID, startAt: startAt, flying: slots, relay: false)
    }

    private func opponents(of flying: [VersusPlayer]) -> [VersusOpponent] {
        flying.filter { $0.id != myID }.map {
            VersusOpponent(slot: $0.slot, name: $0.name, ship: Ship(rawValue: $0.ship) ?? .manta,
                           color: UIColor(versusColor(slot: $0.slot)))
        }
    }

    /// The host wants a race. The course is made, then this phone answers.
    private func guestPrepare(raceID id: UUID, seed seedText: String, levelRaw: String, list: [VersusPlayer]) {
        guard state == .waitingRoom, let seed = UInt64(seedText),
              let newLevel = GameMode(rawValue: levelRaw), newLevel.isLevel,
              let clean = Self.validated(list), clean.contains(where: { $0.id == myID }) else { return }
        resetRace()
        raceID = id
        raceLevel = newLevel
        level = newLevel
        racePlayers = clean
        roomNotice = nil
        setState(.preparing)
        pingsSent = 5   // 5 new pings: the clock is checked again before the start
        nextPing = 0
        buildCourse(seed: seed, level: newLevel, raceID: id) { [weak self] course in
            guard let self, let hostID = self.hostID else { return }
            self.course = course
            self.raceMeters = course.raceMeters
            self.send(.ready(raceID: id, fingerprint: String(course.fingerprint)), to: hostID)
        }
    }

    /// The start, on the clock of the host that started the race (`gid`). It is changed to the clock of this phone
    /// with the offset for that host, which is not asked for again. The first `go` starts the race and is sent
    /// one time to all the others; every later `go` of the same race is ignored. So all phones start, also when
    /// the host leaves at this moment. A phone without an offset for `gid` does not use the `go`.
    private func applyGo(raceID id: UUID, hostID gid: UUID, startAt: Double, flying: [Int], relay: Bool) {
        guard id == raceID, !raceStarted, state == .preparing || state == .results,
              startAt.isFinite, flying.count <= versusMaxPlayers, Set(flying).count == flying.count,
              flying.allSatisfy({ (0..<versusMaxPlayers).contains($0) }),
              let offset = clockOffsets[gid] else { return }
        raceStarted = true
        if relay { send(.go(raceID: id, hostID: gid, startAt: startAt, flying: flying), toAll: true) }
        // The prepare list can be older than a ship change: the room message always comes before go.
        racePlayers = racePlayers.filter { flying.contains($0.slot) }.map { racer in
            guard let current = players.first(where: { $0.id == racer.id }) else { return racer }
            var updated = racer
            updated.ship = current.ship
            return updated
        }
        // Every phone has the entries of all players that fly.
        entries = Dictionary(racePlayers.map { ($0.slot, VersusRaceEntry(player: $0)) }, uniquingKeysWith: { first, _ in first })
        guard flying.contains(mySlot), state == .preparing else {
            updateTable()   // this phone does not fly: it only shows the results
            if state == .preparing { setState(.results) }
            return
        }
        let localStart = startAt - offset
        guard let course, localStart - CACurrentMediaTime() >= Self.minimumStartTime else {
            // Too late for the countdown: this phone does not fly.
            raceNotice = "TOO LATE"
            markDone(slot: mySlot, status: .out, meters: 0, hits: 0)
            send(.out(raceID: id, meters: 0, hits: 0), toAll: true)
            setState(.results)
            updateTable()
            return
        }
        setState(.racing)
        raceSceneActive = true
        display?.startVersusRace(course: course, startAt: localStart, opponents: opponents(of: racePlayers))
        updateTable()
    }

    // MARK: - The race: the table

    /// The distance of a player that is gone, from its last run time (the distance runs at the start speed).
    private func estimatedMeters(_ entry: VersusRaceEntry) -> Int {
        let speed = Double(LevelTuning.forMode(raceLevel).startSpeed)
        return min(raceMeters, max(0, Int(speed * entry.lastRunTime / 20)))
    }

    /// A player is gone at its last distance (if it still flies). Returns whether the table changed.
    @discardableResult
    private func markGone(slot: Int) -> Bool {
        guard let entry = entries[slot], entry.status == .flying else { return false }
        return markDone(slot: slot, status: .gone, meters: estimatedMeters(entry), hits: entry.hits)
    }

    /// A player is out, finished or gone. A row is only taken if it is better than the one that is known: any
    /// row is better than flying; out or finished is better than gone; for two gone rows more meters is
    /// better, then more hits. Returns whether the entry changed (the caller works out the table).
    @discardableResult
    private func markDone(slot: Int, status: VersusResultStatus, meters: Int, hits: Int) -> Bool {
        guard status != .flying, var entry = entries[slot] else { return false }
        let newMeters = min(raceMeters, max(0, meters))
        let newHits = max(0, hits)
        switch entry.status {
        case .flying:
            break
        case .gone:
            guard status != .gone || (newMeters, newHits) > (entry.meters, entry.hits) else { return false }
        case .out, .finished:
            return false
        }
        entry.status = status
        entry.meters = newMeters
        entry.hits = newHits
        entries[slot] = entry
        if slot != mySlot {
            switch status {
            case .out: display?.opponentOut(slot: slot)
            default: display?.opponentGone(slot: slot)   // finished, or the connection is lost: the ship fades out
            }
        }
        return true
    }

    /// Works out the table from the own entries and shows it. When nobody flies any more, it is sent to all, so
    /// the tables of all phones become the same.
    private func updateTable() {
        guard raceStarted, let raceID else { return }
        let list = VersusRanking.rows(Array(entries.values))
        let over = !list.contains { $0.status == .flying }
        rows = VersusRanking.sorted(list)
        raceOver = over
        checkPrize(rows: list, over: over)
        if raceSceneActive {
            display?.setFlying(list.filter { $0.status == .flying }.count, of: list.count)
        }
        if over {
            send(.table(raceID: raceID, rows: list.filter { $0.status != .flying }), toAll: true)
        }
    }

    /// The rows of another phone. A row is taken only if it is better than the own one. Rows about the own ship
    /// are ignored, and so is a gone row for a player that still sends data to this phone.
    private func mergeTable(_ list: [VersusResultRow]) {
        var changed = false
        for row in list where row.status != .flying && row.slot != mySlot && entries[row.slot] != nil
            && (0...raceMeters).contains(row.meters) && (0...100_000).contains(row.hits) {
            if row.status == .gone, stillSends(slot: row.slot) { continue }
            if markDone(slot: row.slot, status: row.status, meters: row.meters, hits: row.hits) { changed = true }
        }
        if changed { updateTable() }
    }

    /// Does the player of this slot send data to this phone now?
    private func stillSends(slot: Int) -> Bool {
        guard let id = raceSlotOwner(slot), let heard = lastHeard[id] else { return false }
        return CACurrentMediaTime() - heard < 2
    }

    private func raceSlotOwner(_ slot: Int) -> UUID? { racePlayers.first { $0.slot == slot }?.id }

    /// The prize for winning: TALON, once. Every phone comes here, with the rows of its own table.
    private func checkPrize(rows checked: [VersusResultRow], over: Bool) {
        guard over, wonShip == nil,
              let mine = checked.first(where: { $0.slot == mySlot }),
              mine.place == 1, mine.meters > 0, mine.status == .finished || mine.status == .out else { return }
        let others = checked.filter { $0.slot != mySlot }
        guard !others.isEmpty,
              mine.status == .finished || others.contains(where: { $0.status != .gone }) else { return }
        if Ship.addWon(.talon) { wonShip = .talon }
    }

    // MARK: - The race: the end

    /// RACE AGAIN (the host, when nobody flies any more): everybody goes back to the waiting room.
    func raceAgain() {
        guard isHost, state == .results, raceOver else { return }
        returnToRoom(notice: nil, tell: true)
    }

    /// Back to the waiting room: the scene is cleaned up, the race is forgotten.
    private func returnToRoom(notice: VersusRoomNotice?, tell: Bool = false) {
        if tell && isHost {
            send(.backToRoom(notice), toAll: true)
            awaitingBack = Set(players.map(\.id)).subtracting([myID])
            awaitingDeadline = CACurrentMediaTime() + Self.newHostTime
        }
        endRaceScene()
        resetRace()
        roomNotice = notice?.text
        roomNoticeUntil = nil
        setState(.waitingRoom)
        if isHost {
            roomChanged()
        } else if let hostID {
            send(.inRoom, to: hostID)
        }
    }

    /// The scene goes back to the normal play area and the lobby music (once).
    private func endRaceScene() {
        guard raceSceneActive else { return }
        raceSceneActive = false
        display?.endVersusRace()
    }

    private func resetRace() {
        courseTask?.cancel()
        courseTask = nil
        raceID = nil
        raceStarted = false
        course = nil
        hostFingerprint = nil
        readyFrom = [:]
        entries = [:]
        rows = []
        raceOver = false
        raceNotice = nil
        wonShip = nil
        racePlayers = []
        raceMeters = 0
    }

    // MARK: - Sending

    private func send(_ message: VersusMessage, to peer: VersusPeerID, mode: VersusSendMode = .reliable) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        transport?.send(data, to: peer, mode: mode)
    }

    /// To the host and all the players in the list (the transport skips the ones it is not connected to).
    private func send(_ message: VersusMessage, toAll: Bool, mode: VersusSendMode = .reliable) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        var recipients = Set(players.map(\.id))
        if let hostID { recipients.insert(hostID) }
        recipients.remove(myID)
        for peer in recipients { transport?.send(data, to: peer, mode: mode) }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension VersusSession: VersusRaceReporter {
    func raceFrame(runTime: Double, y: Double, hits: Int) {
        guard state == .racing, raceStarted, let raceID, Self.valid(runTime: runTime, y: y, hits: hits) else { return }
        if var entry = entries[mySlot], entry.status == .flying {
            entry.lastRunTime = runTime
            entry.lastY = y
            entry.hits = hits
            entry.hasSample = true
            entries[mySlot] = entry
        }
        send(.position(raceID: raceID, runTime: runTime, y: y, hits: hits), toAll: true, mode: .latest)
    }

    func raceOut(meters: Int, hits: Int) {
        guard state == .racing, raceStarted, let raceID else { return }
        markDone(slot: mySlot, status: .out, meters: meters, hits: hits)
        send(.out(raceID: raceID, meters: min(raceMeters, max(0, meters)), hits: max(0, hits)), toAll: true)
        setState(.results)
        updateTable()
    }

    func raceFinished(hits: Int) {
        guard state == .racing, raceStarted, let raceID else { return }
        markDone(slot: mySlot, status: .finished, meters: raceMeters, hits: hits)
        send(.finished(raceID: raceID, hits: max(0, hits)), toAll: true)
        setState(.results)
        updateTable()
    }
}
