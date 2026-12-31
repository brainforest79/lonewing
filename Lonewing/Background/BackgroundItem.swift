import SpriteKit
import UIKit

/// The values that a background element reads in one frame. The scene makes one for each frame (and one for a
/// build, a reset or a toggle). An element never gets a reference to the scene.
struct BackgroundWorld {
    var size: CGSize
    /// The background style that the scene is showing.
    var style: BackgroundStyle
    var mode: GameMode
    /// The scene is in the state ready (the landing screen, before a run).
    var isReady: Bool
    var dt: CGFloat = 0
    /// The points that the tunnel scrolled in this frame.
    var scrolled: CGFloat = 0
    var distance: CGFloat
    var runTime: CGFloat
    var shipPosition: CGPoint
    /// How strongly the white milestone or medal text in the middle shows: 0...1.
    var middleTextStrength: CGFloat
    /// The color of the sky as the last `updateColors` made it.
    var skyColor: UIColor
    /// The x of the exit edge of the mothership; `nil` when it is off or gone. Set by the mothership (`publish`),
    /// so only the elements that update after it can read it.
    var mothershipExitX: CGFloat?
    /// The points that the tunnel scrolls from the start of a run until the given run time.
    var scrollUpTo: (CGFloat) -> CGFloat
    /// Seconds since the start of the scene SPACE DEBRIS (below 0 before it); `nil` when this run does not have it.
    var debrisTime: CGFloat?
    /// The same for the scene MONOLITH.
    var monolithTime: CGFloat?
    /// The same for the scene LIVING PLANET.
    var planetTime: CGFloat?
    /// The same for the final scene BLACK HOLE. It goes on after the finish, when the run time stands still.
    var blackHoleTime: CGFloat?

    var isBlackout: Bool { mode == .blackout }
    /// The level ECLIPSE (not the element solar eclipse).
    var isEclipse: Bool { mode == .eclipse }
}

/// The nodes that an element gets to put its nodes in.
struct BackgroundLayers {
    let scene: SKNode
    let camera: SKNode
    let glowTexture: SKTexture
}

/// A color and how much of it is mixed in (0...1).
struct BackgroundTint {
    let color: UIColor
    let strength: CGFloat
}

/// What a tint is for.
enum BackgroundTintTarget {
    case sky
    /// A ridge layer with its brightness.
    case ridge(brightness: CGFloat)
    /// The edge line of the walls and rocks.
    case edge
}

/// One element of the background (see `BackgroundElement`). The scene keeps a list of them and calls them in loops.
/// The list order is the order of updates and of tints.
protocol BackgroundItem: AnyObject {
    var element: BackgroundElement { get }
    /// Once, in setUp: nodes that live on the camera.
    func attach(to camera: SKNode)
    /// Makes the nodes for the size and style of the world (from `layout` and when the style changes).
    func build(_ world: BackgroundWorld, in layers: BackgroundLayers)
    /// Takes the nodes away. Always called before `build`.
    func remove()
    /// The debug toggle may have changed (only called in the state ready).
    func applyToggle(_ world: BackgroundWorld)
    /// Every frame.
    func update(_ world: BackgroundWorld)
    /// After `update`: puts results for the elements that come later into the world.
    func publish(into world: inout BackgroundWorld)
    /// In resetGame.
    func reset(_ world: BackgroundWorld)
    /// At the end of startGame.
    func start(_ world: BackgroundWorld)
    /// In updateColors, with the hue of the level.
    func updateColors(hue: CGFloat, style: BackgroundStyle)
    /// How much of the (white) ship is in front of the element: 0...1.
    var shipCover: CGFloat { get }
    /// The color that the element mixes into the sky, the ridges or the edges; `nil` for none.
    func tint(_ target: BackgroundTintTarget, style: BackgroundStyle) -> BackgroundTint?
}

extension BackgroundItem {
    func attach(to camera: SKNode) {}
    func applyToggle(_ world: BackgroundWorld) {}
    func publish(into world: inout BackgroundWorld) {}
    func reset(_ world: BackgroundWorld) {}
    func start(_ world: BackgroundWorld) {}
    func updateColors(hue: CGFloat, style: BackgroundStyle) {}
    var shipCover: CGFloat { 0 }
    func tint(_ target: BackgroundTintTarget, style: BackgroundStyle) -> BackgroundTint? { nil }
}

/// An element that drifts left with the scroll and comes back at the right side (the same math as the drifting
/// squares). It moves in every frame, also when the element is hidden.
struct BackgroundDrift {
    let node: SKSpriteNode
    let speedFactor: CGFloat      // fraction of the scroll speed
    let baseY: CGFloat
    let verticalFactor: CGFloat   // how much it follows the ship's height

    func advance(_ world: BackgroundWorld) {
        let width = world.size.width
        guard width > 1 else { return }
        // Looking up or down shifts far layers a little and near layers more.
        let shipOffset = world.shipPosition.y - world.size.height / 2
        node.position.x -= world.scrolled * speedFactor
        node.position.y = baseY - shipOffset * verticalFactor
        // Wrap around once fully off the left edge.
        let margin = max(node.size.width, node.size.height) + 40
        if node.position.x < -margin { node.position.x = world.size.width + margin }
    }
}

/// Textures that several elements use.
enum BackgroundTextures {
    /// A flat white disc, drawn at `diameter` points with the scale of the device, so the edge is sharp.
    static func disc(diameter: CGFloat) -> SKTexture {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter), format: format).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: diameter, height: diameter)).fill()
        }
        return SKTexture(image: image)
    }
}

enum BackgroundColors {
    static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
    }
}
