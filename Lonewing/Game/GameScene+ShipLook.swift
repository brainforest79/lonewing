import SpriteKit
import UIKit

// MARK: - Ship look

/// How the ship looks: the selected ship, the cracks, the shield liquid, the hull split and the window.
extension GameScene {
    static func dartPath(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 13 * scale, y: 0))
        path.addLine(to: CGPoint(x: -9 * scale, y: 7.5 * scale))
        path.addLine(to: CGPoint(x: -5 * scale, y: 0))
        path.addLine(to: CGPoint(x: -9 * scale, y: -7.5 * scale))
        path.closeSubpath()
        return path
    }

    /// Shows the selected ship (image or vector) and moves the engine trail to its tail.
    /// Also called from the landing screen after the player picks a ship.
    func applyShip() {
        let selected = Ship.selected
        if let name = selected.textureName {
            let texture = SKTexture(imageNamed: name)
            let aspect = texture.size().height / max(texture.size().width, 1)
            shipSprite.texture = texture
            shipSprite.size = CGSize(width: selected.spriteWidth, height: selected.spriteWidth * aspect)
            shipSprite.isHidden = false
            shipBody.isHidden = true
        } else {
            shipSprite.isHidden = true
            shipBody.path = selected.path(scale: 1)
            shipBody.isHidden = false
        }

        // The ships button in settings shows the selected ship, scaled to fit and centered.
        let outline = selected.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let fit = 28 / max(bounds.width, bounds.height, 1)
        var transform = CGAffineTransform(scaleX: fit, y: fit)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        shipsIconShip.path = outline.copy(using: &transform)

        // The shield follows the shape of the selected ship.
        let shieldMargin: CGFloat = 4
        let shieldPath = selected.shieldPath(margin: shieldMargin)
        shield.path = shieldPath
        shipCover = -1   // the edge colors are set again in the next updateSun()
        // The liquid fills the shape of the shield.
        shieldBounds = shieldPath.boundingBoxOfPath
        let liquidMask = SKShapeNode(path: shieldPath)
        liquidMask.fillColor = .white
        liquidMask.strokeColor = .clear
        liquidCrop.maskNode = liquidMask
        updateCracks(for: selected)
        drawLiquid()

        // The trail starts a little behind the back of the shield, leaving a gap.
        let trailGap: CGFloat = 8
        updateHullSplit(for: selected)
        updateWindowHull(for: selected)
        trail.position = CGPoint(x: shieldPath.boundingBoxOfPath.minX - trailGap, y: 0)
        flame.position = trail.position
        mixedTrail.position = trail.position
        applyTrailStyle()
    }

    // MARK: - Hull cracks

    func buildCracks() {
        crackCrop.zPosition = 0.8
        ship.addChild(crackCrop)
        for crack in [crackMinor, crackMore] {
            crack.strokeColor = UIColor(white: 0.05, alpha: 0.9)
            crack.lineWidth = 0.9
            crack.lineCap = .round
            crack.lineJoin = .round
            crack.isHidden = true
            crackCrop.addChild(crack)
        }
    }

    /// Draws the cracks for the selected ship (the points are parts of the hull's width and height).
    private func updateCracks(for selected: Ship) {
        let outline = selected.path(scale: 1)
        let b = outline.boundingBoxOfPath
        func point(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
            CGPoint(x: b.minX + fx * b.width, y: b.minY + fy * b.height)
        }
        let mask = SKShapeNode(path: outline)
        mask.fillColor = .white
        mask.strokeColor = .clear
        crackCrop.maskNode = mask

        let minor = CGMutablePath()
        minor.move(to: point(0.34, 1.05))
        minor.addLine(to: point(0.40, 0.74))
        minor.addLine(to: point(0.35, 0.56))
        minor.addLine(to: point(0.46, 0.40))
        crackMinor.path = minor

        let more = CGMutablePath()
        more.move(to: point(0.62, -0.05))
        more.addLine(to: point(0.56, 0.24))
        more.addLine(to: point(0.67, 0.42))
        more.addLine(to: point(0.60, 0.58))
        more.move(to: point(0.46, 0.40))
        more.addLine(to: point(0.30, 0.30))
        more.move(to: point(0.40, 0.74))
        more.addLine(to: point(0.58, 0.84))
        more.move(to: point(0.67, 0.42))
        more.addLine(to: point(0.82, 0.36))
        crackMore.path = more
    }

    // MARK: - Shield liquid

    func buildLiquid() {
        liquidCrop.zPosition = 0.9
        liquid.fillColor = UIColor(white: 0.25, alpha: 0.4)   // dark grey, 60% transparent
        liquid.strokeColor = UIColor(white: 0.9, alpha: 0.45)
        liquid.lineWidth = 1
        liquidCrop.addChild(liquid)
        ship.addChild(liquidCrop)
    }

    /// How full the shield should be: the points plus the way to the next one.
    /// Even with no points left a thin membrane holds the shield's shape, so the liquid starts filling at once.
    func shieldTargetLevel() -> CGFloat {
        guard mode != .oneLife else { return 0 }
        var points = CGFloat(shieldPoints)
        if shieldPoints < maxShield, let interval = tuning.shieldRegen, interval > 0 {
            points += min(1, shieldRegenTimer / interval)
        }
        return min(1, points / CGFloat(maxShield))
    }

    /// Moves the shown level to the real one (a hit drops it quickly, the refill follows the timer exactly).
    func updateShieldLiquid(dt: CGFloat) {
        let target = shieldTargetLevel()
        if target < shieldLevel {
            shieldLevel += (target - shieldLevel) * min(1, dt * 10)
            if shieldLevel - target < 0.002 { shieldLevel = target }
        } else {
            // A new shield point makes the level jump up: the liquid rises to it (quickly) instead of snapping.
            shieldLevel = min(target, shieldLevel + dt * 1.5)
        }
        if shieldLevel >= 0.999 {
            if !liquidDrawnFull { drawLiquid() }   // full: a still, flat fill
            return
        }
        liquidWave += dt * 6
        drawLiquid()
    }

    /// Draws the liquid up to the current level, with a gently moving surface.
    func drawLiquid() {
        let b = shieldBounds
        liquidDrawnFull = shieldLevel >= 0.999
        liquid.isHidden = shieldLevel <= 0.001
        guard !liquid.isHidden else { return }
        let left = b.minX - 6, right = b.maxX + 6, bottom = b.minY - 6
        let path = CGMutablePath()
        if liquidDrawnFull {
            path.addRect(CGRect(x: left, y: bottom, width: right - left, height: b.maxY + 6 - bottom))
        } else {
            let surface = b.minY + shieldLevel * b.height
            let steps = 16
            path.move(to: CGPoint(x: left, y: bottom))
            for i in 0...steps {
                let x = left + (right - left) * CGFloat(i) / CGFloat(steps)
                let y = surface + 1.1 * sin(x * 0.55 + liquidWave)
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: right, y: bottom))
            path.closeSubpath()
        }
        liquid.path = path
        // The stroke would also run along the sides and the bottom, which are outside the shield shape.
    }

    // MARK: - Hull split

    private func updateHullSplit(for selected: Ship) {
        let outline = selected.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let splitX = bounds.minX + bounds.width * selected.splitShare

        let mask = SKShapeNode(path: outline)
        mask.fillColor = .white
        mask.strokeColor = .clear
        hullSplit.maskNode = mask
        hullSplit.removeAllChildren()
        shipBand = nil
        shipPaint = nil

        if selected.hasBand {
            // A ship with a band has no grey section and no dark line.
            let band = ShipBand(scale: 1)
            band.update(phase: bandRolls ? windowPhase : 0)
            shipBand = band
            hullSplit.addChild(band)
            return
        }
        if let paint = selected.paint {
            // A painted ship has no grey section and no dark line. The mask of hullSplit keeps the paint in the hull.
            let node = ShipPaintNode(paint: paint, scale: 1)
            node.update(phase: bandRolls ? windowPhase : 0)
            shipPaint = node
            hullSplit.addChild(node)
            return
        }

        let back = SKSpriteNode(color: UIColor(white: 0.62, alpha: 1),
                                size: CGSize(width: splitX - bounds.minX + 2, height: bounds.height + 4))
        back.anchorPoint = CGPoint(x: 1, y: 0.5)
        back.position = CGPoint(x: splitX, y: 0)
        hullSplit.addChild(back)

        let line = SKSpriteNode(color: UIColor(white: 0.3, alpha: 1),
                                size: CGSize(width: 1.6, height: bounds.height + 4))
        line.position = CGPoint(x: splitX, y: 0)
        line.zPosition = 1
        hullSplit.addChild(line)
    }

    // MARK: - Cockpit window

    /// A round window painted on the hull. The ship rolls around its length, so the window
    /// travels up and down the body, gets squashed as it nears the edge, and disappears
    /// round the back before coming around again.
    func buildWindow() {
        let r = windowRadius
        let glass = SKShapeNode(circleOfRadius: r)
        glass.fillColor = UIColor(red: 0.08, green: 0.1, blue: 0.14, alpha: 1)
        glass.strokeColor = UIColor(red: 0.55, green: 0.85, blue: 1, alpha: 1)
        glass.lineWidth = 0.7
        windowNode.addChild(glass)

        windowCrop.addChild(windowNode)
        windowCrop.zPosition = 1
        ship.addChild(windowCrop)
        updateWindow()
    }

    /// Re-clips the window to the current ship and works out how far it can travel.
    private func updateWindowHull(for selected: Ship) {
        let mask = SKShapeNode(path: selected.path(scale: 1))
        mask.fillColor = .white
        mask.strokeColor = .clear
        windowCrop.maskNode = mask
        windowCrop.isHidden = !selected.hasWindow
        windowX = selected.windowX
        windowTravel = max(0, selected.halfHeight(at: windowX) - 0.5)
        updateWindow()
    }

    func updateWindow() {
        let facing = cos(windowPhase)                     // > 0: on the side facing us
        windowNode.isHidden = facing < 0.08
        windowNode.position = CGPoint(x: windowX, y: windowTravel * sin(windowPhase))
        windowNode.yScale = max(facing, 0.08)             // squashed as it turns away
    }
}
