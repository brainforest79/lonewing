import SpriteKit
import UIKit

/// The space debris (background element `.spaceDebris`): a giant broken hull with a tail of light. It comes in at the
/// top right corner, moves slowly down on a diagonal and goes out at the bottom left. The tail flows, sparks fly out,
/// and every loose piece turns and moves by itself. Only a picture: the ship cannot hit it.
/// `DebrisPassage` decides when it comes and takes the walls and the rocks away. No random numbers of the course.
///
/// Everything is measured in the units of the picture (1456 x 816, y points down); `place` changes them to the node.
final class SpaceDebrisItem: BackgroundItem {
    let element = BackgroundElement.spaceDebris

    // The path. Times are seconds after the start of the scene.
    private let comesIn: CGFloat = 2.2
    private let isGone: CGFloat = 23.6
    private let middle: CGFloat = 12                 // the loose pieces are at their place in the picture at this time
    private let unit: CGFloat = 0.002436             // one unit of the picture, as a part of the scene height
    private let direction: CGFloat = 38 * .pi / 180  // it moves down to the left at this angle
    private let pathStart: CGFloat = 1.333           // of the scene height, from the center of the path ...
    private let pathLength: CGFloat = 4.513          // ... and the length of the path
    private let pathCenterY: CGFloat = 0.58          // of the scene height
    private let turn: (from: CGFloat, by: CGFloat) = (50.7 * .pi / 180, 14 * .pi / 180)
    private let z: CGFloat = -0.2                    // in front of the ridges, behind the mothership (-0.05) and the walls
    private let edgeStrength: CGFloat = 0.9          // the dark edge of the white ship
    private let crashDim: CGFloat = 0.6              // how much darker the scene gets behind the result screen

    // Two large pieces hit each other.
    private let hitTime: CGFloat = 10.2
    private let hitPoint = CGPoint(x: 762, y: 570)
    private struct Hit {
        let place: CGPoint, before: CGVector, after: CGVector, turnBefore: CGFloat, turnAfter: CGFloat
    }
    private let hits: [Int: Hit] = [
        8: Hit(place: CGPoint(x: 786, y: 572), before: CGVector(dx: -17, dy: -5), after: CGVector(dx: 13, dy: 3),
               turnBefore: 0.18, turnAfter: -0.42),
        15: Hit(place: CGPoint(x: 738, y: 568), before: CGVector(dx: 20, dy: 8), after: CGVector(dx: -9, dy: 10),
                turnBefore: -0.25, turnAfter: 0.6)
    ]

    private let picture = CGSize(width: 1456, height: 816)
    private let hullCenter = CGPoint(x: 495, y: 390)      // the node turns around this point

    private struct Speck {
        let node: SKSpriteNode
        let offset, life, length, lane, alpha, wobble: CGFloat
    }
    private struct Spark {
        let node: SKSpriteNode
        let offset, life, pause, start, speed, angle: CGFloat
    }
    private struct Mote {
        let node: SKSpriteNode
        let x, speed: CGFloat
    }

    private var root: SKNode?                 // the debris
    private var screen: SKNode?               // the motes and the dark spots behind the texts
    private var glowTexture: SKTexture?
    private var isPrepared = false
    private var dust: SKSpriteNode?
    private var specks: [Speck] = []
    private var sparks: [Spark] = []
    private var hitSparks: [SKSpriteNode] = []
    private var small: [SKSpriteNode] = []
    private var large: [SKSpriteNode] = []
    private var motes: [Mote] = []
    private var textShade: SKSpriteNode?
    private var scoreShade: SKSpriteNode?
    private var crashShade: SKSpriteNode?
    private let flowTime = SKUniform(name: "u_flow", float: 0)
    private var lastTime: CGFloat = 0
    private var extraTime: CGFloat = 0        // the light still flows after a crash, when the run time stands still
    private(set) var shipCover: CGFloat = 0

    /// 60 fixed numbers from 0 to 1: every piece takes its values from them, so it looks the same in each run.
    private let numbers: [CGFloat] = {
        var random = FixedNumbers(seed: 7)
        return (0..<60).map { _ in random.next() }
    }()

    // MARK: - Building

    func remove() {
        root?.removeFromParent()
        screen?.removeFromParent()
        root = nil
        screen = nil
        dust = nil
        textShade = nil
        scoreShade = nil
        crashShade = nil
        specks.removeAll()
        sparks.removeAll()
        hitSparks.removeAll()
        small.removeAll()
        large.removeAll()
        motes.removeAll()
        isPrepared = false
        shipCover = 0
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        let root = SKNode(), screen = SKNode()
        root.zPosition = z
        root.isHidden = true
        screen.isHidden = true
        layers.scene.addChild(root)
        layers.scene.addChild(screen)
        self.root = root
        self.screen = screen
        glowTexture = layers.glowTexture
    }

    func reset(_ world: BackgroundWorld) { hide() }

    func start(_ world: BackgroundWorld) {
        hide()
        // The pictures are loaded at the start of the run, long before the debris comes.
        if world.debrisTime != nil { prepare(world) }
    }

    private func hide() {
        root?.isHidden = true
        screen?.isHidden = true
        shipCover = 0
        lastTime = 0
        extraTime = 0
    }

    /// Makes all nodes one time, when a run needs them.
    private func prepare(_ world: BackgroundWorld) {
        guard !isPrepared, let root, let screen else { return }
        isPrepared = true
        let light = SKTexture(imageNamed: "debrisLight"), hull = SKTexture(imageNamed: "debrisHull")
        let dustTexture = SKTexture(imageNamed: "debrisDust"), pieces = SKTexture(imageNamed: "debrisPieces")
        SKTexture.preload([light, hull, dustTexture, pieces]) {}

        // Warm light in the space around it.
        let aura = SKSpriteNode(texture: glowTexture, size: CGSize(width: 1120, height: 1120))
        aura.color = UIColor(red: 1, green: 0.74, blue: 0.52, alpha: 1)
        aura.colorBlendFactor = 1
        aura.alpha = 0.2
        aura.position = place(CGPoint(x: 685, y: 450))
        aura.zPosition = -0.01
        root.addChild(aura)

        let lightNode = SKSpriteNode(texture: light, size: picture)
        lightNode.position = place(CGPoint(x: 728, y: 408))
        lightNode.shader = SKShader(source: SpaceDebrisArt.flowShader, uniforms: [flowTime])
        root.addChild(lightNode)

        var random = FixedNumbers(seed: 77)
        let speckColors = [UIColor(red: 1, green: 0.957, blue: 0.839, alpha: 1), UIColor(red: 1, green: 0.839, blue: 0.627, alpha: 1),
                           UIColor(red: 0.839, green: 0.925, blue: 0.886, alpha: 1), UIColor(red: 1, green: 0.69, blue: 0.431, alpha: 1)]
        for i in 0..<420 {
            let life = 5 + 8 * random.next(), offset = random.next() * 40, length = 300 + 520 * random.next()
            let lane = (random.next() + random.next() - 1) * 1.25, alpha = 0.35 + 0.6 * random.next()
            let r = random.next()
            let side = 1.2 + 2.6 * r * r * r, wobble = 1 + 3 * random.next()
            let node = SKSpriteNode(color: speckColors[min(3, Int(random.next() * 4))], size: CGSize(width: side, height: side * 0.7))
            node.zPosition = 0.01 + CGFloat(i) * 0.00001
            root.addChild(node)
            specks.append(Speck(node: node, offset: offset, life: life, length: length, lane: lane, alpha: alpha, wobble: wobble))
        }

        let hullNode = SKSpriteNode(texture: hull, size: CGSize(width: 180, height: 330))
        hullNode.position = place(CGPoint(x: 495, y: 385))
        hullNode.zPosition = 0.02
        root.addChild(hullNode)

        let dustNode = SKSpriteNode(texture: dustTexture, size: picture)
        dustNode.zPosition = 0.03
        root.addChild(dustNode)
        dust = dustNode

        let atlas = SpaceDebrisArt.atlasSize
        func piece(_ v: [CGFloat], z: CGFloat) -> SKSpriteNode {
            // The rows count y from the top of the picture, SpriteKit from the bottom.
            let rect = CGRect(x: v[0] / atlas.width, y: 1 - (v[1] + v[3]) / atlas.height,
                              width: v[2] / atlas.width, height: v[3] / atlas.height)
            let node = SKSpriteNode(texture: SKTexture(rect: rect, in: pieces), size: CGSize(width: v[2] / 2, height: v[3] / 2))
            node.zPosition = z
            root.addChild(node)
            return node
        }
        for (i, row) in SpaceDebrisArt.smallPieces.enumerated() { small.append(piece(row, z: 0.04 + CGFloat(i) * 0.00001)) }
        for (i, row) in SpaceDebrisArt.largePieces.enumerated() { large.append(piece(row, z: 0.06 + CGFloat(i) * 0.0001)) }

        let sparkTexture = Self.sparkTexture()
        func spark(z: CGFloat) -> SKSpriteNode {
            let node = SKSpriteNode(texture: sparkTexture, size: CGSize(width: 10, height: 2))
            node.colorBlendFactor = 1
            node.zPosition = z
            node.isHidden = true
            root.addChild(node)
            return node
        }
        for i in 0..<110 {
            let offset = random.next() * 30, life = 1.1 + 1.7 * random.next(), pause = 1.6 + 4 * random.next()
            let start = random.next(), speed = 90 + 190 * random.next(), angle = (random.next() - 0.5) * 1.1
            sparks.append(Spark(node: spark(z: 0.05 + CGFloat(i) * 0.00001), offset: offset, life: life, pause: pause,
                                start: start, speed: speed, angle: angle))
        }
        for i in 0..<46 { hitSparks.append(spark(z: 0.08 + CGFloat(i) * 0.00001)) }

        // Small, faint lines that pass by: without the walls they show how fast the ship is.
        let w = world.size.width, h = world.size.height
        for i in 0..<34 {
            let r = numbers[(i * 13 + 5) % 60]
            let speed = 60 + 260 * r * r
            let node = SKSpriteNode(color: UIColor(red: 0.88, green: 0.87, blue: 0.94, alpha: 1),
                                    size: CGSize(width: 1 + speed / 38, height: 0.65 + 1.1 * numbers[(i * 5 + 1) % 60]))
            node.position.y = numbers[(i * 7 + 3) % 60] * h
            node.zPosition = z - 0.02
            screen.addChild(node)
            motes.append(Mote(node: node, x: numbers[i] * (w + 60), speed: speed))
        }
        // The texts are white and the light is pale: a soft dark spot between them.
        func shade(_ size: CGSize, _ position: CGPoint) -> SKSpriteNode {
            let node = SKSpriteNode(texture: glowTexture, size: size)
            node.color = UIColor(red: 0.05, green: 0.04, blue: 0.09, alpha: 1)
            node.colorBlendFactor = 1
            node.alpha = 0
            node.position = position
            node.zPosition = z + 0.11
            screen.addChild(node)
            return node
        }
        textShade = shade(CGSize(width: w * 0.85, height: h * 0.8), CGPoint(x: w / 2, y: h / 2))
        scoreShade = shade(CGSize(width: 420, height: 190), CGPoint(x: w - 130, y: h - 45))
        // After a crash the whole scene gets darker behind the result screen.
        let dark = SKSpriteNode(color: UIColor(red: 0.05, green: 0.04, blue: 0.09, alpha: 1), size: CGSize(width: w + 60, height: h + 60))
        dark.alpha = 0
        dark.position = CGPoint(x: w / 2, y: h / 2)
        dark.zPosition = z + 0.1
        screen.addChild(dark)
        crashShade = dark
    }

    /// A thin wedge with its point at the right side.
    private static func sparkTexture() -> SKTexture {
        let size = CGSize(width: 32, height: 8)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: size.width, y: size.height / 2))
            path.addLine(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: size.width * 0.1, y: size.height))
            path.close()
            UIColor.white.setFill()
            path.fill()
        }
        return SKTexture(image: image)
    }

    // MARK: - Every frame

    func update(_ world: BackgroundWorld) {
        guard let time = world.debrisTime, time > -0.4, time < 27, let root, let screen else {
            if root?.isHidden == false || screen?.isHidden == false { hide() }
            return
        }
        prepare(world)
        if time == lastTime { extraTime += world.dt }
        lastTime = time
        let flow = time + 5 + extraTime
        let w = world.size.width, h = world.size.height

        let open = DebrisPassage.smooth(time, -0.4, 2.4) * (1 - DebrisPassage.smooth(time, 23.4, 25.6))
        screen.isHidden = false
        for mote in motes {
            let range = w + 60
            mote.node.position.x = w + 20 - (mote.x + flow * mote.speed).truncatingRemainder(dividingBy: range)
            mote.node.alpha = 0.34 * open
        }

        root.isHidden = time < comesIn || time > isGone
        shipCover = edgeStrength * DebrisPassage.smooth(time, 7, 10) * (1 - DebrisPassage.smooth(time, 20, 23))
        let isNear = DebrisPassage.smooth(time, 3, 5) * (1 - DebrisPassage.smooth(time, 20, 23))
        textShade?.alpha = 0.75 * world.middleTextStrength * isNear
        scoreShade?.alpha = 0.5 * isNear
        crashShade?.alpha = crashDim * DebrisPassage.smooth(extraTime, 0, 0.8)
        guard !root.isHidden else { return }

        let part = (time - comesIn) / (isGone - comesIn)
        let along = (pathStart - pathLength * part) * h
        root.position = CGPoint(x: w / 2 + cos(direction) * along, y: h * pathCenterY + sin(direction) * along)
        root.zRotation = turn.from + turn.by * part
        root.setScale(unit * h * (0.94 + 0.12 * part))
        flowTime.floatValue = Float(flow)

        // The small dust spreads out.
        let spread = 1 + 0.16 * (part - 0.5)
        dust?.setScale(spread)
        dust?.position = place(CGPoint(x: 560 + (728 - 560) * spread, y: 400 + (408 - 400) * spread))

        let t = time - middle
        updateSpecks(flow)
        updateSmallPieces(t)
        updateSparks(flow)
        updateLargePieces(time, t)
        updateHitSparks(time - hitTime)
    }

    /// Fine dust that streams along the tail.
    private func updateSpecks(_ flow: CGFloat) {
        for s in specks {
            let f = ((flow + s.offset) / s.life).truncatingRemainder(dividingBy: 1)
            s.node.position = place(Tail.point(lane: s.lane, distance: 20 + f * s.length))
            s.node.alpha = min(1, sin(.pi * f) * s.alpha * (0.75 + 0.25 * sin(flow * s.wobble + s.offset)))
            s.node.zRotation = -(s.wobble * flow * 0.5 + s.offset)
        }
    }

    /// The small pieces: each one leaves the hull and turns.
    private func updateSmallPieces(_ t: CGFloat) {
        for (i, node) in small.enumerated() {
            let row = SpaceDebrisArt.smallPieces[i]
            func r(_ k: Int) -> CGFloat { numbers[(i * k + k) % 60] }
            let speed = (12 + 26 * r(7)) * min(1, 60 / (row[6] + 20) + 0.45)
            let angle = Tail.direction(x: row[4], y: row[5]) + (r(11) - 0.5) * 0.5
            let x = row[4] + cos(angle) * speed * t
            let y = row[5] + sin(angle) * speed * t + (r(17) - 0.5) * 5 * t
            // Behind the hull there is nothing to see.
            node.isHidden = x > 425 && x < 552 && y > 240 && y < 535
            if node.isHidden { continue }
            let spin = (r(13) < 0.5 ? -1 : 1) * (0.35 + 1.5 * r(19))
            node.alpha = row[4] > 570 ? min(max((x - 560) / 50, 0), 1) : 1
            node.position = place(CGPoint(x: x, y: y))
            node.zRotation = -spin * t
            node.yScale = 0.72 + 0.28 * cos(spin * 1.3 * t)
        }
    }

    /// The large pieces: the dark ones are near and move against the tail, the others move with it.
    private func updateLargePieces(_ time: CGFloat, _ t: CGFloat) {
        for (i, node) in large.enumerated() {
            if let hit = hits[i] {
                let dt = time - hitTime
                let v = dt < 0 ? hit.before : hit.after
                node.position = place(CGPoint(x: hit.place.x + v.dx * dt, y: hit.place.y + v.dy * dt))
                node.zRotation = -(dt < 0 ? hit.turnBefore : hit.turnAfter) * dt
                continue
            }
            let row = SpaceDebrisArt.largePieces[i]
            let width = row[2] / 2, height = row[3] / 2
            let isBig = width * height > 4500
            let spin = (numbers[i] < 0.5 ? -1 : 1) * (0.10 + 0.30 * numbers[i + 22]) * (width > 90 ? 0.75 : 1.35)
            let speed = isBig ? -13 : 11 + 9 * numbers[i + 30]
            let away = atan2(row[5] - 430, row[4] - 640)
            // The piece in front of the hull moves away from it, not into it.
            let side: CGFloat = row[4] < 420 ? -0.45 : 1
            node.position = place(CGPoint(x: row[4] + cos(away) * 8 * t + speed * (isBig ? 0.93 : 0.9) * t * side,
                                          y: row[5] + sin(away) * 9 * t + speed * 0.34 * t))
            node.zRotation = -spin * t
        }
    }

    /// Sparks from the broken side of the hull.
    private func updateSparks(_ flow: CGFloat) {
        for s in sparks {
            let t = (flow + s.offset).truncatingRemainder(dividingBy: s.life + s.pause)
            s.node.isHidden = t > s.life
            if s.node.isHidden { continue }
            let y = 305 + 225 * s.start, f = t / s.life
            let angle = Tail.direction(x: 620, y: y) + s.angle, way = s.speed * (t - 0.16 * t * t)
            draw(s.node, at: CGPoint(x: 556 + cos(angle) * way, y: y + sin(angle) * way + 6 * t * t), angle: angle,
                 length: 5 + 13 * (1 - f), width: 2.4 * (1 - f) + 0.6, age: f)
        }
    }

    /// The burst when the two large pieces hit each other.
    private func updateHitSparks(_ t: CGFloat) {
        for (i, node) in hitSparks.enumerated() {
            func r(_ k: Int) -> CGFloat { numbers[(i * k + 3) % 60] }
            let life = 0.5 + 0.8 * r(17)
            node.isHidden = t <= 0 || t > life
            if node.isHidden { continue }
            let f = t / life, angle = r(7) * 2 * .pi, way = (12 + 200 * r(13) * r(13)) * (1 - t * 0.3) * t
            draw(node, at: CGPoint(x: hitPoint.x + cos(angle) * way, y: hitPoint.y + sin(angle) * way), angle: angle,
                 length: 2 + 6 * r(23) * (1 - f), width: 1.5 * (1 - f) + 0.6, age: f)
        }
    }

    private static let sparkColors = [UIColor(red: 1, green: 0.84, blue: 0.47, alpha: 1), UIColor(red: 1, green: 0.52, blue: 0.17, alpha: 1),
                                      UIColor(red: 0.81, green: 0.28, blue: 0.13, alpha: 1)]

    /// `age` is 0...1: a spark starts yellow, gets orange and goes out dark red.
    private func draw(_ node: SKSpriteNode, at point: CGPoint, angle: CGFloat, length: CGFloat, width: CGFloat, age: CGFloat) {
        node.position = place(point)
        node.zRotation = -angle
        node.size = CGSize(width: length, height: width)
        node.color = Self.sparkColors[age < 0.18 ? 0 : age < 0.55 ? 1 : 2]
        node.alpha = 0.95 * (1 - age * age)
    }

    /// From the picture (y down) to the node (y up, the hull in the middle).
    private func place(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - hullCenter.x, y: hullCenter.y - p.y) }
}

/// The shape of the tail in the picture: where the light flows. The shader in `SpaceDebrisArt` uses the same numbers.
private enum Tail {
    private static let origin = CGPoint(x: 500, y: 390)
    private static let angle: CGFloat = 19.7 * .pi / 180
    private static let c = cos(angle), s = sin(angle)

    /// Half the width of the light at a distance from the hull.
    private static func width(_ d: CGFloat) -> CGFloat { 26 + 140 * exp(-d / 330) }

    /// A point on one line of the flow: lane -1...1 is from one side of the light to the other.
    static func point(lane: CGFloat, distance d: CGFloat) -> CGPoint {
        let v = lane * width(d), u = d + 60
        return CGPoint(x: origin.x + c * u - s * v, y: origin.y + s * u + c * v)
    }

    /// The direction of the flow at a point of the picture.
    static func direction(x: CGFloat, y: CGFloat) -> CGFloat {
        let dx = x - origin.x, dy = y - origin.y
        let d = dx * c + dy * s - 60, v = -dx * s + dy * c
        let lane = min(max(v / width(max(0, d)), -1.6), 1.6)
        var result = angle
        if d > 0 { result += atan(lane * (width(d + 10) - width(d)) / 10) }
        if abs(lane) > 1 { result += lane > 0 ? 0.25 : -0.25 }
        return result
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
