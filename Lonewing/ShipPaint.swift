import Foundation
import CoreGraphics

/// The paint of a ship whose red parts roll with the ship: colored layers on the white hull, the first one at the
/// bottom. All numbers are in points at scale 1, nose to the right. Used by HALO, EMBER, CYCLOPS, KESTREL, SPADE,
/// CONDOR, SWALLOW and LANTERN. (CHEVRON has its own band in Ships.swift.)
///
/// The roll: `phase` is the roll of the ship in radians. A point at `angle` around the hull is at the height
/// radius * sin(angle + phase), and it is on the side toward the player while the cosine is positive.
struct ShipPaint {
    enum Layer {
        /// An area that does not move.
        case fixed(UInt32, [(CGFloat, CGFloat)])
        /// Red stripes that roll inside an area. The area itself does not move. The stripes lie on a cone with
        /// `frontRadius` at `frontX` and `rearRadius` at `rearX`, around the line y = `centerY`.
        case stripes(StripeSet, frontX: CGFloat, rearX: CGFloat, frontRadius: CGFloat, rearRadius: CGFloat,
                     centerY: CGFloat, area: [(CGFloat, CGFloat)])
        /// A window, a light or a ring on the center line. It does not move. `ring` is the width of the ring,
        /// 0 for a full disc.
        case disc(UInt32, x: CGFloat, radiusX: CGFloat, radiusY: CGFloat, ring: CGFloat)
    }

    /// One stripe, in degrees around the hull: 0 is toward the player, 90 is the upper edge, 180 is the far side.
    struct Stripe {
        let from: CGFloat, to: CGFloat
        let color: UInt32                // 0xRRGGBB
        var rearColor: UInt32? = nil     // a second shade in the rear part of the stripe
        var rearStart: CGFloat = 1       // where that part starts (0 = frontX, 1 = rearX)
    }

    enum StripeSet {
        case band, tip

        var stripes: [Stripe] {
            switch self {
            case .band:   // the same shades as the band of CHEVRON
                return Ship.bandPanels.map {
                    Stripe(from: $0.from, to: $0.to, color: $0.color, rearColor: $0.rearColor, rearStart: $0.rearStart)
                }
            case .tip: return ShipPaint.tipStripes
            }
        }
    }

    /// Fewer stripes with more contrast, for small areas.
    static let tipStripes: [Stripe] = [
        Stripe(from: -12, to: 12, color: 0x9E3529),
        Stripe(from: 12, to: 60, color: 0xF3B29A),
        Stripe(from: 60, to: 120, color: 0xE4705A),
        Stripe(from: 120, to: 168, color: 0xF7BFA8),
        Stripe(from: 168, to: 192, color: 0x9E3529),
        Stripe(from: 192, to: 240, color: 0xEA8468),
        Stripe(from: 240, to: 300, color: 0xF7BFA8),
        Stripe(from: 300, to: 348, color: 0xD9533E),
    ]

    let layers: [Layer]

    // MARK: - Drawing

    /// All shapes to draw at a roll of `phase`, in the correct order. The number of shapes changes with the roll,
    /// because a stripe on the far side is left out.
    func shapes(phase: CGFloat, scale: CGFloat) -> [(color: UInt32, path: CGPath)] {
        var result: [(color: UInt32, path: CGPath)] = []
        func add(_ color: UInt32, _ points: [CGPoint]) {
            guard points.count > 2 else { return }
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
            path.closeSubpath()
            result.append((color, path))
        }
        for layer in layers {
            switch layer {
            case .fixed(let color, let area):
                add(color, area.map { CGPoint(x: $0.0, y: $0.1) })

            case .stripes(let set, let frontX, let rearX, let frontRadius, let rearRadius, let centerY, let area):
                let points = area.map { CGPoint(x: $0.0, y: $0.1) }
                /// The straight line (y = slope * x + offset) of an angle on the cone.
                func line(_ angle: CGFloat) -> (slope: CGFloat, offset: CGFloat) {
                    let front = centerY + frontRadius * sin(angle), rear = centerY + rearRadius * sin(angle)
                    let slope = (rear - front) / (rearX - frontX)
                    return (slope, front - slope * frontX)
                }
                for stripe in set.stripes {
                    guard let (low, high) = ShipPaint.visible(from: stripe.from, to: stripe.to, phase: phase) else { continue }
                    let bottom = line(low), top = line(high)
                    var part = ShipPaint.cut(points) { $0.y - bottom.slope * $0.x - bottom.offset }
                    part = ShipPaint.cut(part) { top.slope * $0.x + top.offset - $0.y }
                    add(stripe.color, part)
                    if let rearColor = stripe.rearColor {
                        let startX = frontX + (rearX - frontX) * stripe.rearStart
                        add(rearColor, ShipPaint.cut(part) { startX - $0.x })
                    }
                }

            case .disc(let color, let x, let radiusX, let radiusY, let ring):
                func ellipse(_ extra: CGFloat, reversed: Bool) -> [CGPoint] {
                    (0...36).map { step in
                        let t = CGFloat(reversed ? 36 - step : step) / 36 * 2 * .pi
                        return CGPoint(x: x + (radiusX + extra) * cos(t), y: (radiusY + extra) * sin(t))
                    }
                }
                // A ring is one line: around the outer edge, then back around the inner edge.
                add(color, ring > 0 ? ellipse(ring / 2, reversed: false) + ellipse(-ring / 2, reversed: true)
                                    : ellipse(0, reversed: false))
            }
        }
        return result
    }

    /// The part of a stripe on the side toward the player, in radians, or nil if it is on the far side.
    private static func visible(from: CGFloat, to: CGFloat, phase: CGFloat) -> (CGFloat, CGFloat)? {
        var low = from * .pi / 180 + phase, high = to * .pi / 180 + phase
        let turns = ((low + high) / 2 / (2 * .pi)).rounded() * 2 * .pi
        low = max(low - turns, -.pi / 2)
        high = min(high - turns, .pi / 2)
        return high - low > 0.001 ? (low, high) : nil
    }

    /// The part of a polygon where `side` is zero or more. `side` must be linear (one straight cut).
    private static func cut(_ points: [CGPoint], _ side: (CGPoint) -> CGFloat) -> [CGPoint] {
        var result: [CGPoint] = []
        for (i, p) in points.enumerated() {
            let q = points[(i + 1) % points.count]
            let a = side(p), b = side(q)
            if a >= 0 { result.append(p) }
            if (a > 0 && b < 0) || (a < 0 && b > 0) {
                let t = a / (a - b)
                result.append(CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t))
            }
        }
        return result
    }
}

// MARK: - The ships

extension ShipPaint {
    static let halo = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(13, 0), (-12.5, 0), (-12.5, -1.8), (-11, -2.8), (-8.8, -2.9), (-8.8, -6.8), (-11, -6.8), (-11, -8.2), (-5.4, -8.2), (-2, -5.9), (-0.4, -3.6), (5.7, -2.6), (6, -3.5), (9.6, -2.9)]),
        .stripes(.band, frontX: -8.8, rearX: -12.5, frontRadius: 2.95, rearRadius: 2.95, centerY: 0,
                     area: [(-8.8, 2.9), (-11, 2.8), (-12.5, 1.8), (-12.5, -1.8), (-11, -2.8), (-8.8, -2.9)]),
        .stripes(.band, frontX: 13, rearX: 9, frontRadius: 0.1, rearRadius: 3.5, centerY: 0,
                     area: [(13, 0), (9.6, 2.9), (9, 0), (9.6, -2.9)]),
        .stripes(.band, frontX: 3, rearX: -5.4, frontRadius: 8.3, rearRadius: 8.3, centerY: 0,
                     area: [(-5.4, 8.2), (-2, 5.9), (-0.4, 3.6), (3, 3.04), (3, 2.1), (-1, 2.6), (-3.3, 5.4)]),
        .stripes(.band, frontX: 3, rearX: -5.4, frontRadius: 8.3, rearRadius: 8.3, centerY: 0,
                     area: [(-3.3, -5.4), (-1, -2.6), (3, -2.1), (3, -3.04), (-0.4, -3.6), (-2, -5.9), (-5.4, -8.2)]),
        .stripes(.tip, frontX: 7.8, rearX: 3.4, frontRadius: 1.25, rearRadius: 1.25, centerY: 0,
                     area: [(7.8, 1.2), (7.8, -1.2), (3.4, -1.2), (3.4, 1.2)]),
        .disc(0xE8604A, x: -4.8, radiusX: 2.5, radiusY: 2.5, ring: 1.4),
    ])

    static let ember = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(-12, 0), (-12, -1.7), (-10.7, -3.6), (-10.7, -5.6), (-7.5, -6.2), (-4.8, -10), (0.1, -9.7), (0.9, -7.2), (4, -4.8), (6.2, -4.1), (10.5, -1.7), (13, -0.8), (13, 0)]),
        .fixed(0x6B5A58, [(-7.5, 6.2), (-10.7, 5.6), (-10.7, 3.6), (-12, 1.7), (-9.9, 1.7), (-9.9, 4.1)]),
        .fixed(0x6B5A58, [(-9.9, -4.1), (-9.9, -1.7), (-12, -1.7), (-10.7, -3.6), (-10.7, -5.6), (-7.5, -6.2)]),
        .fixed(0xC79A86, [(-9.9, 1.7), (-12, 1.7), (-12, -1.7), (-9.9, -1.7)]),
        .stripes(.band, frontX: -1, rearX: -9.9, frontRadius: 6.2, rearRadius: 6.2, centerY: 0,
                     area: [(-1, 0.7), (-4.2, 1.2), (-1.2, 3), (-3.8, 5.8), (-7.3, 6.1), (-9.9, 4.1), (-9.9, -4.1), (-7.3, -6.1), (-3.8, -5.8), (-1.2, -3), (-4.2, -1.2), (-1, -0.7)]),
        .disc(0x2A2A33, x: 8.6, radiusX: 1.9, radiusY: 1, ring: 0),
    ])

    static let cyclops = ShipPaint(layers: [
        .fixed(0xCFCFCB, [(13, 0.9), (10.3, 2.2), (3.5, 5.9), (-5.2, 9.9), (-6.6, 10.9), (4.5, 0), (13, 0)]),
        .stripes(.band, frontX: 13, rearX: -6.6, frontRadius: 1.2, rearRadius: 11.8, centerY: 0,
                     area: [(13, 0), (4.5, 0), (-6.6, -10.9), (-5.2, -9.9), (3.5, -5.9), (10.3, -2.2), (13, -0.9)]),
        .disc(0xE0392B, x: -0.2, radiusX: 2.3, radiusY: 2.3, ring: 0),
        .disc(0xFFC15A, x: -0.2, radiusX: 1, radiusY: 1, ring: 0),
    ])

    static let kestrel = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(-6.2, 0), (-11.6, -6), (-10.8, -8.6), (-8, -9.4), (8.2, -2.8), (8.2, -3.8), (9.4, -3.8), (11.9, -1.5), (13, -1), (13, 0)]),
        .stripes(.band, frontX: 13, rearX: 2.9, frontRadius: 1.05, rearRadius: 5.2, centerY: 0,
                     area: [(13, 1), (11.9, 1.5), (8.2, 2.8), (3.9, 4.55), (2.9, 0), (3.9, -4.55), (8.2, -2.8), (11.9, -1.5), (13, -1)]),
        .stripes(.tip, frontX: -8, rearX: -11.2, frontRadius: 1.2, rearRadius: 1.2, centerY: 8.3,
                     area: [(-8, 9.4), (-10.8, 8.6), (-11.2, 7.3)]),
        .stripes(.tip, frontX: -8, rearX: -11.2, frontRadius: 1.2, rearRadius: 1.2, centerY: -8.3,
                     area: [(-8, -9.4), (-11.2, -7.3), (-10.8, -8.6)]),
    ])

    static let spade = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(13, 0), (-12, 0), (-12, -1.3), (-10, -1.5), (-9, -2.7), (-5.8, -2.9), (-6, -7.4), (-4.1, -9.1), (-0.5, -8.9)]),
        .stripes(.band, frontX: 8.5, rearX: 3.6, frontRadius: 3.2, rearRadius: 6.25, centerY: 0,
                     area: [(8.5, 0), (8.3, 3.1), (3.6, 6.2), (4.7, 0), (3.6, -6.2), (8.3, -3.1)]),
        .stripes(.tip, frontX: -6, rearX: -9, frontRadius: 1.35, rearRadius: 1.35, centerY: 0,
                     area: [(-6, 1.3), (-9, 1.3), (-9, -1.3), (-6, -1.3)]),
    ])

    static let condor = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(9.5, 0), (-9.2, 0), (-9.2, -1.4), (-7.4, -3), (-5.5, -3.4), (-4.9, -13.2), (-2.4, -13.2), (4.7, -4), (6.6, -3.6)]),
        .stripes(.tip, frontX: 1.5, rearX: -5.2, frontRadius: 2.2, rearRadius: 2.2, centerY: 10.35,
                     area: [(1.46, 8.2), (-1.86, 12.5), (-4.94, 12.5), (-5.21, 8.2)]),
        .stripes(.tip, frontX: 1.5, rearX: -5.2, frontRadius: 2.2, rearRadius: 2.2, centerY: -10.35,
                     area: [(-5.21, -8.2), (-4.94, -12.5), (-1.86, -12.5), (1.46, -8.2)]),
        .stripes(.band, frontX: 9.5, rearX: -0.3, frontRadius: 8.4, rearRadius: 8.4, centerY: 0,
                     area: [(1.46, 8.2), (4.7, 4), (6.6, 3.6), (9.5, 0), (8, 0), (5.9, 2.5), (4, 2.9), (-0.24, 8.2)]),
        .stripes(.band, frontX: 9.5, rearX: -0.3, frontRadius: 8.4, rearRadius: 8.4, centerY: 0,
                     area: [(-0.24, -8.2), (4, -2.9), (5.9, -2.5), (8, 0), (9.5, 0), (6.6, -3.6), (4.7, -4), (1.46, -8.2)]),
        .disc(0xB23A33, x: -5.4, radiusX: 2.1, radiusY: 2.1, ring: 0),
        .disc(0xFFE9E2, x: -5.4, radiusX: 1.1, radiusY: 1.1, ring: 0),
    ])

    static let swallow = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(-11.8, 0), (-11.8, -2.2), (-8.2, -2.8), (-6.8, -3.6), (-10.6, -5.2), (-11, -6.2), (-7, -8.7), (-5.2, -8.9), (-3, -7.8), (1.8, -5.6), (6.3, -3.6), (9, -3.1), (13, -1.2), (13, 0)]),
        .fixed(0x7B6A66, [(-3.2, 0), (-5.6, 1.5), (-8.2, 2.8), (-11.8, 2.2), (-11.8, -2.2), (-8.2, -2.8), (-5.6, -1.5)]),
        .stripes(.tip, frontX: -3, rearX: -11, frontRadius: 2.8, rearRadius: 2.8, centerY: 6.25,
                     area: [(-3, 7.8), (-5.2, 8.9), (-7, 8.7), (-11, 6.2), (-10.6, 5.2), (-6.8, 3.6), (-4.6, 4.8)]),
        .stripes(.tip, frontX: -3, rearX: -11, frontRadius: 2.8, rearRadius: 2.8, centerY: -6.25,
                     area: [(-4.6, -4.8), (-6.8, -3.6), (-10.6, -5.2), (-11, -6.2), (-7, -8.7), (-5.2, -8.9), (-3, -7.8)]),
        .disc(0xA9C6D3, x: 5.6, radiusX: 2.7, radiusY: 1.2, ring: 0),
    ])

    static let lantern = ShipPaint(layers: [
        .fixed(0xE6DDD3, [(-11.8, 0), (-11.8, -1), (-11.2, -2.4), (-8, -3.4), (-4.8, -4.4), (-6.2, -11), (-5, -12.4), (-1.6, -12.4), (4.6, -5), (6.4, -3.6), (9.9, -2.9), (12.3, -2.4), (13, -1.2), (13, 0)]),
        .stripes(.band, frontX: 9.9, rearX: -1.6, frontRadius: 3, rearRadius: 12, centerY: 0,
                     area: [(9.9, 2.9), (6.4, 3.6), (4.6, 5), (1.58, 8.6), (-1.6, 8.6), (0.8, 4.2), (-0.1, 2), (-0.1, -2), (0.8, -4.2), (-1.6, -8.6), (1.58, -8.6), (4.6, -5), (6.4, -3.6), (9.9, -2.9)]),
        .fixed(0x7A2F2A, [(13, 1.2), (12.3, 2.4), (9.9, 2.9), (9.9, -2.9), (12.3, -2.4), (13, -1.2)]),
    ])
}
