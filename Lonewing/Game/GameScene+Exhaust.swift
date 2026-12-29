import SpriteKit
import UIKit

// MARK: - Exhaust

/// The exhaust of the ship: the trail styles, the flame and the pieces of the mixed style.
extension GameScene {
    /// Sets up the emitters and the flame for the chosen exhaust style (see `TrailConfig`).
    func applyTrailStyle() {
        trailConfig = TrailConfig.current
        let style = trailConfig.style
        let usesEmitter = style == .glow || style == .flatParticles

        if style == .flatParticles {
            // Rolling flat squares: they change size along the tail and fade out far behind the ship.
            trail.particleTexture = squareTexture
            trail.particleLifetime = 0.9
            trail.particleLifetimeRange = 0.3
            trail.particlePositionRange = CGVector(dx: 0, dy: 5)
            trail.particleAlpha = 1
            trail.particleAlphaSpeed = 0
            trail.particleAlphaSequence = GameScene.fadeSequence()
            trail.particleScale = 1
            trail.particleScaleRange = 0
            trail.particleScaleSpeed = 0
            trail.particleScaleSequence = GameScene.sizeSequence(peak: 1.1)
            trail.particleRotation = 0
            trail.particleRotationRange = .pi
            trail.particleRotationSpeed = 5
            trail.particleColor = UIColor(red: 1, green: 0.82, blue: 0.12, alpha: 1)
            trail.particleBlendMode = .alpha
        } else {
            trail.particleTexture = glowTexture
            trail.particleLifetime = 0.45
            trail.particleLifetimeRange = 0.15
            trail.particlePositionRange = CGVector(dx: 0, dy: 3)
            trail.particleAlpha = 0.8
            trail.particleAlphaSpeed = -1.8
            trail.particleAlphaSequence = nil
            trail.particleScale = 0.32
            trail.particleScaleRange = 0
            trail.particleScaleSpeed = -0.6
            trail.particleScaleSequence = nil
            trail.particleRotation = 0
            trail.particleRotationRange = 0
            trail.particleRotationSpeed = 0
            trail.particleBlendMode = .add
        }

        trail.isHidden = !usesEmitter
        mixedLayer.removeAllChildren()
        flame.isHidden = !style.usesFlame
        flameCore.isHidden = !trailConfig.core
        debris.isHidden = !(style.usesFlame && trailConfig.debris)
        trail.resetSimulation()
        debris.resetSimulation()
        applyTrailSetting()
    }

    func applyTrailSetting() {
        let on = Setting.particles.isOn && state != .crashed
        let style = trailConfig.style
        let usesEmitter = style == .glow || style == .flatParticles
        trail.particleBirthRate = on && usesEmitter ? (style == .glow ? 240 : 60) : 0
        debris.particleBirthRate = on && style.usesFlame && trailConfig.debris ? 28 : 0
        flame.alpha = on ? 1 : 0
    }

    /// Mixed style: three separate streams, each in its own direction. A stream sheds in short
    /// bursts with random pauses in between, so the three never run as one continuous stream and
    /// their order is random. Every piece gets a random shape (from the current pool, never the
    /// same as the piece before it), a random color and its own way of fading out.
    private func updateMixedTrail(dt: CGFloat) {
        guard Setting.particles.isOn, state != .crashed else { return }

        // Swap one shape in the pool for one that is not in it.
        mixedPoolTimer -= dt
        if mixedPoolTimer <= 0 {
            mixedPoolTimer = CGFloat.random(in: 1.5...3)
            if let outgoing = mixedShapePool.indices.randomElement(),
               let incoming = MixedShape.allCases.filter({ !mixedShapePool.contains($0) }).randomElement() {
                mixedShapePool[outgoing] = incoming
            }
        }

        for i in mixedStreamTimers.indices {
            mixedStreamTimers[i] -= dt
            if mixedStreamTimers[i] <= 0 {
                mixedStreamActive[i].toggle()
                if mixedStreamActive[i] {
                    mixedStreamTimers[i] = CGFloat.random(in: 0.35...0.9)
                    mixedEmitTimers[i] = 0
                } else {
                    mixedStreamTimers[i] = CGFloat.random(in: 0.3...1.1)   // pause
                }
            }
            guard mixedStreamActive[i] else { continue }
            mixedEmitTimers[i] -= dt
            if mixedEmitTimers[i] <= 0 {
                mixedEmitTimers[i] = CGFloat.random(in: 0.1...0.18)
                shedMixedPiece(fromStream: i)
            }
        }
    }

    /// One flat shape that flies back from the ship, rolling, growing by 45-100% and fading out.
    private func shedMixedPiece(fromStream stream: Int) {
        let candidates = mixedShapePool.filter { $0 != mixedLastShape }
        let shape = candidates.randomElement() ?? mixedShapePool[0]
        mixedLastShape = shape
        let piece = SKSpriteNode(texture: mixedTextures[shape])
        piece.color = MixedShape.palette.randomElement() ?? .white
        piece.colorBlendFactor = 1
        piece.zRotation = CGFloat.random(in: 0...(2 * .pi))
        let startScale = CGFloat.random(in: 0.8...1.2)
        piece.setScale(startScale)
        let origin = ship.convert(mixedTrail.position, to: self)
        piece.position = CGPoint(x: origin.x, y: origin.y + CGFloat.random(in: -3...3))
        mixedLayer.addChild(piece)

        let life = TimeInterval.random(in: 0.6...0.9)
        // A little jitter on top of the stream's angle, so the pieces scatter.
        let angle = mixedStreamAngles[stream] + CGFloat.random(in: -0.1...0.1)
        let travel = speedValue * CGFloat.random(in: 0.6...1.0) * CGFloat(life)
        let roll = CGFloat.random(in: 3...6) * (Bool.random() ? 1 : -1) * CGFloat(life)
        let endScale = startScale * CGFloat.random(in: 1.45...2.0)

        // Each piece fades out in its own way.
        var scale = SKAction.scale(to: endScale, duration: life)
        let fade: SKAction
        switch Int.random(in: 0..<4) {
        case 0:   // solid for half its life, then a smooth fade
            fade = .sequence([.wait(forDuration: life * 0.5), .fadeOut(withDuration: life * 0.5)])
        case 1:   // starts fading almost at once, slowly
            fade = .sequence([.wait(forDuration: life * 0.1), .fadeOut(withDuration: life * 0.9)])
        case 2:   // stays solid, then blinks out
            let blink = SKAction.sequence([.fadeAlpha(to: 0.15, duration: life * 0.06),
                                           .fadeAlpha(to: 1, duration: life * 0.06)])
            fade = .sequence([.wait(forDuration: life * 0.5), .repeat(blink, count: 3), .fadeOut(withDuration: 0.01)])
        default:  // no fade: it grows, then shrinks to nothing
            scale = .sequence([.scale(to: endScale, duration: life * 0.6),
                               .scale(to: 0.01, duration: life * 0.4)])
            fade = .wait(forDuration: life)
        }
        piece.run(.sequence([
            .group([
                .moveBy(x: -cos(angle) * travel, y: sin(angle) * travel, duration: life),
                scale,
                .rotate(byAngle: roll, duration: life),
                fade
            ]),
            .removeFromParent()
        ]))
    }

    /// Sizes the flame: it grows with speed, flickers, and in the beat style kicks longer on every beat of the music.
    func updateFlame(dt: CGFloat) {
        checkDebugToggles()
        if trailConfig.style == .mixed {
            updateMixedTrail(dt: dt)
            return
        }
        guard trailConfig.style.usesFlame else { return }

        flameFlickerTimer -= dt
        if flameFlickerTimer <= 0 {
            flameFlickerTimer = 0.05
            flameFlicker = CGFloat.random(in: 0.85...1.15)
        }
        var length = (12 + 14 * progress) * flameFlicker * (1 + 0.6 * boost)   // boost: up to 60 percent longer
        // React to steering: the flame lags behind the ship's tilt (it swings against it),
        // and stretches a little while the ship is moving up or down.
        let steer = min(1, abs(shipVelocityY) / (size.height * 1.5))
        let swingTarget = -ship.zRotation * 0.7
        flameSwing += (swingTarget - flameSwing) * min(1, dt * 7)
        flame.zRotation = flameSwing
        // It also slides opposite to the vertical movement, then drifts back to the center.
        let slideTarget = max(-9, min(9, -shipVelocityY * 0.03))
        flameSlide += (slideTarget - flameSlide) * min(1, dt * 7)
        flame.position.y = flameSlide
        length *= 1 + 0.5 * steer
        if trailConfig.style == .beatWedge {
            // 1 right on the beat, falling to 0 before the next one.
            let phase = musicTime.truncatingRemainder(dividingBy: beatInterval) / beatInterval
            let pulse = CGFloat(pow(1 - phase, 3))
            length *= 1 + 0.5 * pulse
        }
        let height = 8 + 2 * progress
        flameOuter.xScale = length
        flameOuter.yScale = height
        flameCore.xScale = length * 0.55
        flameCore.yScale = height * 0.5
        // Sparks start a little behind the tip of the flame.
        let tip = length + 8
        debris.position = CGPoint(x: flame.position.x - tip * cos(flameSwing),
                                  y: flame.position.y - tip * sin(flameSwing))
        debris.particleSpeed = speedValue * 0.8
        debris.particleSpeedRange = speedValue * 0.2
    }
}
