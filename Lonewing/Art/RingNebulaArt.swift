import SpriteKit
import UIKit

/// The picture of the Ring Nebula (the background element `.ringNebula`): the data comes from a fixed generator (no
/// random numbers, so the Versus course stays the same and the picture is the same in each run), and is drawn one
/// time into five textures (four bands of threads, and the small squares). All lengths are in parts of H (the scene
/// height); y is UP in the data, so the images are turned around.
enum RingNebulaArt {
    struct RingThread { var r, t, length, width, alpha: Double; var color: SIMD3<Double> }
    struct RingSquare { var r, t, side, rotation, alpha: Double; var color: SIMD3<Double> }

    /// The side of the five sprites, in H: thread bands 0, 1, 2, 3 and the squares.
    static let spriteSides: [Double] = [0.42, 0.60, 0.74, 1.06, 1.08]
    /// The turn of each sprite, in radians for each unit of time.
    static let turns: [Double] = [0.085, 0.055, 0.036, 0.022, 0.030]

    /// The stars: (x, y) and R in H, and alpha. The first one is in the middle.
    static let stars: [(x: Double, y: Double, radius: Double, alpha: Double)] = [
        (0, 0, 0.024, 1.0), (0.062, 0.040, 0.009, 0.65), (-0.085, -0.030, 0.007, 0.55),
        (-0.045, 0.052, 0.006, 0.5), (0.030, -0.058, 0.006, 0.5), (0.105, 0.018, 0.005, 0.4)
    ]

    // MARK: - The data

    static func makeRingData() -> (bands: [[RingThread]], squares: [RingSquare]) {
        var seed: UInt32 = 77
        func next() -> Double { seed = seed &* 1664525 &+ 1013904223; return Double(seed) / 4294967296 }
        func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double { min(hi, max(lo, v)) }
        let stops: [(Double, SIMD3<Double>)] = [
            (0.30, [0.30, 0.52, 0.55]), (0.70, [0.36, 0.62, 0.62]), (0.86, [0.70, 0.78, 0.68]), (0.97, [0.93, 0.82, 0.53]),
            (1.10, [0.90, 0.61, 0.31]), (1.28, [0.78, 0.38, 0.26]), (1.50, [0.62, 0.26, 0.27]), (1.80, [0.45, 0.22, 0.30])]
        func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ f: Double) -> SIMD3<Double> { a + (b - a) * f }
        func ramp(_ r: Double) -> SIMD3<Double> {
            if r <= stops[0].0 { return stops[0].1 }
            for i in 1..<stops.count where r < stops[i].0 {
                let f = (r - stops[i - 1].0) / (stops[i].0 - stops[i - 1].0)
                return mix(stops[i - 1].1, stops[i].1, f)
            }
            return stops[stops.count - 1].1
        }
        var bands: [[RingThread]] = [[], [], [], []]
        for _ in 0..<2400 {
            let inRing = next() < 0.62
            let a = next(), b = next(), c = next()
            let r = inRing ? 1.02 + (a + b + c - 1.5) * 0.26 : 0.35 + 1.6 * a.squareRoot()
            let t = next() * 2 * Double.pi
            let u = next()
            let length = (0.10 + 0.75 * u * u) * (r < 0.8 ? 0.7 : 1)              // radians
            let w = next()
            let width = (0.0009 + 0.0040 * w * w) * (r > 0.85 && r < 1.2 ? 1.25 : 0.8)   // of H
            let strength = next(), light = next()
            let fade: Double = r > 1.3 ? clamp(1.1 - (r - 1.3) / 0.8) : (r < 0.7 ? 0.6 : 1)
            let color = mix(ramp(r), [1, 1, 0.95], 0.10 + 0.25 * light)
            let band = r < 0.82 ? 0 : (r < 1.10 ? 1 : (r < 1.38 ? 2 : 3))
            bands[band].append(RingThread(r: r, t: t, length: length, width: width, alpha: (0.35 + 0.6 * strength) * fade, color: color))
        }
        var squares: [RingSquare] = []
        for _ in 0..<420 {
            let a = next()
            let t = next() * 2 * Double.pi
            let b = next(), kind = next(), light = next(), strength = next()
            let r = 1.2 + 0.95 * a * a
            let side = (0.003 + 0.0145 * b * b) * clamp(1.35 - (r - 1.2) * 0.8, 0.35, 1)   // of H
            let color = mix(ramp(r * 0.92), [1, 0.9, 0.8], 0.2 * light)
            squares.append(RingSquare(r: r, t: t, side: side, rotation: kind < 0.5 ? Double.pi / 4 : t,
                                      alpha: (0.45 + 0.55 * strength) * clamp((2.2 - r) / 0.7), color: color))
        }
        return (bands, squares)
    }

    // MARK: - The textures

    /// The five textures and the H they were drawn for. They are drawn again only when H changes.
    private static var textures: [SKTexture] = []
    private static var texturesHeight: CGFloat = 0

    /// The five textures for the scene height `h` (drawn the first time they are needed).
    static func textures(height h: CGFloat) -> [SKTexture] {
        if textures.count == 5, texturesHeight == h { return textures }
        let data = makeRingData()
        #if DEBUG
        verify(data)
        #endif
        var made: [SKTexture] = []
        for index in 0..<4 {
            made.append(texture(side: spriteSides[index] * h, height: h) { ctx in
                for thread in data.bands[index] { drawThread(thread, in: ctx, h: h) }
            })
        }
        made.append(texture(side: spriteSides[4] * h, height: h) { ctx in
            for square in data.squares { drawSquare(square, in: ctx, h: h) }
        })
        textures = made
        texturesHeight = h
        return made
    }

    /// One image, `side` points wide and high, with the center at (0, 0) and y up. Drawn 1.3 times sharper than the
    /// sprite needs (the nebula grows), with the scale of the device but not more than 3000 pixels.
    private static func texture(side: CGFloat, height h: CGFloat, draw: (CGContext) -> Void) -> SKTexture {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = min(UIScreen.main.scale * 1.3, 3000 / side)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let ctx = context.cgContext
            ctx.translateBy(x: side / 2, y: side / 2)
            ctx.scaleBy(x: 1, y: -1)   // y up
            draw(ctx)
        }
        return SKTexture(image: image)
    }

    /// A line with round ends through 25 points around the center.
    private static func drawThread(_ thread: RingThread, in ctx: CGContext, h: CGFloat) {
        let p = thread.r > 0.9 ? 0.05 : 0.02
        let q = thread.r > 1.1 ? 0.03 : 0.008
        let path = CGMutablePath()
        for k in 0...24 {
            let u = thread.t + thread.length * Double(k) / 24
            let radius = 0.24 * Double(h) * thread.r * (1 + p * sin(3 * u + 1.2) + q * sin(8 * u + 4 * thread.r))
            let point = CGPoint(x: radius * cos(u), y: radius * sin(u))
            if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        ctx.setStrokeColor(UIColor(red: thread.color.x, green: thread.color.y, blue: thread.color.z, alpha: thread.alpha).cgColor)
        ctx.setLineWidth(CGFloat(thread.width) * h)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    /// A small square, turned by its rotation, no outline.
    private static func drawSquare(_ square: RingSquare, in ctx: CGContext, h: CGFloat) {
        let radius = 0.24 * Double(h) * square.r
        let side = CGFloat(square.side) * h
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(radius * cos(square.t)), y: CGFloat(radius * sin(square.t)))
        ctx.rotate(by: CGFloat(square.rotation))
        ctx.setFillColor(UIColor(red: square.color.x, green: square.color.y, blue: square.color.z, alpha: square.alpha).cgColor)
        ctx.fill(CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
        ctx.restoreGState()
    }

    #if DEBUG
    /// Checks that the generator still gives the picture that was made for it; prints a warning if not.
    private static func verify(_ data: (bands: [[RingThread]], squares: [RingSquare])) {
        let counts = data.bands.map(\.count)
        var ok = counts == [183, 1091, 590, 536]
        if let first = data.bands[0].first, let last = data.squares.last {
            ok = ok && abs(first.r - 0.71748) < 1e-4 && abs(first.t - 2.49653) < 1e-4 && abs(first.width - 0.0025941) < 1e-6
                && abs(last.r - 2.00620) < 1e-4 && abs(last.t - 0.09386) < 1e-4
        } else {
            ok = false
        }
        if !ok { print("WARNING: the Ring Nebula generator does not give the expected data (counts \(counts))") }
    }
    #endif
}
