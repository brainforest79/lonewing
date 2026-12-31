import SpriteKit
import UIKit

/// The black hole at the end of a level (background element `.blackHole`). One shader calculates how the hole bends the
/// light of the stars and of the gas around it (see `BlackHoleArt`). Rocks and dust fly past, then they turn round and go
/// into the hole. After the dark, one cold star shows and many more come out of it. `BlackHolePassage` has all the times
/// and the path of the camera. Only a picture. No random numbers of the course.
///
/// Everything is measured in units (1/390 of the scene height). The root node is in the middle of the screen, y up.
final class BlackHoleItem: BackgroundItem {
    let element = BackgroundElement.blackHole

    private static let sceneHeight: CGFloat = 390
    private let backZ: CGFloat = -0.2              // in front of the ridges, behind the walls
    private let margin: CGFloat = 60               // the picture is wider and higher than the screen (the camera shakes)
    private let edgeStrength: CGFloat = 0.9        // the dark edge of the white ship in front of the bright gas
    private let crashDim: CGFloat = 0.6            // how much darker the scene gets behind the result screen
    private let rockCount = 30, dustCount = 170, starCount = 330
    /// The rocks in the picture blackHoleRocks.png (pixels from its upper left corner): x, y, width, height.
    private static let rockCells: [CGRect] = [
        CGRect(x: 2, y: 2, width: 132, height: 200), CGRect(x: 138, y: 2, width: 84, height: 112), CGRect(x: 226, y: 2, width: 132, height: 94),
        CGRect(x: 362, y: 2, width: 152, height: 110), CGRect(x: 518, y: 2, width: 212, height: 204), CGRect(x: 734, y: 2, width: 128, height: 268),
        CGRect(x: 2, y: 274, width: 208, height: 98), CGRect(x: 214, y: 274, width: 240, height: 240), CGRect(x: 458, y: 274, width: 160, height: 124),
        CGRect(x: 622, y: 274, width: 108, height: 112), CGRect(x: 734, y: 274, width: 184, height: 252), CGRect(x: 2, y: 530, width: 136, height: 96),
        CGRect(x: 142, y: 530, width: 116, height: 84), CGRect(x: 262, y: 530, width: 98, height: 138), CGRect(x: 364, y: 530, width: 148, height: 132),
        CGRect(x: 516, y: 530, width: 144, height: 156), CGRect(x: 664, y: 530, width: 108, height: 108), CGRect(x: 776, y: 530, width: 94, height: 88),
        CGRect(x: 874, y: 530, width: 88, height: 84), CGRect(x: 2, y: 690, width: 108, height: 112), CGRect(x: 114, y: 690, width: 90, height: 108)
    ]
    private static let rockPicture = CGSize(width: 1024, height: 804)

    /// A rock or a speck of dust. Its place is in units from the upper left corner of the screen.
    private struct Bit {
        let node: SKSpriteNode
        let isRock: Bool
        var depth: CGFloat          // small = far away
        var place: CGPoint
        var age: CGFloat = 1
        let turn, spin: CGFloat
    }
    private struct Star {
        let node: SKSpriteNode
        let angle, far, light, delay: CGFloat
    }

    private var root: SKNode?
    private var glowTexture: SKTexture?
    private var isPrepared = false
    private var warmFrames = 0, isWarm = false     // see `warmUp`
    private var width: CGFloat = 844               // of the scene, in units
    private var hole: SKSpriteNode?, dark: SKSpriteNode?, scoreShade: SKSpriteNode?, crashShade: SKSpriteNode?
    private var bits: [Bit] = []
    private var stars: [Star] = []
    private var coldStar: [(node: SKSpriteNode, light: CGFloat)] = []
    private var skyGlow: SKSpriteNode?
    private var random = FixedNumbers(seed: 5)
    private let viewValue = SKUniform(name: "u_view", vectorFloat4: SIMD4<Float>(844, 390, 0, 0))
    private let eyeValue = SKUniform(name: "u_eye", vectorFloat4: SIMD4<Float>(62, 0, 1, 0))
    private let rollValue = SKUniform(name: "u_roll", vectorFloat3: SIMD3<Float>(1, 0, 1))
    private let clockValue = SKUniform(name: "u_clock", vectorFloat4: SIMD4<Float>(0, 1, 1, 0.00125))
    private let gasTurnValue = SKUniform(name: "u_gasTurn", vectorFloat2: SIMD2<Float>(0, 0))
    private var extraTime: CGFloat = 0             // after a crash the run time stands still, but the gas goes on
    private var lastTime: CGFloat = -100
    private(set) var shipCover: CGFloat = 0

    // MARK: - Building

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        let root = SKNode()
        root.zPosition = backZ
        root.isHidden = true
        layers.scene.addChild(root)
        self.root = root
        glowTexture = layers.glowTexture
        warmUp(world)
    }

    func applyToggle(_ world: BackgroundWorld) { warmUp(world) }

    /// On the landing screen: draws the scene for a few frames, too faint to see. The device prepares the shader at the
    /// first drawing, and that must not happen in a run.
    private func warmUp(_ world: BackgroundWorld) {
        guard element.isShown, world.isReady, !isWarm, warmFrames == 0 else { return }
        prepare(world)
        warmFrames = isPrepared ? 8 : 0
    }

    func remove() {
        root?.removeFromParent()
        root = nil
        (hole, dark, scoreShade, crashShade, skyGlow) = (nil, nil, nil, nil, nil)
        bits.removeAll()
        stars.removeAll()
        coldStar.removeAll()
        isPrepared = false
        isWarm = false
        hide()
    }

    func reset(_ world: BackgroundWorld) {
        hide()
        warmUp(world)
    }

    func start(_ world: BackgroundWorld) {
        hide()
        guard world.blackHoleTime != nil else { return }
        prepare(world)
        placeBits()
    }

    private func hide() {
        root?.isHidden = true
        warmFrames = 0
        shipCover = 0
        extraTime = 0
        lastTime = -100
    }

    private func add(_ node: SKSpriteNode, z: CGFloat) {
        node.zPosition = z
        root?.addChild(node)
    }

    private func glow(_ size: CGSize, _ color: UIColor, z: CGFloat, isLight: Bool = true) -> SKSpriteNode {
        let node = SKSpriteNode(texture: glowTexture, size: size)
        node.color = color
        node.colorBlendFactor = 1
        if isLight { node.blendMode = .add }
        node.alpha = 0
        add(node, z: z)
        return node
    }

    /// A JPG file of the app as a texture.
    private func photo(_ name: String) -> SKTexture {
        SKTexture(image: UIImage(named: name + ".jpg") ?? UIImage())
    }

    /// Makes all nodes one time, when a run needs them.
    private func prepare(_ world: BackgroundWorld) {
        guard !isPrepared, root != nil, world.size.height > 1 else { return }
        isPrepared = true
        width = world.size.width / world.size.height * Self.sceneHeight
        let disc = photo("blackHoleDisc"), gas = photo("blackHoleGas")
        let colors = SKTexture(imageNamed: "blackHoleColors"), rocks = SKTexture(imageNamed: "blackHoleRocks")
        SKTexture.preload([disc, gas, colors, rocks]) {}
        let size = CGSize(width: width + margin, height: Self.sceneHeight + margin)

        let hole = SKSpriteNode(texture: disc, size: size)
        hole.shader = SKShader(source: BlackHoleArt.shader, uniforms: [
            SKUniform(name: "u_gas", texture: gas), SKUniform(name: "u_colors", texture: colors),
            viewValue, eyeValue, rollValue, clockValue, gasTurnValue
        ])
        add(hole, z: 0)
        self.hole = hole

        random = FixedNumbers(seed: 5)
        for i in 0..<dustCount + rockCount {
            let isRock = i >= dustCount
            let node: SKSpriteNode
            if isRock {
                let cell = Self.rockCells[(i * 8) % Self.rockCells.count], full = Self.rockPicture
                let rect = CGRect(x: cell.minX / full.width, y: 1 - cell.maxY / full.height,
                                  width: cell.width / full.width, height: cell.height / full.height)
                node = SKSpriteNode(texture: SKTexture(rect: rect, in: rocks),
                                    size: CGSize(width: cell.width / 2, height: cell.height / 2))
            } else {
                node = SKSpriteNode(color: UIColor(red: 0.94, green: 0.82, blue: 0.66, alpha: 1), size: CGSize(width: 1, height: 1))
            }
            node.isHidden = true
            add(node, z: (isRock ? 0.02 : 0.01) + CGFloat(i) * 0.00001)
            bits.append(Bit(node: node, isRock: isRock, depth: 1, place: .zero, turn: random.next(0, 2 * .pi),
                            spin: random.next(-0.7, 0.7)))
        }
        placeBits()

        // The score is white: a soft dark spot behind it. After a crash the whole scene gets darker.
        let shadow = UIColor(red: 0.06, green: 0.04, blue: 0.03, alpha: 1)
        let shade = glow(CGSize(width: 420, height: 190), shadow, z: 0.04, isLight: false)
        shade.position = CGPoint(x: width / 2 - 130, y: Self.sceneHeight / 2 - 45)
        scoreShade = shade
        let crash = SKSpriteNode(color: shadow, size: size)
        crash.alpha = 0
        add(crash, z: 0.05)
        crashShade = crash

        makeOtherSide(size)
    }

    /// The dark, the cold star and the stars that come out of it.
    private func makeOtherSide(_ size: CGSize) {
        let dark = SKSpriteNode(color: .black, size: size)
        dark.isHidden = true
        add(dark, z: 0.06)
        self.dark = dark
        skyGlow = glow(CGSize(width: 1150, height: 1000), UIColor(red: 0.13, green: 0.28, blue: 0.47, alpha: 1), z: 0.061)
        for _ in 0..<starCount {
            let r = random.next(), light = r * r * r * r, side = 2.4 + 4.6 * light
            let node = glow(CGSize(width: side, height: side), UIColor(red: 0.86, green: 0.94, blue: 1, alpha: 1), z: 0.062)
            stars.append(Star(node: node, angle: random.next(0, 2 * .pi), far: 430 * random.next(0, 1.3).squareRoot() + 8,
                              light: light, delay: random.next(0, 1.1)))
        }
        let ice = UIColor(red: 0.77, green: 0.89, blue: 1, alpha: 1)
        let parts: [(size: CGSize, color: UIColor, light: CGFloat)] = [
            (CGSize(width: 210, height: 3.2), ice, 0.8), (CGSize(width: 8, height: 8), .white, 1),
            (CGSize(width: 26, height: 26), ice, 0.45), (CGSize(width: 74, height: 74), ice, 0.17),
            (CGSize(width: 210, height: 210), ice, 0.09)
        ]
        coldStar = parts.enumerated().map { (glow($1.size, $1.color, z: 0.066 - CGFloat($0) * 0.0005), $1.light) }
    }

    /// The rocks and the dust at the start of a run.
    private func placeBits() {
        random = FixedNumbers(seed: 9)
        for i in bits.indices {
            bits[i].age = 1
            if bits[i].isRock {
                bits[i].depth = random.next(0.22, 0.62)
                let y = random.next() < 0.5 ? random.next(15, 120) : random.next(265, 378)
                bits[i].place = CGPoint(x: random.next(3300, 5900), y: y)
            } else {
                bits[i].depth = pow(random.next(0.25, 1), 1.4)
                bits[i].place = CGPoint(x: random.next(-120, 1380), y: random.next(15, 375))
            }
        }
    }

    // MARK: - Every frame

    func update(_ world: BackgroundWorld) {
        if warmFrames > 0, world.isReady, let root {
            warmFrames -= 1
            if warmFrames == 0 { isWarm = true }
            root.isHidden = false
            root.alpha = 0.003
            root.setScale(world.size.height / Self.sceneHeight)
            root.position = CGPoint(x: world.size.width / 2, y: world.size.height / 2)
            return
        }
        guard let time = world.blackHoleTime, time > 0, let root else {
            if root?.isHidden == false { hide() }
            return
        }
        prepare(world)
        guard isPrepared else { return }
        if time == lastTime { extraTime += world.dt }
        lastTime = time

        let smooth = DebrisPassage.smooth, unit = world.size.height / Self.sceneHeight
        root.isHidden = false
        root.alpha = smooth(time, 0, 3.6)
        root.setScale(unit)
        root.position = CGPoint(x: world.size.width / 2, y: world.size.height / 2)

        let isOver = time >= BlackHolePassage.arrives
        dark?.isHidden = !isOver
        hole?.isHidden = isOver
        updateOtherSide(time)
        if isOver {
            for bit in bits { bit.node.isHidden = true }
            scoreShade?.alpha = 0
            shipCover = 0
            return
        }
        let place = BlackHolePassage.hole(at: time)
        let middle = CGPoint(x: place.x * width, y: place.y), far = BlackHolePassage.distance(at: time)
        updateHole(time, clock: time + extraTime, middle, far, pixel: 1 / (1000 * unit))
        updateBits(time, middle, far, speed: world.dt > 0 ? world.scrolled / unit / world.dt : 0, dt: world.dt)

        shipCover = edgeStrength * smooth(time, 6, 12) * (1 - smooth(time, 43, 46))
        scoreShade?.alpha = 0.6 * (1 - smooth(time, BlackHolePassage.hudFades.lowerBound, BlackHolePassage.hudFades.upperBound))
        crashShade?.alpha = crashDim * smooth(extraTime, 0, 0.8)
    }

    private func updateHole(_ time: CGFloat, clock: CGFloat, _ middle: CGPoint, _ far: CGFloat, pixel: CGFloat) {
        let smooth = DebrisPassage.smooth
        let height = BlackHolePassage.height(at: time), tilt = 4 * .pi / 180 * (1 - smooth(time, 38, 46))
        viewValue.vectorFloat4Value = SIMD4(Float(width + margin), Float(Self.sceneHeight + margin), Float(middle.x - width / 2),
                                            Float(Self.sceneHeight / 2 - middle.y))
        eyeValue.vectorFloat4Value = SIMD4(Float(far), Float(sin(height)), Float(cos(height)), Float(0.85 * time / 60 - 0.1))
        rollValue.vectorFloat3Value = SIMD3(Float(cos(tilt)), Float(sin(tilt)), Float(1 - smooth(time, 46.4, 48.5)))
        clockValue.vectorFloat4Value = SIMD4(Float(clock), Float(1 - 0.42 * smooth(time, 32, 42)), 1, Float(pixel))
        gasTurnValue.vectorFloat2Value = SIMD2(Float(0.01 * clock - 2.22), Float(0.01 * clock - 1.86))
    }

    /// First the rocks and the dust fly past with the course. Then the hole pulls them: they go round it and into it.
    private func updateBits(_ time: CGFloat, _ middle: CGPoint, _ far: CGFloat, speed: CGFloat, dt: CGFloat) {
        let smooth = DebrisPassage.smooth
        let pulled = smooth(time, BlackHolePassage.pull, BlackHolePassage.pull + 7)
        let radius = 1040 / max(far, 1.2) * (1 - 0.22 * (1 - smooth(far, 1.6, 5)))      // of the hole on the screen
        let stronger = 34 + 30 * smooth(time, 20, 40)
        // Near the hole they go past the camera.
        let zoom = 1 + 2.6 * pow(smooth(time, 40.5, 45.5), 1.5), rockZoom = pow(zoom, 0.7)
        let dustLight = 0.85 * (1 - smooth(time, 42.5, 45.5))
        for i in bits.indices {
            var bit = bits[i]
            let dx = middle.x - bit.place.x, dy = middle.y - bit.place.y, away = max(hypot(dx, dy), 0.001)
            var move = CGVector(dx: -speed * bit.depth * (1 - pulled), dy: 0)
            if pulled > 0 {
                let pace = pulled * (stronger + 9500 / max(away, 40)) * (0.45 + 0.9 * bit.depth)
                let ux = dx / away, uy = dy / away
                let round = (away < radius * 2 ? 0.35 : 0.75) * (bit.place.y < middle.y + 40 ? 1 : -1)
                move.dx += pace * (ux + uy * round)
                move.dy += pace * (uy * 0.9 - ux * round * 0.55)
            }
            let size = 1 - pulled + pulled * min(max(away / 300, 0.05), 1.15)
            let near = min(max((away - radius * 0.98) / (radius * 0.7 + 12), 0), 1)
            let light = pulled > 0 ? near * min(1, bit.age / 0.8) : 1
            show(bit, middle, move, size: size * (bit.isRock ? rockZoom : 1), light: bit.isRock ? light : light * dustLight, zoom, time)

            bit.place.x += move.dx * dt
            bit.place.y += move.dy * dt
            bit.age += dt
            if pulled <= 0 {
                if bit.place.x < -120 { bit.place.x += bit.isRock ? 2100 : 1500 }
            } else if away < radius || bit.place.x < -160, time < 43 {
                // A new one comes in at the left side, at the top or at the bottom.
                bit.place = random.next() < 0.55
                    ? CGPoint(x: random.next(-110, -50), y: random.next(20, 380))
                    : CGPoint(x: random.next(0, width), y: random.next() < 0.35 ? -50 : 440)
                bit.age = 0
            }
            bits[i] = bit
        }
    }

    private func show(_ bit: Bit, _ middle: CGPoint, _ move: CGVector, size: CGFloat, light: CGFloat, _ zoom: CGFloat, _ time: CGFloat) {
        let x = middle.x + (bit.place.x - middle.x) * zoom, y = middle.y + (bit.place.y - middle.y) * zoom
        let node = bit.node
        node.isHidden = light <= 0.02 || x < -90 || x > width + 90 || y < -90 || y > Self.sceneHeight + 90
        guard !node.isHidden else { return }
        node.position = CGPoint(x: x - width / 2, y: Self.sceneHeight / 2 - y)
        if bit.isRock {
            node.setScale(size * bit.depth * 1.05)
            node.zRotation = bit.turn + bit.spin * (time + extraTime)
            node.alpha = light
        } else {
            let pace = hypot(move.dx, move.dy) + 1
            node.xScale = 2 * (min(9 * bit.depth + 2, pace / 45) * max(size, 0.25) + 0.6)
            node.yScale = bit.depth * size < 0.55 ? 0.6 : 1
            node.zRotation = atan2(-move.dy, move.dx)
            node.alpha = light * (0.16 + 0.5 * bit.depth)
        }
    }

    /// After the dark: one cold star, then many.
    private func updateOtherSide(_ time: CGFloat) {
        let smooth = DebrisPassage.smooth, since = time - BlackHolePassage.star
        let first = smooth(since, 0, 1.2), wide = smooth(since, 1.6, 6)
        let y = Self.sceneHeight / 2 - 190
        skyGlow?.position.y = y
        skyGlow?.alpha = 0.34 * wide
        for (i, part) in coldStar.enumerated() {
            part.node.position.y = y
            part.node.alpha = part.light * first * (1 - 0.55 * wide)
            if i == 0 { part.node.xScale = 0.55 + 0.45 * first }
        }
        for star in stars {
            let age = max(0, since - 1.1 - star.delay)
            star.node.isHidden = age <= 0
            guard age > 0 else { continue }
            let r = star.far * (1 - exp(-age / 2.6)) * min(1 + 0.012 * age, 1.6)
            star.node.position = CGPoint(x: r * cos(star.angle) * 1.15, y: y - r * sin(star.angle) * 0.72)
            star.node.alpha = (0.3 + 0.7 * star.light) * min(1, age / 1.2)
        }
    }
}

/// Always the same row of numbers (not the random numbers of the course).
private struct FixedNumbers {
    private var state: Int
    init(seed: Int) { state = seed }
    mutating func next() -> CGFloat {
        state = state * 16807 % 2147483647
        return CGFloat(state) / 2147483647
    }
    mutating func next(_ low: CGFloat, _ high: CGFloat) -> CGFloat { low + (high - low) * next() }
}
