import SpriteKit
import UIKit

/// The monolith (background element `.monolith`): a tall monolith on a wide plain under a dark sky. At first it is dark
/// and small pieces of stone lie on the ground around it. When the ship is near, a red flare starts in the middle and
/// slowly pulses. The pieces shake, rise and turn around the flare: a bright pulse pulls them in, a dim one lets them go.
/// Only a picture: the ship cannot hit it. `MonolithPassage` decides when it comes. No random numbers of the course.
///
/// Everything is measured in units (1/390 of the scene height). The root node is in the middle of the horizon, y up.
final class MonolithItem: BackgroundItem {
    let element = BackgroundElement.monolith

    private let horizon: CGFloat = 97              // units over the bottom of the screen
    private let followShip: CGFloat = 0.05         // how much it moves against the height of the ship
    private let z: CGFloat = -0.2                  // in front of the ridges, behind the mothership (-0.05) and the walls
    private let foot: CGFloat = 13                 // the monolith stands this far under the horizon
    private let flareHeight: CGFloat = 163.6       // the flare is this far over the foot
    private let faceSize = CGSize(width: 54.55, height: 275)
    private let growTime: CGFloat = 3              // from the first spark to the full flare
    private let pulseTime: CGFloat = 3.3           // one slow pulse
    private let dimLight: CGFloat = 0.3            // the light between two pulses (1 = the bright moment)
    private let wallLight: CGFloat = 0.4           // how much red the edges of the walls and rocks get
    private let edgeStrength: CGFloat = 0.9        // the dark edge of the white ship in front of the monolith
    private let crashDim: CGFloat = 0.6            // how much darker the scene gets behind the result screen
    private let skySize = CGSize(width: 1119.7, height: 333)   // the horizon is 13 units over its bottom
    private let skySpeed: CGFloat = 6
    private let plainDepth: CGFloat = 125, hazeHeight: CGFloat = 26

    private let red = UIColor(red: 1, green: 0.259, blue: 0.173, alpha: 1)
    private let hazeColor = UIColor(red: 0.573, green: 0.573, blue: 0.463, alpha: 1)

    /// A stone on the plain. `row` is how far it is under the horizon, `x` its place on the plain.
    private struct Stone {
        let node: SKSpriteNode
        let row, x, haze: CGFloat
    }
    /// A small piece that lies on the plain and then turns around the flare.
    private struct Piece {
        let node: SKSpriteNode
        let shadow: SKSpriteNode?
        let isLarge: Bool
        let size, row, x, lift, rise, radius, height, phase, speed: CGFloat
        let r: [CGFloat]          // five fixed numbers from 0 to 1
    }
    private struct Mote {
        let node: SKSpriteNode
        let x, speed: CGFloat
    }

    private var root: SKNode?
    private var glowTexture: SKTexture?
    private var isPrepared = false
    private var width: CGFloat = 844               // of the scene, in units
    private var passTime: CGFloat = 0
    private var endTime: CGFloat = 0
    private var glowStart: CGFloat = 0
    private var sky: SKSpriteNode?
    private var halo: SKSpriteNode?
    private var flare: SKSpriteNode?
    private var face: SKSpriteNode?
    private var dust: [(node: SKSpriteNode, x: CGFloat)] = []
    private var stones: [Stone] = []
    private var pieces: [Piece] = []
    private var motes: [Mote] = []
    private var scoreShade: SKSpriteNode?
    private var crashShade: SKSpriteNode?
    private let moveValues = SKUniform(name: "u_move", vectorFloat3: SIMD3<Float>(0, 0, 0))
    private let flareValues = SKUniform(name: "u_flare", vectorFloat3: SIMD3<Float>(0, 0, 0))
    private let glowValue = SKUniform(name: "u_glow", float: 0)
    private var light: CGFloat = 0                 // the light of the flare now, 0...1
    private var visible: CGFloat = 0
    private var extraTime: CGFloat = 0             // after a crash the run time stands still, but the glow goes on
    private var lastTime: CGFloat = -100
    private(set) var shipCover: CGFloat = 0

    // MARK: - Building

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        let root = SKNode()
        root.zPosition = z
        root.isHidden = true
        layers.scene.addChild(root)
        self.root = root
        glowTexture = layers.glowTexture
    }

    func remove() {
        root?.removeFromParent()
        root = nil
        sky = nil
        halo = nil
        flare = nil
        face = nil
        scoreShade = nil
        crashShade = nil
        dust.removeAll()
        stones.removeAll()
        pieces.removeAll()
        motes.removeAll()
        isPrepared = false
        hide()
    }

    func reset(_ world: BackgroundWorld) { hide() }

    func start(_ world: BackgroundWorld) {
        hide()
        // The pictures are loaded at the start of the run, long before the monolith comes.
        if world.monolithTime != nil { prepare(world) }
    }

    private func hide() {
        root?.isHidden = true
        light = 0
        visible = 0
        shipCover = 0
        extraTime = 0
        lastTime = -100
    }

    /// The x of the monolith from the middle of the screen, in units.
    private func monolithX(_ time: CGFloat) -> CGFloat {
        width / 2 + MonolithPassage.margin - MonolithPassage.speed * (time - MonolithPassage.comesIn)
    }

    /// Makes all nodes one time, when a run needs them.
    private func prepare(_ world: BackgroundWorld) {
        guard !isPrepared, let root, world.size.height > 1 else { return }
        isPrepared = true
        width = world.size.width / world.size.height * MonolithPassage.unitsPerHeight
        passTime = MonolithPassage.passTime(size: world.size)
        endTime = MonolithPassage.endTime(size: world.size)
        glowStart = passTime - MonolithPassage.glowLead
        let skyPicture = SKTexture(imageNamed: "monolithSky"), plainPicture = SKTexture(imageNamed: "monolithPlain")
        let facePicture = SKTexture(imageNamed: "monolith"), stonePicture = SKTexture(imageNamed: "monolithStones")
        let piecePicture = SKTexture(imageNamed: "monolithPieces")
        SKTexture.preload([skyPicture, plainPicture, facePicture, stonePicture, piecePicture]) {}

        func add(_ node: SKSpriteNode, z: CGFloat, to parent: SKNode? = nil) {
            node.zPosition = z
            (parent ?? root).addChild(node)
        }
        func vector(_ size: CGSize) -> SIMD2<Float> { SIMD2(Float(size.width), Float(size.height)) }

        // The sky: wide enough for the whole scene (wider screens get a larger picture).
        let skyScale = max(1, (width + skySpeed * (endTime + 4)) / (skySize.width - 10))
        let sky = SKSpriteNode(texture: skyPicture, size: CGSize(width: skySize.width * skyScale, height: skySize.height))
        sky.position.y = skySize.height / 2 - 13
        add(sky, z: 0)
        self.sky = sky

        // Red light in the space around the flare, behind the plain.
        let haloSize = CGSize(width: 560, height: 560)
        let halo = SKSpriteNode(color: .white, size: haloSize)
        halo.blendMode = .add
        halo.shader = SKShader(source: MonolithArt.haloShader,
                               uniforms: [SKUniform(name: "u_size", vectorFloat2: vector(haloSize)), glowValue])
        halo.position.y = flareHeight - foot
        add(halo, z: 0.005)
        self.halo = halo

        let plainSize = CGSize(width: width + 40, height: plainDepth + hazeHeight)
        let plain = SKSpriteNode(texture: plainPicture, size: plainSize)
        plain.position.y = plainSize.height / 2 - plainDepth
        let plainValues = SIMD4<Float>(Float(plainSize.width), Float(plainSize.height), Float(hazeHeight), Float(foot))
        plain.shader = SKShader(source: MonolithArt.plainShader,
                                uniforms: [SKUniform(name: "u_plain", vectorFloat4: plainValues), moveValues])
        add(plain, z: 0.01)

        // Stones on the plain. A stone in a lower row is nearer: larger and faster.
        var random = FixedNumbers(seed: 33)
        func cell(_ picture: SKTexture, _ index: Int, columns: Int, rows: Int) -> SKTexture {
            let w = 1 / CGFloat(columns), h = 1 / CGFloat(rows)
            return SKTexture(rect: CGRect(x: CGFloat(index % columns) * w, y: 1 - CGFloat(index / columns + 1) * h,
                                          width: w, height: h), in: picture)
        }
        let stoneTextures = (0..<10).map { cell(stonePicture, $0, columns: 5, rows: 2) }
        for _ in 0..<150 {
            let row = foot * 0.45 + 62 * pow(random.next(), 1.7), x = -1000 + 3500 * random.next()
            let size = (3.2 + 4.8 * random.next()) * (random.next() < 0.15 ? 1.7 : 1)
            let texture = stoneTextures[min(9, Int(random.next() * 10))], isMirrored = random.next() < 0.5
            // Not where the monolith stands.
            let place = x - monolithX(0)
            if abs(place) < 48, row < foot * 1.6 { continue }
            let side = size * row / foot * 1.9
            let node = SKSpriteNode(texture: texture, size: CGSize(width: side, height: side))
            if isMirrored { node.xScale = -1 }
            node.position.y = -row + side * 0.19
            node.isHidden = true
            add(node, z: (row < foot ? 0.012 : 0.04) + row * 0.0001)
            stones.append(Stone(node: node, row: row, x: x, haze: 0.45 * exp(-row / 26)))
        }

        // Dust at the foot of the monolith: three soft spots behind it, one in front of it.
        let spots: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, alpha: CGFloat, z: CGFloat)] = [
            (-26, 7, 70, 30, 0.28, 0.03), (24, 9, 80, 34, 0.3, 0.0301), (0, 3, 118, 48, 0.3, 0.0302), (0, -1, 146, 21, 0.8, 0.032)
        ]
        for spot in spots {
            let node = SKSpriteNode(texture: glowTexture, size: CGSize(width: spot.w, height: spot.h))
            node.colorBlendFactor = 1
            node.alpha = spot.alpha
            node.position.y = -foot + spot.y
            add(node, z: spot.z)
            dust.append((node, spot.x))
        }

        let face = SKSpriteNode(texture: facePicture, size: faceSize)
        face.position.y = -foot + 126.7                      // the foot of the stone is a little over the edge of the picture
        let faceValues = SIMD4<Float>(Float(faceSize.width), Float(faceSize.height), 0, Float(126.7 - flareHeight))
        face.shader = SKShader(source: MonolithArt.faceShader,
                               uniforms: [SKUniform(name: "u_face", vectorFloat4: faceValues), glowValue])
        add(face, z: 0.031)
        self.face = face

        // The flare is 25 units over the middle of its sprite, because its line is longer below.
        let flareSize = CGSize(width: 600, height: 260)
        let flare = SKSpriteNode(color: .white, size: flareSize)
        flare.blendMode = .add
        flare.shader = SKShader(source: MonolithArt.flareShader,
                                uniforms: [SKUniform(name: "u_size", vectorFloat2: vector(flareSize)),
                                           SKUniform(name: "u_offset", float: -25), flareValues])
        flare.position.y = -foot + flareHeight - 25
        add(flare, z: 0.033)
        self.flare = flare

        // The small pieces. The ones near the monolith rise first.
        random = FixedNumbers(seed: 14)
        let shapes = (0..<8).map { cell(piecePicture, $0, columns: 8, rows: 1) }
        for i in 0..<210 {
            let isLarge = i < 62
            let row = 8.5 + 14.5 * random.next(), side: CGFloat = random.next() < 0.5 ? -1 : 1
            let away = side * (20 + 118 * pow(random.next(), 1.25))
            let lift = glowStart + 0.6 + abs(away) / 95 + 1.3 * random.next() + (isLarge ? 0.35 : 0)
            // It lies on the plain, so it moves with its row. When it rises, it is `away` from the monolith.
            let x = (monolithX(lift) + away) * foot / row + MonolithPassage.speed * lift
            let size = isLarge ? 1.9 + 3.6 * pow(random.next(), 1.6) : 0.5 + 0.65 * random.next()
            let node: SKSpriteNode
            var shadow: SKSpriteNode?
            if isLarge {
                node = SKSpriteNode(texture: shapes[i % 8], size: CGSize(width: size * 2.6, height: size * 2.6))
                let dark = SKSpriteNode(color: UIColor(red: 0.1, green: 0.07, blue: 0.05, alpha: 1),
                                        size: CGSize(width: size * 2.2, height: 0.7))
                add(dark, z: 0.0195)
                shadow = dark
            } else {
                node = SKSpriteNode(color: .white, size: CGSize(width: size * 1.15, height: size * 0.95))
            }
            node.colorBlendFactor = 1
            add(node, z: 0.02)
            let rise = 2.6 + 1.2 * random.next(), radius = 26 + 62 * pow(random.next(), 1.1)
            let height = (random.next() + random.next() + random.next() - 1.5) * 30
            pieces.append(Piece(node: node, shadow: shadow, isLarge: isLarge, size: size, row: row, x: x, lift: lift,
                                rise: rise, radius: radius, height: height, phase: random.next() * 2 * .pi,
                                speed: (0.38 + 0.37 * random.next()) * (isLarge ? 1 : 1.25),
                                r: (0..<5).map { _ in random.next() }))
        }

        // Small, faint lines that pass by: they show how fast the ship is.
        for _ in 0..<40 {
            let speed = 450 + 800 * random.next()
            let node = SKSpriteNode(color: UIColor(red: 0.84, green: 0.84, blue: 0.75, alpha: 1),
                                    size: CGSize(width: 3 + 6 * random.next(), height: 0.9))
            node.alpha = 0.1 + 0.26 * random.next()
            node.position.y = MonolithPassage.unitsPerHeight * random.next() - horizon
            add(node, z: 0.06)
            motes.append(Mote(node: node, x: random.next() * (width + 80), speed: speed))
        }

        // The score is white: a soft dark spot behind it while the pale monolith is there.
        let shade = SKSpriteNode(texture: glowTexture, size: CGSize(width: 420, height: 190))
        shade.color = UIColor(red: 0.06, green: 0.08, blue: 0.1, alpha: 1)
        shade.colorBlendFactor = 1
        shade.alpha = 0
        shade.position = CGPoint(x: width / 2 - 130, y: MonolithPassage.unitsPerHeight - horizon - 45)
        add(shade, z: 0.07)
        scoreShade = shade

        // The result screen has white and yellow text: after a crash the whole scene gets darker behind it.
        let dark = SKSpriteNode(color: UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1),
                                size: CGSize(width: width + 60, height: MonolithPassage.unitsPerHeight + 80))
        dark.alpha = 0
        dark.position.y = MonolithPassage.unitsPerHeight / 2 - horizon
        add(dark, z: 0.08)
        crashShade = dark
    }

    // MARK: - Every frame

    func update(_ world: BackgroundWorld) {
        guard let time = world.monolithTime, time > -0.4, let root else {
            if root?.isHidden == false { hide() }
            return
        }
        prepare(world)
        let smooth = DebrisPassage.smooth
        visible = smooth(time, -0.4, 1.8) * (1 - smooth(time, endTime - 0.4, endTime + 1.8))
        guard isPrepared, visible > 0 else {
            if !root.isHidden { hide() }
            return
        }
        if time == lastTime { extraTime += world.dt }
        lastTime = time
        let clock = time + extraTime

        let h = world.size.height, unit = h / MonolithPassage.unitsPerHeight
        root.isHidden = false
        root.alpha = visible
        root.setScale(unit)
        // Whole steps of a third of a point, so the fine rows at the horizon do not flicker.
        let shift = (world.shipPosition.y - h / 2) * followShip
        root.position = CGPoint(x: world.size.width / 2, y: ((horizon * unit - shift) * 3).rounded() / 3)

        let x = monolithX(time)
        // The flare: a spark, then it grows, then it pulses slowly. White text in front of it stays easy to read.
        let since = clock - glowStart
        let grown = smooth(since, 0.7, growTime)
        let flicker = 0.55 + 0.12 * sin(since * 31) * (1 - smooth(since, 0.6, 1.6))
        let spark = since > 0 ? smooth(since, 0, 0.5) * flicker : 0
        let wave = since < growTime ? 1 : pow(0.5 + 0.5 * cos((since - growTime) / pulseTime * 2 * .pi), 1.25)
        let calm = 1 - 0.4 * world.middleTextStrength
        let pulse = (dimLight + (1 - dimLight) * wave) * calm
        light = grown * pulse
        glowValue.floatValue = Float(light)
        flareValues.vectorFloat3Value = SIMD3(Float(spark), Float(grown), Float(pulse))
        // 2048 / 1.9 units of the plain are one picture, then it repeats.
        let moved = (MonolithPassage.speed * time * 1.9 / 2048).truncatingRemainder(dividingBy: 1)
        moveValues.vectorFloat3Value = SIMD3(Float(moved), Float(x), Float(light))

        if let sky { sky.position.x = sky.size.width / 2 - width / 2 - 5 - skySpeed * (time + 0.4) }
        face?.position.x = x + 0.9
        halo?.position.x = x + 0.9
        flare?.position.x = x + 0.9
        halo?.isHidden = light <= 0
        flare?.isHidden = spark <= 0
        let dustColor = BackgroundColors.blend(UIColor(red: 0.85, green: 0.78, blue: 0.6, alpha: 1), red, 0.28 * light)
        for spot in dust {
            spot.node.position.x = x + spot.x
            spot.node.color = dustColor
        }
        for mote in motes {
            mote.node.position.x = width / 2 + 40 - (mote.x + clock * mote.speed).truncatingRemainder(dividingBy: width + 80)
        }
        updateStones(time, x)
        updatePieces(time, clock, x, pulse: grown * wave)

        let shipX = (world.shipPosition.x - world.size.width / 2) / unit
        shipCover = edgeStrength * visible * (1 - smooth(abs(x - shipX), 30, 75))
        crashShade?.alpha = crashDim * smooth(extraTime, 0, 0.8)
        scoreShade?.alpha = 0.6 * (1 - smooth(abs(x - (width / 2 - 95)), 90, 170))
    }

    private func updateStones(_ time: CGFloat, _ x: CGFloat) {
        for stone in stones {
            let place = (stone.x - MonolithPassage.speed * time) * stone.row / foot
            stone.node.isHidden = abs(place) > width / 2 + 90
            if stone.node.isHidden { continue }
            stone.node.position.x = place
            let far = (place - x) / 90
            let glow = exp(-far * far) * light * 0.35
            stone.node.color = BackgroundColors.blend(hazeColor, red, glow)
            stone.node.colorBlendFactor = min(1, stone.haze + glow)
        }
    }

    /// `pulse`: 1 = bright (the pieces are pulled in), 0 = dim (they are farther out and a little lower).
    private func updatePieces(_ time: CGFloat, _ clock: CGFloat, _ x: CGFloat, pulse: CGFloat) {
        let flareY = flareHeight - foot
        let breathe = 1.3 - 0.42 * pulse
        for (i, p) in pieces.enumerated() {
            let part = min(max((clock - p.lift) / p.rise, 0), 1)
            let up = part * part * part * (part * (6 * part - 15) + 10)
            let angle = p.phase + p.speed * clock
            let depth = sin(angle)                                  // 1 = in front of the monolith, -1 = behind it
            var ground = CGPoint(x: (p.x - MonolithPassage.speed * time) * p.row / foot, y: -p.row + p.size * 0.18)
            let shadowX = ground.x
            if clock > glowStart + 0.3, up < 0.02 {
                // It shakes before it rises.
                let shake = DebrisPassage.smooth(clock, glowStart + 0.3, p.lift)
                ground.x += shake * 0.35 * sin(clock * 41 + p.r[0] * 9)
                ground.y += shake * 0.5 * abs(sin(clock * 33 + p.r[1] * 9))
            }
            let ring = CGPoint(x: x + cos(angle) * p.radius * breathe,
                               y: flareY - p.height * breathe - depth * p.radius * 0.2 - (1 - pulse) * 15
                                   + 2 * sin(clock * 0.9 + p.r[2] * 9))
            let side = DebrisPassage.smooth(up, 0.15, 1)
            let place = CGPoint(x: ground.x + (ring.x - ground.x) * side, y: ground.y + (ring.y - ground.y) * up)
            p.shadow?.isHidden = up > 0.6
            p.shadow?.position = CGPoint(x: shadowX, y: -p.row)
            p.shadow?.alpha = 0.5 * (1 - min(1, up / 0.6))
            p.node.isHidden = abs(place.x) > width / 2 + 20
            if p.node.isHidden { continue }
            p.node.position = place
            let isInFront = up > 0.35 ? depth > 0 : p.row > foot
            p.node.zPosition = (isInFront ? 0.05 : 0.02) + CGFloat(i) * 0.00001

            let far = hypot(place.x - x, place.y - flareY)
            let near = min(1, exp(-far / 62) * light * 1.25)
            let tone = (0.42 + 0.58 * p.r[2]) * (1 - 0.18 * (1 - depth) * up) * (p.isLarge ? 1.22 : 1.1)
            let keep = tone * (1 - 0.75 * near), add = near * (p.isLarge ? 1.16 : 1.05)
            p.node.color = UIColor(red: min(1, 0.722 * keep + add), green: min(1, 0.62 * keep + 0.486 * add),
                                   blue: min(1, 0.439 * keep + 0.376 * add), alpha: 1)
            let spin = max(0, clock - p.lift) * (p.r[4] - 0.5) * 2.2 * DebrisPassage.smooth(part, 0, 0.3)
            p.node.zRotation = -((p.r[3] - 0.5) * 0.5 + p.r[3] * 6 * up + spin)
            if p.isLarge {
                // On the ground it lies flat; in the air it turns over.
                let turn = up > 0 ? 0.8 + 0.4 * cos(clock * 1.1 * up + p.r[0] * 20) : 1
                p.node.yScale = turn * (0.62 + 0.38 * DebrisPassage.smooth(up, 0, 0.3)) * (1 + 0.22 * depth * up)
                p.node.xScale = 1 + 0.22 * depth * up
            }
        }
    }

    /// The red light also falls on the edges of the walls and rocks.
    func tint(_ target: BackgroundTintTarget, style: BackgroundStyle) -> BackgroundTint? {
        guard case .edge = target, light * visible > 0.001 else { return nil }
        return BackgroundTint(color: red, strength: wallLight * light * visible)
    }
}

/// Always the same row of numbers from 0 to 1 (not the random numbers of the course).
private struct FixedNumbers {
    private var state: Int
    init(seed: Int) { state = seed }
    mutating func next() -> CGFloat {
        state = state * 16807 % 2147483647
        return CGFloat(state) / 2147483647
    }
}
