import SpriteKit
import UIKit

/// The star Antares (background element `.antares`). H = scene height, W = scene width, r = radius of the star.
/// It is NOT a drifter: its x comes from the distance, so it passes one time, at the place ANTARES.
/// One sprite with one flat-color texture, two gas discs, a small blue companion and nine shapes that move
/// (see `update`). Always created; the toggle only hides it. No random numbers.
final class AntaresItem: BackgroundItem {
    let element = BackgroundElement.antares

    private let antaresDiameter: CGFloat = 1.25         // of H
    private let antaresCenterY: CGFloat = 0.52          // of H
    private let antaresVerticalFactor: CGFloat = 0.015  // how much it follows the ship's height
    private let antaresZ: CGFloat = -0.776
    private let antaresMiddleX: CGFloat = 0.45          // of W: where it is when the ship is at the place
    private let antaresPerMeter: CGFloat = 0.0022       // of W for each meter of distance to the place
    private let antaresGasPulse: CGFloat = 0.015        // the gas discs get this much larger and smaller ...
    private let antaresGasRate: CGFloat = 0.035         // ... with this rate (per meter of distance)
    // The nine shapes on the star: a small simulation, only for the look (units of r).
    private let antaresBlobSpeed = 0.018                // r per second
    private let antaresBlobEdge = 0.74                  // the circle the shapes stay inside
    private let antaresBlobGap = 0.008                  // the gap between two shapes
    private let antaresBlobPush = 0.5
    private struct AntaresBlob {
        let start: SIMD2<Double>      // the position at the start
        var c: SIMD2<Double>          // position (from the center of the innermost circle)
        var v: SIMD2<Double>
        var angle: Double
        let rx: Double, ry: Double, p: Double, heading: Double, spin: Double
        let radius: Double            // sqrt(rx * ry)
        let node: SKShapeNode
    }

    private var antaresNode: SKSpriteNode?
    private var antaresGas: [SKSpriteNode] = []
    private var antaresBlobs: [AntaresBlob] = []
    private var antaresShown = BackgroundElement.antares.isShown
    private var antaresWasHidden = true     // the shapes start again when the star is shown again
    private var antaresNear: CGFloat = 0    // 0...1: how red the world is (see `tint`)

    func remove() {
        antaresNode?.removeFromParent()   // not a drifter: its shapes and gas discs go with it
        antaresNode = nil
        antaresGas.removeAll()
        antaresBlobs.removeAll()
        antaresWasHidden = true
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        antaresShown = element.isShown
        let h = world.size.height
        let r = h * antaresDiameter / 2
        let side = 2.1 * r   // a little larger than the star, so the edge is not cut

        let star = SKSpriteNode(texture: AntaresItem.makeAntaresTexture(radius: r), size: CGSize(width: side, height: side))
        star.zPosition = antaresZ
        star.isHidden = true
        star.position = CGPoint(x: world.size.width * antaresMiddleX, y: h * antaresCenterY)
        layers.scene.addChild(star)

        // Gas around the star (the diameters are fractions of the star's diameter).
        let gasColor = UIColor(hue: 0.02, saturation: 0.75, brightness: 0.85, alpha: 1)
        for (fraction, alpha, z) in [(1.38, 0.10, -0.002), (1.19, 0.16, -0.001)] as [(CGFloat, CGFloat, CGFloat)] {
            let diameter = 2 * r * fraction
            let gas = SKSpriteNode(texture: BackgroundTextures.disc(diameter: diameter), size: CGSize(width: diameter, height: diameter))
            gas.color = gasColor
            gas.colorBlendFactor = 1
            gas.alpha = alpha
            gas.zPosition = z
            star.addChild(gas)
            antaresGas.append(gas)
        }

        // Antares B: a small blue companion.
        let bDiameter = 0.044 * h
        let companion = SKSpriteNode(texture: BackgroundTextures.disc(diameter: bDiameter), size: CGSize(width: bDiameter, height: bDiameter))
        companion.color = UIColor(red: 0.80, green: 0.88, blue: 1.0, alpha: 1)
        companion.colorBlendFactor = 1
        companion.position = CGPoint(x: 1.20 * r, y: 0.42 * r)
        companion.zPosition = 0.001
        star.addChild(companion)

        // The nine shapes: (x, y, rx, ry, p, heading, spin). 1-5 dark, 6-9 light.
        let table: [(Double, Double, Double, Double, Double, Double, Double)] = [
            (-0.34, 0.38, 0.26, 0.18, 0.4, -0.6, 0.020), (-0.50, -0.10, 0.15, 0.21, 1.9, 0.9, -0.025),
            (0.08, -0.50, 0.29, 0.14, 3.1, 1.2, 0.015), (0.50, 0.10, 0.12, 0.18, 4.4, 3.6, -0.020),
            (0.02, 0.06, 0.11, 0.09, 2.6, 5.2, 0.035),
            (0.26, 0.42, 0.23, 0.15, 5.2, 4.2, -0.015), (-0.14, -0.18, 0.20, 0.13, 0.9, 0.4, 0.022),
            (0.44, -0.28, 0.17, 0.12, 2.2, 1.9, -0.028), (-0.10, 0.60, 0.09, 0.11, 3.7, 4.9, 0.030)
        ]
        let dark = UIColor(hue: 0.008, saturation: 0.82, brightness: 0.62, alpha: 1)
        let light = UIColor(hue: 0.050, saturation: 0.72, brightness: 0.86, alpha: 1)
        antaresBlobs = table.enumerated().map { index, t in
            let node = SKShapeNode()
            node.lineWidth = 0
            node.strokeColor = .clear
            node.fillColor = index < 5 ? dark : light
            node.alpha = index < 5 ? 0.40 : 0.34
            node.zPosition = 0.0001 * CGFloat(index + 1)
            // Their coordinates start at the center of the innermost circle, (-0.03, 0.04) in the star.
            node.position = CGPoint(x: -0.03 * r, y: 0.04 * r)
            star.addChild(node)
            return AntaresBlob(start: SIMD2(t.0, t.1), c: SIMD2(t.0, t.1), v: SIMD2(cos(t.5), sin(t.5)) * antaresBlobSpeed, angle: 0,
                               rx: t.2, ry: t.3, p: t.4, heading: t.5, spin: t.6, radius: (t.2 * t.3).squareRoot(), node: node)
        }
        antaresNode = star
        antaresWasHidden = true
    }

    func applyToggle(_ world: BackgroundWorld) {
        // Antares: update reads `antaresShown` (no UserDefaults in each frame).
        antaresShown = element.isShown
    }

    /// The shapes on the star start again with each run.
    func start(_ world: BackgroundWorld) {
        antaresWasHidden = true
    }

    /// The star's texture: three flat shapes (the outline is not a perfect circle), drawn at the scale of the device.
    /// Units of r, center (0, 0), y up.
    private static func makeAntaresTexture(radius r: CGFloat) -> SKTexture {
        let side = 2.1 * r
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let ctx = context.cgContext
            ctx.translateBy(x: side / 2, y: side / 2)
            ctx.scaleBy(x: 1, y: -1)   // y up
            func outline(_ q: CGFloat, center: CGPoint) -> CGPath {
                let path = CGMutablePath()
                for i in 0..<180 {
                    let a = 2 * CGFloat.pi * CGFloat(i) / 180
                    let d = q * (1 + 0.009 * sin(5 * a + 1) + 0.006 * sin(8 * a + 2.2)) * r
                    let p = CGPoint(x: center.x * r + d * cos(a), y: center.y * r + d * sin(a))
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
                return path
            }
            ctx.addPath(outline(1.00, center: .zero))
            ctx.setFillColor(UIColor(hue: 0.012, saturation: 0.82, brightness: 0.60, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.addPath(outline(1.00, center: .zero))
            ctx.clip()   // all that follows stays inside the star
            ctx.addPath(outline(0.92, center: .zero))
            ctx.setFillColor(UIColor(hue: 0.020, saturation: 0.80, brightness: 0.72, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.addPath(outline(0.76, center: CGPoint(x: -0.03, y: 0.04)))
            ctx.setFillColor(UIColor(hue: 0.032, saturation: 0.77, brightness: 0.79, alpha: 1).cgColor)
            ctx.fillPath()
        }
        return SKTexture(image: image)
    }

    /// The position comes from the distance (not the scroll), so the star is in the middle when the ship crosses the
    /// dotted line of the place. Also sets `antaresNear` for the colors, and moves the shapes.
    func update(_ world: BackgroundWorld) {
        guard let star = antaresNode else { antaresNear = 0; return }
        let w = world.size.width, h = world.size.height
        let r = h * antaresDiameter / 2
        guard antaresShown, let ly = journeyPlaces.first(where: { $0.name == "ANTARES" })?.lightYears else {
            star.isHidden = true
            antaresNear = 0
            antaresWasHidden = true
            return
        }
        let place = CGFloat(world.mode.meters(forLightYears: ly))
        let x = w * (antaresMiddleX + antaresPerMeter * (place - world.distance))
        let y = antaresCenterY * h - (world.shipPosition.y - h / 2) * antaresVerticalFactor
        star.position = CGPoint(x: x, y: y)

        let gasScale = 1 + antaresGasPulse * sin(antaresGasRate * world.distance)
        for gas in antaresGas { gas.setScale(gasScale) }

        // How red the world is: 0 far away, 1 when the star is in the middle (smooth).
        var near = max(0, min(1, (w + r - x) / (0.5 * w), (x + r) / (0.5 * w)))
        near = near * near * (3 - 2 * near)
        antaresNear = near

        let hidden = x > w + 1.4 * r || x < -1.4 * r
        star.isHidden = hidden
        if hidden {
            antaresWasHidden = true
            return
        }
        if antaresWasHidden {
            antaresWasHidden = false
            for i in antaresBlobs.indices {
                let t = antaresBlobs[i]
                antaresBlobs[i].c = t.start
                antaresBlobs[i].v = SIMD2(cos(t.heading), sin(t.heading)) * antaresBlobSpeed
                antaresBlobs[i].angle = 0
            }
        }
        stepAntaresBlobs(dt: Double(world.dt), r: Double(r))
    }

    /// Near Antares the world turns red: the sky and the ridges only (not the hue, the walls or the rocks).
    func tint(_ target: BackgroundTintTarget, style: BackgroundStyle) -> BackgroundTint? {
        guard antaresNear > 0 else { return nil }
        switch target {
        case .sky:
            let backgroundBrightness: CGFloat = style == .nightSky ? 0.16 : 0.37
            let redSaturation: CGFloat = style == .nightSky ? 0.70 : 0.55
            return BackgroundTint(color: UIColor(hue: 0.015, saturation: redSaturation, brightness: backgroundBrightness * 1.06, alpha: 1),
                                  strength: 0.8 * antaresNear)
        case .ridge(let brightness):
            return BackgroundTint(color: UIColor(hue: 0.015, saturation: 0.55, brightness: brightness * 1.06, alpha: 1),
                                  strength: 0.8 * antaresNear)
        case .edge:
            return nil
        }
    }

    /// One step of the small simulation (shapes push each other and the edge), then new outlines.
    private func stepAntaresBlobs(dt: Double, r: Double) {
        let n = antaresBlobs.count
        let speed = antaresBlobSpeed, push = antaresBlobPush
        func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
        func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.x + a.y * b.y }

        var acceleration = [SIMD2<Double>](repeating: .zero, count: n)
        for i in 0..<n {
            let a = antaresBlobs[i]
            for j in 0..<n where j != i {
                let b = antaresBlobs[j]
                let delta = a.c - b.c
                let d = max(0.001, length(delta))
                let o = 0.95 * (a.radius + b.radius) - d
                if o > 0 {
                    // A large shape moves a small shape more than the other way round.
                    let rb2: Double = b.radius * b.radius
                    let ra2: Double = a.radius * a.radius
                    let strength: Double = push * o * 2 * rb2 / (ra2 + rb2)
                    acceleration[i] += delta / d * strength
                }
            }
            let distance = max(0.001, length(a.c))
            let o = distance + a.radius - antaresBlobEdge
            if o > 0 { acceleration[i] += a.c / distance * (-2 * push * o) }
        }
        for i in 0..<n {
            antaresBlobs[i].v += acceleration[i] * dt
            let now = max(0.0001, length(antaresBlobs[i].v))
            antaresBlobs[i].v = antaresBlobs[i].v * (1 + (speed / now - 1) * min(1, 0.8 * dt))
            antaresBlobs[i].c += antaresBlobs[i].v * dt
            antaresBlobs[i].angle += antaresBlobs[i].spin * dt
        }

        // New outlines: 18 corners, shortened so no shape overlaps another or leaves the circle.
        let corners = 18
        for i in 0..<n {
            let a = antaresBlobs[i]
            let path = CGMutablePath()
            for k in 0..<corners {
                let t = 2 * Double.pi * Double(k) / Double(corners)
                let f = 1 + 0.14 * sin(3 * t + a.p) + 0.08 * sin(5 * t + 2 * a.p)
                let px = a.rx * f * cos(t), py = a.ry * f * sin(t)
                let cosA = cos(a.angle), sinA = sin(a.angle)
                let corner = SIMD2(px * cosA - py * sinA, px * sinA + py * cosA)
                var l = max(0.0001, length(corner))
                let u = corner / l
                for j in 0..<n where j != i {
                    let b = antaresBlobs[j]
                    let delta = b.c - a.c
                    let d = max(0.001, length(delta))
                    let direction = delta / d
                    let h = max(0.01, (d * d + a.radius * a.radius - b.radius * b.radius) / (2 * d) - antaresBlobGap / 2)
                    let facing = dot(u, direction)
                    if facing > 0 { l = min(l, h / facing) }
                }
                let b = dot(a.c, u)
                l = min(l, -b + (max(0, b * b - dot(a.c, a.c) + antaresBlobEdge * antaresBlobEdge)).squareRoot())
                let point = a.c + u * l
                let p = CGPoint(x: point.x * r, y: point.y * r)
                if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            a.node.path = path
        }
    }}
