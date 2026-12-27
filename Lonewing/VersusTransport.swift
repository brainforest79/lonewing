import Foundation

// The transport of Versus. It moves bytes between the players and knows nothing about the game, so a Game Center
// version can replace the Wi-Fi one later. The shape is a star: the guests connect to the host only, never to each other.

/// A connection to one other phone. It is made up by the transport and only lives as long as the connection.
typealias VersusPeerID = UUID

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

/// What the host tells the phones near it (the Bonjour TXT record, for the Wi-Fi transport).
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
    /// The peers that are connected now. The host has all guests; a guest only has the host.
    var peers: [VersusPeerID] { get }
    var onEvent: (@MainActor (VersusTransportEvent) -> Void)? { get set }

    func send(_ data: Data, to peer: VersusPeerID, mode: VersusSendMode)
    func send(_ data: Data, toAll mode: VersusSendMode)
    /// Closes one peer after everything that was sent before has gone out. No event follows.
    func disconnect(_ peer: VersusPeerID)
    /// Stops everything (search, race, connections, timers). No event follows.
    func close()

    // Finding each other
    func startBrowsing()
    func stopBrowsing()
    func startHosting(_ advert: VersusAdvert)
    func updateAdvert(_ advert: VersusAdvert)
    func join(raceID: String)
    #if DEBUG
    /// Connects to a host on a known address, without a search (two simulators on one Mac).
    func joinDirect(address: String)
    #endif
}
