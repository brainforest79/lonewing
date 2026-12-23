import Foundation
import CoreGraphics

/// The ships the player can choose from. To add one, drop a PNG (nose pointing right)
/// into the project and add a case here, or give it a vector outline in `outline`.
enum Ship: String, CaseIterable {
    case dart, hauler, needle, manta, kite, stinger, prism

    var title: String {
        switch self {
        case .dart: return "DART"
        case .hauler: return "HAULER"
        case .needle: return "NEEDLE"
        case .manta: return "MANTA"
        case .kite: return "KITE"
        case .stinger: return "STINGER"
        case .prism: return "PRISM"
        }
    }

    /// Name of the image in the bundle. `nil` means the ship is drawn as a vector shape.
    var textureName: String? {
        switch self {
        case .hauler: return "ship_hauler"
        default: return nil
        }
    }

    /// Outline of a vector ship, nose pointing right, in points at scale 1.
    private var outline: [CGPoint] {
        switch self {
        case .dart, .hauler:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -9, y: 7.5), CGPoint(x: -5, y: 0), CGPoint(x: -9, y: -7.5)]
        case .needle:
            return [CGPoint(x: 18, y: 0), CGPoint(x: -10, y: 3.5), CGPoint(x: -6, y: 0), CGPoint(x: -10, y: -3.5)]
        case .manta:
            return [CGPoint(x: 10, y: 0), CGPoint(x: -4, y: 13), CGPoint(x: -9, y: 9), CGPoint(x: -4, y: 0),
                    CGPoint(x: -9, y: -9), CGPoint(x: -4, y: -13)]
        case .kite:
            return [CGPoint(x: 14, y: 0), CGPoint(x: -3, y: 8), CGPoint(x: -10, y: 0), CGPoint(x: -3, y: -8)]
        case .stinger:
            return [CGPoint(x: 14, y: 0), CGPoint(x: 2, y: 4), CGPoint(x: -10, y: 9), CGPoint(x: -7, y: 0),
                    CGPoint(x: -10, y: -9), CGPoint(x: 2, y: -4)]
        case .prism:
            return (0..<6).map { i in
                let angle = CGFloat(i) * .pi / 3
                return CGPoint(x: 10 * cos(angle), y: 10 * sin(angle))
            }
        }
    }

    /// Vector outline of the ship, scaled. Image ships fall back to the dart outline.
    func path(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let points = outline.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Rough silhouette of the hauler image, as pixel coordinates in the 880 x 440 picture (y down).
    private static let haulerImagePoints: [CGPoint] = [
        (870, 175), (790, 130), (700, 150), (490, 130), (430, 85), (380, 30), (290, 30), (250, 85),
        (90, 125), (60, 165), (10, 175), (10, 270), (60, 290), (215, 285), (215, 400), (280, 425),
        (470, 410), (475, 330), (520, 370), (680, 385), (850, 370), (870, 330)
    ].map { CGPoint(x: $0.0, y: $0.1) }

    /// The ship's silhouette in game points, centered on the ship (nose pointing right).
    private var silhouette: [CGPoint] {
        switch self {
        case .hauler:
            let scale = spriteWidth / 880
            return Ship.haulerImagePoints.map { CGPoint(x: ($0.x - 440) * scale, y: (220 - $0.y) * scale) }
        default:
            return outline
        }
    }

    /// A shield outline that hugs the ship's shape, pushed outwards by `margin` points.
    func shieldPath(margin: CGFloat) -> CGPath {
        let points = silhouette
        let count = points.count
        // Work out the winding direction so the offset always goes outwards.
        var area: CGFloat = 0
        for i in 0..<count {
            let a = points[i], b = points[(i + 1) % count]
            area += a.x * b.y - b.x * a.y
        }
        let outwardSign: CGFloat = area > 0 ? 1 : -1   // counter-clockwise: outward normal is (dy, -dx)

        func normal(from a: CGPoint, to b: CGPoint) -> CGVector {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(hypot(dx, dy), 0.0001)
            return CGVector(dx: outwardSign * dy / length, dy: -outwardSign * dx / length)
        }

        let path = CGMutablePath()
        for i in 0..<count {
            let previous = points[(i + count - 1) % count], current = points[i], next = points[(i + 1) % count]
            let n1 = normal(from: previous, to: current), n2 = normal(from: current, to: next)
            var bx = n1.dx + n2.dx, by = n1.dy + n2.dy
            let blen = max(hypot(bx, by), 0.0001)
            bx /= blen; by /= blen
            // Miter length, limited so sharp corners don't spike out too far.
            let miter = margin / max(bx * n1.dx + by * n1.dy, 0.4)
            let p = CGPoint(x: current.x + bx * miter, y: current.y + by * miter)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// Width of the ship in the game, in points (image ships keep their aspect ratio).
    var spriteWidth: CGFloat {
        switch self {
        case .hauler: return 50
        default: return 22
        }
    }

    /// Where the engine trail starts, relative to the ship center.
    var trailOffset: CGFloat {
        switch self {
        case .dart: return -8
        case .hauler: return -spriteWidth / 2
        case .needle: return -9
        case .manta: return -7
        case .kite: return -9
        case .stinger: return -8
        case .prism: return -9
        }
    }

    static var selected: Ship {
        get {
            let raw = UserDefaults.standard.string(forKey: "selectedShip") ?? ""
            return Ship(rawValue: raw) ?? .dart
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "selectedShip") }
    }
}
