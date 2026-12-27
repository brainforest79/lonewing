import Foundation
import Observation
import QuartzCore
import SwiftUI
import UIKit

/// The version of the Versus messages. A host refuses a guest with another version.
let versusProtocolVersion = 2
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
    /// A random UUID for each session. Never saved.
    let id: UUID
    var name: String
    /// The raw value of the ship.
    var ship: String
    /// 0...7. The host is 0.
    var slot: Int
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

/// Everything that goes between the phones. The race messages of the next step are new cases here.
enum VersusMessage: Codable {
    /// Guest to host, first message.
    case hello(version: Int, id: UUID, name: String, ship: String)
    /// Host to guest: you are in, this is your slot.
    case welcome(slot: Int)
    case refused(VersusRefusal)
    /// Host to all guests: the whole list of players and the level (raw value).
    case room(players: [VersusPlayer], level: String)
    /// Guest to host, with the time of the guest (CACurrentMediaTime).
    case ping(sent: Double)
    /// Host to guest: the time of the guest that came back, and the time of the host.
    case pong(sent: Double, host: Double)
    case leave
    /// Guest to host: the guest picked another ship (raw value) in the waiting room.
    case ship(String)

    // The race. Every one has the race id; a message with another race id is ignored.
    /// Host to all: the seed is a string (a JSON number can lose digits), the level, and the players.
    case prepare(raceID: UUID, seed: String, level: String, players: [VersusPlayer])
    /// Guest to host: the course is made; the fingerprint is a decimal string.
    case ready(raceID: UUID, fingerprint: String)
    /// Host to a guest that does not fly in this race.
    case excluded(raceID: UUID, reason: VersusExclusion)
    /// Host to the players who fly: the start on the clock of the host, and the slots that fly.
    case go(raceID: UUID, startAt: Double, flying: [Int])
    /// Guest to host, 30 times each second (.latest).
    case position(raceID: UUID, runTime: Double, y: Double, hits: Int)
    /// Host to all guests, 30 times each second (.latest): the newest values of everybody.
    case positions(raceID: UUID, list: [VersusPosition])
    /// A crash and the finish are reliable. A guest sends its own slot; the host sends them to all.
    case out(raceID: UUID, slot: Int, meters: Int, hits: Int)
    case finished(raceID: UUID, slot: Int, hits: Int)
    /// Host to all: the table of the race (the host calculates the places) and whether nobody flies any more.
    case results(raceID: UUID, rows: [VersusResultRow], over: Bool)
    /// Host to all: back to the waiting room (RACE AGAIN, or the race did not start).
    case backToRoom(VersusRoomNotice?)
}

/// The state of Versus. It talks only to a `VersusTransport`, so no other file knows about Wi-Fi.
@Observable @MainActor
final class VersusSession {
    // MARK: What the screens read

    private(set) var state: VersusState = .closed
    /// The races near the phone (guests' list).
    private(set) var races: [VersusRace] = []
    /// A message for the list page ("CONNECTION LOST", "THE HOST LEFT", ...).
    private(set) var notice: String?
    private(set) var localNetworkDenied = false
    private(set) var isJoining = false
    private(set) var players: [VersusPlayer] = []
    private(set) var level: GameMode = .adrift
    private(set) var isHost = false
    private(set) var playerName = ""
    private(set) var mySlot = 0
    /// The id of this phone in this session.
    let myID = UUID()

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
    /// The host is gone during the race: "THE HOST LEFT" or "CONNECTION LOST".
    private(set) var hostGone: String?
    /// The ship this phone won in the race that just ended (new only; nil otherwise).
    private(set) var wonShip: Ship?
    /// A message in the waiting room (the race did not start).
    private(set) var roomNotice: String?

    // MARK: Internals

    @ObservationIgnored private let makeTransport: @MainActor () -> any VersusTransport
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
    @ObservationIgnored private var relayTask: Task<Void, Never>?
    @ObservationIgnored private var raceSceneActive = false
    @ObservationIgnored private var raceMeters = 0
    /// The result of this phone's own run (for the page when the host is gone).
    @ObservationIgnored private var myResult: VersusResultRow?
    // Host
    @ObservationIgnored private var hostFingerprint: UInt64?
    @ObservationIgnored private var readyFrom: [VersusPeerID: UInt64] = [:]
    @ObservationIgnored private var prepareDeadline = 0.0
    @ObservationIgnored private var entries: [Int: VersusRaceEntry] = [:]
    static let prepareTime = 5.0
    static let startDelay = 4.0
    static let minimumStartTime = 1.5
    static let raceSilence = 5.0

    // Host
    /// Which player is behind which connection.
    @ObservationIgnored private var playerByPeer: [VersusPeerID: UUID] = [:]
    @ObservationIgnored private var lastHeard: [VersusPeerID: Double] = [:]

    // Guest
    @ObservationIgnored private var hostPeer: VersusPeerID?
    @ObservationIgnored private var hasWelcome = false
    @ObservationIgnored private var lastHostMessage = 0.0
    @ObservationIgnored private var pingsSent = 0
    @ObservationIgnored private var nextPing = 0.0
    @ObservationIgnored private var samples: [(roundTrip: Double, offset: Double)] = []
    /// Host clock minus own clock, in seconds (CACurrentMediaTime). 0 until the first answer.
    private(set) var clockOffset = 0.0

    static let timeout = 6.0
    private static let maxSamples = 20

    init(transportFactory: @escaping @MainActor () -> any VersusTransport = VersusTransports.makeDefault) {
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

    /// Versus closes: a race that is joined is left, and the whole network stops.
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

    /// The app goes to the background: the race is left (the host closes it for all) and the network stops.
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
        let transport = makeTransport()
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
        playerByPeer = [:]
        lastHeard = [:]
        hostPeer = nil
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
        players = []
        isHost = false
        mySlot = 0
        hasWelcome = false
        pingsSent = 0
        samples = []
        clockOffset = 0
        wantsHosting = false
    }

    /// Tells the others that this phone leaves. The transport sends it before it closes.
    private func sayGoodbye() {
        guard inRoomOrRace || isJoining else { return }
        if isHost {
            send(.leave, toAll: true)
        } else if let hostPeer {
            send(.leave, to: hostPeer)
        }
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
        isHost = true
        mySlot = 0
        level = .adrift
        players = [VersusPlayer(id: myID, name: sendName, ship: Ship.selected.rawValue, slot: 0)]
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
            isHost = false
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
        isHost = false
        hasWelcome = false
        lastHostMessage = CACurrentMediaTime()   // the 6 seconds for the connection start now
        startTick()
    }

    /// A race that is full or racing cannot be joined.
    func canJoin(_ race: VersusRace) -> Bool {
        race.state == .waiting && race.players < versusMaxPlayers && GameMode.levels.contains { $0.rawValue == race.level }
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
        } else if let hostPeer {
            send(.ship(ship.rawValue), to: hostPeer)
        }
    }

    /// LEAVE: a guest goes back to the list; the host closes the race for all.
    func leave() {
        guard inRoomOrRace || isJoining else { return }
        sayGoodbye()
        returnToList(notice: nil)
    }

    // MARK: - Host: the room

    private var advert: VersusAdvert {
        VersusAdvert(hostName: sendName, level: level.rawValue, players: players.count,
                     state: (state == .preparing || state == .racing || state == .results) ? .racing : .waiting, version: versusProtocolVersion)
    }

    /// The list of players or the level changed: tell the guests and the phones near.
    private func roomChanged() {
        transport?.updateAdvert(advert)
        send(.room(players: players, level: level.rawValue), toAll: true)
    }

    /// The slot of the player behind a connection.
    private func slot(of peer: VersusPeerID) -> Int? {
        guard let id = playerByPeer[peer] else { return nil }
        return players.first { $0.id == id }?.slot
    }

    private func removePlayer(of peer: VersusPeerID) {
        lastHeard[peer] = nil
        readyFrom[peer] = nil
        guard let id = playerByPeer.removeValue(forKey: peer) else { return }
        let gone = players.first { $0.id == id }
        players.removeAll { $0.id == id }
        // A player that leaves in the race is out at its last distance.
        if let gone, state == .racing || state == .results, let entry = entries[gone.slot], entry.status == .flying {
            markDone(slot: gone.slot, status: .gone, meters: estimatedMeters(entry), hits: entry.hits)
        }
        roomChanged()
    }

    private func dropGuest(_ peer: VersusPeerID) {
        transport?.disconnect(peer)
        removePlayer(of: peer)
    }

    private func refuse(_ peer: VersusPeerID, _ reason: VersusRefusal) {
        send(.refused(reason), to: peer)
        transport?.disconnect(peer)
        lastHeard[peer] = nil
    }

    // MARK: - Events

    private func handle(_ event: VersusTransportEvent) {
        switch event {
        case .racesChanged(let list):
            races = list
        case .browsingReady:
            localNetworkDenied = false
        case .hostingReady:
            guard state == .searching, isHost else { return }
            localNetworkDenied = false
            setState(.waitingRoom)
            startTick()
        case .failed(let failure):
            handleFailure(failure)
        case .peerConnected(let peer):
            if isHost {
                lastHeard[peer] = CACurrentMediaTime()
            } else {
                hostPeer = peer
                lastHostMessage = CACurrentMediaTime()
                send(.hello(version: versusProtocolVersion, id: myID, name: sendName, ship: Ship.selected.rawValue),
                     to: peer)
            }
        case .peerDisconnected(let peer):
            if isHost {
                removePlayer(of: peer)
            } else if peer == hostPeer {
                hostLost(hasWelcome ? "CONNECTION LOST" : "COULD NOT CONNECT")
            }
        case .received(let data, let peer):
            guard let message = try? JSONDecoder().decode(VersusMessage.self, from: data) else {
                transport?.disconnect(peer)   // data that cannot be read
                if isHost { removePlayer(of: peer) } else if peer == hostPeer {
                    hostLost("CONNECTION LOST")
                }
                return
            }
            if isHost { hostReceived(message, from: peer) } else { guestReceived(message, from: peer) }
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
            } else if isHost {
                returnToList(notice: "CONNECTION LOST")
            } else {
                hostLost("CONNECTION LOST")
            }
        }
    }

    /// The host is gone. Before the race this is the list page with a message; in a race the guest flies on to the
    /// end without the others, and the results page shows the message.
    private func hostLost(_ text: String) {
        guard !isHost else { return }
        switch state {
        case .racing, .results:
            guard hostGone == nil else { return }
            tick?.cancel()
            tick = nil
            transport?.close()
            transport = nil
            hostPeer = nil
            hostGone = text
            display?.removeOpponents()
            showOwnResultOnly()
        default:
            returnToList(notice: text)
        }
    }

    /// The host is gone: the table has only this player (if the run is over).
    private func showOwnResultOnly() {
        raceOver = true
        rows = myResult.map { [$0] } ?? []
    }

    // MARK: - Host: messages

    private func hostReceived(_ message: VersusMessage, from peer: VersusPeerID) {
        lastHeard[peer] = CACurrentMediaTime()
        switch message {
        case .hello(let version, let id, let name, let ship):
            guard playerByPeer[peer] == nil else { return }
            guard version == versusProtocolVersion else { return refuse(peer, .version) }
            guard state == .waitingRoom else { return refuse(peer, .started) }
            guard players.count < versusMaxPlayers,
                  let slot = (0..<versusMaxPlayers).first(where: { s in !players.contains { $0.slot == s } })
            else { return refuse(peer, .full) }
            guard id != myID, !players.contains(where: { $0.id == id }) else { return dropGuest(peer) }
            let player = VersusPlayer(id: id, name: Self.cleanName(name).trimmingCharacters(in: .whitespaces).nonEmpty ?? "PILOT",
                                      ship: Ship(rawValue: ship)?.rawValue ?? Ship.manta.rawValue, slot: slot)
            players.append(player)
            playerByPeer[peer] = id
            send(.welcome(slot: slot), to: peer)
            roomChanged()
        case .ping(let sent):
            guard playerByPeer[peer] != nil, sent.isFinite else { return }
            send(.pong(sent: sent, host: CACurrentMediaTime()), to: peer)
        case .leave:
            dropGuest(peer)
        case .ready(let id, let fingerprint):
            guard id == raceID, state == .preparing, playerByPeer[peer] != nil,
                  let value = UInt64(fingerprint) else { return }
            readyFrom[peer] = value
            checkPrepare(now: CACurrentMediaTime())
        case .position(let id, let runTime, let y, let hits):
            guard id == raceID, state == .racing || state == .results, let slot = slot(of: peer),
                  var entry = entries[slot], entry.status == .flying,
                  Self.valid(runTime: runTime, y: y, hits: hits) else { return }
            entry.lastRunTime = runTime
            entry.lastY = y
            entry.hits = hits
            entry.hasSample = true
            entries[slot] = entry
            display?.opponentSample(slot: slot, runTime: runTime, y: y)   // the host shows the guest too
        case .out(let id, let slot, let meters, let hits):
            guard id == raceID, slot == self.slot(of: peer), (0...raceMeters).contains(meters), hits >= 0 else { return }
            markDone(slot: slot, status: .out, meters: meters, hits: hits)
        case .finished(let id, let slot, let hits):
            guard id == raceID, slot == self.slot(of: peer), hits >= 0 else { return }
            markDone(slot: slot, status: .finished, meters: raceMeters, hits: hits)
        case .ship(let raw):
            // The player comes from the connection, never from the message. Unknown ships are ignored.
            guard state == .waitingRoom || state == .preparing, let id = playerByPeer[peer], let ship = Ship(rawValue: raw),
                  let index = players.firstIndex(where: { $0.id == id }) else { return }
            players[index].ship = ship.rawValue
            roomChanged()
        case .welcome, .refused, .room, .pong, .prepare, .excluded, .go, .positions, .results, .backToRoom:
            break   // messages for guests
        }
    }

    /// A run time, height and number of hits from the network: finite and in a sensible range.
    private static func valid(runTime: Double, y: Double, hits: Int) -> Bool {
        runTime.isFinite && y.isFinite && (-30...3000).contains(runTime) && (-500...1000).contains(y)
            && (0...100_000).contains(hits)
    }

    // MARK: - Guest: messages

    private func guestReceived(_ message: VersusMessage, from peer: VersusPeerID) {
        guard peer == hostPeer else { return }
        lastHostMessage = CACurrentMediaTime()
        switch message {
        case .welcome(let slot):
            guard (0..<versusMaxPlayers).contains(slot) else { return }
            mySlot = slot
            hasWelcome = true
            pingsSent = 0
            nextPing = 0
        case .refused(let reason):
            returnToList(notice: reason.text)
        case .room(let list, let levelRaw):
            guard hasWelcome, let newLevel = GameMode(rawValue: levelRaw), newLevel.isLevel,
                  let clean = Self.validated(list), let me = clean.first(where: { $0.id == myID }) else { return }
            mySlot = me.slot
            players = clean
            if state == .searching || state == .waitingRoom { level = newLevel }
            isJoining = false
            if state == .searching { setState(.waitingRoom) }
        case .pong(let sent, let host):
            guard sent.isFinite, host.isFinite else { return }
            let received = CACurrentMediaTime()
            let roundTrip = received - sent
            guard roundTrip >= 0, roundTrip < 10 else { return }
            samples.append((roundTrip, host - (sent + received) / 2))
            if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
            if let best = samples.min(by: { $0.roundTrip < $1.roundTrip }) { clockOffset = best.offset }
        case .leave:
            hostLost("THE HOST LEFT")
        case .prepare(let id, let seed, let levelRaw, let list):
            guestPrepare(raceID: id, seed: seed, levelRaw: levelRaw, list: list)
        case .excluded(let id, let reason):
            guard id == raceID, state == .preparing else { return }
            raceNotice = reason.text
            setState(.results)
        case .go(let id, let startAt, let flying):
            guestGo(raceID: id, startAt: startAt, flying: flying)
        case .positions(let id, let list):
            guard id == raceID, raceSceneActive, list.count <= versusMaxPlayers else { return }
            for position in list where position.slot != mySlot && (0..<versusMaxPlayers).contains(position.slot)
                && Self.valid(runTime: position.runTime, y: position.y, hits: position.hits) {
                display?.opponentSample(slot: position.slot, runTime: position.runTime, y: position.y)
            }
        case .out(let id, let slot, _, _):
            guard id == raceID, slot != mySlot else { return }
            display?.opponentOut(slot: slot)
        case .finished(let id, let slot, _):
            guard id == raceID, slot != mySlot else { return }
            display?.opponentGone(slot: slot)
        case .results(let id, let list, let over):
            guard id == raceID else { return }
            applyResults(list, over: over)
        case .backToRoom(let notice):
            guard raceID != nil, hostGone == nil else { return }
            returnToRoom(notice: notice)
        case .hello, .ping, .ready, .position, .ship:
            break   // messages for the host
        }
    }

    /// The player list of the host, checked: at most 8, slots 0...7 and different, ids different, names and ships clean.
    private static func validated(_ list: [VersusPlayer]) -> [VersusPlayer]? {
        guard !list.isEmpty, list.count <= versusMaxPlayers,
              Set(list.map(\.slot)).count == list.count, Set(list.map(\.id)).count == list.count,
              list.allSatisfy({ (0..<versusMaxPlayers).contains($0.slot) }) else { return nil }
        return list.map { player in
            VersusPlayer(id: player.id, name: cleanName(player.name).nonEmpty ?? "PILOT",
                         ship: Ship(rawValue: player.ship)?.rawValue ?? Ship.manta.rawValue, slot: player.slot)
        }.sorted { $0.slot < $1.slot }
    }

    // MARK: - Timers

    /// Every 0.1 s while a race is joined or hosted: the 6 second rule and the pings.
    private func onTick() {
        let now = CACurrentMediaTime()
        if isHost {
            // In a race a player that sent nothing for 5 s is out at its last distance.
            let limit = state == .racing || state == .results ? Self.raceSilence : Self.timeout
            for (peer, heard) in lastHeard where now - heard > limit { dropGuest(peer) }
            if state == .preparing { checkPrepare(now: now) }
        } else {
            guard transport != nil else { return }
            if now - lastHostMessage > Self.timeout {
                hostLost(hasWelcome ? "CONNECTION LOST" : "COULD NOT CONNECT")
                return
            }
            // 10 pings 0.1 s apart, then one every 2 s.
            if hasWelcome, let hostPeer, now >= nextPing {
                send(.ping(sent: now), to: hostPeer)
                pingsSent += 1
                nextPing = now + (pingsSent < 10 ? 0.1 : 2.0)
            }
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
        transport?.updateAdvert(advert)   // the TXT record says racing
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

    /// Host: everybody has answered, or the time is up.
    private func checkPrepare(now: Double) {
        guard isHost, state == .preparing else { return }
        let allAnswered = hostFingerprint != nil && playerByPeer.keys.allSatisfy { readyFrom[$0] != nil }
        if allAnswered || now >= prepareDeadline { finishPrepare() }
    }

    private func finishPrepare() {
        guard isHost, state == .preparing, let raceID, let course, let fingerprint = hostFingerprint,
              let me = players.first(where: { $0.id == myID }) else {
            returnToRoom(notice: .notEnoughPlayers, tell: true)   // the course of the host is not ready
            return
        }
        // Who flies: the host, and the guests with the same fingerprint. The others see the reason.
        var flying = [me]
        var excluded: [(VersusPeerID, VersusExclusion)] = []
        for (peer, id) in playerByPeer {
            guard let player = players.first(where: { $0.id == id }) else { continue }
            if let answer = readyFrom[peer] {
                if answer == fingerprint { flying.append(player) } else { excluded.append((peer, .version)) }
            } else {
                excluded.append((peer, .notReady))
            }
        }
        guard flying.count >= 2 else {
            returnToRoom(notice: .notEnoughPlayers, tell: true)
            return
        }
        for (peer, reason) in excluded { send(.excluded(raceID: raceID, reason: reason), to: peer) }
        flying.sort { $0.slot < $1.slot }
        racePlayers = flying
        entries = Dictionary(uniqueKeysWithValues: flying.map { ($0.slot, VersusRaceEntry(player: $0)) })
        let startAt = CACurrentMediaTime() + Self.startDelay
        let slots = flying.map(\.slot)
        let flyingIDs = Set(flying.map(\.id))
        for (peer, id) in playerByPeer where flyingIDs.contains(id) {
            send(.go(raceID: raceID, startAt: startAt, flying: slots), to: peer)
        }
        setState(.racing)
        raceSceneActive = true
        display?.startVersusRace(course: course, startAt: startAt, opponents: opponents(of: flying))
        publishResults()   // everybody flies: the table at the start
        relayTask?.cancel()
        relayTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                self?.relayPositions()
            }
        }
    }

    private func opponents(of flying: [VersusPlayer]) -> [VersusOpponent] {
        flying.filter { $0.id != myID }.map {
            VersusOpponent(slot: $0.slot, name: $0.name, ship: Ship(rawValue: $0.ship) ?? .manta,
                           color: UIColor(versusColor(slot: $0.slot)))
        }
    }

    /// Guest: the host wants a race. The course is made, then it answers.
    private func guestPrepare(raceID id: UUID, seed seedText: String, levelRaw: String, list: [VersusPlayer]) {
        guard state == .waitingRoom, hostGone == nil, let seed = UInt64(seedText),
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
            guard let self, let hostPeer = self.hostPeer else { return }
            self.course = course
            self.raceMeters = course.raceMeters
            self.send(.ready(raceID: id, fingerprint: String(course.fingerprint)), to: hostPeer)
        }
    }

    /// Guest: the start, on the clock of the host. It is changed to the clock of this phone with the offset of this
    /// moment, which stays the same until the end of the race.
    private func guestGo(raceID id: UUID, startAt: Double, flying: [Int]) {
        guard id == raceID, state == .preparing, let course, startAt.isFinite, flying.count <= versusMaxPlayers,
              flying.allSatisfy({ (0..<versusMaxPlayers).contains($0) }), flying.contains(mySlot) else { return }
        let localStart = startAt - clockOffset
        let now = CACurrentMediaTime()
        guard localStart - now >= Self.minimumStartTime else {
            // Too late for the countdown: this phone does not fly.
            raceNotice = "TOO LATE"
            myResult = VersusResultRow(slot: mySlot, status: .out, meters: 0, hits: 0, place: 0)
            if let hostPeer { send(.out(raceID: id, slot: mySlot, meters: 0, hits: 0), to: hostPeer) }
            setState(.results)
            return
        }
        // The prepare list can be older than a ship change: the room message always comes before go.
        racePlayers = racePlayers.filter { flying.contains($0.slot) }.map { racer in
            guard let current = players.first(where: { $0.id == racer.id }) else { return racer }
            var updated = racer
            updated.ship = current.ship
            return updated
        }
        setState(.racing)
        raceSceneActive = true
        display?.startVersusRace(course: course, startAt: localStart, opponents: opponents(of: racePlayers))
    }

    // MARK: - The race: positions and the table

    /// Host: one message with the newest values of all players, 30 times each second.
    private func relayPositions() {
        guard isHost, let raceID, state == .racing || state == .results else { return }
        let list = entries.values.filter { $0.status == .flying && $0.hasSample }.map {
            VersusPosition(slot: $0.player.slot, runTime: $0.lastRunTime, y: $0.lastY, hits: $0.hits)
        }
        guard !list.isEmpty else { return }
        send(.positions(raceID: raceID, list: list), toAll: true, mode: .latest)
    }

    /// The distance of a player that is gone, from its last run time (the distance runs at the start speed).
    private func estimatedMeters(_ entry: VersusRaceEntry) -> Int {
        let speed = Double(LevelTuning.forMode(raceLevel).startSpeed)
        return min(raceMeters, max(0, Int(speed * entry.lastRunTime / 20)))
    }

    /// Host: a player is out, finished or gone.
    private func markDone(slot: Int, status: VersusResultStatus, meters: Int, hits: Int) {
        guard let raceID, var entry = entries[slot], entry.status == .flying else { return }
        entry.status = status
        entry.meters = min(raceMeters, max(0, meters))
        entry.hits = max(0, hits)
        entries[slot] = entry
        switch status {
        case .out:
            send(.out(raceID: raceID, slot: slot, meters: entry.meters, hits: entry.hits), toAll: true)
            if slot != mySlot { display?.opponentOut(slot: slot) }
        case .finished:
            send(.finished(raceID: raceID, slot: slot, hits: entry.hits), toAll: true)
            if slot != mySlot { display?.opponentGone(slot: slot) }
        default:
            if slot != mySlot { display?.opponentGone(slot: slot) }   // the connection is lost: the ship fades out
        }
        publishResults()
    }

    /// Host: works out the places, shows them here and sends them to all.
    private func publishResults() {
        guard let raceID else { return }
        let list = VersusRanking.rows(Array(entries.values))
        let over = !list.contains { $0.status == .flying }
        applyResults(list, over: over)
        send(.results(raceID: raceID, rows: list, over: over), toAll: true)
        if over { relayTask?.cancel() }
    }

    /// The table of the race, from the host (or made by the host here). The ships of the others that are out or gone
    /// are removed from the scene (a second time does nothing).
    private func applyResults(_ list: [VersusResultRow], over: Bool) {
        guard hostGone == nil, list.count <= versusMaxPlayers else { return }
        let slots = Set(racePlayers.map(\.slot))
        let clean = list.filter {
            slots.contains($0.slot) && (0...max(raceMeters, 0)).contains($0.meters) && $0.hits >= 0 && $0.place >= 0
                && $0.place <= versusMaxPlayers + 1
        }
        rows = VersusRanking.sorted(clean)
        raceOver = over
        checkPrize(rows: clean, over: over)
        let flying = clean.filter { $0.status == .flying }.count
        if raceSceneActive { display?.setFlying(flying, of: clean.count) }
        guard !isHost else { return }
        for row in clean where row.slot != mySlot {
            switch row.status {
            case .out: display?.opponentOut(slot: row.slot)
            case .finished, .gone: display?.opponentGone(slot: row.slot)
            case .flying: break
            }
        }
    }

    /// The prize for winning: TALON, once. Host and guests both come here, with the rows that were checked.
    private func checkPrize(rows checked: [VersusResultRow], over: Bool) {
        guard over, hostGone == nil, wonShip == nil,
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
        if tell && isHost { send(.backToRoom(notice), toAll: true) }
        relayTask?.cancel()
        endRaceScene()
        resetRace()
        roomNotice = notice?.text
        setState(.waitingRoom)
        if isHost { roomChanged() }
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
        relayTask?.cancel()
        relayTask = nil
        raceID = nil
        course = nil
        hostFingerprint = nil
        readyFrom = [:]
        entries = [:]
        rows = []
        raceOver = false
        raceNotice = nil
        hostGone = nil
        wonShip = nil
        racePlayers = []
        myResult = nil
        raceMeters = 0
    }

    // MARK: - The scene tells about the ship of the player

    /// The own run is over: the results page shows.
    private func ownRunEnded(_ row: VersusResultRow) {
        myResult = row
        setState(.results)
        if hostGone != nil { showOwnResultOnly() }
    }

    // MARK: - Sending

    private func send(_ message: VersusMessage, to peer: VersusPeerID, mode: VersusSendMode = .reliable) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        transport?.send(data, to: peer, mode: mode)
    }

    private func send(_ message: VersusMessage, toAll: Bool, mode: VersusSendMode = .reliable) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        // Only the guests that have joined get the room; a connection that has not said hello waits.
        for peer in playerByPeer.keys { transport?.send(data, to: peer, mode: mode) }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension VersusSession: VersusRaceReporter {
    func raceFrame(runTime: Double, y: Double, hits: Int) {
        guard state == .racing, let raceID, Self.valid(runTime: runTime, y: y, hits: hits) else { return }
        if isHost {
            guard var entry = entries[mySlot], entry.status == .flying else { return }
            entry.lastRunTime = runTime
            entry.lastY = y
            entry.hits = hits
            entry.hasSample = true
            entries[mySlot] = entry
        } else if let hostPeer {
            send(.position(raceID: raceID, runTime: runTime, y: y, hits: hits), to: hostPeer, mode: .latest)
        }
    }

    func raceOut(meters: Int, hits: Int) {
        guard state == .racing, let raceID else { return }
        let row = VersusResultRow(slot: mySlot, status: .out, meters: meters, hits: hits, place: 1)
        if isHost {
            markDone(slot: mySlot, status: .out, meters: meters, hits: hits)
        } else if let hostPeer {
            send(.out(raceID: raceID, slot: mySlot, meters: meters, hits: hits), to: hostPeer)
        }
        ownRunEnded(row)
    }

    func raceFinished(hits: Int) {
        guard state == .racing, let raceID else { return }
        let row = VersusResultRow(slot: mySlot, status: .finished, meters: raceMeters, hits: hits, place: 1)
        if isHost {
            markDone(slot: mySlot, status: .finished, meters: raceMeters, hits: hits)
        } else if let hostPeer {
            send(.finished(raceID: raceID, slot: mySlot, hits: hits), to: hostPeer)
        }
        ownRunEnded(row)
    }
}
