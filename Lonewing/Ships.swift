import Foundation
import CoreGraphics

/// The ships the player can choose from. To add one, give it a vector outline in `outline`,
/// or drop a PNG (nose pointing right) into the project and return its name from `textureName`.
enum Ship: String, CaseIterable {
    case manta, dart, kite, flatKite, stinger, pincer, pike, raven, talon, oldFriend   // the order of the select ship menu

    var title: String {
        switch self {
        case .dart: return "DART"
        case .manta: return "MANTA"
        case .kite: return "KITE"
        case .flatKite: return "FLAT KITE"
        case .stinger: return "STINGER"
        case .talon: return "TALON"
        case .pincer: return "PINCER"
        case .pike: return "PIKE"
        case .raven: return "RAVEN"
        case .oldFriend: return "OLD FRIEND"
        }
    }

    /// UserDefaults key of the list of ships won in a Versus race (raw values).
    static let wonKey = "ships.won"

    /// A ship can be locked. OLD FRIEND comes from the medal (nothing is saved a second time), TALON from a saved
    /// list of ships won in a Versus race. The lock is for choosing a ship only: a ship that another player or a
    /// saved ghost run uses is always drawn.
    @MainActor
    var isUnlocked: Bool {
        switch self {
        case .oldFriend: return MedalStore.shared.has(.oldFriend)
        case .talon: return (UserDefaults.standard.stringArray(forKey: Ship.wonKey) ?? []).contains(rawValue)
        default: return true
        }
    }

    /// Adds a ship to the won list. True only if the ship was not in it yet.
    @discardableResult
    static func addWon(_ ship: Ship) -> Bool {
        var list = UserDefaults.standard.stringArray(forKey: wonKey) ?? []
        guard !list.contains(ship.rawValue) else { return false }
        list.append(ship.rawValue)
        UserDefaults.standard.set(list, forKey: wonKey)
        return true
    }

    /// How to get a locked ship. `nil` for a ship that is always available.
    var unlockText: String? {
        switch self {
        case .oldFriend: return "REACH 26000 LY TO UNLOCK"
        case .talon: return "WIN A VERSUS RACE TO UNLOCK"
        default: return nil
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
        case .talon:
            // Pointed kite nose, angled shoulders, and one flat tail. The valleys beside the tail are round.
            return [CGPoint(x: 13, y: 0), CGPoint(x: -4.6, y: 9.5), CGPoint(x: -8.8, y: 5.2), CGPoint(x: -6.2, y: 3.3),
                    CGPoint(x: -12.5, y: 2.2), CGPoint(x: -12.5, y: -2.2), CGPoint(x: -6.2, y: -3.3),
                    CGPoint(x: -8.8, y: -5.2), CGPoint(x: -4.6, y: -9.5)]
        case .pincer:
            // A narrow flat nose and two wide wings that point back, with an open V between them.
            return [CGPoint(x: 10, y: 2.6), CGPoint(x: 5, y: 3.8), CGPoint(x: -11, y: 12.5), CGPoint(x: -11, y: 6.5),
                    CGPoint(x: -3.5, y: 0), CGPoint(x: -11, y: -6.5), CGPoint(x: -11, y: -12.5),
                    CGPoint(x: 5, y: -3.8), CGPoint(x: 10, y: -2.6)]
        case .pike:
            // Long broad body with a blunt nose, short wings, and a round valley at the back.
            return [CGPoint(x: 14, y: 0), CGPoint(x: 12, y: 3.2), CGPoint(x: -3.3, y: 6), CGPoint(x: -5, y: 8.8),
                    CGPoint(x: -8.8, y: 6), CGPoint(x: -12, y: 3.1), CGPoint(x: -4, y: 0),
                    CGPoint(x: -12, y: -3.1), CGPoint(x: -8.8, y: -6), CGPoint(x: -5, y: -8.8),
                    CGPoint(x: -3.3, y: -6), CGPoint(x: 12, y: -3.2)]
        case .raven:
            // Wide delta wing on a broad center body, with a short flat nose and a wide engine block.
            return [CGPoint(x: 10, y: 2.6), CGPoint(x: 5.4, y: 4.6), CGPoint(x: -3.2, y: 13), CGPoint(x: -5, y: 13),
                    CGPoint(x: -8, y: 5), CGPoint(x: -10.5, y: 4.2), CGPoint(x: -10.5, y: -4.2),
                    CGPoint(x: -8, y: -5), CGPoint(x: -5, y: -13), CGPoint(x: -3.2, y: -13),
                    CGPoint(x: 5.4, y: -4.6), CGPoint(x: 10, y: -2.6)]
        case .oldFriend:
            // A cone with a flat nose, and a grey engine block that gets narrower to the back.
            return [CGPoint(x: 10.5, y: 4.2), CGPoint(x: -5.5, y: 10.5), CGPoint(x: -9, y: 10.5), CGPoint(x: -12.3, y: 7),
                    CGPoint(x: -12.3, y: -7), CGPoint(x: -9, y: -10.5), CGPoint(x: -5.5, y: -10.5), CGPoint(x: 10.5, y: -4.2)]
        }
    }

    /// Corners of `outline` (by index) that are drawn as a round valley, with the radius in points.
    private var roundCorners: [Int: CGFloat] {
        switch self {
        case .talon: return [3: 1.2, 6: 1.2]
        case .pike: return [6: 2.2]
        default: return [:]
        }
    }

    /// The outline that the shield follows. A simpler shape where the hull has narrow valleys.
    private var shieldOutline: [CGPoint] {
        switch self {
        case .talon:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -4.6, y: 9.5), CGPoint(x: -8.8, y: 5.2), CGPoint(x: -12.5, y: 2.2),
                    CGPoint(x: -12.5, y: -2.2), CGPoint(x: -8.8, y: -5.2), CGPoint(x: -4.6, y: -9.5)]
        case .pike:
            var points = outline
            points[6] = CGPoint(x: -7.5, y: 0)   // a shallower valley than the hull
            return points
        default:
            return outline
        }
    }

    /// Where the round cockpit window sits along the hull (x, in points at scale 1).
    var windowX: CGFloat {
        switch self {
        case .talon: return 5
        case .pike: return 4.5
        case .oldFriend: return 2
        default: return 2.5
        }
    }

    /// Where the grey back section ends and the dark line is (part of the hull's length, from the back).
    var splitShare: CGFloat {
        switch self {
        case .pincer: return 0.42
        case .pike: return 0.46
        case .oldFriend: return 0.263
        default: return 0.3
        }
    }

    /// Vector outline of the ship, scaled. Corners in `roundCorners` are drawn as arcs.
    func path(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let points = outline.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        let rounded = roundCorners
        path.move(to: points[0])   // corner 0 is never round
        for i in 1..<points.count {
            if let radius = rounded[i] {
                path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % points.count], radius: radius * scale)
            } else {
                path.addLine(to: points[i])
            }
        }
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
        let points = shieldOutline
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

    /// The ship in use. A locked ship is never returned (for example after RESET SCORE): it is MANTA then.
    @MainActor
    static var selected: Ship {
        get {
            let raw = UserDefaults.standard.string(forKey: "selectedShip") ?? ""
            guard let ship = Ship(rawValue: raw), ship.isUnlocked else { return .manta }
            return ship
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "selectedShip") }
    }
}
