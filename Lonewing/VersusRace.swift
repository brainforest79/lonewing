import Foundation
import SwiftUI
import UIKit

// What the scene and the session say to each other during a network race. The scene knows nothing about the
// network: it talks to these two protocols only.

/// One ship of another player, as the scene needs it.
struct VersusOpponent {
    let slot: Int
    let name: String
    let ship: Ship
    let color: UIColor
}

/// The scene tells the session what happens to the ship of the player.
@MainActor
protocol VersusRaceReporter: AnyObject {
    /// 30 times each second while the ship flies (run time, height in the 800 x 400 area, hits so far).
    func raceFrame(runTime: Double, y: Double, hits: Int)
    /// The ship crashed (the moment the old result panel would show), at this many full meters.
    func raceOut(meters: Int, hits: Int)
    /// The ship reached the end of the race.
    func raceFinished(hits: Int)
}

/// The session tells the scene what happens in the race.
@MainActor
protocol VersusRaceDisplay: AnyObject {
    func startVersusRace(course: VersusCourse, startAt: TimeInterval, opponents: [VersusOpponent])
    func opponentSample(slot: Int, runTime: Double, y: Double)
    func opponentOut(slot: Int)
    func opponentGone(slot: Int)
    func removeOpponents()
    func setFlying(_ flying: Int, of total: Int)
    func endVersusRace()
    /// The player picked another ship in the waiting room: show Ship.selected.
    func applyShip()
}

enum VersusResultStatus: String, Codable {
    case flying, out, finished, gone
}

/// One line of the results page. Only the host makes these.
struct VersusResultRow: Codable, Equatable, Identifiable {
    var slot: Int
    var status: VersusResultStatus
    var meters: Int
    var hits: Int
    /// 1 = best. 0 for a player who still flies.
    var place: Int
    var id: Int { slot }
}

enum VersusExclusion: String, Codable {
    case version, notReady

    var text: String {
        switch self {
        case .version: "DIFFERENT GAME VERSION"
        case .notReady: "NOT READY"
        }
    }
}

enum VersusRoomNotice: String, Codable {
    case notEnoughPlayers

    var text: String {
        switch self {
        case .notEnoughPlayers: "NOT ENOUGH PLAYERS"
        }
    }
}

/// One position of a player in the race: the run time of the sender, the height, and the hits so far.
struct VersusPosition: Codable, Equatable {
    var slot: Int
    var runTime: Double
    var y: Double
    var hits: Int
}

/// What the host knows of one player in the race.
struct VersusRaceEntry {
    var player: VersusPlayer
    var status: VersusResultStatus = .flying
    var meters = 0
    var hits = 0
    var lastRunTime = 0.0
    var lastY = 0.0
    var hasSample = false
}

enum VersusRanking {
    /// More full meters is better; with the same meters, fewer hits is better; the same hits share the place.
    /// Players who still fly have no place. The others count them as better (a ship that still flies is at least
    /// as far as one that is out), so a place is only final when nobody flies.
    static func rows(_ entries: [VersusRaceEntry]) -> [VersusResultRow] {
        let flying = entries.filter { $0.status == .flying }.count
        let done = entries.filter { $0.status != .flying }
        return entries.map { entry in
            guard entry.status != .flying else {
                return VersusResultRow(slot: entry.player.slot, status: .flying, meters: 0, hits: entry.hits, place: 0)
            }
            let better = done.filter { $0.meters > entry.meters || ($0.meters == entry.meters && $0.hits < entry.hits) }.count
            return VersusResultRow(slot: entry.player.slot, status: entry.status, meters: entry.meters,
                                   hits: entry.hits, place: 1 + flying + better)
        }
    }

    /// The order on the page: still flying first, then by place, then by slot.
    static func sorted(_ rows: [VersusResultRow]) -> [VersusResultRow] {
        rows.sorted {
            ($0.status == .flying ? 0 : 1, $0.place, $0.slot) < ($1.status == .flying ? 0 : 1, $1.place, $1.slot)
        }
    }
}
