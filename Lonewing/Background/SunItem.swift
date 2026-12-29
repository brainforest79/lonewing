import SpriteKit
import UIKit

/// The sun (background element `.sun`) and the light disc over the rocks. A drifter. No random numbers here,
/// so the Versus course stays the same. Both are always created; the toggle only sets isHidden.
/// All values in one place; sizes are fractions of the scene size.
final class SunItem: BackgroundItem {
    let element = BackgroundElement.sun

    private let sunDiameter: CGFloat = 0.37        // of the scene height
    private let sunCenterY: CGFloat = 0.55         // of the scene height
    private let sunStartX: CGFloat = 0.75          // of the scene width
    private let sunSpeedFactor: CGFloat = 0.02     // fraction of the scroll speed
    private let sunVerticalFactor: CGFloat = 0.015 // how much it follows the ship's height
    private let sunZ: CGFloat = -0.75              // behind the ridges (-0.5 and up)
    // The light over the rocks: a second disc at the sun's position, above the rock fill (3), below the orange
    // line of a large rock (3.2) and the "!" (3.3). On the sun it is invisible; on a rock it makes a pale circle.
    private let sunLightRatio: CGFloat = 0.565     // of the sun's diameter
    private let sunLightAlpha: CGFloat = 0.6
    private let sunLightZ: CGFloat = 3.1

    private var sunNode: SKSpriteNode?
    private var sunLight: SKSpriteNode?
    private var drift: BackgroundDrift?
    private var sunShown = BackgroundElement.sun.isShown
    /// How much of the ship is in front of the sun (the edge itself is set by the scene).
    private(set) var shipCover: CGFloat = 0

    func remove() {
        sunNode?.removeFromParent()
        drift = nil
        sunLight?.removeFromParent()
        sunLight = nil
        sunNode = nil
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        sunShown = element.isShown
        let diameter = world.size.height * sunDiameter
        let hidden = !sunShown || world.isEclipse

        let sun = SKSpriteNode(texture: BackgroundTextures.disc(diameter: diameter), size: CGSize(width: diameter, height: diameter))
        sun.zPosition = sunZ
        sun.position = CGPoint(x: world.size.width * sunStartX, y: world.size.height * sunCenterY)
        sun.isHidden = hidden
        layers.scene.addChild(sun)
        drift = BackgroundDrift(node: sun, speedFactor: sunSpeedFactor, baseY: sun.position.y, verticalFactor: sunVerticalFactor)
        sunNode = sun

        let lightDiameter = diameter * sunLightRatio
        let light = SKSpriteNode(texture: BackgroundTextures.disc(diameter: lightDiameter), size: CGSize(width: lightDiameter, height: lightDiameter))
        light.zPosition = sunLightZ
        light.alpha = sunLightAlpha
        light.position = sun.position
        light.isHidden = hidden
        layers.scene.addChild(light)
        sunLight = light
    }

    func applyToggle(_ world: BackgroundWorld) {
        // Same for the sun: only isHidden changes (update applies it to the sun and its light).
        if element.isShown != sunShown {
            sunShown = element.isShown
            sunNode?.isHidden = !sunShown || world.isEclipse
            sunLight?.isHidden = !sunShown || world.isEclipse
        }
    }

    /// Moves the sun, copies its position to its light, keeps the ship's edge and the middle text readable in front of it.
    func update(_ world: BackgroundWorld) {
        drift?.advance(world)
        guard let sun = sunNode, let light = sunLight else { return }
        let hidden = !sunShown || world.isEclipse   // the rocks are white in Eclipse
        sun.isHidden = hidden
        light.isHidden = hidden
        light.position = sun.position

        let radius = sun.size.width / 2
        // The ship is white: a dark edge while it is in front of the sun (not when the sun is hidden).
        var cover: CGFloat = 0
        if !hidden {
            let d = hypot(world.shipPosition.x - sun.position.x, world.shipPosition.y - sun.position.y)
            cover = min(max((radius + 16 - d) / 16, 0), 1)
        }

        // The milestone and medal texts are white: the sun gets dim while one shows, near the middle.
        let text = world.middleTextStrength
        let near = min(max((radius + 190 - abs(sun.position.x - world.size.width / 2)) / 40, 0), 1)
        let sunAlpha: CGFloat = hidden ? 1 : 1 - 0.75 * text * near
        sun.alpha = sunAlpha
        // Not on the inside wall of the mothership: the light only shows to the right of its exit edge.
        let clear = mothershipClear(world, x: light.position.x - light.size.width / 2, fade: 30)
        light.alpha = sunLightAlpha * sunAlpha * (1 - text * near) * clear

        shipCover = cover * sunAlpha
    }

    /// 1 when the mothership is off or gone; otherwise 0...1 by how far `x` is to the right of its exit edge
    /// (0 at the edge and left of it, 1 at `fade` points to the right). For lights that are in front of the hull.
    private func mothershipClear(_ world: BackgroundWorld, x: CGFloat, fade: CGFloat) -> CGFloat {
        guard let exitX = world.mothershipExitX else { return 1 }
        return min(max((x - exitX) / fade, 0), 1)
    }
}
