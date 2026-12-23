import Foundation
import CoreGraphics

/// The ships the player can choose from. To add one, give it a vector outline in `outline`,
/// or drop a PNG (nose pointing right) into the project and return its name from `textureName`.
enum Ship: String, CaseIterable {
    case dart, manta, kite, flatKite, stinger

    var title: String {
        switch self {
        case .dart: return "DART"
        case .manta: return "MANTA"
        case .kite: return "KITE"
        case .flatKite: return "FLAT KITE"
        case .stinger: return "STINGER"
        }
    }

    /// Name of the image in the bundle. `nil` means the ship is drawn as a vector shape.
    var textureName: String? { nil }

    /// Outline of a vector ship, nose pointing right, in points at scale 1.
    private var outline: [CGPoint] {
        switch self {
        case .dart:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -9, y: 7.5), CGPoint(x: -5, y: 0), CGPoint(x: -9, y: -7.5)]
        case .manta:
            return [CGPoint(x: 10, y: 0), CGPoint(x: -4, y: 13), CGPoint(x: -9, y: 9), CGPoint(x: -4, y: 0),
                    CGPoint(x: -9, y: -9), CGPoint(x: -4, y: -13)]
        case .kite:
            return [CGPoint(x: 14, y: 0), CGPoint(x: -3, y: 8), CGPoint(x: -10, y: 0), CGPoint(x: -3, y: -8)]
        case .flatKite:
            // Same kite body, but the nose is cut off into a flat edge.
            return [CGPoint(x: 10, y: 3.5), CGPoint(x: -3, y: 8), CGPoint(x: -10, y: 0), CGPoint(x: -3, y: -8),
                    CGPoint(x: 10, y: -3.5)]
        case .stinger:
            return [CGPoint(x: 14, y: 0), CGPoint(x: 2, y: 4), CGPoint(x: -10, y: 9), CGPoint(x: -7, y: 0),
                    CGPoint(x: -10, y: -9), CGPoint(x: 2, y: -4)]
        }
    }

    /// Vector outline of the ship, scaled.
    func path(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let points = outline.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Half the hull's height at a given x (how far the outline reaches above the centre line).
    func halfHeight(at x: CGFloat) -> CGFloat {
        var top: CGFloat = 0
        for i in 0..<outline.count {
            let a = outline[i], b = outline[(i + 1) % outline.count]
            guard (a.x - x) * (b.x - x) <= 0, a.x != b.x else { continue }
            let t = (x - a.x) / (b.x - a.x)
            top = max(top, abs(a.y + (b.y - a.y) * t))
        }
        return top
    }

    /// A shield outline that hugs the ship's shape, pushed outwards by `margin` points.
    func shieldPath(margin: CGFloat) -> CGPath {
        let points = outline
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
    var spriteWidth: CGFloat { 22 }

    /// Where the engine trail starts, relative to the ship center.
    var trailOffset: CGFloat {
        switch self {
        case .dart: return -8
        case .manta: return -7
        case .kite, .flatKite: return -9
        case .stinger: return -8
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
