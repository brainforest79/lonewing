import SpriteKit
import UIKit

/// The painted look: walls, rocks and background as brush strokes. Debug menu: PAINTED (one button for all three).
/// Only the picture changes: the course, the collisions, the ghosts and the Versus course do not know about it.
/// The pictures are grey; one small shader gives them the colors of the level, so a color change costs nothing.
final class PaintedLook {

    /// Whether the painted nodes are on the screen now.
    private(set) var isActive = false

    private let wallMaterial = Material()
    private let skyMaterial = Material()
    private let farMaterials = PaintedRidge.specs.map { _ in Material() }
    private let topMaterials = PaintedRidge.specs.map { _ in Material() }

    private weak var scene: SKScene?
    private let background = SKNode()
    private let walls = SKNode()
    private var ridges: [Ridge] = []
    private var hazes: [SKSpriteNode] = []
    private var builtSize = CGSize.zero
    private let queue = DispatchQueue(label: "painted.walls", qos: .userInitiated, attributes: .concurrent)

    private struct Ridge {
        let node: SKNode
        let speedFactor: CGFloat
        let verticalFactor: CGFloat
        /// How far it moves to leave the screen (up for the top ridges, down for the others).
        let away: CGFloat
        var offset: CGFloat = 0
    }

    // The walls: the points of the course so far, and one picture for every `pointsPerPiece` points.
    private static let pointsPerPiece = 4
    private static let pointsAround = 2            // more points on each side, so the strokes fit at the seams
    private static let drawingScale: CGFloat = 2   // pixels per point of all pictures
    private struct Piece {
        var floor: SKSpriteNode?
        var ceiling: SKSpriteNode?
        var isReady = false
    }
    private var floorPoints: [PaintPoint] = []
    private var ceilingPoints: [PaintPoint] = []
    private var lastID: UInt64?
    private var pieces: [Int: Piece] = [:]
    private var nextPiece = 0
    private var course = 0                         // goes up with every new course: late pictures of the old one are dropped

    // MARK: - On and off

    /// Shows or hides the painted look. Makes the background pictures the first time and after a new screen size.
    func setActive(_ active: Bool, in scene: SKScene) {
        if active && (builtSize != scene.size || self.scene !== scene) { build(in: scene) }
        guard active != isActive else { return }
        isActive = active
        background.isHidden = !active
        walls.isHidden = !active
        if !active { resetWalls() }
    }

    private func build(in scene: SKScene) {
        let size = scene.size
        guard size.width > 1, size.height > 1 else { return }
        self.scene = scene
        builtSize = size
        background.removeAllChildren()
        ridges.removeAll()
        hazes.removeAll()
        resetWalls()
        for node in [background, walls] where node.parent == nil {
            node.isHidden = !isActive
            scene.addChild(node)
        }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)

        // A little larger than the screen, because the camera shakes.
        let sky = SKSpriteNode(texture: Self.texture(size: size) { PaintedArt.drawSky($0, size: size) },
                               size: CGSize(width: size.width * 1.06, height: size.height * 1.06))
        sky.position = center
        sky.zPosition = -0.99
        sky.shader = skyMaterial.shader
        background.addChild(sky)
        let stars = SKSpriteNode(texture: Self.texture(size: size) { PaintedArt.drawStars($0, size: size) }, size: size)
        stars.position = center
        stars.zPosition = -0.98
        background.addChild(stars)

        let hazeTexture = Self.hazeTexture()
        for (i, spec) in PaintedRidge.specs.enumerated() {
            for top in [true, false] {
                let picture = CGSize(width: size.width, height: PaintedRidge.pictureHeight(spec, top: top, size: size))
                let texture = Self.texture(size: picture) {
                    PaintedRidge.draw($0, spec: spec, index: i, top: top, size: size)
                }
                let row = SKNode()
                for copy in 0..<2 {
                    let sprite = SKSpriteNode(texture: texture, size: picture)
                    sprite.anchorPoint = .zero
                    sprite.yScale = top ? -1 : 1
                    sprite.position = CGPoint(x: CGFloat(copy) * size.width,
                                              y: top ? size.height + PaintedRidge.margin : -PaintedRidge.margin)
                    sprite.shader = (top ? topMaterials[i] : farMaterials[i]).shader
                    row.addChild(sprite)
                }
                row.zPosition = -0.5 + CGFloat(i) * 0.1
                background.addChild(row)
                ridges.append(Ridge(node: row, speedFactor: spec.speedFactor, verticalFactor: spec.verticalFactor,
                                    away: (top ? 1 : -1) * (picture.height + 30)))
            }
            // Haze in front of this ridge, thick at the bottom.
            let haze = SKSpriteNode(texture: hazeTexture, size: CGSize(width: size.width * 1.06, height: size.height * 0.58))
            haze.anchorPoint = CGPoint(x: 0.5, y: 0)
            haze.position = CGPoint(x: size.width / 2, y: -size.height * 0.03)
            haze.zPosition = -0.45 + CGFloat(i) * 0.1
            haze.colorBlendFactor = 1
            haze.alpha = 0.3
            background.addChild(haze)
            hazes.append(haze)
        }
    }

    // MARK: - Every frame

    /// `away`: 0 = the ridges are at their place, 1 = they are out of the screen (space debris).
    func updateBackground(scrolled: CGFloat, shipY: CGFloat, away: CGFloat) {
        guard isActive, builtSize.width > 1 else { return }
        let shipOffset = shipY - builtSize.height / 2
        for i in ridges.indices {
            ridges[i].offset = (ridges[i].offset + scrolled * ridges[i].speedFactor)
                .truncatingRemainder(dividingBy: builtSize.width)
            ridges[i].node.position = CGPoint(x: -ridges[i].offset, y: -shipOffset * ridges[i].verticalFactor + away * ridges[i].away)
        }
    }

    /// `flash`: 0...1, the light edge after a near miss. `tint` is asked for the sky, the ridges and the edges, so the
    /// painted world also follows Antares and the Ring Nebula.
    func updateColors(hue: CGFloat, flash: CGFloat, tint: (BackgroundTintTarget) -> [BackgroundTint]) {
        guard isActive else { return }
        let palette = PaintedPalette(hue: hue)
        var rock = palette.rock
        for t in tint(.edge) { rock.light = Self.mix(rock.light, t) }
        rock.light = PaintedPalette.mix(rock.light, SIMD3(1, 1, 1), Float(min(1, max(0, flash))) * 0.7)
        wallMaterial.set(rock)
        let skyTints = tint(.sky)
        var sky = palette.sky
        var haze = palette.haze
        for t in skyTints {
            sky.shadow = Self.mix(sky.shadow, t, 0.6)
            sky.middle = Self.mix(sky.middle, t)
            sky.light = Self.mix(sky.light, t)
            haze = Self.mix(haze, t)
        }
        skyMaterial.set(sky)
        let ridgeTints = tint(.ridge(brightness: 0.32))
        for (materials, ramps) in [(farMaterials, palette.farRidge), (topMaterials, palette.topRidge)] {
            for (material, base) in zip(materials, ramps) {
                var ramp = base
                for t in ridgeTints {
                    ramp.shadow = Self.mix(ramp.shadow, t, 0.6)
                    ramp.middle = Self.mix(ramp.middle, t, 0.8)
                    ramp.light = Self.mix(ramp.light, t, 0.6)
                }
                material.set(ramp)
            }
        }
        let hazeColor = UIColor(red: CGFloat(haze.x), green: CGFloat(haze.y), blue: CGFloat(haze.z), alpha: 1)
        for node in hazes { node.color = hazeColor }
    }

    // MARK: - Walls

    /// Follows the terrain points of the scene and makes the pictures that are needed next. Returns true when the
    /// painted walls cover the whole screen, so the plain walls can be hidden.
    func updateWalls(_ segments: [GameScene.Segment], sharp: Bool, spacing: CGFloat) -> Bool {
        guard isActive, let first = segments.first else { return false }
        let height = builtSize.height, width = builtSize.width

        // Where the points go on. When the last known point is gone, this is a new course.
        var next = 0
        if let lastID, let known = segments.lastIndex(where: { $0.paintID == lastID }) {
            next = known + 1
        } else {
            resetWalls()
        }
        while next < segments.count {
            let s = segments[next]
            // The first point has no look of its own; the others wait until their look is complete.
            if sharp && next > 0 && !(s.floorLook?.notchDone == true && s.ceilLook?.notchDone == true) { break }
            floorPoints.append(PaintPoint(dx: s.floorLook?.dx ?? 0, height: s.floorLook?.height ?? s.floorH,
                                          notch: s.floorLook?.notch, seed: s.paintID))
            ceilingPoints.append(PaintPoint(dx: s.ceilLook?.dx ?? 0, height: s.ceilLook?.height ?? s.ceilH,
                                            notch: s.ceilLook?.notch, seed: s.paintID ^ 0xCE11))
            lastID = s.paintID
            next += 1
        }
        guard let lastID, let last = segments.last(where: { $0.paintID == lastID }) else { return false }
        /// The screen x of point 0. The first segment can be gone already, so count back from the last point.
        let origin = last.x - CGFloat(floorPoints.count - 1) * spacing
        let pieceWidth = CGFloat(Self.pointsPerPiece) * spacing

        // Start the pictures whose points (and the ones around them) are all there.
        var jobs: [(index: Int, onScreen: Bool)] = []
        while nextPiece * Self.pointsPerPiece + Self.pointsPerPiece + Self.pointsAround < floorPoints.count {
            let x = origin + CGFloat(nextPiece) * pieceWidth
            if x + pieceWidth > first.x - pieceWidth { jobs.append((nextPiece, x < width)) }
            nextPiece += 1
        }
        start(jobs, spacing: spacing, screenHeight: height)

        // Move the pictures with the terrain; remove the ones that are off the screen.
        var covered = true
        for index in Array(pieces.keys) {
            guard let piece = pieces[index] else { continue }
            let x = origin + CGFloat(index) * pieceWidth
            if x + pieceWidth < -40 {
                piece.floor?.removeFromParent()
                piece.ceiling?.removeFromParent()
                pieces[index] = nil
                continue
            }
            piece.floor?.position.x = x - 1
            piece.ceiling?.position.x = x - 1
            if x < width && !piece.isReady { covered = false }
        }
        return covered && origin + CGFloat(nextPiece) * pieceWidth >= width
    }

    /// What one job needs; made on the main thread, used on the queue.
    private struct WallJob {
        let points: [PaintPoint]
        let firstIndex: Int
        let rect: CGRect
        let ceiling: Bool
    }

    private func wallJob(_ all: [PaintPoint], piece index: Int, ceiling: Bool, spacing: CGFloat) -> WallJob? {
        let from = max(0, index * Self.pointsPerPiece - Self.pointsAround)
        let to = min(all.count, (index + 1) * Self.pointsPerPiece + Self.pointsAround + 1)
        let points = Array(all[from..<to])
        let top = points.map { max($0.height, $0.notch?.y ?? 0) }.max() ?? 0
        guard top > 0 else { return nil }   // this wall is off the screen here
        // One point wider on each side, so there is no thin line between two pictures.
        let rect = CGRect(x: CGFloat(index * Self.pointsPerPiece) * spacing - 1, y: 0,
                          width: CGFloat(Self.pointsPerPiece) * spacing + 2, height: (top + 2).rounded(.up))
        return WallJob(points: points, firstIndex: from, rect: rect, ceiling: ceiling)
    }

    /// Pictures that are on the screen already (the start of a run) are drawn at once, on all cores. The others are
    /// drawn in the background while they are still to the right of the screen.
    private func start(_ jobs: [(index: Int, onScreen: Bool)], spacing: CGFloat, screenHeight: CGFloat) {
        guard !jobs.isEmpty else { return }
        let work = jobs.map { job in
            (index: job.index, onScreen: job.onScreen,
             parts: [wallJob(floorPoints, piece: job.index, ceiling: false, spacing: spacing),
                     wallJob(ceilingPoints, piece: job.index, ceiling: true, spacing: spacing)].compactMap { $0 })
        }
        for item in work { pieces[item.index] = Piece() }

        let now = work.filter(\.onScreen)
        var results = [[UIImage]](repeating: [], count: now.count)
        results.withUnsafeMutableBufferPointer { buffer in
            let slots = UncheckedSlots(base: buffer.baseAddress)
            DispatchQueue.concurrentPerform(iterations: now.count) { i in
                slots.base?[i] = now[i].parts.map { Self.draw($0, spacing: spacing) }
            }
        }
        for (item, images) in zip(now, results) {
            finish(item.index, item.parts, images, spacing: spacing, screenHeight: screenHeight)
        }

        let course = self.course
        for item in work where !item.onScreen {
            queue.async { [weak self] in
                let images = item.parts.map { Self.draw($0, spacing: spacing) }
                DispatchQueue.main.async {
                    guard let self, self.course == course else { return }
                    self.finish(item.index, item.parts, images, spacing: spacing, screenHeight: screenHeight)
                }
            }
        }
    }

    private struct UncheckedSlots: @unchecked Sendable { let base: UnsafeMutablePointer<[UIImage]>? }

    private static func draw(_ job: WallJob, spacing: CGFloat) -> UIImage {
        image(size: job.rect.size) { c in
            c.translateBy(x: -job.rect.minX, y: 0)
            PaintedArt.drawWall(c, points: job.points, firstIndex: job.firstIndex, spacing: spacing, rect: job.rect,
                                ceiling: job.ceiling)
        }
    }

    private func finish(_ index: Int, _ parts: [WallJob], _ images: [UIImage], spacing: CGFloat, screenHeight: CGFloat) {
        guard var piece = pieces[index] else { return }   // already off the screen
        for (part, image) in zip(parts, images) {
            let sprite = SKSpriteNode(texture: SKTexture(image: image), size: part.rect.size)
            sprite.anchorPoint = .zero
            sprite.yScale = part.ceiling ? -1 : 1
            // The x is set again in every frame; until then it is to the right of the screen.
            sprite.position = CGPoint(x: builtSize.width * 2, y: part.ceiling ? screenHeight : 0)
            sprite.zPosition = 1.01   // just in front of the plain walls (1)
            sprite.shader = wallMaterial.shader
            walls.addChild(sprite)
            if part.ceiling { piece.ceiling = sprite } else { piece.floor = sprite }
        }
        piece.isReady = true
        pieces[index] = piece
    }

    private func resetWalls() {
        walls.removeAllChildren()
        pieces.removeAll()
        floorPoints.removeAll()
        ceilingPoints.removeAll()
        lastID = nil
        nextPiece = 0
        course += 1
    }

    // MARK: - Rocks

    /// Puts a painted picture on a rock. The plain rock stays under it, with an edge in the same dark color.
    func paintRock(_ node: SKShapeNode, outline: [CGPoint], radius: CGFloat) {
        guard isActive, radius > 1 else { return }
        // Half of the edge line of the plain rock is outside its outline: the painted rock is that much larger.
        let grow = (radius + 2.5) / radius
        let points = outline.map { CGPoint(x: $0.x * grow, y: $0.y * grow) }
        let half = (points.map { max(abs($0.x), abs($0.y)) }.max() ?? radius) + 2
        let seed = UInt64.random(in: 0...UInt64.max)   // only for the picture
        let material = wallMaterial
        queue.async { [weak node] in
            let picture = Self.image(size: CGSize(width: half * 2, height: half * 2)) { c in
                c.translateBy(x: half, y: half)
                PaintedArt.drawRock(c, outline: points, radius: radius, seed: seed)
            }
            DispatchQueue.main.async {
                guard let node else { return }
                let sprite = SKSpriteNode(texture: SKTexture(image: picture), size: CGSize(width: half * 2, height: half * 2))
                sprite.zPosition = 0.1   // over the rock, under the shield line (0.2)
                sprite.shader = material.shader
                node.addChild(sprite)
            }
        }
    }

    // MARK: - Pictures

    /// A picture with y up, like the scene.
    private static func image(size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = drawingScale
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.translateBy(x: 0, y: size.height)
            context.cgContext.scaleBy(x: 1, y: -1)
            draw(context.cgContext)
        }
    }

    private static func texture(size: CGSize, _ draw: (CGContext) -> Void) -> SKTexture {
        SKTexture(image: image(size: size, draw))
    }

    /// White, solid at the bottom and clear at the top.
    private static func hazeTexture() -> SKTexture {
        texture(size: CGSize(width: 4, height: 128)) { c in
            for y in 0..<128 {
                let t = 1 - CGFloat(y) / 127
                c.setFillColor(red: 1, green: 1, blue: 1, alpha: t * t * (3 - 2 * t))
                c.fill(CGRect(x: 0, y: CGFloat(y), width: 4, height: 1))
            }
        }
    }

    private static func mix(_ color: SIMD3<Float>, _ tint: BackgroundTint, _ share: Float = 1) -> SIMD3<Float> {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        tint.color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return PaintedPalette.mix(color, SIMD3(Float(r), Float(g), Float(b)), Float(tint.strength) * share)
    }

    // MARK: - Shader

    /// Gives a grey picture three colors: shadow for 0, middle for 0.5, light for 1.
    private final class Material {
        private let shadow = SKUniform(name: "u_shadow", vectorFloat3: SIMD3<Float>(0, 0, 0))
        private let middle = SKUniform(name: "u_middle", vectorFloat3: SIMD3<Float>(0.5, 0.5, 0.5))
        private let light = SKUniform(name: "u_light", vectorFloat3: SIMD3<Float>(1, 1, 1))
        let shader: SKShader

        init() {
            shader = SKShader(source: """
            void main() {
                vec4 t = texture2D(u_texture, v_tex_coord);
                float g = t.a > 0.003 ? clamp(t.r / t.a, 0.0, 1.0) : 0.0;
                vec3 c = g < 0.5 ? mix(u_shadow, u_middle, g * 2.0) : mix(u_middle, u_light, g * 2.0 - 1.0);
                float a = t.a * v_color_mix.a;
                gl_FragColor = vec4(c * a, a);
            }
            """, uniforms: [shadow, middle, light])
        }

        func set(_ ramp: PaintRamp) {
            shadow.vectorFloat3Value = ramp.shadow
            middle.vectorFloat3Value = ramp.middle
            light.vectorFloat3Value = ramp.light
        }
    }
}
