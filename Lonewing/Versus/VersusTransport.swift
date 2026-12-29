import Foundation

// The transport of Versus. It moves bytes between the players and knows nothing about the game, so a Game Center
// version can replace the Wi-Fi one later. The protocol says only WHAT is connected, never HOW: no address, port or
// Bonjour word. The shape is a full mesh: every phone in the waiting room keeps a direct connection to all the others.

/// The id of a player: a random UUID that stays the same for as long as Versus is open. The session makes it and gives
/// it to the transport, so one phone has the same peer id on all the other phones.
typealias VersusPeerID = UUID

/// Another phone and the text that the transport of a phone needs to find it (see `localContact`).
struct VersusContact: Equatable {
    let id: VersusPeerID
    let contact: String
}

/// How a message is sent.
enum VersusSendMode {
    /// Always arrives, in the order it was sent.
    case reliable
    /// For positions. If the last `.latest` message to this peer is not sent yet, the one that waits is replaced:
    /// there is never a queue.
    case latest
}

/// Whether a race can still be joined.
enum VersusRaceState: String {
    case waiting
    case racing
}

/// What the host (the phone that leads the waiting room) tells the phones near it (the Bonjour TXT record, for the
/// Wi-Fi transport).
struct VersusAdvert: Equatable {
    var hostName: String
    var level: String
    var players: Int
    var state: VersusRaceState
    var version: Int
}

/// A race that a guest can see in the list.
struct VersusRace: Identifiable, Equatable {
    /// Whatever the transport needs to find the race again in `join(raceID:)`.
    let id: String
    let hostName: String
    /// The raw value of the level. The transport does not check it; the session does.
    let level: String
    let players: Int
    let state: VersusRaceState
    let version: Int
}

enum VersusFailure: Equatable {
    /// The player has not allowed the local network (or has taken the permission away).
    case localNetworkDenied
    case other(String)
}

enum VersusTransportEvent {
    /// Only comes when the id of the other phone is known.
    case peerConnected(VersusPeerID)
    case peerDisconnected(VersusPeerID)
    case received(Data, from: VersusPeerID)
    case failed(VersusFailure)
    // Setting up
    case racesChanged([VersusRace])   // guest: the list of races near the phone
    case browsingReady                // guest: the search works (again)
    case hostingReady                 // host: the race can be found and joined
}

@MainActor
protocol VersusTransport: AnyObject {
    /// The peers that are connected now (only phones whose id is known).
    var peers: [VersusPeerID] { get }
    /// Text that the transport of another phone needs to find this phone. Can be empty. The session only passes it on.
    var localContact: String { get }
    var onEvent: (@MainActor (VersusTransportEvent) -> Void)? { get set }

    func send(_ data: Data, to peer: VersusPeerID, mode: VersusSendMode)
    func send(_ data: Data, toAll mode: VersusSendMode)
    /// Closes one peer after everything that was sent before has gone out. No event follows.
    func disconnect(_ peer: VersusPeerID)
    /// Stops everything (search, race, connections, timers). No event follows.
    func close()
    /// Keep a direct connection to each phone in this list. Can be called many times, with the same or a new list.
    /// The transport ignores its own id and the ids that are connected already.
    func connect(to contacts: [VersusContact])

    // Finding each other
    func startBrowsing()
    func stopBrowsing()
    /// Makes this phone findable as the host. Can also be called on a transport that is connected to other phones
    /// already (a new host after the host left): the connections stay open.
    func startHosting(_ advert: VersusAdvert)
    /// This phone is not findable as a host any more. The connections stay open.
    func stopHosting()
    func updateAdvert(_ advert: VersusAdvert)
    func join(raceID: String)
    #if DEBUG
    /// Connects to the host on a known address, without a search (two simulators on one Mac).
    func joinDirect(address: String)
    #endif
}
