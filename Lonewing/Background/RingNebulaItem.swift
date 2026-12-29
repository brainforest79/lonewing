import SpriteKit
import UIKit

/// The Ring Nebula (background element `.ringNebula`). W, H = scene width and height. Not a drifter: its position
/// comes from the distance of the run (D = points to the place), so it passes one time, at the place RING NEBULA.
/// A tilted, squashed disc with five turning sprites (four bands of threads and the small squares), and a few stars
/// that do not turn. Always created; the textures are drawn the first time it is shown.
/// No random numbers (see `RingNebulaArt`).
final class RingNebulaItem: BackgroundItem {
    let element = BackgroundElement.ringNebula

    private let ringNebulaX: CGFloat = 0.62             // of W: x when D = 0 ...
    private let ringNebulaSpeed: CGFloat = 0.055        // ... and how much x follows D
    private let ringNebulaY: CGFloat = 0.53             // of H
    private let ringNebulaVerticalFactor: CGFloat = 0.015
    private let ringNebulaZ: CGFloat = -0.79
    private let ringNebulaTilt: CGFloat = 28 * .pi / 180  // zRotation of the disc ...
    private let ringNebulaSquash: CGFloat = 0.77          // ... and its yScale: the ring is an ellipse

    private var ringNode: SKNode?
    private var ringSprites: [SKSpriteNode] = []          // 4 thread bands, then the squares (they turn slowly)
    private var ringCenterStar: SKShapeNode?
    private var ringNebulaShown = BackgroundElement.ringNebula.isShown
    private var ringNebulaNear: CGFloat = 0               // 0...1: how much the sky has the color of the nebula
    private var ringNebulaPreviewD: CGFloat?              // the preview in the state .ready: D, counted down by the scroll
    /// How much of the ship is in front of the ring (the edge itself is set by the scene).
    private(set) var shipCover: CGFloat = 0

    func remove() {
        ringNode?.removeFromParent()      // not a drifter: its sprites and stars go with it
        ringNode = nil
        ringSprites.removeAll()
        ringCenterStar = nil
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        ringNebulaShown = element.isShown
        let h = world.size.height
        let node = SKNode()
        node.zPosition = ringNebulaZ
        node.isHidden = true

        // The parent makes the ellipse, so a turning sprite follows it.
        let disc = SKNode()
        disc.zRotation = ringNebulaTilt
        disc.yScale = ringNebulaSquash
        node.addChild(disc)
        for (index, side) in RingNebulaArt.spriteSides.enumerated() {
            let sprite = SKSpriteNode(color: .clear, size: CGSize(width: CGFloat(side) * h, height: CGFloat(side) * h))
            sprite.zPosition = 0.001 * CGFloat(index)
            disc.addChild(sprite)
            ringSprites.append(sprite)
        }

        // A soft light behind the star in the middle, then the stars (white, 8 points, the first one straight up).
        let glow = SKSpriteNode(texture: layers.glowTexture, size: CGSize(width: 0.10 * h, height: 0.10 * h))
        glow.color = UIColor(red: 0.75, green: 0.90, blue: 0.95, alpha: 1)
        glow.colorBlendFactor = 1
        glow.alpha = 0.35
        glow.zPosition = 0.005
        node.addChild(glow)
        for (index, star) in RingNebulaArt.stars.enumerated() {
            let radius = CGFloat(star.radius) * h
            let path = CGMutablePath()
            for k in 0..<8 {
                let angle = CGFloat.pi / 2 + CGFloat(k) * CGFloat.pi / 4
                let r = k % 2 == 0 ? radius : 0.22 * radius
                let point = CGPoint(x: r * cos(angle), y: r * sin(angle))
                if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            let shape = SKShapeNode(path: path)
            shape.fillColor = .white
            shape.strokeColor = .clear
            shape.lineWidth = 0
            shape.alpha = CGFloat(star.alpha)
            shape.position = CGPoint(x: CGFloat(star.x) * h, y: CGFloat(star.y) * h)
            shape.zPosition = 0.006
            node.addChild(shape)
            if index == 0 { ringCenterStar = shape }
        }
        layers.scene.addChild(node)
        ringNode = node
        if ringNebulaShown { prepareRingNebula(height: world.size.height) }
    }

    func applyToggle(_ world: BackgroundWorld) {
        // The Ring Nebula: turned on, it goes past one time (the preview); turned off, it is gone.
        if element.isShown != ringNebulaShown {
            ringNebulaShown = element.isShown
            if ringNebulaShown {
                prepareRingNebula(height: world.size.height)
                ringNebulaPreviewD = 0
            } else {
                ringNebulaPreviewD = nil
            }
        }
    }

    /// Draws the five textures the first time (and again when H changes) and gives them to the sprites.
    private func prepareRingNebula(height: CGFloat) {
        guard height > 1, ringSprites.count == 5 else { return }
        let textures = RingNebulaArt.textures(height: height)
        for (sprite, texture) in zip(ringSprites, textures) { sprite.texture = texture }
    }

    /// The position comes only from the distance (D = the points to the place), so there is no timer. Sets
    /// `ringNebulaNear` for the colors of the sky and `shipCover` for the edge of the ship.
    func update(_ world: BackgroundWorld) {
        let scrolled = world.scrolled
        shipCover = 0
        guard let node = ringNode, ringSprites.count == 5 else { ringNebulaNear = 0; return }
        func hide() {
            node.isHidden = true
            ringNebulaNear = 0
        }
        guard ringNebulaShown, world.mode != .sprint else {
            ringNebulaPreviewD = nil
            hide()
            return
        }
        let d: CGFloat
        if world.isReady {
            // Only the preview (the toggle was just turned on) shows the nebula in this state.
            guard let preview = ringNebulaPreviewD else { hide(); return }
            d = preview - scrolled
            ringNebulaPreviewD = d
        } else {
            ringNebulaPreviewD = nil
            guard let ly = journeyPlaces.first(where: { $0.name == "RING NEBULA" })?.lightYears else { hide(); return }
            d = (CGFloat(world.mode.meters(forLightYears: ly)) - world.distance) * CourseRules.metersPerPoint
        }

        let w = world.size.width, h = world.size.height
        let x = ringNebulaX * w + ringNebulaSpeed * d
        let y = ringNebulaY * h - ringNebulaVerticalFactor * (world.shipPosition.y - h / 2)
        let scale = 1 + 0.35 * (0.62 - x / w)
        let time = -d / 900 + 12   // the slow turning; it stops in a pause, because the scroll stops

        // The sky is ready before the nebula comes in.
        func f(_ v: CGFloat) -> CGFloat {
            let c = min(max(v, 0), 1)
            return c * c * (3 - 2 * c)
        }
        ringNebulaNear = f((w + 1.1 * h - x) / (0.6 * h)) * f((x + 1.25 * h) / (0.6 * h))
        if let preview = ringNebulaPreviewD, preview < 0, ringNebulaNear == 0, x < w / 2 {
            ringNebulaPreviewD = nil   // the preview has passed on the left side
        }

        let hidden = x > w + 0.6 * h || x < -0.75 * h
        node.isHidden = hidden
        if hidden { return }
        node.position = CGPoint(x: x, y: y)
        node.setScale(scale)
        for (sprite, turn) in zip(ringSprites, RingNebulaArt.turns) { sprite.zRotation = CGFloat(turn) * time }
        ringCenterStar?.setScale(1 + 0.12 * sin(1.8 * time))

        // The milestone and medal texts in the middle stay readable.
        let text = world.middleTextStrength * min(max((0.45 * h * scale + 190 - abs(x - w / 2)) / 40, 0), 1)
        node.alpha = 1 - 0.55 * text

        // The ship is white and the ring is bright: a dark edge on the ship in front of the ring.
        var vx = (world.shipPosition.x - x) / (scale * h)
        var vy = (world.shipPosition.y - y) / (scale * h)
        let c = cos(ringNebulaTilt), s = sin(ringNebulaTilt)
        (vx, vy) = (vx * c + vy * s, -vx * s + vy * c)   // turned by -28 degrees
        vy /= ringNebulaSquash
        let rho = (vx * vx + vy * vy).squareRoot() / 0.24
        func clamp01(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        shipCover = 0.8 * clamp01((rho - 0.65) / 0.15) * clamp01((1.4 - rho) / 0.15) * node.alpha
    }

    /// The sky has the color of the center of the nebula; the ridges and the edge line of the walls and rocks get
    /// it too (the edge not in ECLIPSE: the scene decides that).
    func tint(_ target: BackgroundTintTarget, style: BackgroundStyle) -> BackgroundTint? {
        guard ringNebulaNear > 0 else { return nil }
        switch target {
        case .sky:
            return BackgroundTint(color: UIColor(hue: 0.536, saturation: 0.60, brightness: style == .nightSky ? 0.19 : 0.30, alpha: 1),
                                  strength: ringNebulaNear)
        case .ridge(let layerBrightness):
            let brightness = layerBrightness * (style == .nightSky ? 1.0 : 0.80)
            return BackgroundTint(color: UIColor(hue: 0.536, saturation: 0.55, brightness: brightness, alpha: 1),
                                  strength: ringNebulaNear)
        case .edge:
            return BackgroundTint(color: UIColor(hue: 0.536, saturation: 0.35, brightness: 0.28, alpha: 1),
                                  strength: ringNebulaNear)
        }
    }
}
