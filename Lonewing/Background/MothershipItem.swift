import SpriteKit
import UIKit

/// The mothership (background element `.mothership`): the run starts inside a huge old wreck and leaves it.
/// H = the scene height; a wall panel is `mothershipPanelWidth` H wide (W), the exit piece 0.86 H.
/// The four sprites (three wall panels, one exit piece) are not drifters, because they must not come back. They keep
/// no position of their own: `update` places them from `mothershipHullX`. No random numbers.
final class MothershipItem: BackgroundItem {
    let element = BackgroundElement.mothership

    private let mothershipSpeedFactor: CGFloat = 0.6      // fraction of the scroll speed
    private let mothershipVerticalFactor: CGFloat = 0.08  // how much it follows the ship's height
    private let mothershipExitTime: CGFloat = 4.5         // run time (s) at which the exit edge is at the ship ...
    private let mothershipPanelWidth: CGFloat = 1.4       // ... W = 1.4 H
    private let mothershipZ: CGFloat = -0.05              // in front of the ridges and far elements, behind the walls (1)

    private var mothershipShown = BackgroundElement.mothership.isShown
    private var mothershipPanels: [SKSpriteNode] = []     // one for each panel type (A, B, C)
    private var mothershipExit: SKSpriteNode?
    private var mothershipHullX: CGFloat = 0              // x of the left edge of the exit piece
    private var mothershipTypeOffset = 0                  // panel k has the type (k + offset) mod 3
    private var mothershipGone = false                    // the exit piece is off the screen: all hidden until reset
    private var mothershipTextures: [SKTexture] = []      // drawn the first time it shows, and again when H changes
    private var mothershipTexturesHeight: CGFloat = 0

    func remove() {
        for sprite in mothershipPanels { sprite.removeFromParent() }
        mothershipExit?.removeFromParent()
        mothershipPanels.removeAll()
    }

    func build(_ world: BackgroundWorld, in layers: BackgroundLayers) {
        mothershipShown = element.isShown
        let night = world.style == .nightSky
        func makeSprite() -> SKSpriteNode {
            let sprite = SKSpriteNode()
            sprite.anchorPoint = .zero
            sprite.zPosition = mothershipZ
            if night {
                sprite.color = UIColor(white: 0.5, alpha: 1)   // darker in the night background
                sprite.colorBlendFactor = 1
            } else {
                sprite.colorBlendFactor = 0
            }
            sprite.isHidden = !mothershipShown || mothershipGone
            layers.scene.addChild(sprite)
            return sprite
        }
        for _ in 0..<3 { mothershipPanels.append(makeSprite()) }
        mothershipExit = makeSprite()
        if mothershipShown { prepareMothershipTextures(height: world.size.height) }
        placeMothership(world)
    }

    func applyToggle(_ world: BackgroundWorld) {
        // The mothership: only isHidden changes (update applies it); the textures are drawn the first time.
        if element.isShown != mothershipShown {
            mothershipShown = element.isShown
            if mothershipShown { prepareMothershipTextures(height: world.size.height) }
            for sprite in mothershipPanels + [mothershipExit].compactMap({ $0 }) {
                sprite.isHidden = !mothershipShown || mothershipGone
            }
        }
    }

    /// Draws the textures the first time and again when H changes, and gives them to the sprites.
    private func prepareMothershipTextures(height h: CGFloat) {
        guard h > 1 else { return }
        if mothershipTexturesHeight != h || mothershipTextures.count != MothershipArt.Piece.allCases.count {
            mothershipTextures = MothershipArt.Piece.allCases.map { MothershipArt.texture(of: $0, height: h) }
            mothershipTexturesHeight = h
        }
        for (index, sprite) in mothershipPanels.enumerated() { sprite.texture = mothershipTextures[index] }
        mothershipExit?.texture = mothershipTextures[MothershipArt.Piece.exit.rawValue]
    }

    /// In resetGame: the ship starts inside the mothership.
    func reset(_ world: BackgroundWorld) {
        mothershipHullX = world.size.width + mothershipPanelWidth * world.size.height
        mothershipTypeOffset = 0
        mothershipGone = false
    }

    /// Moves the hull with the scroll, keeps the ship inside it while the scene is ready, and hides it when it is gone.
    func update(_ world: BackgroundWorld) {
        let w = mothershipPanelWidth * world.size.height
        guard w > 1 else { return }
        mothershipHullX -= world.scrolled * mothershipSpeedFactor   // also when the element is off
        if world.isReady {
            // Nothing jumps: panel k with type (k + offset) becomes panel k + 1 with offset - 1.
            while mothershipHullX < world.size.width + w {
                mothershipHullX += w
                mothershipTypeOffset = (mothershipTypeOffset + 2) % 3
            }
        }
        if mothershipHullX + CGFloat(MothershipArt.Piece.exit.width) * world.size.height < 0 { mothershipGone = true }
        placeMothership(world)
    }

    /// The sun must not show its light on the inside wall: it reads the exit edge from the world.
    func publish(into world: inout BackgroundWorld) {
        guard mothershipShown, !mothershipGone else {
            world.mothershipExitX = nil
            return
        }
        world.mothershipExitX = mothershipHullX + CGFloat(MothershipArt.exitEdge) * world.size.height
    }

    /// Puts the three panels and the exit piece at their places.
    private func placeMothership(_ world: BackgroundWorld) {
        guard let exit = mothershipExit, mothershipPanels.count == 3 else { return }
        let h = world.size.height
        let w = mothershipPanelWidth * h
        let hidden = !mothershipShown || mothershipGone
        for sprite in mothershipPanels + [exit] { sprite.isHidden = hidden }
        if hidden { return }

        let y = -0.1 * h - (world.shipPosition.y - h / 2) * mothershipVerticalFactor
        // For each type: the copy with the largest left edge that is still left of the screen's right edge.
        let first = max(0, Int(((mothershipHullX - world.size.width) / w).rounded(.down)))
        for type in 0..<3 {
            let k = first + (((type - (first + mothershipTypeOffset)) % 3) + 3) % 3
            let sprite = mothershipPanels[type]
            sprite.size = CGSize(width: w + 0.5, height: 1.2 * h)   // 0.5 wider: no gap between two pieces
            sprite.position = CGPoint(x: mothershipHullX - CGFloat(k + 1) * w, y: y)
        }
        exit.size = CGSize(width: CGFloat(MothershipArt.Piece.exit.width) * h, height: 1.2 * h)
        exit.position = CGPoint(x: mothershipHullX, y: y)
    }

    /// At the end of startGame: moves the hull by whole panels, so that the exit edge passes the ship between
    /// `mothershipExitTime` and about one second later. The visible wall does not jump.
    func start(_ world: BackgroundWorld) {
        let h = world.size.height
        let w = mothershipPanelWidth * h
        guard w > 1 else { return }
        let target = world.shipPosition.x
            + mothershipSpeedFactor * (world.scrollUpTo(mothershipExitTime) - world.scrollUpTo(world.runTime))
            - CGFloat(MothershipArt.exitEdge) * h
        let n = Int(((mothershipHullX - target) / w).rounded(.down))
        mothershipHullX -= CGFloat(n) * w
        mothershipTypeOffset = (((mothershipTypeOffset + n) % 3) + 3) % 3
        placeMothership(world)
    }
}
