import SwiftUI

/// A short picture that plays on the selection screen during the text of a day. ModeRoute owns the times;
/// LandingView draws it (see `TributeSceneView`).
struct TributeScene: Equatable {
    let day: StarDay
    let start: Date
    var fadeStart: Date?
    var fadeDuration: Double
    /// The outlines of the ships for the scene of Laser Dog (made one time, when the scene starts); nil for the others.
    var hulls: TributeHulls? = nil
}

/// The dots of the two ships in the scene of Laser Dog, from the outlines in Ships.swift. A class, so that
/// comparing two scenes is cheap.
final class TributeHulls: Equatable {
    let friend: [TributeDrawing.Point]
    let player: [TributeDrawing.Point]

    private init(friend: [TributeDrawing.Point], player: [TributeDrawing.Point]) {
        self.friend = friend
        self.player = player
    }

    static func == (lhs: TributeHulls, rhs: TributeHulls) -> Bool { lhs === rhs }

    /// The ships of a day, or nil when its scene has none. OLD FRIEND, and the ship of the player
    /// (MANTA if the player flies OLD FRIEND).
    @MainActor
    static func make(for day: StarDay) -> TributeHulls? {
        guard day == .laserDog else { return nil }
        let selected = Ship.selected
        return TributeHulls(friend: dots(of: .oldFriend), player: dots(of: selected == .oldFriend ? .manta : selected))
    }

    /// The outline at a scale of 1.1, flattened, as a closed line of dots.
    private static func dots(of ship: Ship) -> [TributeDrawing.Point] {
        var points: [TributeDrawing.Point] = []
        ship.path(scale: 1.1).flattened(threshold: 0.2).applyWithBlock { element in
            let e = element.pointee
            if e.type == .moveToPoint || e.type == .addLineToPoint {
                points.append(TributeDrawing.Point(Double(e.points[0].x), Double(e.points[0].y)))
            }
        }
        // No two equal points after each other (no division by zero), and the last point is not the first.
        var clean: [TributeDrawing.Point] = []
        for p in points where clean.last != p { clean.append(p) }
        if clean.count > 1, clean.last == clean.first { clean.removeLast() }
        guard clean.count > 1 else { return [] }
        return TributeDrawing.along(clean, closed: true)
    }
}

/// The 320 x 100 point Canvas of a scene. No touches, hidden from VoiceOver. A compact screen gets the same
/// drawing with a scale of 0.75.
struct TributeSceneView: View {
    let scene: TributeScene
    let compact: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let reduceSeconds = 0.5

    var body: some View {
        let scale: CGFloat = compact ? 0.75 : 1
        TimelineView(.animation) { timeline in
            Canvas { context, _ in draw(context, now: timeline.date, scale: scale) }
        }
        .frame(width: 320 * scale, height: 100 * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, now: Date, scale: CGFloat) {
        guard let seconds = scene.day.sceneSeconds else { return }
        let elapsed = max(0, now.timeIntervalSince(scene.start))
        var alpha = 1.0
        let t: Double
        if reduceMotion && !EasterEggs.forceTributeAnimations {
            t = seconds   // no flight: only the last picture, faded in
            alpha = min(1, elapsed / Self.reduceSeconds)
        } else {
            t = min(seconds, elapsed)   // stays at the end during the fade
        }
        if let fadeStart = scene.fadeStart {
            alpha *= min(1, max(0, 1 - now.timeIntervalSince(fadeStart) / scene.fadeDuration))
        }
        guard alpha > 0 else { return }
        var c = context
        c.scaleBy(x: scale, y: scale)
        c.opacity = alpha
        TributeDrawing.draw(scene.day, c, t, scene.hulls)
    }
}

/// The drawings. All is made of round dots, the same dots as in the text of the day.
enum TributeDrawing {
    typealias Point = SIMD2<Double>
    struct RGB { let r: Double, g: Double, b: Double }

    static let step = 2.5   // distance between two dots, as in the text
    static let white = RGB(r: 242, g: 240, b: 245)
    static let neon = RGB(r: 51, g: 230, b: 255)
    static let brown = RGB(r: 190, g: 128, b: 88)

    /// One drawing function for each day. The other days have no scene yet.
    static func draw(_ day: StarDay, _ c: GraphicsContext, _ t: Double, _ hulls: TributeHulls?) {
        switch day {
        case .laika: drawLaika(c, t)
        case .gagarin: drawGagarin(c, t)
        case .apollo11: drawApollo11(c, t)
        case .wowSignal: drawWowSignal(c, t)
        case .laserDog: if let hulls { drawAlone(c, t, hulls) }
        }
    }

    // MARK: Helpers

    /// 0...1 between two times.
    static func part(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
    static func smooth(_ p: Double) -> Double { p * p * (3 - 2 * p) }

    /// 0...1, always the same for the same i.
    static func random(_ i: Double) -> Double {
        let s = sin(i * 91.7) * 4373
        return s - s.rounded(.down)
    }

    /// One dot. Its number i gives it a radius of 0.36 to 0.5 of the step and an opacity of 0.8 to 1.
    static func dot(_ c: GraphicsContext, _ x: Double, _ y: Double, _ i: Int, _ color: RGB, _ alpha: Double, _ size: Double = 1) {
        let a = alpha * (0.8 + 0.2 * random(Double(i + 500)))
        let r = step * (0.36 + 0.14 * random(Double(i))) * size
        c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
               with: .color(Color(.sRGB, red: color.r / 255, green: color.g / 255, blue: color.b / 255, opacity: a)))
    }

    /// Dots at equal distances along a line through the points. The last point has a dot only if the line is open.
    static func along(_ points: [Point], closed: Bool) -> [Point] {
        let all = closed ? points + [points[0]] : points
        var lengths = [0.0]
        for i in 1..<all.count {
            lengths.append(lengths[i - 1] + hypot(all[i].x - all[i - 1].x, all[i].y - all[i - 1].y))
        }
        let total = lengths[lengths.count - 1]
        let n = Int((total / step).rounded())
        var dots: [Point] = []
        var j = 1
        for k in 0..<(closed ? n : n + 1) {
            let at = total * Double(k) / Double(n)
            while j < all.count - 1 && lengths[j] < at { j += 1 }
            let p = (at - lengths[j - 1]) / (lengths[j] - lengths[j - 1])
            dots.append(all[j - 1] + (all[j] - all[j - 1]) * p)
        }
        return dots
    }

    private static func pts(_ list: [[Double]]) -> [Point] { list.map { Point($0[0], $0[1]) } }

    // MARK: Laika (made one time, not for each frame)

    /// The star of Laika, the eye of the dog.
    static let eye = Point(186, 27)

    static let dog: [Point] =
        along(pts([[207, 32], [195, 25], [187, 17], [180, 4], [174, 19], [168, 32], [158, 43], [146, 53], [136, 65], [132, 78],
                   [137, 91], [160, 91], [160, 78], [171, 70], [174, 91], [185, 91], [184, 62], [188, 45], [198, 40], [207, 37]]),
              closed: true)
        + along(pts([[129, 80], [119, 79], [111, 72], [108, 61]]), closed: false)

    static let body: [Point] = {
        // the round front of the capsule
        let nose = (0..<13).map { i -> [Double] in
            let a = -Double.pi / 2 + Double.pi * Double(i) / 12
            return [12 + 28 * cos(a), 23 * sin(a)]
        }
        return along(pts([[-32, -25]] + nose + [[-32, 25]]), closed: true)
    }()

    static let ring: [Point] = along(pts((0..<48).map { i in
        [-3 + 19.5 * cos(Double(i) * Double.pi / 24), 19.5 * sin(Double(i) * Double.pi / 24)]
    }), closed: true)

    static let antennas: [Point] =
        [[[-35, -13], [-55, -20]], [[-35, -7], [-52, -9]], [[-35, 7], [-52, 9]], [[-35, 13], [-55, 20]]]
            .flatMap { along(pts($0), closed: false) }

    /// The head of Laika, from the front. B = brown, W = white, n = nose (no dot), . = no dot,
    /// e = eye (a larger white dot; a brown dot when it is closed), u / d = the ear when it is up / when its tip is down.
    private static let head = [
        ".BB.......uu.",
        ".BBB.....BBu.",
        ".BBBBBWBBBBBd",
        "..BBBBWBBBBdd",
        "..BeBBWBBeB..",
        "..BBBWWWBBB..",
        "...BWWWWWB...",
        "...WWWnWWW...",
        "....WWWWW....",
        ".....WWW....."
    ]

    /// The cells of the head that can have a dot.
    private static let headCells: [(sign: Character, x: Double, y: Double, i: Int)] = {
        var cells: [(Character, Double, Double, Int)] = []
        for (r, row) in head.enumerated() {
            for (k, sign) in row.enumerated() where "BWeud".contains(sign) {
                cells.append((sign, -3 + Double(k - 6) * step, (Double(r) - 4.4) * step, r * 13 + k))
            }
        }
        return cells
    }()

    static func drawLaika(_ c: GraphicsContext, _ t: Double) {
        // 1. The Earth: two rows of dots that come on from left to right. It sinks and goes out when the capsule leaves.
        let sink = smooth(part(t, 4.6, 6.0)), grow = part(t, 0.2, 1.4)
        if sink < 1 {
            for (row, alpha) in [(0, 1.0), (1, 0.4)] {
                for k in 0..<96 {
                    if Double(k) / 96 > grow { break }
                    let x = 40 + (Double(k) + 0.5 + Double(row) / 2) * step
                    let y = 84 + 16 * sink + 460 - (460 * 460 - (x - 160) * (x - 160)).squareRoot()
                    dot(c, x, y + Double(row) * 4, k + row * 100, neon,
                        alpha * sin(Double.pi * (Double(k) + 0.5) / 96) * (1 - sink))
                }
            }
        }

        // 2. The capsule: it follows the curve, then becomes smaller and goes to the place of the eye.
        let leave = smooth(part(t, 4.4, 5.6))
        if t > 0.9 && leave < 1 {
            let a = (-90 + 112 * part(t, 0.9, 5.6)) / 500   // angle on the orbit, 0 = highest point
            let x = 160 + 500 * sin(a), y = 544 - 500 * cos(a)
            var cc = c   // a copy of the context: save / restore
            cc.translateBy(x: x + (eye.x - x) * leave, y: y + (eye.y - y) * leave)
            cc.rotate(by: .radians(a * (1 - leave)))
            cc.scaleBy(x: 1 - 0.95 * leave, y: 1 - 0.95 * leave)
            drawCapsule(cc, t, smooth(part(t, 0.9, 1.6)))
        }

        // 3. The dots of the dog come on along its outline.
        let count = Double(dog.count)
        for (i, p) in dog.enumerated() {
            let from = 5.7 + 1.6 * Double(i) / count
            let alpha = smooth(part(t, from, from + 0.25))
            if alpha > 0 { dot(c, p.x, p.y, i, white, alpha) }
        }
        // The eye: a cross of dots shines when the capsule arrives. At 8.0 s it closes for a moment: Laika blinks.
        let on = smooth(part(t, 5.1, 5.6)), light = sin(Double.pi * part(t, 5.2, 6.5))
        let open = 1 - sin(Double.pi * part(t, 8.0, 8.35))
        if on > 0 { dot(c, eye.x, eye.y, 3, neon, on * open, 1.9) }
        if light > 0 {
            for k in 1...4 {
                for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                    dot(c, eye.x + dx * Double(k) * step * 1.3, eye.y + dy * Double(k) * step * 1.3, k, neon,
                        max(0, light * 1.6 - Double(k) * 0.3) / 1.6, 0.9)
                }
            }
        }
    }

    /// Sputnik 2 flies to the right. Its center is 0, 0.
    private static func drawCapsule(_ c: GraphicsContext, _ t: Double, _ alpha: Double) {
        for (i, p) in body.enumerated() { dot(c, p.x, p.y, i, white, alpha) }
        for (i, p) in antennas.enumerated() { dot(c, p.x, p.y, i, white, alpha * 0.7) }
        for (i, p) in ring.enumerated() { dot(c, p.x, p.y, i, neon, alpha) }
        let earUp = (t > 3.1 && t < 3.3) || (t > 3.45 && t < 3.7)   // the ear moves two times
        let closed = (t > 2.3 && t < 2.5) || (t > 4.0 && t < 4.2)   // the eyes blink two times
        for cell in headCells {
            let sign = cell.sign
            let isBrown = sign == "B" || (sign == "e" && closed) || (sign == "u" && earUp) || (sign == "d" && !earUp)
            let isEye = sign == "e" && !closed
            if isBrown || isEye || sign == "W" {
                dot(c, cell.x, cell.y, cell.i, isBrown ? brown : white, alpha, isEye ? 1.35 : 1)
            }
        }
    }
}

// MARK: - Yuri Gagarin

extension TributeDrawing {
    // Colors for this scene only (its brown is not the brown of Laika).
    static let gagarinBrown = RGB(r: 128, g: 76, b: 50)
    static let orange = RGB(r: 255, g: 140, b: 50)
    static let gold = RGB(r: 255, g: 200, b: 60)
    static let red = RGB(r: 230, g: 72, b: 77)
    static let skin = RGB(r: 228, g: 176, b: 142)

    /// The way around the Earth, and later the helmet.
    private static let center = Point(160, 50)
    private static let orbit = 42.0

    /// A circle of n points from the top, clockwise.
    private static func circle(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ n: Int = 96) -> [Point] {
        (0..<n).map { i in
            let a = -Double.pi / 2 + 2 * Double.pi * Double(i) / Double(n)
            return Point(x + rx * cos(a), y + ry * sin(a))
        }
    }

    // Made one time, not for each frame.
    static let trail: [Point] = along(circle(center.x, center.y, orbit, orbit), closed: true)
    static let visor: [Point] = along(circle(160, 57, 27, 24), closed: true)
    static let collar: [Point] =
        along([Point(134, 92), Point(186, 92)], closed: false) + along([Point(128, 96.5), Point(192, 96.5)], closed: false)

    private static let rocket = [
        ".....W.....", "....W.W....", "....W.W....", "....W.W....", "....WWW....", "....W.W....", "....W.W....", "....WWW....",
        "....W.W....", "...WW.WW...", "...WW.WW...", "..W.W.W.W..", "..W.W.W.W..", "..W.W.W.W..", ".W..W.W..W.", ".W..W.W..W.",
        ".W..W.W..W.", "W...W.W...W", "WWWWWWWWWWW"]

    /// The face of Gagarin. S = skin, B = brown, e = eye (no dot, then a brown dot when it is closed), . = no dot,
    /// m = mouth (brown, then white in the smile), w = skin, then white in the smile.
    private static let face = [
        "...BBBBBBBBB...",
        "..BBBBBBBBBBB..",
        ".BBSSSSSSSSSBB.",
        ".BSSSSSSSSSSSB.",
        ".SSBBBSSSBBBSS.",
        ".SSSSSSSSSSSSS.",
        ".SSSeSSSSSeSSS.",
        ".SSSeSSSSSeSSS.",
        ".SSSSSSSSSSSSS.",
        ".SSSSSSBSSSSSS.",
        ".SSSSSSSSSSSSS.",
        ".SSwSSSSSSSwSS.",
        "..SSwmmmmmwSS..",
        "...SSSSSSSSS...",
        "....SSSSSSS...."]

    private static let cccp = ["111.111.111.111", "1...1...1...1.1", "1...1...1...111", "1...1...1...1..", "111.111.111.1.."]

    private static let rocketCells: [(r: Int, x: Double, dy: Double, i: Int)] = {
        var cells: [(Int, Double, Double, Int)] = []
        for (r, row) in rocket.enumerated() {
            for (k, sign) in row.enumerated() where sign == "W" {
                cells.append((r, 100 + Double(k - 5) * step, Double(r) * step, r * 11 + k))
            }
        }
        return cells
    }()

    private static let faceCells: [(sign: Character, x: Double, y: Double, i: Int)] = {
        var cells: [(Character, Double, Double, Int)] = []
        for (r, row) in face.enumerated() {
            for (k, sign) in row.enumerated() where sign != "." {
                cells.append((sign, 160 + Double(k - 7) * step, 57 + Double(r - 7) * step, r * 15 + k))
            }
        }
        return cells
    }()

    private static let cccpCells: [(x: Double, y: Double, i: Int)] = {
        var cells: [(Double, Double, Int)] = []
        for (r, row) in cccp.enumerated() {
            for (k, bit) in row.enumerated() where bit == "1" {
                cells.append((160 + Double(k - 7) * 2, 17 + Double(r) * 2, r * 15 + k))
            }
        }
        return cells
    }()

    /// "POYEKHALI!" in the font of the tribute text, distance 2.0.
    private static let wordCells: [(column: Int, x: Double, y: Double, i: Int)] = {
        var cells: [(Int, Double, Double, Int)] = []
        for (n, letter) in "POYEKHALI!".enumerated() {
            let rows = StarFont.rows(for: letter)
            assert(rows != nil, "No font for \"\(letter)\" in the scene of Gagarin")
            for (r, row) in (rows ?? []).enumerated() {
                for (k, bit) in row.enumerated() where bit == "1" {
                    let column = n * 6 + k
                    cells.append((column, 138 + Double(column) * 2, 50 + Double(r - 3) * 2, column * 7 + r))
                }
            }
        }
        return cells
    }()

    static func drawGagarin(_ c: GraphicsContext, _ t: Double) {
        // 1. The rocket stands on the ground, then goes up. Near the top of the canvas its dots fade out.
        let come = part(t, 0.2, 0.9), ground = come * (1 - part(t, 2.4, 3.0))
        if ground > 0 {
            for k in 0..<40 where abs(Double(k) - 19.5) / 20 <= come {
                dot(c, 100 + (Double(k) - 19.5) * step, 95, k, neon, ground * (1 - abs(Double(k) - 19.5) / 22))
            }
        }
        if t < 3.4 {
            let up = part(t, 1.6, 3.4), top = 44 - 150 * up * up
            func edge(_ y: Double) -> Double { min(1, max(0, y / 18)) }
            for cell in rocketCells where 1 - Double(cell.r) / 19 <= come * 1.05 {
                dot(c, cell.x, top + cell.dy, cell.i, white, edge(top + cell.dy))
            }
            // The fire: it changes 12 times in one second.
            let fire = part(t, 1.3, 1.6), step12 = Int((t * 12).rounded(.down))
            if fire > 0 {
                for r in 0..<9 {
                    for k in -4...4 {
                        let y = top + Double(19 + r) * step
                        if (y > 93 && up < 0.35) || random(Double(r * 9 + k + step12 * 31)) < Double(r) / 9
                            || abs(Double(k)) > 4.5 - Double(r) * 0.4 { continue }
                        dot(c, 100 + Double(k) * step, y, r * 9 + k + 40, r < 3 ? gold : orange,
                            fire * edge(y) * (1 - Double(r) / 11))
                    }
                }
            }
        }

        // 2. "POYEKHALI!" (Let's go!)
        let word = 1 - part(t, 3.0, 3.5)
        if t > 1.3 && word > 0 {
            let reach = part(t, 1.3, 2.0) * 59
            for cell in wordCells where reach > Double(cell.column) {
                dot(c, cell.x, cell.y, cell.i, gold, word, 0.8)
            }
        }

        // 3. The Earth turns slowly. The bright dots are land.
        let earth = smooth(part(t, 3.2, 3.9)) * (1 - smooth(part(t, 6.7, 7.3)))
        if earth > 0 {
            for r in -9...9 {
                for k in -9...9 {
                    let x = Double(k) / 9.6, y = Double(r) / 9.6
                    if x * x + y * y > 1 { continue }
                    let lon = asin(x / (1 - y * y + 0.0001).squareRoot()) + 0.5 * (t - 3), lat = asin(y)
                    let land = sin(3 * lon) * cos(2.5 * lat + 0.6) + 0.6 * sin(5 * lon + 4 * lat) > 0.3
                    dot(c, center.x + Double(k) * step, center.y + Double(r) * step, (r + 9) * 19 + k + 9, neon,
                        earth * (land ? 1 : 0.28))
                }
            }
        }

        // 4. Vostok 1 flies one time around the Earth, from the top, clockwise. Its way stays as a row of dots.
        let way = smooth(part(t, 3.8, 6.7))
        if t > 3.8 {
            let count = Double(trail.count)
            for (i, p) in trail.enumerated() where Double(i) / count <= way { dot(c, p.x, p.y, i, white, 1) }
        }
        let ship = part(t, 3.6, 3.9) * (1 - part(t, 6.7, 7.0))
        if ship > 0 {
            var cc = c   // a copy of the context: save / restore
            cc.translateBy(x: center.x, y: center.y)
            cc.rotate(by: .radians(2 * Double.pi * way))
            cc.translateBy(x: 0, y: -orbit)
            for k in 0..<7 {
                let a = Double(k) * Double.pi / 3
                dot(cc, k > 0 ? 3 + 3 * cos(a) : 3, k > 0 ? 3 * sin(a) : 0, k, orange, ship, 1.15)
            }
            for (x, y) in [(-3.0, -2.6), (-3.0, 0.0), (-3.0, 2.6), (-5.6, -1.3), (-5.6, 1.3)] {
                dot(cc, x, y, 7, white, ship)
            }
        }

        // 5. The way around the Earth is now the helmet of Gagarin. The other dots come on from top to bottom.
        func show(_ y: Double) -> Double { smooth(part(t, 7.1 + 1.1 * y / 100, 7.4 + 1.1 * y / 100)) }
        if t > 7.1 {
            for cell in cccpCells { dot(c, cell.x, cell.y, cell.i, red, show(17), 0.8) }
            for (i, p) in visor.enumerated() { dot(c, p.x, p.y, i, neon, show(p.y)) }
            for (i, p) in collar.enumerated() { dot(c, p.x, p.y, i, orange, show(p.y)) }
            let smile = t > 8.8, closed = t > 9.3 && t < 9.5   // he smiles, then blinks one time
            for cell in faceCells {
                let sign = cell.sign
                let color: RGB?
                if smile && (sign == "m" || sign == "w") {
                    color = white
                } else if sign == "B" || sign == "m" || (sign == "e" && closed) {
                    color = gagarinBrown
                } else if sign == "S" || sign == "w" {
                    color = skin
                } else {
                    color = nil
                }
                if let color { dot(c, cell.x, cell.y, cell.i, color, show(cell.y)) }
            }
        }
    }
}

// MARK: - Apollo 11

extension TributeDrawing {
    private static let moonGround = 90.0

    /// The ground of the Moon: small hills and two flat craters.
    private static func hill(_ x: Double) -> Double {
        let waves = 0.8 * sin(x * 0.11) + 0.6 * sin(x * 0.27)
        let a = (x - 52) / 12, b = (x - 262) / 14
        let craters = 3 * exp(-(a * a)) + 2.5 * exp(-(b * b))
        return moonGround + waves + craters
    }

    /// The footprint: half of its width at the height v, from -1 (toe) to 1 (heel). Its center is 0, 0.
    private static func halfWidth(_ v: Double) -> Double {
        if v < -0.45 {
            let q = (v + 0.45) / 0.55
            return 17 * max(0, 1 - q * q).squareRoot()
        }
        if v > 0.6 {
            let q = (v - 0.6) / 0.4
            return 13.5 * max(0, 1 - q * q).squareRoot()
        }
        return 17 - 3.5 * smooth((v + 0.45) / 1.05)
    }

    // Made one time, not for each frame.
    private static let printRows: [Double] = (0..<61).map { -1 + Double($0) / 30 }

    static let footprint: [Point] = {
        let right = printRows.map { Point(halfWidth($0), 42 * $0) }
        let left = printRows.reversed().map { Point(-halfWidth($0), 42 * $0) }
        return along(right + left, closed: true)
    }()

    /// The ribs of the sole.
    static let ribs: [[Point]] = (0..<10).map { i in
        let y = -31.5 + Double(i) * 7
        let n = max(0, Int(((halfWidth(y / 42) - 3.5) / step).rounded(.down)))
        return (0..<(2 * n + 1)).map { k in Point(Double(k - n) * step, y) }
    }

    /// W = white, G = gold, N = blue, . = no dot.
    private static let eagle = [
        "........W........",
        "......WWWWW......",
        ".....WW...WW.....",
        "....WNN...NNW....",
        "....W.N...N.W....",
        "....WW.WWW.WW....",
        ".....WWW.WWW.....",
        "...GGGGGGGGGGG...",
        "...GGGGGGGGGGG...",
        "...GG.GGGGG.GG...",
        "..WGGGGGGGGGGGW..",
        "..W....GGG....W..",
        ".W.....G.G.....W.",
        ".W.............W.",
        "WWW...........WWW"]
    private static let astronaut = [
        "..WWW..", ".WGGGW.", ".WGGGW.", "..WWW..", ".WWWWW.", "WWWWWWW", "W.WWW.W", "..WWW..", "..W.W..", "..W.W..", ".WW.WW."]

    private static func signColor(_ sign: Character) -> RGB? {
        switch sign {
        case "W": white
        case "G": gold
        case "N": neon
        default: nil
        }
    }

    /// The dots of a picture made of signs.
    private static func spriteCells(_ sprite: [String]) -> [(k: Int, r: Int, color: RGB, i: Int)] {
        var cells: [(Int, Int, RGB, Int)] = []
        for (r, row) in sprite.enumerated() {
            for (k, sign) in row.enumerated() {
                if let color = signColor(sign) { cells.append((k, r, color, r * 17 + k)) }
            }
        }
        return cells
    }
    private static let eagleCells = spriteCells(eagle)
    private static let astronautCells = spriteCells(astronaut)

    /// A picture made of signs. x, y = its first dot.
    private static func picture(_ c: GraphicsContext, _ cells: [(k: Int, r: Int, color: RGB, i: Int)],
                                _ x: Double, _ y: Double, _ gap: Double, _ alpha: (Double) -> Double, _ size: Double = 1) {
        for cell in cells {
            let py = y + Double(cell.r) * gap
            dot(c, x + Double(cell.k) * gap, py, cell.i, cell.color, alpha(py), size)
        }
    }

    /// The words of Neil Armstrong in the font of the tribute text, distance 2.0.
    private static let armstrong: [(from: Double, cells: [(column: Int, x: Double, y: Double, i: Int)])] = {
        var result: [(Double, [(Int, Double, Double, Int)])] = []
        for (words, y, from) in [("ONE SMALL STEP", 41.0, 7.5), ("ONE GIANT LEAP", 61.0, 8.8)] {
            var cells: [(Int, Double, Double, Int)] = []
            for (n, letter) in words.enumerated() {
                let rows = StarFont.rows(for: letter)
                assert(rows != nil, "No font for \"\(letter)\" in the scene of Apollo 11")
                for (r, row) in (rows ?? []).enumerated() {
                    for (k, bit) in row.enumerated() where bit == "1" {
                        let column = n * 6 + k
                        cells.append((column, 110 + Double(column) * 2, y + Double(r - 3) * 2, column * 7 + r))
                    }
                }
            }
            result.append((from, cells))
        }
        return result
    }()

    static func drawApollo11(_ c: GraphicsContext, _ t: Double) {
        // 1. The Moon: the ground comes on from the center to both sides. The Earth is in the sky.
        let out = 1 - smooth(part(t, 6.2, 6.8)), sky = smooth(part(t, 0.4, 1.2)) * out
        if out > 0 {
            let reach = part(t, 0.2, 1.1)
            for (row, alpha) in [(0, 0.9), (1, 0.35)] {
                for k in 0..<104 {
                    let x = 160 + (Double(k) - 51.5 + Double(row) / 2) * step
                    let side = abs(x - 160) / 130
                    if side <= reach {
                        let edgeFade = min(1, (1.03 - side) * 4)
                        dot(c, x, hill(x) + Double(row) * 4.5, k + row * 110, white, alpha * out * edgeFade)
                    }
                }
            }
        }
        if sky > 0 {
            for r in -4...4 {
                for k in -4...4 where r * r + k * k <= 18 {
                    let cloud = sin(Double(k) * 1.1 + Double(r) * 2.1) > 0.45
                    dot(c, 252 + Double(k) * step, 24 + Double(r) * step, r * 9 + k + 50,
                        cloud ? white : neon, sky * (cloud ? 0.9 : 0.6))
                }
            }
            for i in 0..<12 {
                dot(c, 34 + 190 * random(Double(i + 40)), 6 + 50 * random(Double(i + 70)), i, white, 0.45 * sky, 0.7)
            }
        }

        // 2. The Eagle comes down slower and slower. Its fire stops when it is on the ground, and dust flies to both sides.
        let down = part(t, 0.7, 3.2)
        let high = 100 * (1 - down) * (1 - down)
        let top = moonGround - 2 - 14 * step - high
        func edge(_ y: Double) -> Double { min(1, max(0, y / 18)) * out }
        if t > 0.7 && out > 0 {
            picture(c, eagleCells, 120 - 8 * step, top, step, edge)
            let step12 = Int((t * 12).rounded(.down))   // the fire changes 12 times in one second
            if t < 3.2 {
                for r in 0..<7 {
                    for k in -2...2 {
                        let y = top + Double(13 + r) * step
                        if y > moonGround - 2 || random(Double(r * 5 + k + step12 * 31)) < Double(r) / 8
                            || abs(Double(k)) > 2.5 - Double(r) * 0.25 { continue }
                        dot(c, 120 + Double(k) * step, y, r * 5 + k + 40, r < 2 ? gold : orange,
                            edge(y) * (1 - Double(r) / 9))
                    }
                }
            }
            for i in 0..<26 {   // dust
                let delay = 0.8 * random(Double(i))
                let p = part(t, 2.3 + delay, 3.3 + delay)
                if p <= 0 || p >= 1 { continue }
                let sideSign: Double = i % 2 == 1 ? 1 : -1
                let way = sideSign * (12 + 46 * random(Double(i + 9)) * p + 8 * p)
                let lift = 12 * random(Double(i + 20)) * sin(Double.pi * p)
                dot(c, 120 + way, moonGround - 2 - lift, i, white, 0.6 * (1 - p) * out, 0.8)
            }
        }

        // 3. The astronaut comes down the ladder, then makes two slow jumps to the right.
        if t > 3.6 && out > 0 {
            let ladder = smooth(part(t, 3.6, 4.4)), one = part(t, 4.5, 5.2), two = part(t, 5.3, 6.0)
            let x = 146 + 30 * one + 32 * two
            let jumps = 14 * sin(Double.pi * one) + 14 * sin(Double.pi * two)
            let y = moonGround - 1.5 - 14 * (1 - ladder) - jumps
            let visible = part(t, 3.6, 3.9) * out
            picture(c, astronautCells, x - 6, y - 20, 2, { _ in visible }, 0.8)
        }

        // 4. The first footprint: it starts small at the feet of the astronaut and becomes large.
        //    Then the ribs come on, from toe to heel.
        let grow = smooth(part(t, 6.1, 7.1))
        if grow > 0 {
            var cc = c   // a copy of the context: save / restore
            cc.translateBy(x: 208 + (68 - 208) * grow, y: moonGround + (50 - moonGround) * grow)
            cc.rotate(by: .radians(0.14 * grow))
            let s = 0.04 + 0.96 * grow
            cc.scaleBy(x: s, y: s)
            let outline = part(t, 6.1, 6.4)
            for (i, p) in footprint.enumerated() { dot(cc, p.x, p.y, i, white, outline) }
            for (r, rib) in ribs.enumerated() {
                let from = 6.9 + Double(r) * 0.07
                let p = smooth(part(t, from, from + 0.25))
                if p > 0 {
                    for (k, point) in rib.enumerated() { dot(cc, point.x, point.y, r * 15 + k, white, 0.75 * p) }
                }
            }
        }

        // 5. The words of Neil Armstrong.
        for line in armstrong where t > line.from {
            let reach = part(t, line.from, line.from + 0.9) * 83
            for cell in line.cells where reach > Double(cell.column) {
                dot(c, cell.x, cell.y, cell.i, gold, 1, 0.8)
            }
        }
    }
}

// MARK: - The Wow! signal

extension TributeDrawing {
    private static let wowHorn = Point(150, 84)
    private static let wowStar = Point(178, 8)

    /// The curve of the curved wall sends all to the horn.
    private static func wowWall(_ y: Double) -> Double {
        let d = y - 84
        return 72 + d * d / 312
    }

    // Made one time, not for each frame.
    static let wowGroundDots: [Point] = along([Point(56, 91), Point(264, 91)], closed: false)

    /// The Big Ear telescope from the side: a curved wall on the left, a flat sloping wall on the right, and a horn.
    static let wowTelescope: [Point] = {
        let curved = (0..<19).map { i -> Point in
            let y = 88 - Double(i) * 2.2
            return Point(wowWall(y), y)
        }
        var all = along(curved, closed: false)
        all += along([Point(72, 88), Point(62, 88), Point(wowWall(48.4), 48.4)], closed: false)   // support of the curved wall
        all += along([Point(236, 88), Point(253, 48)], closed: false)
        all += along([Point(253, 48), Point(262, 88)], closed: false)                            // support of the flat wall
        all += along([Point(145, 80), Point(155, 77), Point(155, 88), Point(145, 88)], closed: true)
        return all
    }()

    /// Three ways of the signal: from the sky to the flat wall, to the curved wall, to the horn.
    static let wowWays: [[Point]] = [56.0, 66.0, 76.0].map { y in
        let x = 253 - (y - 48) * 0.425, far = (y - 6) / 0.719
        let corners = [Point(x - 0.694 * far, 6), Point(x, y), Point(wowWall(y) + 2, y), Point(wowHorn.x - 5, wowHorn.y)]
        return along(corners, closed: false)
    }

    /// The code: each sign tells how strong the signal was (times the noise).
    private static let wowCodeSigns: [(letter: Character, strength: Double)] =
        [("6", 6), ("E", 14), ("Q", 26), ("U", 30), ("J", 19), ("5", 5)]

    private static func wowCodeX(_ k: Int) -> Double { 160 + (Double(k) - 2.5) * 20 }

    /// The paper: weak signals around the code, as columns of 20 points. " " = nothing.
    private static let wowPaperRows = ["1 1  2 1  1 3 ", " 21        1 1", "1  1      2  1"]

    private static func wowFont(_ sign: Character) -> [String] {
        let rows = StarFont.rows(for: sign)
        assert(rows != nil, "No font for \"\(sign)\" in the scene of the Wow! signal")
        return rows ?? []
    }

    private static let wowCode: [(rows: [String], strength: Double)] = wowCodeSigns.map { (wowFont($0.letter), $0.strength) }

    private static let wowPaper: [(r: Int, k: Int, rows: [String])] = {
        var cells: [(Int, Int, [String])] = []
        for (r, row) in wowPaperRows.enumerated() {
            for (k, digit) in row.enumerated() where digit != " " { cells.append((r, k, wowFont(digit))) }
        }
        return cells
    }()

    private static func wowRing(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ from: Double, _ to: Double) -> [Point] {
        (0..<41).map { i in
            let a = from + (to - from) * Double(i) / 40
            return Point(x + rx * cos(a), y + ry * sin(a))
        }
    }

    /// "Wow!", written by hand: the lines of the pen, from 0, 0 in the center.
    static let wowPen: [Point] = {
        func pts(_ list: [[Double]]) -> [Point] { list.map { Point($0[0], $0[1]) } }
        let lines: [[Point]] = [
            pts([[-48, -13], [-45, 0], [-40, 13], [-35, 2], [-31, -7], [-27, 3], [-22, 13], [-17, 0], [-13, -16]]),
            wowRing(-4, 5, 7, 8, -1.8, 4.6),
            pts([[8, -3], [11, 6], [14, 13], [18, 5], [20, 0], [22, 6], [26, 13], [30, 4], [33, -5]]),
            pts([[45, -17], [43, -5], [42, 4]]),
            pts([[41, 11], [40.7, 13.5]])]
        return lines.flatMap { along($0, closed: false) }
    }()

    /// The red circle goes around the code by hand, for 400 degrees, and becomes a little larger.
    static let wowCircle: [Point] = {
        let loop = (0..<81).map { i -> Point in
            let a = (-110 + 5 * Double(i)) * Double.pi / 180
            let g = 0.96 + 0.09 * Double(i) / 80
            return Point(160 + 66 * g * cos(a), 34 + 14.5 * g * sin(a))
        }
        return along(loop, closed: false)
    }()

    /// One sign with its center at x, y; distance 2.0.
    private static func wowSign(_ c: GraphicsContext, _ rows: [String], _ x: Double, _ y: Double,
                                _ color: RGB, _ alpha: Double, _ number: Int) {
        for (r, row) in rows.enumerated() {
            for (k, bit) in row.enumerated() where bit == "1" {
                dot(c, x + Double(k - 2) * 2, y + Double(r - 3) * 2, number * 35 + r * 5 + k, color, alpha, 0.8)
            }
        }
    }

    static func drawWowSignal(_ c: GraphicsContext, _ t: Double) {
        // 1. The telescope comes on from left to right. A star in the sky shines, and the signal comes down to the horn.
        let out = 1 - smooth(part(t, 3.3, 3.8)), come = part(t, 0.2, 1.1)
        if out > 0 {
            let reach = 56 + 210 * come
            for (i, p) in wowGroundDots.enumerated() where p.x < reach {
                dot(c, p.x, p.y, i, neon, out * min(1, (106 - abs(p.x - 160)) / 40))
            }
            for (i, p) in wowTelescope.enumerated() where p.x < reach { dot(c, p.x, p.y, i, white, out * 0.95) }
            for i in 0..<14 {
                dot(c, 40 + 240 * random(Double(i + 11)), 5 + 34 * random(Double(i + 60)), i, white, 0.45 * come * out, 0.7)
            }
            let light = sin(Double.pi * part(t, 0.9, 3.5)) * out
            if light > 0 {
                dot(c, wowStar.x, wowStar.y, 3, gold, light, 1.6)
                for k in 1...2 {
                    for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                        dot(c, wowStar.x + dx * Double(k) * 3, wowStar.y + dy * Double(k) * 3, k, gold,
                            light * (1 - Double(k) * 0.3), 0.8)
                    }
                }
            }
            // Short groups of dots move along the ways.
            let head = part(t, 1.2, 2.3) * 1.02, tail = part(t, 2.4, 3.3) * 1.02
            for way in wowWays {
                let count = Double(way.count)
                for (i, p) in way.enumerated() {
                    let place = Double(i) / count
                    let wave = 0.5 + 0.5 * sin(Double(i) * 0.7 - t * 14)
                    if place < head && place >= tail && wave > 0.35 { dot(c, p.x, p.y, i, gold, wave * out, 0.85) }
                }
            }
        }

        // 2. The signal becomes stronger and then weaker, sign by sign. Then the columns go out and the signs go up to the paper.
        let move = smooth(part(t, 6.6, 7.2)), codeY = 88 + (34 - 88) * move
        for (k, sign) in wowCode.enumerated() {
            let p = part(t, 3.7 + Double(k) * 0.4, 4.3 + Double(k) * 0.4)
            if p <= 0 { continue }
            let dots = (sign.strength * 0.95).rounded(), away = 1 - part(t, 6.4, 6.9)
            if away > 0 {
                var r = 0
                while Double(r) < dots * smooth(p) {
                    for n in -2...2 {
                        dot(c, wowCodeX(k) + Double(n) * step, 76 - Double(r) * step, k * 160 + r * 5 + n + 2, neon,
                            away * (0.45 + 0.55 * Double(r) / 28))
                    }
                    r += 1
                }
            }
            wowSign(c, sign.rows, wowCodeX(k), codeY, gold, p, k)
        }

        // 3. The paper of the computer: the weak signals come on around the code.
        let paperY = [10.0, 34.0, 60.0]
        for cell in wowPaper {
            let delay = 0.6 * random(Double(cell.r * 14 + cell.k))
            let p = part(t, 7.0 + delay, 7.3 + delay)
            if p > 0 { wowSign(c, cell.rows, wowCodeX(cell.k - 4), paperY[cell.r], white, 0.38 * p, cell.r * 14 + cell.k + 10) }
        }

        // 4. A red pen draws a circle around the code and writes "Wow!".
        let circleReach = part(t, 7.8, 8.6), penReach = part(t, 8.8, 9.9)
        let circleCount = Double(wowCircle.count), penCount = Double(wowPen.count)
        for (i, p) in wowCircle.enumerated() where Double(i) / circleCount < circleReach { dot(c, p.x, p.y, i, red, 1) }
        for (i, p) in wowPen.enumerated() where Double(i) / penCount < penReach { dot(c, 160 + p.x, 77 + p.y, i, red, 1, 1.15) }
    }
}

// MARK: - Laser Dog

extension TributeDrawing {
    static let laserRed = RGB(r: 255, g: 64, b: 64)
    static let laserRock = RGB(r: 176, g: 150, b: 128)
    private static let laserWrite = (from: 8.9, to: 10.8)   // the laser writes from ... to

    /// The dark line of OLD FRIEND.
    private static let laserLine: [Point] = along([Point(-6, -9), Point(-6, 9)], closed: false)

    private static func laserPts(_ list: [[Double]]) -> [Point] { list.map { Point($0[0], $0[1]) } }

    /// A jagged rock: [distance from its left end, how far it comes into the picture]. One hangs from above, one stands below.
    private static let laserAbove = laserPts([[0, 0], [7, 15], [14, 10], [23, 32], [30, 26], [40, 52], [46, 35], [54, 43], [62, 19],
                                         [70, 27], [82, 7], [90, 0]])
    private static let laserBelow = laserPts([[0, 0], [9, 9], [16, 24], [22, 18], [31, 41], [37, 34], [45, 51], [53, 27], [60, 36],
                                         [71, 12], [78, 17], [90, 0]])

    /// Weaker dots in the rock, distance 5.
    private static func laserInside(_ rock: [Point]) -> [Point] {
        var dots: [Point] = []
        for r in 0..<11 {
            for k in 0..<18 {
                let x = 2.5 + Double(k) * 5 + Double(r % 2) * 2.5, y = 2.5 + Double(r) * 4.3
                guard let j = rock.firstIndex(where: { $0.x > x }), j >= 1 else { continue }
                let a = rock[j - 1], b = rock[j]
                let edge = a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x) - 3
                if y < edge { dots.append(Point(x, y)) }
            }
        }
        return dots
    }

    private static let laserRocks: [(edge: [Point], fill: [Point], at: Double, tip: Double, below: Bool)] = [
        (along(laserAbove, closed: false), laserInside(laserAbove), 2.4, 40, false),
        (along(laserBelow, closed: false), laserInside(laserBelow), 3.9, 45, true)]

    /// From the points of the picture to the scene.
    private static func laserPlace(_ p: Point) -> Point { Point(28 + (p.x - 25) * 0.375, 4 + (p.y - 19) * 0.375) }

    /// The dog of Laser Dog, from its logo: the outline, two eyes and the mouth. It looks to the right.
    private static let laserDog: [Point] = along(laserPts([
        [128, 19], [130, 53], [161, 50], [195, 24], [195, 95], [234, 97], [232, 128], [210, 185], [191, 195], [191, 264],
        [181, 264], [179, 228], [146, 228], [143, 259], [133, 259], [136, 230], [110, 226], [104, 262], [93, 262], [92, 223],
        [71, 228], [65, 260], [55, 260], [47, 222], [25, 150], [58, 193], [65, 188], [62, 165], [91, 108], [91, 58]]).map(laserPlace),
        closed: true)
    private static let laserMouth: [Point] = along(laserPts([[123, 121], [221, 108.5]]).map(laserPlace), closed: false)

    /// Small ovals of dots, distance 1.9.
    private static let laserEyes: [[Point]] = [(124.0, 87.0, 7.0, 11.0), (171.0, 87.0, 5.5, 9.0)].map { eye in
        let c = laserPlace(Point(eye.0, eye.1))
        var dots: [Point] = []
        for r in -3...3 {
            for k in -2...2 {
                let u = Double(k) * 1.9 / (eye.2 * 0.375), v = Double(r) * 1.9 / (eye.3 * 0.375)
                if u * u + v * v <= 1 { dots.append(Point(c.x + Double(k) * 1.9, c.y + Double(r) * 1.9)) }
            }
        }
        return dots
    }

    /// The laser comes from this eye.
    private static let laserEye = laserPlace(Point(171, 87))

    /// The dots of the two lines: the text and the height of its center. 53 columns for each line.
    private static let laserWords: [(y: Double, cells: [(column: Int, x: Double, y: Double, i: Int)])] = {
        var result: [(Double, [(Int, Double, Double, Int)])] = []
        for (w, (word, y)) in [("THANK YOU", 13.0), ("LASER DOG", 33.0)].enumerated() {
            var cells: [(Int, Double, Double, Int)] = []
            for (n, letter) in word.enumerated() {
                let rows = StarFont.rows(for: letter)
                assert(rows != nil, "No font for \"\(letter)\" in the scene of Laser Dog")
                for (r, row) in (rows ?? []).enumerated() {
                    for (k, bit) in row.enumerated() where bit == "1" {
                        cells.append((w * 53 + n * 6 + k, 138 + Double(n * 6 + k) * step, y + Double(r - 3) * step,
                                      (w * 53 + n * 6 + k) * 7 + r))
                    }
                }
            }
            result.append((y, cells))
        }
        return result
    }()

    /// The dots go out near the left and right ends.
    private static func laserSide(_ x: Double) -> Double { min(1, max(0, min(x - 22, 298 - x) / 26)) }

    private static func laserBump(_ t: Double, _ at: Double, _ width: Double) -> Double {
        let d = (t - at) / width
        return exp(-(d * d))
    }

    private static func laserShip(_ c: GraphicsContext, _ dots: [Point], isFriend: Bool, _ x: Double, _ y: Double,
                                  _ lean: Double, _ color: RGB, _ t: Double, _ number: Int) {
        let alpha = laserSide(x), step12 = Int((t * 12).rounded(.down))
        for k in 0..<9 {   // the fire: it changes 12 times in one second
            let fx = x - 16 - Double(k) * 3
            let jitter = (random(Double(k + number + step12 * 17)) - 0.5) * (2 + Double(k) * 0.7)
            dot(c, fx, y + jitter, k + step12, k < 3 ? gold : color, laserSide(fx) * (0.9 - Double(k) * 0.1), 1 - Double(k) * 0.05)
        }
        var cc = c   // a copy of the context: save / restore
        cc.translateBy(x: x, y: y)
        cc.rotate(by: .radians(lean))
        for (i, p) in dots.enumerated() { dot(cc, p.x, p.y, i, color, alpha) }
        if isFriend { for (i, p) in laserLine.enumerated() { dot(cc, p.x, p.y, i, color, alpha * 0.5) } }
        dot(cc, 3, 0, 3, isFriend ? neon : white, alpha, 1.7)   // the window
    }

    static func drawAlone(_ c: GraphicsContext, _ t: Double, _ hulls: TributeHulls) {
        // 1. The stars, and two jagged rocks that come from the right: first one from above, then one from below.
        let come = part(t, 0.2, 0.9), night = come * (1 - part(t, 7.7, 8.4))
        if night > 0 {
            for i in 0..<26 {
                let drift = 276 * random(Double(i + 31)) - 12 * t * (0.5 + random(Double(i))) + 552
                let x = 22 + drift.truncatingRemainder(dividingBy: 276)
                dot(c, x, 6 + 88 * random(Double(i + 87)), i, white, 0.5 * night * laserSide(x), 0.8)
            }
        }
        for rock in laserRocks {
            let left = 120 - rock.tip - 90 * (t - rock.at)
            if left > 300 || left < -70 { continue }
            func end(_ y: Double) -> Double { min(1, y / 9) }   // the dots go out at the top or bottom of the picture
            for (i, p) in rock.edge.enumerated() {
                dot(c, left + p.x, rock.below ? 100 - p.y : p.y, i, laserRock, come * laserSide(left + p.x) * end(p.y))
            }
            for (i, p) in rock.fill.enumerated() {
                dot(c, left + p.x, rock.below ? 100 - p.y : p.y, i, laserRock, 0.35 * come * laserSide(left + p.x) * end(p.y))
            }
        }

        // 2. OLD FRIEND flies alone and goes under the first rock and over the second one.
        //    At 5.2 s the ship of the player comes from behind and stays at its side.
        if t < 8.2 {
            let late = part(t, 7.1, 8.2)
            let leave = 230 * late * late, near = smooth(part(t, 5.2, 6.4))
            let both = 2.5 * sin(2.2 * (t - 6.4)) * near
            func friendY(_ time: Double) -> Double {
                52 + 19 * laserBump(time, 2.4, 0.5) - 20 * laserBump(time, 3.9, 0.5) - 13 * smooth(part(time, 4.4, 5.4))
            }
            let x = 60 + 60 * smooth(part(t, 0.3, 1.8)) + 34 * near + leave
            let lean = 0.5 * (friendY(t + 0.05) - friendY(t - 0.05)) * 0.12
            laserShip(c, hulls.friend, isFriend: true, x, friendY(t) + both, lean, white, t, 0)
            if t > 5.2 {
                laserShip(c, hulls.player, isFriend: false, 10 + 144 * near + leave, 69 - 2 * near + both, 0, neon, t, 50)
            }
        }

        // 3. The dog comes on from left to right.
        func seen(_ x: Double, _ from: Double) -> Double {
            smooth(part(t, from + (x - 28) / 90, from + 0.25 + (x - 28) / 90))
        }
        if t > 7.7 {
            for (i, p) in laserDog.enumerated() { dot(c, p.x, p.y, i, white, seen(p.x, 7.7)) }
            for (i, p) in laserMouth.enumerated() { dot(c, p.x, p.y, i, white, seen(p.x, 7.7)) }
            let closed = t > 11.6 && t < 11.8, laser = t > 8.6 && t < laserWrite.to + 0.1   // it blinks one time
            if !closed {
                for (e, eye) in laserEyes.enumerated() {
                    for (i, p) in eye.enumerated() { dot(c, p.x, p.y, i + e * 20, laser ? laserRed : white, seen(p.x, 7.7)) }
                }
            }
        }

        // 4. Its laser writes the two lines, column by column, distance 2.5. New dots are red and become gold.
        if t > laserWrite.from {
            let total = 53.0 * Double(laserWords.count), now = part(t, laserWrite.from, laserWrite.to) * total
            for line in laserWords {
                for cell in line.cells where now > Double(cell.column) {
                    let age = (now - Double(cell.column)) / total * (laserWrite.to - laserWrite.from) + max(0, t - laserWrite.to)
                    let p = part(age, 0, 0.5)
                    let color = RGB(r: laserRed.r + (gold.r - laserRed.r) * p,
                                    g: laserRed.g + (gold.g - laserRed.g) * p,
                                    b: laserRed.b + (gold.b - laserRed.b) * p)
                    dot(c, cell.x, cell.y, cell.i, color, 1)
                }
            }
            if t < laserWrite.to {   // the beam, from the eye to the new dots
                let w = min(laserWords.count - 1, Int((now / 53).rounded(.down)))
                let toX = 138 + (now - Double(w) * 53) * step
                let toY = laserWords[w].y + 6 * sin(t * 40)
                for (i, p) in along([laserEye, Point(toX, toY)], closed: false).enumerated() {
                    dot(c, p.x, p.y, i, laserRed, 0.85, 0.9)
                }
            }
        }
    }
}
