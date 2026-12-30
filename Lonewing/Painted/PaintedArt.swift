import Foundation
import UIKit

// The drawing code of the painted look (debug menu: PAINTED): walls, rocks, ridges and sky. Everything is drawn in
// grey (0 = shadow, 0.5 = middle, 1 = light); a shader gives the picture its three colors (see `PaintedLook`).
// Nothing here touches the scene, so it can run on a background queue.

/// One terrain point of a wall, as it is drawn: heights are measured from the screen edge into the open space.
struct PaintPoint {
    var dx: CGFloat = 0
    var height: CGFloat
    /// The extra notch before the next point (x offset from this terrain point, height).
    var notch: CGPoint?
    var seed: UInt64
}

/// One straight piece of an outline. The rock is on the right side when you go from a to b (y points up).
struct PaintEdge {
    var a: CGPoint
    var b: CGPoint
    var seed: UInt64
}

enum PaintedArt {

    // MARK: - Constants

    static let chipStep: CGFloat = 8          // the outline gets a new corner about every 8 points
    static let chipDepth: CGFloat = 3.6       // normal depth of a chip, into the rock
    static let biteDepth: CGFloat = 8         // depth of a large chip
    static let biteChance: CGFloat = 0.16
    static let bandBase: CGFloat = 5          // depth of the lit band on a dark face ...
    static let bandLight: CGFloat = 24        // ... and how much deeper it is on a fully lit face
    static let edgeTone: CGFloat = 0.92       // brightest grey of the edge line (lower = darker edges)
    static let faceTone: CGFloat = 0.80       // brightest grey of a face

    // MARK: - Random numbers

    /// A random number 0..<1.
    private static func unit(_ random: inout SplitMix64) -> CGFloat { CGFloat(random.nextDouble()) }

    private static func hash(_ x: Int, _ y: Int, _ salt: Int) -> CGFloat {
        var random = SplitMix64(seed: UInt64(bitPattern: Int64(x &* 73_856_093 ^ y &* 19_349_663 ^ salt &* 83_492_791)))
        return CGFloat(random.nextDouble())
    }

    /// Smooth noise 0...1. With `period` (in cells) it repeats from left to right.
    static func noise(_ x: CGFloat, _ y: CGFloat, salt: Int, period: Int? = nil) -> CGFloat {
        let fx = x.rounded(.down), fy = y.rounded(.down)
        let ix = Int(fx), iy = Int(fy)
        func cell(_ i: Int, _ j: Int) -> CGFloat {
            guard let period else { return hash(i, j, salt) }
            return hash(((i % period) + period) % period, j, salt)
        }
        let tx = (x - fx) * (x - fx) * (3 - 2 * (x - fx))
        let ty = (y - fy) * (y - fy) * (3 - 2 * (y - fy))
        let low = cell(ix, iy) * (1 - tx) + cell(ix + 1, iy) * tx
        let high = cell(ix, iy + 1) * (1 - tx) + cell(ix + 1, iy + 1) * tx
        return low * (1 - ty) + high * ty
    }

    // MARK: - Brush

    private static func setGrey(_ c: CGContext, _ tone: CGFloat, _ alpha: CGFloat) {
        let g = min(1, max(0, tone))
        c.setFillColor(red: g, green: g, blue: g, alpha: alpha)
    }

    private static func fill(_ c: CGContext, _ points: [CGPoint]) {
        c.beginPath()
        c.addLines(between: points)
        c.closePath()
        c.fillPath()
    }

    /// One brush stroke: an angular dab with one lighter or darker bristle line in it.
    private static func dab(_ c: CGContext, at p: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat,
                            tone: CGFloat, alpha: CGFloat, random: inout SplitMix64) {
        let l = length * (0.5 + unit(&random)), w = width * (0.5 + unit(&random))
        let u = CGPoint(x: cos(angle), y: sin(angle))
        func at(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            CGPoint(x: p.x + u.x * along - u.y * across, y: p.y + u.y * along + u.x * across)
        }
        setGrey(c, tone, alpha)
        fill(c, [at(-l / 2, -w / 2 + unit(&random) * w * 0.3), at(l / 2 - unit(&random) * l * 0.25, -w / 2),
                 at(l / 2, w / 2 - unit(&random) * w * 0.4), at(-l / 2 + unit(&random) * l * 0.25, w / 2)])
        let y = (unit(&random) - 0.5) * w * 0.7
        setGrey(c, tone * (0.8 + 0.4 * unit(&random)), alpha * 0.6)
        fill(c, [at(-l * 0.45, y), at(l * (0.1 + 0.3 * unit(&random)), y - 0.35), at(l * 0.1, y + 0.45)])
    }

    // MARK: - Outline

    /// The direction from an edge into the rock.
    private static func inward(_ e: PaintEdge) -> CGPoint {
        let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y
        let l = max(0.001, hypot(dx, dy))
        return CGPoint(x: dy / l, y: -dx / l)
    }

    /// The edge with chips broken out of it: from a (included) to b (not included). Chips only go into the rock,
    /// so the picture is never nearer to the open space than the edge without chips.
    static func chipped(_ e: PaintEdge, scale: CGFloat = 1) -> [CGPoint] {
        var random = SplitMix64(seed: e.seed ^ 0xC41F)
        let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y
        let length = hypot(dx, dy)
        let n = inward(e)
        let count = Int(length / (chipStep * scale))
        var points = [e.a]
        guard count >= 2 else { return points }
        for i in 1..<count {
            let t = (CGFloat(i) + (unit(&random) - 0.5) * 0.8) / CGFloat(count)
            let big = unit(&random) < biteChance
            // Near the two ends the chips are small, so the tips stay sharp.
            let room = min(1, min(t, 1 - t) * length / (10 * scale))
            let depth = (big ? biteDepth : chipDepth) * scale * unit(&random) * room
            points.append(CGPoint(x: e.a.x + dx * t + n.x * depth, y: e.a.y + dy * t + n.y * depth))
        }
        return points
    }

    // MARK: - Rock surface

    /// How much light a face gets, 0...1. The light comes from the upper right.
    private static func light(_ e: PaintEdge, ceiling: Bool) -> CGFloat {
        let n = inward(e)
        if ceiling { return 0.20 + 0.28 * max(0, -n.x) }
        return 0.22 + 0.78 * max(0, -n.x * 0.62 - n.y * 0.78 - 0.25) / 0.75
    }

    /// The dark inside of the rock: big, quiet strokes in a column from x to x + width, from the edge down to `bottom`.
    private static func paintMass(_ c: CGContext, x: CGFloat, width: CGFloat, top: CGFloat, bottom: CGFloat,
                                  scale: CGFloat, period: Int?, cell: CGFloat, random: inout SplitMix64) {
        let depth = top - bottom
        guard depth > 1 else { return }
        let count = Int(width * depth / (95 * scale * scale)) + 1
        for _ in 0..<count {
            let p = CGPoint(x: x + unit(&random) * width, y: bottom + unit(&random) * depth)
            let patch = noise(p.x / cell, p.y / cell, salt: 5, period: period)
            let tone = max(0, 0.30 * (patch - 0.35)) + 0.07 * unit(&random)
            dab(c, at: p, length: 34 * scale, width: 13 * scale, angle: 0.7 + (unit(&random) - 0.5) * 0.7,
                tone: tone, alpha: 0.5, random: &random)
        }
    }

    /// The lit faces under one edge: strokes that start deep and dark and end at the edge, light. The band has a
    /// different depth at every place, so it has no straight lower border.
    private static func paintFace(_ c: CGContext, _ e: PaintEdge, scale: CGFloat, ceiling: Bool) {
        var random = SplitMix64(seed: e.seed ^ 0xFACE)
        let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y
        let length = hypot(dx, dy)
        guard length > 0.5 else { return }
        let n = inward(e)
        // Each face gets its own share of the light, so two faces next to each other never look the same.
        let lit = light(e, ceiling: ceiling) * (0.65 + 0.5 * unit(&random))
        let band = min(length * 0.9, (bandBase + bandLight * lit) * scale)
        // The strokes go into the rock and down, not at a right angle, like broken stone.
        let down = CGPoint(x: n.x * 0.6, y: n.y * 0.6 - 0.5)
        let phase = unit(&random) * 20
        let along = atan2(dy, dx)
        let bright = faceTone * (0.34 + 0.66 * lit)
        func reach(_ t: CGFloat) -> CGFloat { band * (0.55 + 0.95 * noise(t * length / (10 * scale) + phase, 0, salt: 9)) }
        func inside(_ t: CGFloat, _ d: CGFloat) -> CGPoint {
            CGPoint(x: e.a.x + dx * t + down.x * d, y: e.a.y + dy * t + down.y * d)
        }
        // Two flat facets first: a half-dark one, and on it a light one with a broken lower side.
        let steps = max(2, Int(length / (7 * scale)))
        let ts = (0...steps).map { CGFloat($0) / CGFloat(steps) }
        setGrey(c, bright * 0.42 + 0.04, 1)
        fill(c, [e.a, e.b] + ts.reversed().map { inside($0, reach($0) * (1.0 + 0.35 * unit(&random))) })
        setGrey(c, bright * 0.86, 1)
        fill(c, [e.a, e.b] + ts.reversed().map { inside($0, reach($0) * (0.35 + 0.35 * unit(&random))) })
        // Then the strokes, from deep and dark to the edge and light. All strokes of a face go about the same way.
        let lean: CGFloat = unit(&random) < 0.6 ? -0.75 : 0.45
        let count = Int(length * band / (16 * scale * scale)) + 3
        for i in 0..<count {
            let depth = 1 - CGFloat(i) / CGFloat(count)              // 1 = deep, 0 = at the edge
            let t = unit(&random)
            var tone = bright * (1.02 - 0.66 * depth) + (unit(&random) - 0.5) * 0.14
            if unit(&random) < 0.05 { tone *= 0.5 }                  // a dark crack in the lit part
            dab(c, at: inside(t, reach(t) * depth * 1.05), length: 13 * scale, width: 4.2 * scale,
                angle: along + lean + (unit(&random) - 0.5) * 0.45, tone: tone, alpha: 0.62, random: &random)
        }
    }

    /// The edge line: it follows the chips, has a different width in every piece and is broken in some places.
    private static func paintEdgeLine(_ c: CGContext, _ e: PaintEdge, scale: CGFloat, ceiling: Bool) {
        var random = SplitMix64(seed: e.seed ^ 0x11FE)
        let n = inward(e)
        let lit = light(e, ceiling: ceiling)
        let points = chipped(e, scale: scale) + [e.b]
        var width = (0.8 + 1.8 * unit(&random)) * scale
        for i in 1..<points.count {
            let next = (0.5 + (0.9 + 2.2 * lit) * unit(&random)) * scale
            let skip = unit(&random) < 0.20
            let tone = edgeTone * (0.42 + 0.58 * lit) * (0.72 + 0.28 * unit(&random))
            if !skip {
                let a = points[i - 1], b = points[i]
                setGrey(c, tone, 0.95)
                fill(c, [CGPoint(x: a.x - n.x, y: a.y - n.y), CGPoint(x: b.x - n.x, y: b.y - n.y),
                         CGPoint(x: b.x + n.x * next, y: b.y + n.y * next),
                         CGPoint(x: a.x + n.x * width, y: a.y + n.y * width)])
            }
            width = next
        }
    }

    // MARK: - Walls and ridges

    /// The edges of a row of terrain points. Point i stands at x = (firstIndex + i) * spacing.
    static func edges(_ points: [PaintPoint], firstIndex: Int, spacing: CGFloat) -> [PaintEdge] {
        var result: [PaintEdge] = []
        for i in 0..<max(0, points.count - 1) {
            let x = CGFloat(firstIndex + i) * spacing
            let p = points[i], q = points[i + 1]
            let a = CGPoint(x: x + p.dx, y: p.height), b = CGPoint(x: x + spacing + q.dx, y: q.height)
            if let notch = p.notch {
                let m = CGPoint(x: x + notch.x, y: notch.y)
                result.append(PaintEdge(a: a, b: m, seed: p.seed))
                result.append(PaintEdge(a: m, b: b, seed: p.seed ^ 0x5EED))
            } else {
                result.append(PaintEdge(a: a, b: b, seed: p.seed))
            }
        }
        return result
    }

    /// Draws a wall or a ridge. The context has y up, with y = 0 at the screen edge (a ceiling is turned over by
    /// the sprite). Only the part inside `rect` is drawn; the strokes come from the points alone, so two pictures
    /// next to each other fit without a seam when both get two more points on each side.
    static func drawWall(_ c: CGContext, points: [PaintPoint], firstIndex: Int, spacing: CGFloat, rect: CGRect,
                         ceiling: Bool, scale: CGFloat = 1, noiseCell: CGFloat = 70, noisePeriod: Int? = nil) {
        let edges = edges(points, firstIndex: firstIndex, spacing: spacing)
        guard let first = edges.first, let last = edges.last else { return }
        c.saveGState()
        c.clip(to: rect)
        var outline = [CGPoint(x: first.a.x, y: rect.minY - 10)]
        for e in edges { outline += chipped(e, scale: scale) }
        outline += [last.b, CGPoint(x: last.b.x, y: rect.minY - 10)]
        c.beginPath()
        c.addLines(between: outline)
        c.closePath()
        c.clip()
        setGrey(c, 0.05, 1)
        c.fill(rect)
        for i in 0..<(points.count - 1) {
            var random = SplitMix64(seed: points[i].seed ^ 0xDA4C)
            paintMass(c, x: CGFloat(firstIndex + i) * spacing, width: spacing,
                      top: max(points[i].height, points[i + 1].height), bottom: rect.minY,
                      scale: scale, period: noisePeriod, cell: noiseCell, random: &random)
        }
        for e in edges where max(e.a.y, e.b.y) > rect.minY { paintFace(c, e, scale: scale, ceiling: ceiling) }
        for e in edges where max(e.a.y, e.b.y) > rect.minY { paintEdgeLine(c, e, scale: scale, ceiling: ceiling) }
        c.restoreGState()
    }

    /// The points of one ridge: peaks of different heights with a broken shoulder; they repeat after `count` points.
    static func ridgePoints(count: Int, height: CGFloat, base: CGFloat, spacing: CGFloat, seed: UInt64) -> [PaintPoint] {
        var random = SplitMix64(seed: seed)
        return (0..<count).map { i in
            let isPeak = i % 2 == 0
            let hill = noise(CGFloat(i) / 5, 0, salt: Int(seed % 1000), period: max(1, count / 5))
            let peak = 0.25 + 0.55 * hill + 0.35 * (unit(&random) - 0.5)
            let part = isPeak ? min(1, max(0.2, peak)) : 0.10 + 0.22 * unit(&random)
            var point = PaintPoint(dx: (unit(&random) - 0.5) * spacing * 0.7, height: base + height * part, seed: random.next())
            if isPeak && unit(&random) < 0.6 {
                point.notch = CGPoint(x: spacing * (0.38 + 0.15 * unit(&random)), y: base + height * part * (0.45 + 0.2 * unit(&random)))
            }
            return point
        }
    }

    // MARK: - Rocks

    /// Draws a rock around (0, 0) in a context with y up. `outline` goes around against the clock.
    static func drawRock(_ c: CGContext, outline: [CGPoint], radius: CGFloat, seed: UInt64) {
        let corners = Array(outline.reversed())   // with the clock: the rock is on the right side
        guard corners.count > 2 else { return }
        let scale = min(1, max(0.5, radius / 42))
        let edges = corners.indices.map { i in
            PaintEdge(a: corners[i], b: corners[(i + 1) % corners.count], seed: seed &+ UInt64(i) &* 7919)
        }
        c.saveGState()
        c.beginPath()
        c.addLines(between: edges.flatMap { chipped($0, scale: scale) })
        c.closePath()
        c.clip()
        let r = radius * 1.3
        setGrey(c, 0.05, 1)
        c.fill(CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        var random = SplitMix64(seed: seed)
        paintMass(c, x: -r, width: 2 * r, top: r, bottom: -r, scale: scale, period: nil, cell: radius * 0.6,
                  random: &random)
        for e in edges { paintFace(c, e, scale: scale, ceiling: false) }
        for e in edges { paintEdgeLine(c, e, scale: scale, ceiling: false) }
        c.restoreGState()
    }

    // MARK: - Sky

    /// The sky: dark at the top, haze at the bottom, three soft beams of light, all in slanted strokes.
    static func drawSky(_ c: CGContext, size: CGSize) {
        let w = size.width, h = size.height
        func tone(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
            let t = 1 - y / h                                         // 0 = top, 1 = bottom
            var g = t < 0.5 ? t * 0.9 : 0.45 + (t - 0.5) * 1.1
            g += 0.22 * (noise(x / 150, y / 110, salt: 3) - 0.5)
            let across = (x - y * 0.93) / w
            for (middle, half, strength) in [(0.10, 0.035, 0.09), (0.42, 0.07, 0.11), (0.72, 0.025, 0.08)] as [(CGFloat, CGFloat, CGFloat)] {
                if abs(across - middle) < half { g += strength * 0.6 }
            }
            return g
        }
        for row in 0..<40 {
            let y = h * CGFloat(row) / 40
            setGrey(c, tone(w * 0.1, y + h / 80), 1)
            c.fill(CGRect(x: 0, y: y - 0.5, width: w, height: h / 40 + 1))
        }
        var random = SplitMix64(seed: 41)
        let area = w * h / (844 * 390)
        for (count, length, width, alpha) in [(2200, 60, 15, 0.5), (2600, 30, 7, 0.4)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            for _ in 0..<Int(count * area) {
                let p = CGPoint(x: unit(&random) * w, y: unit(&random) * h)
                dab(c, at: p, length: length, width: width, angle: 0.82 + (unit(&random) - 0.5) * 0.5,
                    tone: tone(p.x, p.y) + (unit(&random) - 0.5) * 0.09, alpha: alpha, random: &random)
            }
        }
        // The sides of the beams, a little clearer than the strokes alone.
        for (middle, half) in [(0.10, 0.035), (0.42, 0.07), (0.72, 0.025)] as [(CGFloat, CGFloat)] {
            func x(_ part: CGFloat, _ y: CGFloat) -> CGFloat { part * w + y * 0.93 }
            setGrey(c, 0.95, 0.10)
            fill(c, [CGPoint(x: x(middle - half, h), y: h), CGPoint(x: x(middle + half, h), y: h),
                     CGPoint(x: x(middle + half, h * 0.12), y: h * 0.12), CGPoint(x: x(middle - half, h * 0.2), y: h * 0.2)])
        }
    }

    /// Small white stars, most of them faint; none near the bottom.
    static func drawStars(_ c: CGContext, size: CGSize) {
        var random = SplitMix64(seed: 77)
        for _ in 0..<Int(130 * size.width / 844) {
            let r = 0.5 + 1.1 * pow(unit(&random), 2)
            c.setFillColor(red: 1, green: 0.96, blue: 0.9, alpha: 0.12 + 0.6 * pow(unit(&random), 2))
            let x = unit(&random) * (size.width - 4) + 2, y = size.height * (0.22 + 0.77 * unit(&random))
            c.fill(CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
    }
}

// MARK: - Colors

/// The three colors of a painted part, for the grey values 0, 0.5 and 1.
struct PaintRamp {
    var shadow: SIMD3<Float>
    var middle: SIMD3<Float>
    var light: SIMD3<Float>
}

/// All colors of the painted look, made from the one hue of the level: warm light, cool shadow.
struct PaintedPalette {
    var rock: PaintRamp
    var sky: PaintRamp
    var farRidge: [PaintRamp]    // at the bottom, far to near
    var topRidge: [PaintRamp]    // at the top, far to near
    var haze: SIMD3<Float>

    init(hue: CGFloat) {
        let warm = PaintedPalette.color(0.085, 0.34, 0.88)
        let light = PaintedPalette.mix(warm, PaintedPalette.color(hue, 0.30, 0.86), 0.18)
        let middle = PaintedPalette.mix(PaintedPalette.color(hue, 0.42, 0.44), PaintedPalette.color(0.03, 0.42, 0.44), 0.45)
        let shadow = PaintedPalette.color(hue, 0.30, 0.075)
        rock = PaintRamp(shadow: shadow, middle: middle, light: light)
        let night = PaintedPalette.mix(PaintedPalette.color(0.64, 0.50, 0.15), PaintedPalette.color(hue, 0.4, 0.14), 0.2)
        let air = PaintedPalette.mix(PaintedPalette.color(0.63, 0.46, 0.36), PaintedPalette.color(hue, 0.4, 0.34), 0.25)
        let dust = PaintedPalette.mix(PaintedPalette.color(hue, 0.30, 0.48), PaintedPalette.color(0.02, 0.28, 0.48), 0.35)
        haze = dust
        sky = PaintRamp(shadow: night, middle: air, light: dust)
        farRidge = [0.62, 0.45, 0.28].map { (far: Float) in
            PaintRamp(shadow: PaintedPalette.mix(shadow * 2.2, dust, far), middle: PaintedPalette.mix(middle * 0.8, dust, far),
                      light: PaintedPalette.mix(light * 0.85, dust, far))
        }
        topRidge = [0.72, 0.58, 0.42].map { (far: Float) in
            PaintRamp(shadow: PaintedPalette.mix(shadow, night, far), middle: PaintedPalette.mix(middle * 0.7, air, far),
                      light: PaintedPalette.mix(middle * 1.1, air, far))
        }
    }

    static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    /// A color from hue, saturation and brightness.
    static func color(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> SIMD3<Float> {
        func part(_ n: CGFloat) -> Float {
            let k = (n + h * 6).truncatingRemainder(dividingBy: 6)
            return Float(b - b * s * max(0, min(k, 4 - k, 1)))
        }
        return SIMD3(part(5), part(3), part(1))
    }
}
