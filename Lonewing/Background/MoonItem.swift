import SpriteKit
import UIKit

/// The moon (background element `.moon`): a dark disc (a drifter) with a light part as a child, and a dark layer on the
/// camera that makes the game a little darker while the moon is dark. No random numbers, so the Versus course
/// stays the same. Always created; the toggle only sets isHidden. The colors are set in `updateColors`.
/// Sizes are fractions of the scene size (H = height, W = width).
final class MoonItem: BackgroundItem {
    let element = BackgroundElement.moon

    private let moonDiameter: CGFloat = 0.93         // of H
    private let moonCenterY: CGFloat = 0.278         // of H (the lower part is below the screen)
    private let moonStartX: CGFloat = 0.75           // of W
    private let moonSpeedFactor: CGFloat = 0.010     // fraction of the scroll speed
    private let moonVerticalFactor: CGFloat = 0.01
    private let moonZClassic: CGFloat = -0.85        // behind the drifting squares (-0.8), in front of the light beams (-0.9)
    private let moonZOther: CGFloat = -0.78          // in front of the stars of the night sky (-0.8)
    private let moonLightTilt: CGFloat = -20 * .pi / 180   // zRotation of the light part
    private let moonPhaseStartX: CGFloat = 0.80      // of W: the phase is 0 (dark) at this x ...
    private let moonPhaseLength: CGFloat = 0.60      // of W: ... and a full cycle later it is 0 again
    private let moonShadeMost: CGFloat = 0.22        // the most shade at a dark moon
    private let moonShadeMostNight: CGFloat = 0.12   // the same in the night sky (already dark)
    private let moonShadeFade: CGFloat = 0.20        // of W: the shade fades in/out this far from the screen edges

    private var moonNode: SKSpriteNode?
    private var moonLight: SKShapeNode?
    private var drift: BackgroundDrift?
    private var moonShown = BackgroundElement.moon.isShown
    /// Slightly darker world at a dark moon.
    private let moonShade = SKSpriteNode(color: .black, size: .zero)

    func attach(to camera: SKNode) {
        // Moon: a black layer that gets a little darker when the moon is dark. Above the background, walls, rocks
        // and middle texts (so they all get darker together), below the missiles (3.55), ship (5) and HUD (100).
        moonShade.zPosition = 3.4
        moonShade.alpha = 0
        moonShade.isHidden = true
        camera.addChild(moonShade)
    }

    func remove() {
        moonNode?.removeFromParent()   // its light part goes with it
        drift = nil
        moonNode = nil
        moonLight = nil
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        moonShade.size = CGSize(width: world.size.width + 80, height: world.size.height + 80)
        moonShown = element.isShown
        let diameter = world.size.height * moonDiameter
        let moon = SKSpriteNode(texture: BackgroundTextures.disc(diameter: diameter), size: CGSize(width: diameter, height: diameter))
        moon.colorBlendFactor = 1
        moon.zPosition = world.style == .classic ? moonZClassic : moonZOther
        moon.position = CGPoint(x: world.size.width * moonStartX, y: world.size.height * moonCenterY)
        moon.isHidden = !moonShown

        let light = SKShapeNode()
        light.strokeColor = .clear
        light.lineWidth = 0
        light.zPosition = 0.01
        light.zRotation = moonLightTilt
        moon.addChild(light)
        layers.scene.addChild(moon)
        drift = BackgroundDrift(node: moon, speedFactor: moonSpeedFactor, baseY: moon.position.y, verticalFactor: moonVerticalFactor)
        moonNode = moon
        moonLight = light
        updateMoonLight(world)
    }

    func applyToggle(_ world: BackgroundWorld) {
        // The moon: only isHidden changes. Turned on, it starts at its place again (it may be off the screen).
        if element.isShown != moonShown {
            moonShown = element.isShown
            moonNode?.isHidden = !moonShown
            if moonShown { moonNode?.position.x = world.size.width * moonStartX }
            updateMoon(world)   // the light part's path for the new position
        }
    }

    func update(_ world: BackgroundWorld) {
        drift?.advance(world)
        updateMoon(world)
    }

    /// The moon follows the hue of the background; it is darker than the ship and the texts.
    func updateColors(hue: CGFloat, style: BackgroundStyle) {
        let isNight = style == .nightSky
        moonNode?.color = UIColor(hue: hue, saturation: isNight ? 0.40 : 0.25, brightness: isNight ? 0.25 : 0.45, alpha: 1)
        moonLight?.fillColor = UIColor(hue: hue, saturation: isNight ? 0.30 : 0.20, brightness: isNight ? 0.36 : 0.56, alpha: 1)
    }

    /// The phase comes only from the moon's x: 0 = dark, a quarter = right half, a half = full, three quarters =
    /// left half, 1 = dark again. Returns t (0...1).
    private func moonCycle(x: CGFloat, width: CGFloat) -> CGFloat {
        min(max((moonPhaseStartX * width - x) / (moonPhaseLength * width), 0), 1)
    }

    /// Makes the light part's path again for the moon's x: the moon's edge on one side, then back along the shadow line.
    private func updateMoonLight(_ world: BackgroundWorld) {
        guard let moon = moonNode, let light = moonLight else { return }
        let t = moonCycle(x: moon.position.x, width: world.size.width)
        light.isHidden = t <= 0 || t >= 1   // no area when dark
        if light.isHidden { return }
        let phase = 2 * .pi * t
        let side: CGFloat = phase <= .pi ? 1 : -1
        let r = moon.size.width / 2
        let steps = 64
        let path = CGMutablePath()
        for i in 0...steps {
            let a = -CGFloat.pi / 2 + CGFloat.pi * CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: side * r * cos(a), y: r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        for i in 0...steps {
            let a = CGFloat.pi / 2 - CGFloat.pi * CGFloat(i) / CGFloat(steps)
            path.addLine(to: CGPoint(x: side * r * cos(phase) * cos(a), y: r * sin(a)))
        }
        path.closeSubpath()
        light.path = path
    }

    /// Every frame: the light part's path, and the slight shade over the game while the moon is dark.
    private func updateMoon(_ world: BackgroundWorld) {
        guard let moon = moonNode else { return }
        // Hidden moon (or BLACKOUT / ECLIPSE, which have their own dark layer): no shade.
        let shadeAllowed = moonShown && !world.isBlackout && !world.isEclipse
        if !moonShown {
            moonShade.isHidden = true
            return
        }
        updateMoonLight(world)
        guard shadeAllowed else {
            moonShade.isHidden = true
            return
        }
        let phase = 2 * .pi * moonCycle(x: moon.position.x, width: world.size.width)
        let w = world.size.width
        let r = moon.size.width / 2
        let x = moon.position.x
        let fade = moonShadeFade * w + r
        let near = max(0, min(1, (x + r) / fade, (w + r - x) / fade))
        let most = world.style == .nightSky ? moonShadeMostNight : moonShadeMost
        let alpha = most * (1 + cos(phase)) / 2 * near
        moonShade.alpha = alpha
        moonShade.isHidden = alpha <= 0.001
    }
}
