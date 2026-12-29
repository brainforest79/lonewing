import SpriteKit
import UIKit

/// The solar eclipse (background element `.solarEclipse`; NOT the level ECLIPSE): a parent disc (a drifter) with two
/// pale rings, a dark moon and a diamond as children. No random numbers, so the Versus course stays the same.
/// Always created; the toggle only sets isHidden.
/// D = diameter, R = D / 2, W = scene width. Everything moves from the parent's x position, so there is no timer
/// and no saved state.
final class SolarEclipseItem: BackgroundItem {
    let element = BackgroundElement.solarEclipse

    private let solarEclipseDiameter: CGFloat = 0.42      // D, of the scene height
    private let solarEclipseCenterY: CGFloat = 0.55       // of the scene height
    private let solarEclipseStartX: CGFloat = 0.72        // of W
    private let solarEclipseSpeedFactor: CGFloat = 0.02   // fraction of the scroll speed
    private let solarEclipseVerticalFactor: CGFloat = 0.015
    private let solarEclipseZ: CGFloat = -0.765
    private let solarEclipseFullA: CGFloat = 0.585        // of W: the sun is fully covered between a and b
    private let solarEclipseFullB: CGFloat = 0.515        // of W
    private let solarEclipseSlide: CGFloat = 0.11         // of W: the moon's way in and out
    private let solarEclipseAngle: CGFloat = 0.35         // radians: the moon's line (y up), from the upper right

    private var solarEclipseNode: SKSpriteNode?           // the parent: a white disc
    private var solarEclipseOuter: SKSpriteNode?          // outer pale ring
    private var solarEclipseInner: SKSpriteNode?          // inner pale ring
    private var solarEclipseMoon: SKSpriteNode?
    private var solarEclipseDiamond: SKSpriteNode?
    private var drift: BackgroundDrift?
    private var solarEclipseShown = BackgroundElement.solarEclipse.isShown
    /// The same as the sun's cover (the edge itself is set by the scene).
    private(set) var shipCover: CGFloat = 0

    func remove() {
        solarEclipseNode?.removeFromParent()   // the parts go with it
        drift = nil
        solarEclipseNode = nil
        solarEclipseOuter = nil
        solarEclipseInner = nil
        solarEclipseMoon = nil
        solarEclipseDiamond = nil
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        solarEclipseShown = element.isShown
        let d = world.size.height * solarEclipseDiameter
        func disc(_ diameter: CGFloat, z: CGFloat) -> SKSpriteNode {
            let node = SKSpriteNode(texture: BackgroundTextures.disc(diameter: diameter), size: CGSize(width: diameter, height: diameter))
            node.zPosition = z
            return node
        }

        let parent = disc(d, z: solarEclipseZ)
        parent.colorBlendFactor = 1   // its color changes (see update)
        parent.color = .white
        parent.position = CGPoint(x: world.size.width * solarEclipseStartX, y: world.size.height * solarEclipseCenterY)
        parent.isHidden = !solarEclipseShown || world.isEclipse

        let outer = disc(d * 1.5, z: -0.008)
        outer.alpha = 0
        let inner = disc(d * 1.22, z: -0.005)
        inner.alpha = 0
        let moon = disc(d * 0.94, z: 0.003)
        moon.colorBlendFactor = 1
        moon.alpha = 0
        let diamond = SKSpriteNode(color: .white, size: CGSize(width: 1, height: 1))
        diamond.zRotation = .pi / 4
        diamond.zPosition = 0.006
        diamond.isHidden = true
        for part in [outer, inner, moon, diamond] { parent.addChild(part) }
        layers.scene.addChild(parent)

        drift = BackgroundDrift(node: parent, speedFactor: solarEclipseSpeedFactor, baseY: parent.position.y,
                                verticalFactor: solarEclipseVerticalFactor)
        solarEclipseNode = parent
        solarEclipseOuter = outer
        solarEclipseInner = inner
        solarEclipseMoon = moon
        solarEclipseDiamond = diamond
    }

    func applyToggle(_ world: BackgroundWorld) {
        // The solar eclipse: only isHidden changes. Turned on, it starts at its place again (it may be off the screen).
        if element.isShown != solarEclipseShown {
            solarEclipseShown = element.isShown
            solarEclipseNode?.isHidden = !solarEclipseShown || world.isEclipse
            if solarEclipseShown { solarEclipseNode?.position.x = world.size.width * solarEclipseStartX }
        }
    }

    /// Everything here comes from the parent's x position: the moon slides in from the upper right, covers the disc
    /// between a and b, and leaves to the lower left.
    func update(_ world: BackgroundWorld) {
        drift?.advance(world)
        guard let parent = solarEclipseNode, let outer = solarEclipseOuter, let inner = solarEclipseInner,
              let moon = solarEclipseMoon, let diamond = solarEclipseDiamond else { return }
        let hidden = !solarEclipseShown || world.isEclipse   // the rocks are white in the level ECLIPSE
        parent.isHidden = hidden
        shipCover = 0
        if hidden { return }

        func clamp(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        let w = world.size.width
        let d = parent.size.width
        let r = d / 2
        let x = parent.position.x

        // The moon's offset along its line.
        let t: CGFloat
        if x > solarEclipseFullA * w { t = (x - solarEclipseFullA * w) / (solarEclipseSlide * w) }
        else if x < solarEclipseFullB * w { t = (x - solarEclipseFullB * w) / (solarEclipseSlide * w) }
        else { t = 0 }
        let sign: CGFloat = t > 0 ? 1 : (t < 0 ? -1 : 0)
        let offset = sign * 1.05 * d * t * t
        let direction = CGPoint(x: cos(solarEclipseAngle), y: sin(solarEclipseAngle))
        let distance = abs(offset)
        moon.position = CGPoint(x: offset * direction.x, y: offset * direction.y)
        moon.alpha = clamp((1.5 - distance / d) / 0.5)
        moon.color = BackgroundColors.blend(world.skyColor, .black, 0.54)   // follows the color of the world

        let total = clamp(1 - distance / (0.25 * d))
        outer.alpha = 0.09 * total
        inner.alpha = 0.13 * total
        outer.setScale(0.86 + 0.14 * total)
        inner.setScale(0.86 + 0.14 * total)

        // The diamond: a bright bead on the edge away from the moon, only just before and after the full cover.
        let bead = clamp(1 - abs(distance - 0.04 * d) / (0.04 * d))
        diamond.isHidden = bead <= 0
        let halfDiagonal = 0.12 * d * bead
        diamond.size = CGSize(width: halfDiagonal * sqrt(2), height: halfDiagonal * sqrt(2))
        diamond.position = CGPoint(x: -sign * 0.97 * r * direction.x, y: -sign * 0.97 * r * direction.y)

        // The milestone and medal texts are white: the disc gets dim while one shows, near the middle.
        let near = clamp((r + 190 - abs(x - w / 2)) / 40)
        let dim = world.middleTextStrength * near * (0.75 - 0.4 * total)
        parent.color = BackgroundColors.blend(.white, world.skyColor, dim)   // not the alpha: the disc would show through the moon
        diamond.alpha = 1 - dim

        // The ship: an edge while it is in front of the bright disc, not in front of the dark moon.
        let shipX = world.shipPosition.x, shipY = world.shipPosition.y
        let d1 = hypot(shipX - x, shipY - parent.position.y)
        let d2 = hypot(shipX - (x + moon.position.x), shipY - (parent.position.y + moon.position.y))
        shipCover = clamp((r + 16 - d1) / 16) * (1 - clamp((0.47 * d - d2) / 16)) * (1 - total) * (1 - dim)
    }
}
