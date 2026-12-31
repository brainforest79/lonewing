import SpriteKit
import UIKit

/// The living planet (background element `.livingPlanet`): the ship flies through a forest of green growths, and then
/// past a green planet with a ring. The planet knows that the ship is there: the lights in its surface follow the ship and
/// pulse with a slow heartbeat, green threads take energy from the ship, and at the end the planet turns to look.
/// `PlanetPassage` has all the times. The dark growths of the forest are real obstacles (`strikes`), all the rest is only a
/// picture. No random numbers of the course.
///
/// Everything is measured in units (1/390 of the scene height). Both root nodes are in the middle of the horizon, y up.
final class LivingPlanetItem: BackgroundItem {
    let element = BackgroundElement.livingPlanet

    private static let sceneHeight: CGFloat = 390
    private let horizon: CGFloat = 91              // units over the bottom of the screen
    private let followShip: CGFloat = 0.04         // how much the background moves against the height of the ship
    private let backZ: CGFloat = -0.2              // in front of the ridges, behind the mothership (-0.05) and the walls
    private let frontZ: CGFloat = 1.5              // in front of the walls, behind the texts (2.5) and the ship (5)
    private let radius: CGFloat = 110              // of the planet
    private let planetSpeed: CGFloat = 15.6        // units per second to the left
    private let ringTilt: CGFloat = 0.412          // radians, down to the right
    private let ringTurn: CGFloat = 0.075          // radians per second: once in 84 seconds
    private let nearSpeed: CGFloat = 104, farSpeed: CGFloat = 38   // of the two rows of growths
    private let stripScale: CGFloat = 0.575        // units per pixel of the ground picture
    private let stripLength: CGFloat = 658.375     // units until the ground repeats
    private let threadCount = 26, threadParts = 28
    private let edgeStrength: CGFloat = 0.9        // the dark edge of the white ship in front of the planet
    private let crashDim: CGFloat = 0.6            // how much darker the scene gets behind the result screen

    private let glowColor = UIColor(red: 0.588, green: 1, blue: 0.588, alpha: 1)
    private let threadColor = UIColor(red: 0.74, green: 1, blue: 0.70, alpha: 1)
    private let goldColor = UIColor(red: 1, green: 0.843, blue: 0.431, alpha: 1)
    /// Where the sun is: to the right, up, to the viewer.
    private let sun = Direction(0.66, 0.60, 0.42).normal

    /// The growths in the picture livingPlanetGrowths.png (pixels from its upper left corner).
    private enum Growth {
        case a, b, c, d, e, farB, farD, darkB, darkD

        var cell: (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) {
            switch self {
            case .a: return (2, 2, 300, 580)
            case .b: return (308, 2, 202, 565)
            case .c: return (516, 2, 550, 580)
            case .d: return (320, 588, 282, 460)
            case .e: return (2, 588, 312, 580)
            case .farB: return (608, 588, 141, 396)
            case .farD: return (755, 588, 226, 368)
            case .darkB: return (1072, 2, 179, 500)
            case .darkD: return (987, 588, 307, 500)
            }
        }
        static let pictureSize = CGSize(width: 1300, height: 1172)
    }
    /// The two rows of growths behind the course: the picture, the left side at the start, the height, mirrored.
    private let farRow: [(Growth, x: CGFloat, height: CGFloat, mirrored: Bool)] = [
        (.farB, -40, 175, false), (.farD, 120, 143, true), (.farB, 235, 141, true), (.farD, 330, 161, false),
        (.farB, 430, 141, true), (.farD, 590, 184, false), (.farB, 690, 119, false), (.farB, 800, 186, false),
        (.farD, 905, 138, true), (.farB, 1030, 127, false)
    ]
    private let nearRow: [(Growth, x: CGFloat, height: CGFloat, mirrored: Bool)] = [
        (.a, -30, 325, false), (.b, 210, 305, false), (.c, 400, 325, false), (.e, 850, 333, false), (.b, 1120, 268, true),
        (.c, 1300, 348, true), (.a, 1760, 319, true), (.d, 1990, 235, false), (.b, 2260, 282, false), (.d, 2560, 184, true)
    ]
    /// The left and right side of the two dark growths at nine heights from the tip to the foot (parts of their height).
    private static let shapeB: [(CGFloat, CGFloat)] = [
        (-0.019, 0.057), (-0.087, 0.113), (-0.095, 0.119), (-0.097, 0.125), (-0.087, 0.133), (-0.157, 0.143),
        (-0.153, 0.159), (-0.077, 0.141), (-0.047, 0.149)
    ]
    private static let shapeD: [(CGFloat, CGFloat)] = [
        (-0.193, -0.179), (-0.223, -0.097), (-0.215, -0.057), (-0.185, -0.019), (-0.165, 0.039), (-0.227, 0.101),
        (-0.229, 0.147), (-0.261, 0.183), (-0.273, 0.245)
    ]

    /// A dark growth that the ship can hit.
    private struct Obstacle {
        let node: SKSpriteNode
        let place: CGFloat            // points that the tunnel scrolls until it is at the ship
        let hangs, isMirrored: Bool
        let height, tip: CGFloat      // in units; the y of the tip is measured from the horizon
        let shape: [(CGFloat, CGFloat)]
        var wasHit = false
    }
    private struct Strip {
        let node: SKSpriteNode
        let row, rows, speed, top: CGFloat
        let values, light: SKUniform
    }
    /// A green thread between the planet and the ship.
    private struct Thread {
        let parts: [SKSpriteNode]
        let isFirst: Bool             // the first four stop before the ship, as if they smell it, and then touch it
        let angle, depth, rises, grow, bend1, bend2, width, letsGo: CGFloat
        let end: CGPoint
        let r: [CGFloat]              // four fixed numbers from 0 to 2 pi
    }
    private struct Fly {
        let node: SKSpriteNode
        let x, y, speed, light: CGFloat
        let r: [CGFloat]
    }
    private struct Mote {
        let node: SKSpriteNode
        let x, speed: CGFloat
    }

    private var root: SKNode?, front: SKNode?
    private var glowTexture: SKTexture?
    private var isPrepared = false
    private var warmFrames = 0, isWarm = false     // see `warmUp`
    private var width: CGFloat = 844               // of the scene, in units
    private var scrollAtStart: CGFloat = 0         // points that the tunnel scrolls until the scene starts
    private var space: SKSpriteNode?, forest: SKSpriteNode?, haze: SKSpriteNode?
    private var beams: [SKSpriteNode] = []
    private var halo: SKSpriteNode?, planet: SKSpriteNode?
    private var rings: [SKSpriteNode] = []
    private var growths: [(node: SKSpriteNode, x: CGFloat, speed: CGFloat)] = []
    private var strips: [Strip] = []
    private var obstacles: [Obstacle] = []
    private var threads: [Thread] = []
    private var flies: [Fly] = []
    private var motes: [Mote] = []
    private var shipGlow: SKSpriteNode?, scoreShade: SKSpriteNode?, crashShade: SKSpriteNode?
    private let axis1 = SKUniform(name: "u_axis1", vectorFloat3: SIMD3<Float>(1, 0, 0))
    private let axis2 = SKUniform(name: "u_axis2", vectorFloat3: SIMD3<Float>(0, 1, 0))
    private let axis3 = SKUniform(name: "u_axis3", vectorFloat3: SIMD3<Float>(0, 0, 1))
    private let shipValue = SKUniform(name: "u_ship", vectorFloat3: SIMD3<Float>(0, 0, 1))
    private let sunValue = SKUniform(name: "u_sun", vectorFloat3: SIMD3<Float>(0, 0, 1))
    private let windValue = SKUniform(name: "u_wind", vectorFloat2: SIMD2<Float>(1, 0))
    private let lifeValue = SKUniform(name: "u_life", vectorFloat4: SIMD4<Float>(0, 0, 0, 0))
    private let beatValue = SKUniform(name: "u_beat", vectorFloat4: SIMD4<Float>(0, 9, 1, 1))
    private let tiltValue = SKUniform(name: "u_tilt", vectorFloat3: SIMD3<Float>(1, 0, 0.25))
    private let backBand = SKUniform(name: "u_band", vectorFloat4: SIMD4<Float>(1, 1, 0.25, 0))
    private let frontBand = SKUniform(name: "u_band", vectorFloat4: SIMD4<Float>(1, 1, 0.25, 0))
    private let nearEnds = SKUniform(name: "u_ends", vectorFloat2: SIMD2<Float>(-9999, 9999))
    private var extraTime: CGFloat = 0             // after a crash the run time stands still, but the planet lives on
    private var extraScroll: CGFloat = 0           // and the ground moves on slowly
    private var lastTime: CGFloat = -100
    private(set) var shipCover: CGFloat = 0
    /// How much energy the planet has taken from the ship now: 0...0.8.
    private(set) var drain: CGFloat = 0

    // MARK: - Building

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        let root = SKNode(), front = SKNode()
        root.zPosition = backZ
        front.zPosition = frontZ
        for node in [root, front] {
            node.isHidden = true
            layers.scene.addChild(node)
        }
        self.root = root
        self.front = front
        glowTexture = layers.glowTexture
        warmUp(world)
    }

    func applyToggle(_ world: BackgroundWorld) { warmUp(world) }

    /// On the landing screen: draws everything for a few frames, too faint to see. The device prepares the shaders at
    /// the first drawing. That takes most of a second, and it must not happen in a run.
    private func warmUp(_ world: BackgroundWorld) {
        guard element.isShown, world.isReady, !isWarm, warmFrames == 0 else { return }
        prepare(world)
        warmFrames = isPrepared ? 8 : 0
    }

    func remove() {
        root?.removeFromParent()
        front?.removeFromParent()
        root = nil
        front = nil
        (space, forest, haze, halo, planet) = (nil, nil, nil, nil, nil)
        (shipGlow, scoreShade, crashShade) = (nil, nil, nil)
        beams.removeAll()
        rings.removeAll()
        growths.removeAll()
        strips.removeAll()
        obstacles.removeAll()
        threads.removeAll()
        flies.removeAll()
        motes.removeAll()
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
        guard let time = world.planetTime else { return }
        // The pictures are loaded at the start of the run, long before the planet comes.
        prepare(world)
        // The dark growths get their places on the course of this run.
        let start = world.runTime - time
        scrollAtStart = world.scrollUpTo(start)
        placeObstacles { world.scrollUpTo(start + $0) }
    }

    private func hide() {
        root?.isHidden = true
        front?.isHidden = true
        warmFrames = 0
        shipCover = 0
        drain = 0
        extraTime = 0
        extraScroll = 0
        lastTime = -100
    }

    private func add(_ node: SKSpriteNode, z: CGFloat, to parent: SKNode?) {
        node.zPosition = z
        parent?.addChild(node)
    }

    private func sprite(of growth: Growth, height: CGFloat, in picture: SKTexture) -> SKSpriteNode {
        let cell = growth.cell, full = Growth.pictureSize
        let texture = SKTexture(rect: CGRect(x: cell.x / full.width, y: 1 - (cell.y + cell.h) / full.height,
                                             width: cell.w / full.width, height: cell.h / full.height), in: picture)
        return SKSpriteNode(texture: texture, size: CGSize(width: height * cell.w / cell.h, height: height))
    }

    /// A JPG file of the app as a texture.
    private func photo(_ name: String) -> SKTexture {
        SKTexture(image: UIImage(named: name + ".jpg") ?? UIImage())
    }

    /// Makes all nodes one time, when a run needs them.
    private func prepare(_ world: BackgroundWorld) {
        guard !isPrepared, let root, let front, world.size.height > 1 else { return }
        isPrepared = true
        width = world.size.width / world.size.height * Self.sceneHeight
        let surface = photo("livingPlanetSurface"), lights = photo("livingPlanetLights")
        let spacePicture = photo("livingPlanetSpace"), forestPicture = photo("livingPlanetForest")
        let beamPicture = photo("livingPlanetBeams"), ringPicture = SKTexture(imageNamed: "livingPlanetRing")
        let growthPicture = SKTexture(imageNamed: "livingPlanetGrowths")
        let groundPicture = SKTexture(imageNamed: "livingPlanetGround")
        let threadPicture = SKTexture(imageNamed: "livingPlanetThread")
        SKTexture.preload([surface, lights, spacePicture, forestPicture, beamPicture, ringPicture, growthPicture,
                           groundPicture, threadPicture]) {}

        // The two skies: wide enough for the whole scene (wider screens get a larger picture).
        let skyScale = max(1.09, (width + 5 * (PlanetPassage.length + 4)) / 1180)
        let skySize = CGSize(width: 1194 * skyScale, height: Self.sceneHeight * skyScale)
        let space = SKSpriteNode(texture: spacePicture, size: skySize), forest = SKSpriteNode(texture: forestPicture, size: skySize)
        for sky in [space, forest] { sky.position.y = Self.sceneHeight / 2 - horizon }
        add(space, z: 0, to: root)
        add(forest, z: 0.001, to: root)
        self.space = space
        self.forest = forest
        // Warm beams of light: behind the planet, and softer in front of the far growths.
        for z in [CGFloat(0.002), 0.022] {
            let beam = SKSpriteNode(texture: beamPicture, size: CGSize(width: 2000, height: 420))
            beam.blendMode = .add
            beam.position.y = Self.sceneHeight / 2 - horizon
            add(beam, z: z, to: root)
            beams.append(beam)
        }

        makePlanet(surface: surface, lights: lights, ring: ringPicture, in: root)

        // Mist at the horizon.
        let haze = SKSpriteNode(texture: glowTexture, size: CGSize(width: width * 3, height: 130))
        haze.colorBlendFactor = 1
        haze.alpha = 0.4
        add(haze, z: 0.015, to: root)
        self.haze = haze

        for (row, speed, foot, z) in [(farRow, farSpeed, CGFloat(-2.5), CGFloat(0.02)), (nearRow, nearSpeed, -4.5, 0.03)] {
            for (i, item) in row.enumerated() {
                let node = sprite(of: item.0, height: item.height, in: growthPicture)
                if item.mirrored { node.xScale = -1 }
                node.position.y = foot + item.height / 2
                add(node, z: z + CGFloat(i) * 0.0001, to: root)
                growths.append((node, item.x + node.size.width / 2, speed))
            }
        }

        // The ground: far, middle and near. The near one covers the walls of the course.
        let rows: [(row: CGFloat, rows: CGFloat, speed: CGFloat, top: CGFloat)] = [
            (0, 156, 104, -54), (164, 146, 330, 6.9), (318, 116, 0, 24.1)   // speed 0: with the course
        ]
        for (i, row) in rows.enumerated() {
            let size = CGSize(width: width + 40, height: row.rows * stripScale)
            let node = SKSpriteNode(texture: groundPicture, size: size)
            node.position.y = -row.top - size.height / 2
            let values = SKUniform(name: "u_strip", vectorFloat4: SIMD4(Float(row.row), Float(row.rows), 0, Float(row.top)))
            let light = SKUniform(name: "u_lit", vectorFloat3: SIMD3(Float(size.width), 0, 0))
            let ends = i == 2 ? nearEnds : SKUniform(name: "u_ends", vectorFloat2: SIMD2(-9999, 9999))
            node.shader = SKShader(source: LivingPlanetArt.groundShader, uniforms: [values, light, ends])
            add(node, z: [0.04, 0.06, 0.03][i], to: i == 2 ? front : root)
            strips.append(Strip(node: node, row: row.row, rows: row.rows, speed: row.speed, top: row.top, values: values, light: light))
        }

        makeThreads(threadPicture, in: root)
        makeObstacles(growthPicture, in: front)
        makeSmallThings(root, front)
    }

    private func makePlanet(surface: SKTexture, lights: SKTexture, ring: SKTexture, in root: SKNode) {
        let haloHalf: CGFloat = 2.6
        let halo = SKSpriteNode(color: .white, size: CGSize(width: 2 * haloHalf * radius, height: 2 * haloHalf * radius))
        halo.blendMode = .add
        halo.shader = SKShader(source: LivingPlanetArt.haloShader, uniforms: [
            SKUniform(name: "u_glow", vectorFloat3: SIMD3(Float(haloHalf), Float(sun.x), Float(sun.y)))
        ])
        add(halo, z: 0.003, to: root)
        self.halo = halo

        let planet = SKSpriteNode(texture: surface, size: CGSize(width: 2.06 * radius, height: 2.06 * radius))
        planet.shader = SKShader(source: LivingPlanetArt.planetShader, uniforms: [
            SKUniform(name: "u_lights", texture: lights), axis1, axis2, axis3, shipValue, sunValue, windValue,
            lifeValue, beatValue, tiltValue
        ])
        add(planet, z: 0.005, to: root)
        self.planet = planet

        // The ring two times: all of it behind the planet, and the part that is in front of the planet.
        for (i, half) in [CGSize(width: 2.64, height: 0.78), CGSize(width: 1.02, height: 0.78)].enumerated() {
            let band = i == 0 ? backBand : frontBand
            band.vectorFloat4Value = SIMD4(Float(half.width), Float(half.height), 0.25, 0)
            let node = SKSpriteNode(texture: ring, size: CGSize(width: 2 * half.width * radius, height: 2 * half.height * radius))
            node.shader = SKShader(source: LivingPlanetArt.ringShader, uniforms: [band, SKUniform(name: "u_part", float: Float(i))])
            node.zRotation = -ringTilt
            add(node, z: i == 0 ? 0.004 : 0.006, to: root)
            rings.append(node)
        }
    }

    private func makeThreads(_ picture: SKTexture, in root: SKNode) {
        var random = FixedNumbers(seed: 77)
        for i in 0..<threadCount {
            let isFirst = i < 4
            let angle = isFirst ? [-0.5, 0.12, 0.6, -0.1][i] : random.next(-1.05, 1.05)
            let rises = PlanetPassage.threadsRise + (isFirst ? CGFloat(i) * 0.55 : 2.6 + random.next(0, 3.4))
            let parts = (0..<threadParts).map { _ -> SKSpriteNode in
                let node = SKSpriteNode(texture: picture, size: CGSize(width: 10, height: 40))
                node.blendMode = .add
                node.colorBlendFactor = 1
                node.isHidden = true
                add(node, z: 0.05, to: root)
                return node
            }
            threads.append(Thread(parts: parts, isFirst: isFirst, angle: angle, depth: random.next(0.8, 1), rises: rises,
                                  grow: isFirst ? 3.6 : random.next(2.6, 3.6), bend1: random.next(-60, 60),
                                  bend2: random.next(-55, 55), width: random.next(0.8, 1.5) * (isFirst ? 1.25 : 1),
                                  letsGo: PlanetPassage.threadsLetGo + random.next(0, 1.3),
                                  end: CGPoint(x: random.next(-9, 9), y: random.next(-4.5, 4.5)),
                                  r: (0..<4).map { _ in random.next(0, 2 * .pi) }))
        }
    }

    private func makeObstacles(_ picture: SKTexture, in front: SKNode) {
        for (i, growth) in PlanetPassage.growths.enumerated() {
            let isB = i % 2 == 0, isMirrored = i % 3 == 1
            let node = sprite(of: isB ? .darkB : .darkD, height: growth.height, in: picture)
            if isMirrored { node.xScale = -1 }
            // The foot is under the near ground, or a little over the top of the screen.
            let foot = growth.hangs ? Self.sceneHeight - horizon + 3 : -56
            let tip = growth.hangs ? foot - growth.height : foot + growth.height
            if growth.hangs { node.yScale = -1 }
            node.position.y = (foot + tip) / 2
            node.isHidden = true
            add(node, z: 0.01 + CGFloat(i) * 0.0001, to: front)
            obstacles.append(Obstacle(node: node, place: 0, hangs: growth.hangs, isMirrored: isMirrored, height: growth.height,
                                      tip: tip, shape: isB ? Self.shapeB : Self.shapeD))
        }
    }

    private func placeObstacles(_ scrollAt: (CGFloat) -> CGFloat) {
        obstacles = zip(obstacles, PlanetPassage.growths).map { old, growth in
            Obstacle(node: old.node, place: scrollAt(growth.time) - scrollAtStart, hangs: old.hangs, isMirrored: old.isMirrored,
                     height: old.height, tip: old.tip, shape: old.shape)
        }
    }

    /// Fireflies, fast dust, the green light at the ship and the dark shades behind the texts.
    private func makeSmallThings(_ root: SKNode, _ front: SKNode) {
        var random = FixedNumbers(seed: 12)
        for i in 0..<60 {
            let near = random.next(), side = 2.6 + 4 * near
            let node = SKSpriteNode(texture: glowTexture, size: CGSize(width: side, height: side))
            node.color = i % 5 < 3 ? UIColor(red: 1, green: 0.75, blue: 0.45, alpha: 1) : UIColor(red: 0.85, green: 1, blue: 0.62, alpha: 1)
            node.colorBlendFactor = 1
            node.blendMode = .add
            add(node, z: 0.07, to: root)
            flies.append(Fly(node: node, x: random.next(), y: 269 - 270 * random.next(), speed: 14 + 150 * near * near,
                             light: 0.7 + 0.3 * random.next(), r: (0..<3).map { _ in random.next(0, 9) }))
        }
        for _ in 0..<45 {
            let node = SKSpriteNode(color: UIColor(red: 0.84, green: 0.84, blue: 0.75, alpha: 1),
                                    size: CGSize(width: 3 + 6 * random.next(), height: 0.9))
            node.alpha = 0.08 + 0.22 * random.next()
            node.position.y = Self.sceneHeight * random.next() - horizon
            add(node, z: 0.02, to: front)
            motes.append(Mote(node: node, x: random.next() * (width + 80), speed: 0.45 + 0.8 * random.next()))
        }
        let shipGlow = SKSpriteNode(texture: glowTexture, size: CGSize(width: 150, height: 110))
        shipGlow.color = glowColor
        shipGlow.colorBlendFactor = 1
        shipGlow.blendMode = .add
        add(shipGlow, z: 0.04, to: front)
        self.shipGlow = shipGlow

        // The score is white: a soft dark spot behind it while the bright planet or its ring is there.
        let shade = SKSpriteNode(texture: glowTexture, size: CGSize(width: 420, height: 190))
        shade.color = UIColor(red: 0.04, green: 0.08, blue: 0.09, alpha: 1)
        shade.colorBlendFactor = 1
        shade.position = CGPoint(x: width / 2 - 130, y: Self.sceneHeight - horizon - 45)
        add(shade, z: 0.08, to: root)
        scoreShade = shade

        // The result screen has white and yellow text: after a crash the whole scene gets darker behind it.
        let dark = SKSpriteNode(color: UIColor(red: 0.02, green: 0.05, blue: 0.04, alpha: 1),
                                size: CGSize(width: width + 60, height: Self.sceneHeight + 80))
        dark.alpha = 0
        dark.position.y = Self.sceneHeight / 2 - horizon
        add(dark, z: 0.09, to: front)
        crashShade = dark
    }

    // MARK: - Every frame

    func update(_ world: BackgroundWorld) {
        if warmFrames > 0, world.isReady, let root, let front {
            warmFrames -= 1
            if warmFrames == 0 { isWarm = true }
            for node in [root, front] {
                node.isHidden = false
                node.alpha = 0.003
                node.setScale(world.size.height / Self.sceneHeight)
                node.position = CGPoint(x: world.size.width / 2, y: horizon * world.size.height / Self.sceneHeight)
            }
            return
        }
        guard let time = world.planetTime, time > -0.4, let root, let front else {
            if root?.isHidden == false { hide() }
            return
        }
        prepare(world)
        let smooth = DebrisPassage.smooth
        let length = PlanetPassage.length
        let visible = smooth(time, -0.4, 1.4) * (1 - smooth(time, length, length + 1.8))
        guard isPrepared, visible > 0 else {
            if !root.isHidden { hide() }
            return
        }
        if time == lastTime {
            extraTime += world.dt
            extraScroll += world.scrolled
        }
        lastTime = time
        let clock = time + extraTime

        let h = world.size.height, unit = h / Self.sceneHeight
        for node in [root, front] {
            node.isHidden = false
            node.alpha = visible
            node.setScale(unit)
        }
        // Whole steps of a third of a point, so the fine lines at the horizon do not flicker.
        let shift = (world.shipPosition.y - h / 2) * followShip
        root.position = CGPoint(x: world.size.width / 2, y: ((horizon * unit - shift) * 3).rounded() / 3)
        front.position = CGPoint(x: world.size.width / 2, y: horizon * unit)
        let ship = CGPoint(x: (world.shipPosition.x - root.position.x) / unit, y: (world.shipPosition.y - root.position.y) / unit)

        // How far the course has moved since the start of the scene, in units.
        let moved = (world.scrollUpTo(world.runTime) - scrollAtStart + extraScroll) / unit
        let forestShare = 1 - smooth(time, PlanetPassage.forestEnds.lowerBound, PlanetPassage.forestEnds.upperBound)
        let left = -width / 2
        if let space { space.position.x = left - 5 + space.size.width / 2 - 5 * (time + 0.4) }
        forest?.position.x = space?.position.x ?? 0
        forest?.alpha = forestShare
        forest?.isHidden = forestShare <= 0
        for (i, beam) in beams.enumerated() {
            beam.isHidden = forestShare <= 0
            beam.position.x = left - 60 + 1000 - 26 * time
            beam.alpha = forestShare * (0.42 + 0.05 * sin(clock * 0.6 + CGFloat(i))) * (i == 0 ? 1 : 0.55)
        }
        haze?.color = BackgroundColors.blend(UIColor(red: 0.09, green: 0.17, blue: 0.10, alpha: 1),
                                             UIColor(red: 0.23, green: 0.275, blue: 0.275, alpha: 1), forestShare)
        for growth in growths {
            growth.node.position.x = left + growth.x - growth.speed * time
            growth.node.isHidden = abs(growth.node.position.x) > width / 2 + growth.node.size.width / 2 + 5
        }

        // The planet. It passes more quickly at the end, so that it looks after the ship from the left side.
        let place = CGPoint(x: ship.x + 896.8 - planetSpeed * time - 120 * smooth(time, 47, 59),
                            y: 133 - 3 * sin(time * 0.16))
        let size = 1 - 0.08 * smooth(time, 51, 63)
        updatePlanet(time, clock, place, size, ship, forestShare)
        updateStrips(time, moved, unit, world, place, forestShare)
        updateThreads(time, clock, place, radius * size, ship)
        updateObstacles(moved, unit, shipX: ship.x)

        for fly in flies {
            let way = (fly.x * (width + 260) - fly.speed * time + 9 * sin(clock * 0.8 + fly.r[0])).truncatingRemainder(dividingBy: width + 260)
            fly.node.position = CGPoint(x: left - 130 + (way < 0 ? way + width + 260 : way), y: fly.y + 7 * sin(clock * 1.1 + fly.r[1]))
            fly.node.alpha = (0.30 + 0.65 * forestShare) * fly.light * (0.35 + 0.65 * (0.5 + 0.5 * sin(clock * (1.2 + fly.r[2] * 0.22) + fly.r[0] * 9)))
        }
        for mote in motes {
            let way = (mote.x - moved * mote.speed).truncatingRemainder(dividingBy: width + 80)
            mote.node.position.x = left - 40 + (way < 0 ? way + width + 80 : way)
        }

        drain = PlanetPassage.drain(at: time) * visible
        shipGlow?.position = CGPoint(x: ship.x, y: (world.shipPosition.y - front.position.y) / unit)
        shipGlow?.alpha = extraTime > 0 ? 0 : 0.42 * smooth(drain, 0.04, 0.8)
        let away = hypot(place.x - ship.x, place.y - ship.y)
        shipCover = edgeStrength * visible * max(forestShare, 1 - smooth(away, 1.1 * radius, 2.6 * radius))
        crashShade?.alpha = crashDim * smooth(extraTime, 0, 0.8)
        scoreShade?.alpha = 0.6 * max(0.6 * forestShare, 1 - smooth(abs(place.x - (width / 2 - 95)), 200, 380))
    }

    private func updatePlanet(_ time: CGFloat, _ clock: CGFloat, _ place: CGPoint, _ size: CGFloat, _ ship: CGPoint, _ forestShare: CGFloat) {
        let smooth = DebrisPassage.smooth
        let isNear = place.x - 2.7 * radius < width / 2 && place.x + 2.7 * radius > -width / 2
        for node in [halo, planet, rings[0], rings[1]] {
            node?.isHidden = !isNear
            node?.position = place
            node?.setScale(size)
        }
        guard isNear else { return }
        halo?.alpha = 1 - 0.3 * forestShare
        for ring in rings { ring.alpha = 1 - 0.3 * forestShare }
        let t = clock - 13       // the clock of the planet itself
        let ringDepth = 0.245 + 0.045 * sin(t * 0.07 + 0.4)
        let turned = (ringTurn * (t + 13) / (2 * .pi)).truncatingRemainder(dividingBy: 1)
        for band in [backBand, frontBand] {
            band.vectorFloat4Value.z = Float(ringDepth)
            band.vectorFloat4Value.w = Float(turned)
        }
        tiltValue.vectorFloat3Value = SIMD3(Float(cos(ringTilt)), Float(sin(ringTilt)), Float(ringDepth))

        // At rest it turns slowly and hides the dark lake. Then it turns the lake to the ship.
        let gaze = Direction(ship.x - place.x, ship.y - place.y, 235).normal
        let turn = smooth(time, PlanetPassage.turns.lowerBound, PlanetPassage.turns.upperBound)
        let yaw = (-2.7576 + 0.008 * t) * (1 - turn) + atan2(gaze.x, gaze.z) * turn
        let pitch = -0.04 * (1 - turn) + asin(gaze.y) * turn
        let look = Direction(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        let side = Direction(look.z, 0, -look.x).normal, up = look.cross(side)
        let roll = 0.06 * (1 - turn)
        let axes = [side * cos(roll) + up * sin(roll), up * cos(roll) - side * sin(roll), look]
        for (uniform, axis) in zip([axis1, axis2, axis3], axes) { uniform.vectorFloat3Value = axis.values }
        shipValue.vectorFloat3Value = SIMD3(Float(axes[0].dot(gaze)), Float(axes[1].dot(gaze)), Float(axes[2].dot(gaze)))
        sunValue.vectorFloat3Value = SIMD3(Float(axes[0].dot(sun)), Float(axes[1].dot(sun)), Float(axes[2].dot(sun)))
        windValue.vectorFloat2Value = SIMD2(Float(cos(-0.03 * t)), Float(sin(-0.03 * t)))

        let awake = smooth(time, PlanetPassage.wakes.lowerBound, PlanetPassage.wakes.upperBound) * (1 - 0.75 * smooth(time, 58.5, 62))
        let lights = smooth(time, PlanetPassage.lightsFollow.lowerBound, PlanetPassage.lightsFollow.upperBound)
        let stolen = smooth(time, 40, 46) * (1 - smooth(time, 49, 55))
        lifeValue.vectorFloat4Value = SIMD4(Float(t), Float(awake), Float(lights), Float(stolen))
        let since = PlanetPassage.heartbeats.last { $0 <= clock }.map { clock - $0 } ?? 9
        beatValue.vectorFloat4Value = SIMD4(Float(PlanetPassage.beat(at: clock)), Float(min(since, 9)),
                                            Float(1 - 0.55 * smooth(time, 49, 53)), Float(forestShare))
    }

    private func updateStrips(_ time: CGFloat, _ moved: CGFloat, _ unit: CGFloat, _ world: BackgroundWorld, _ planet: CGPoint, _ forestShare: CGFloat) {
        let awake = DebrisPassage.smooth(time, PlanetPassage.wakes.lowerBound, PlanetPassage.wakes.upperBound)
        let light = (1 - forestShare) * 0.45 + awake * 0.2 + 0.35 * drain
        for strip in strips {
            let way = strip.speed > 0 ? strip.speed * time : moved
            let part = (way / stripLength).truncatingRemainder(dividingBy: 1)
            strip.values.vectorFloat4Value.z = Float(part < 0 ? part + 1 : part)
            strip.light.vectorFloat3Value.y = Float(planet.x)
            strip.light.vectorFloat3Value.z = Float(light)
        }
        // The near ground comes in at the right side and goes out again with the course.
        let start = world.runTime - time
        let gone = (world.scrollUpTo(start + PlanetPassage.length + 0.7) - scrollAtStart) / unit
        let came = (world.scrollUpTo(start + 0.6) - scrollAtStart) / unit
        nearEnds.vectorFloat2Value = SIMD2(Float(width / 2 - (moved - came)), Float(width / 2 - (moved - gone)))
    }

    private func updateThreads(_ time: CGFloat, _ clock: CGFloat, _ planet: CGPoint, _ radius: CGFloat, _ ship: CGPoint) {
        let smooth = DebrisPassage.smooth
        let isTime = time > PlanetPassage.threadsRise && time < PlanetPassage.threadsLetGo + 4
        let end = CGPoint(x: ship.x - 4, y: ship.y)
        let toShip = atan2(end.y - planet.y, end.x - planet.x)
        for thread in threads {
            var grown = isTime ? smooth(time, thread.rises, thread.rises + thread.grow) : 0
            if thread.isFirst {
                let touch = PlanetPassage.threadsTouch + 0.12 * thread.r[0]
                let wait = 0.8 + 0.035 * sin(clock * 2.3 + thread.r[1])
                grown = time < touch ? min(grown, wait) : wait + (1 - wait) * smooth(time, touch, touch + 0.35)
            }
            // They let go at their time, or when the ship is gone.
            let back = max(smooth(time, thread.letsGo, thread.letsGo + 2.6), smooth(extraTime, 0.2, 2))
            grown *= 1 - back
            guard isTime, grown > 0.01 else {
                if thread.parts[0].isHidden == false { thread.parts.forEach { $0.isHidden = true } }
                continue
            }
            let isTouching = grown > 0.99
            let hot = isTouching ? smooth(time, thread.rises + thread.grow, thread.rises + thread.grow + 0.6) : 0
            let angle = toShip + thread.angle
            let from = CGPoint(x: planet.x + cos(angle) * radius * thread.depth, y: planet.y + sin(angle) * radius * thread.depth)
            let to = CGPoint(x: end.x + thread.end.x, y: end.y + thread.end.y)
            let far = max(hypot(to.x - from.x, to.y - from.y), 1)
            let way = CGPoint(x: (to.x - from.x) / far, y: (to.y - from.y) / far), across = CGPoint(x: -way.y, y: way.x)
            let c1 = CGPoint(x: from.x + cos(angle) * far * 0.34 + across.x * thread.bend1 * 0.4,
                             y: from.y + sin(angle) * far * 0.34 + across.y * thread.bend1 * 0.4)
            let c2 = CGPoint(x: to.x - way.x * far * 0.3 + across.x * thread.bend2 * far / 300,
                             y: to.y - way.y * far * 0.3 + across.y * thread.bend2 * far / 300)
            let loose = isTouching ? 0.59 : 0.62
            func point(_ s: CGFloat) -> CGPoint {
                let v = 1 - s, a = v * v * v, b = 3 * v * v * s, c = 3 * v * s * s, d = s * s * s
                let wave = (sin(s * 9 - clock * 2.4 + thread.r[2]) * 5 + sin(s * 21 + clock * 3.1 + thread.r[3]) * 2.2)
                    * sin(.pi * min(1, s / grown)) * loose
                return CGPoint(x: a * from.x + b * c1.x + c * c2.x + d * to.x + across.x * wave,
                               y: a * from.y + b * c1.y + c * c2.y + d * to.y + across.y * wave)
            }
            var last = point(0)
            for (j, part) in thread.parts.enumerated() {
                let s = grown * (CGFloat(j) + 0.5) / CGFloat(threadParts)
                let next = point(grown * CGFloat(j + 1) / CGFloat(threadParts))
                part.isHidden = false
                part.position = CGPoint(x: (last.x + next.x) / 2, y: (last.y + next.y) / 2)
                part.zRotation = atan2(next.y - last.y, next.x - last.x)
                // Lumps of gold light run from the ship to the planet.
                let lump = ((s + clock * 0.62 + thread.r[1]).truncatingRemainder(dividingBy: 1) / 0.5 - 1) / 0.16
                let gold = exp(-lump * lump) * hot
                part.xScale = hypot(next.x - last.x, next.y - last.y) / 10
                part.yScale = thread.width * (0.95 - 0.5 * s) * (1 + 0.9 * gold)
                part.color = BackgroundColors.blend(threadColor, goldColor, min(1, 1.3 * gold * pow(s, 0.7)))
                let bright = 0.42 + 0.22 * sin(s * 12 - clock * 4 + thread.r[0]) + 0.5 * gold
                part.alpha = min(1, bright * max(0, 1 - back * 0.4) * min(1, 0.12 + s * 10))
                last = next
            }
        }
    }

    // MARK: - The dark growths

    /// The x of a dark growth from the middle of the screen, in units.
    private func updateObstacles(_ moved: CGFloat, _ unit: CGFloat, shipX: CGFloat) {
        for obstacle in obstacles {
            let x = shipX + obstacle.place / unit - moved
            obstacle.node.position.x = x
            obstacle.node.isHidden = abs(x) > width / 2 + obstacle.height * 0.35
        }
    }

    /// Whether the ship hits a dark growth now. Each growth answers true only one time. Call it after `update`.
    /// `point` and `radius` are in points of the scene. The shape is a little smaller than the picture.
    func strikes(_ point: CGPoint, radius: CGFloat, sceneSize: CGSize) -> Bool {
        guard let front, !front.isHidden else { return false }
        let unit = sceneSize.height / Self.sceneHeight, r = radius / unit * 0.8
        let x = (point.x - front.position.x) / unit, y = (point.y - front.position.y) / unit
        for (i, obstacle) in obstacles.enumerated() where !obstacle.wasHit && !obstacle.node.isHidden {
            let h = obstacle.height
            // 0 at the tip, 1 at the foot.
            let along = (obstacle.hangs ? y - obstacle.tip : obstacle.tip - y) / h
            for (j, sides) in obstacle.shape.enumerated() {
                guard abs(along - (0.03 + 0.11 * CGFloat(j))) * h < 0.055 * h + r else { continue }
                let left = obstacle.isMirrored ? -sides.1 : sides.0, right = obstacle.isMirrored ? -sides.0 : sides.1
                let dx = x - obstacle.node.position.x
                if dx > left * h * 0.94 - r, dx < right * h * 0.94 + r {
                    obstacles[i].wasHit = true
                    return true
                }
            }
        }
        return false
    }
}

/// A direction in space: x to the right, y up, z to the viewer.
private struct Direction {
    let x, y, z: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) { (self.x, self.y, self.z) = (x, y, z) }

    var normal: Direction {
        let length = max((x * x + y * y + z * z).squareRoot(), 0.0001)
        return Direction(x / length, y / length, z / length)
    }
    var values: SIMD3<Float> { SIMD3(Float(x), Float(y), Float(z)) }
    func dot(_ d: Direction) -> CGFloat { x * d.x + y * d.y + z * d.z }
    func cross(_ d: Direction) -> Direction { Direction(y * d.z - z * d.y, z * d.x - x * d.z, x * d.y - y * d.x) }
    static func * (a: Direction, b: CGFloat) -> Direction { Direction(a.x * b, a.y * b, a.z * b) }
    static func + (a: Direction, b: Direction) -> Direction { Direction(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: Direction, b: Direction) -> Direction { Direction(a.x - b.x, a.y - b.y, a.z - b.z) }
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
