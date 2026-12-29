import Foundation
import CoreGraphics

/// One recorded run: the course that was flown (terrain and rocks) and how the ship flew it.
/// All x values are course coordinates in points: courseX = (screen x - ship x) + distance * metersPerPoint,
/// so position 0 is where the ship is when the run starts.
struct GhostRun: Codable, Sendable {
    /// Raise this when the format changes: older files are then treated as "no ghost".
    static let currentVersion = 2

    struct Rock: Codable, Sendable {
        var courseX: CGFloat
        var y: CGFloat
        /// Radius of the rock itself, without the shield of a large rock.
        var radius: CGFloat
        var isLarge: Bool
        var spin: CGFloat
        /// Corner points of the rock outline (around the origin).
        var outline: [CGPoint]
        /// Diagonal drift (see `Obstacle.driftY`); nil for older recordings and rocks that do not drift.
        var drift: CGFloat?
    }

    /// A rock the ship hit: at which distance (meters) and whether it was a large one.
    struct Hit: Codable, Sendable {
        var meter: CGFloat
        var isLarge: Bool
    }

    var version: Int = GhostRun.currentVersion
    var sceneWidth: CGFloat
    var sceneHeight: CGFloat
    /// Raw value of the `Ship` the run was flown with.
    var ship: String
    /// Final distance in meters.
    var distance: Int
    /// courseX of the first terrain point. The spacing between points is always the scene's segmentSpacing.
    var terrainStartX: CGFloat
    var floorH: [CGFloat]
    var ceilH: [CGFloat]
    var rocks: [Rock]
    /// runTime at which the first rock reaches the ship.
    var firstRockTime: Double?
    /// The ship's y at each full meter, starting at meter 0.
    var flightY: [CGFloat]
    /// Rocks hit during the run, in order.
    var hits: [Hit] = []

    func hasSize(of size: CGSize) -> Bool {
        sceneWidth == size.width && sceneHeight == size.height
    }

    /// False for files that decode but cannot be used (damaged or empty).
    var isUsable: Bool {
        version == GhostRun.currentVersion && distance > 0 && sceneWidth > 0 && sceneHeight > 0
            && floorH.count > 1 && floorH.count == ceilH.count && !flightY.isEmpty
    }

    /// The recorded y at a (fractional) meter, interpolated between meters and held at both ends.
    func flightY(atMeter meter: CGFloat) -> CGFloat {
        guard let last = flightY.last else { return sceneHeight / 2 }
        let m = min(max(meter, 0), CGFloat(flightY.count - 1))
        let i = Int(m)
        guard i + 1 < flightY.count else { return last }
        return flightY[i] + (flightY[i + 1] - flightY[i]) * (m - CGFloat(i))
    }
}

/// Saves and loads the ghost as one binary property list in Application Support.
enum GhostStore {
    /// Reads and writes happen one after another on this queue, so a slow save never overwrites a newer one.
    private static let queue = DispatchQueue(label: "lonewing.ghost-store", qos: .utility)

    private static var fileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("GhostRun.plist")
    }

    /// A missing, damaged or old-version file gives `nil`.
    static func load() -> GhostRun? {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let run = try? PropertyListDecoder().decode(GhostRun.self, from: data),
              run.isUsable else { return nil }
        return run
    }

    /// Encodes and writes in the background.
    static func save(_ run: GhostRun) {
        guard let url = fileURL else { return }
        queue.async {
            do {
                let folder = url.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                try encoder.encode(run).write(to: url, options: .atomic)
            } catch {
                print("GhostStore: cannot save the ghost: \(error)")
            }
        }
    }

    static func delete() {
        guard let url = fileURL else { return }
        queue.async { try? FileManager.default.removeItem(at: url) }
    }
}
