import SpriteKit
import UIKit

// MARK: - Rocks and missiles

/// The rocks and the missiles: planning, adding, moving and removing them.
extension GameScene {
    /// Outline points of a rock (sharp corners; mitered joins are applied where the rock is drawn).
    private static func asteroidOutline(radius: CGFloat) -> [CGPoint] {
        let count = Int.random(in: 7...9)
        return (0..<count).map { i in
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(count) + CGFloat.random(in: -0.2...0.2)
            let r = radius * CGFloat.random(in: 0.7...1.1)
            return CGPoint(x: cos(angle) * r, y: sin(angle) * r)
        }
    }

    private static func closedPath(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// `forceSmall`: the second rock of a pair (FORSAKEN) is always small.
    /// KEEP IN SYNC: this and `VersusCourse.planRock` are two copies (the scene has extra checks for Sprint).
    /// A change of one must be made in the other, and the fingerprints of the Versus seeds must stay the same.
    func planObstacle(atX x: CGFloat, forceSmall: Bool = false, drifting: Bool = false) -> SpawnPlan {
        // Large rocks are rare, big and wrapped in a shield; small rocks are small.
        let isLarge = !forceSmall && CGFloat.random(in: 0..<1) < tuning.largeRock
        let rockRadius = isLarge ? CGFloat.random(in: 50...(58 + 14 * progress)) : CGFloat.random(in: 16...(22 + 8 * progress))
        // The shield counts as part of a large rock for room and collisions.
        let radius = isLarge ? rockRadius * shieldScale : rockRadius
        // A rock must never pop up on the visible screen.
        guard x - radius >= size.width else { return .onScreen }
        // No rocks in a high pass.
        if hasPass(from: x - radius - segmentSpacing, to: x + radius + segmentSpacing) { return .noRoom }

        // The highest ground and lowest ceiling under the rock.
        var floorTop: CGFloat = 0
        var ceilBottom = size.height
        if mode == .sprint {
            // A boost moves the rock to the right in relation to the walls, so check the whole range it
            // can pass over: samples at most sprintSampleSpacing apart, plus every terrain point in it.
            let from = x - radius
            let to = x + radius + (sprintBoostMax + sprintStreakBoost) * (x - ship.position.x) + segmentSpacing
            let count = max(1, Int(((to - from) / sprintSampleSpacing).rounded(.up)))
            for i in 0...count {
                let t = terrain(at: from + (to - from) * CGFloat(i) / CGFloat(count))
                floorTop = max(floorTop, t.floorY)
                ceilBottom = min(ceilBottom, t.ceilY)
            }
            for s in segments where s.x >= from && s.x <= to {
                floorTop = max(floorTop, s.floorH)
                ceilBottom = min(ceilBottom, size.height - s.ceilH)
            }
        } else {
            for dx in [-radius, -radius / 2, 0, radius / 2, radius] {
                let t = terrain(at: x + dx)
                floorTop = max(floorTop, t.floorY)
                ceilBottom = min(ceilBottom, t.ceilY)
            }
        }
        // Leave at least 90 points free around the rock, so one side is always passable.
        guard ceilBottom - floorTop >= radius * 2 + 90 else { return .noRoom }

        let outline = GameScene.asteroidOutline(radius: rockRadius)
        let y = CGFloat.random(in: (floorTop + radius + 10)...(ceilBottom - radius - 10))
        let spin = CGFloat.random(in: -0.6...0.6)
        // A drifting rock flies one straight diagonal line, faster than the terrain scrolls, so it also
        // crosses the terrain diagonally towards the ground or the ceiling. Try a few slopes and use the
        // first one that stays clear of the walls until the rock leaves the screen.
        var drift: CGFloat?
        if drifting {
            for _ in 0..<8 {
                let slope = CGFloat.random(in: 0.2...0.45) * (Bool.random() ? 1 : -1)
                if isDriftPathClear(x: x, y: y, radius: radius, slope: slope) { drift = slope; break }
            }
            if drift == nil { return .noRoom }
        }
        return .rock(GhostRun.Rock(courseX: x - ship.position.x + courseOffset, y: y, radius: rockRadius,
                                   isLarge: isLarge, spin: spin, outline: outline, drift: drift))
    }

    /// Whether any point of a high pass lies between the screen x values `from` and `to`.
    private func hasPass(from: CGFloat, to: CGFloat) -> Bool {
        segments.contains { $0.isPass && $0.x >= from && $0.x <= to }
    }

    /// Checks the whole flight of a drifting rock against the terrain. The terrain scrolls at speed 1 and the
    /// rock at `rockDriftSpeed`, so seen from the terrain the rock moves left by (rockDriftSpeed - 1) of the
    /// scrolled distance and up or down by slope * rockDriftSpeed of it.
    private func isDriftPathClear(x: CGFloat, y: CGFloat, radius: CGFloat, slope: CGFloat) -> Bool {
        let margin: CGFloat = 8
        let end = (x + radius + 20) / rockDriftSpeed
        var s: CGFloat = 0
        while s <= end {
            let px = x - (rockDriftSpeed - 1) * s
            let py = y + slope * rockDriftSpeed * s
            if hasPass(from: px - radius, to: px + radius) { return false }
            for dx in [-radius, 0, radius] {
                let t = terrain(at: px + dx)
                if py - radius < t.floorY + margin || py + radius > t.ceilY - margin { return false }
            }
            s += 16
        }
        return true
    }

    /// Part two: builds the rock's node from given values and adds it at screen position x.
    func makeObstacle(_ rock: GhostRun.Rock, atX x: CGFloat, targetBeat: Int? = nil) {
        let isLarge = rock.isLarge
        let radius = isLarge ? rock.radius * shieldScale : rock.radius
        let rockPath = GameScene.closedPath(through: rock.outline)
        let node = SKShapeNode(path: rockPath)
        node.lineWidth = 5
        node.lineJoin = .miter
        node.miterLimit = 10
        if isLarge {
            // Orange/yellow shield line around the rock, like the ship's.
            var scale = CGAffineTransform(scaleX: shieldScale, y: shieldScale)
            let shieldNode = SKShapeNode(path: rockPath.copy(using: &scale) ?? rockPath)
            shieldNode.strokeColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 0.9)
            shieldNode.fillColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 0.12)
            shieldNode.lineWidth = 2
            shieldNode.lineJoin = .round
            shieldNode.zPosition = 0.2   // small, so it stays under the dark layer (z 3.5) in Blackout
            node.addChild(shieldNode)
        }
        // Warning mark in front of the rock while it is still on its way to the ship. Large rocks have it;
        // in COMET every rock has it, because a rock is on the screen for a very short time there.
        // Small rocks get no orange shield line.
        if isLarge || mode == .comet {
            let warning = SKLabelNode(text: "!")
            warning.name = "warning"
            warning.fontName = "AvenirNext-Heavy"
            warning.fontSize = 34
            warning.fontColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 1)
            warning.verticalAlignmentMode = .center
            warning.horizontalAlignmentMode = .center
            warning.zPosition = 0.3
            warning.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.25), .fadeAlpha(to: 1, duration: 0.25)])))
            node.addChild(warning)
        }
        node.zPosition = 3
        node.position = CGPoint(x: x, y: rock.y)
        addChild(node)
        painted.paintRock(node, outline: rock.outline, radius: rock.radius)
        obstacles.append(Obstacle(node: node, radius: radius, spin: rock.spin, driftY: rock.drift ?? 0, targetBeat: targetBeat))
    }

    /// Ghost race: the recorded rocks come back where and when they were, without a room check.
    /// When none are left, the beat planner takes over again.
    private func replayRecordedRocks() {
        guard let race = activeRace else { rocksHandedOver = true; return }
        if let blackHoleTime, blackHoleTime >= 0 { return }   // no more rocks in the final scene
        let spawnDistance = size.width + rockSpawnOffset - ship.position.x
        while rockReplayIndex < race.rocks.count {
            let rock = race.rocks[rockReplayIndex]
            let ahead = rock.courseX - courseOffset
            guard ahead <= spawnDistance else { return }
            var placed = rock
            var x = ship.position.x + ahead
            if isVersusRun, let drift = rock.drift {
                // The frame can be late: the rock should have appeared exactly `spawnDistance` in front of the
                // ship. A drifting rock moves 1.6 times faster than the tunnel, so it has gone on from there.
                let late = spawnDistance - ahead
                x -= (rockDriftSpeed - 1) * late
                placed.y += drift * rockDriftSpeed * late
            }
            makeObstacle(placed, atX: x)
            rockReplayIndex += 1
        }
        // A seeded course has no more rocks after its last one: the beat planner does not take over.
        if isVersusRun { return }
        // All recorded rocks are out: plan the next ones from the even beat at or just before the music
        // position, and keep the first new rock at least one beat interval behind the last recorded one.
        rocksHandedOver = true
        minNewRockCourseX = race.rocks.last.map { $0.courseX + CGFloat(beatInterval) * speedValue }
        nextRockBeat = min(beatsPerLoop - 2, Int(musicTime / beatInterval) / 2 * 2)
        skipToReachableBeat(spawnDistance: spawnDistance)
    }

    func updateObstacles(scrolled: CGFloat, dt: CGFloat) {
        for index in obstacles.indices {
            let obstacle = obstacles[index]
            let oldX = obstacle.node.position.x
            // Sprint: a rock on its way floats toward the ship at its own speed and arrives on its beat.
            // The music clock was already updated this frame. After the beat it moves with the tunnel.
            var remaining: TimeInterval = 0
            var onBeatPath = false
            if state == .playing, mode == .sprint, let beat = obstacle.targetBeat {
                remaining = timeUntilBeat(beat)
                onBeatPath = !hasBeatPassed(remaining) && remaining + TimeInterval(dt) > 0
            }
            if onBeatPath {
                let shipX = ship.position.x
                obstacle.node.position.x = shipX + (obstacle.node.position.x - shipX)
                    * CGFloat(remaining / (remaining + TimeInterval(dt)))
            } else {
                obstacle.node.position.x -= scrolled * (obstacle.driftY != 0 ? rockDriftSpeed : 1)
            }
            if obstacle.driftY != 0 {
                // One straight diagonal line: up or down by the distance the rock moved to the left.
                obstacle.node.position.y += obstacle.driftY * (oldX - obstacle.node.position.x)
            }
            obstacle.node.zRotation += obstacle.spin * dt
            if let warning = obstacle.node.childNode(withName: "warning") {
                // The "!" sits in front of the rock (towards the ship), upright whatever the rock's
                // rotation. While the rock is still off screen it waits at the right edge.
                let angle = obstacle.node.zRotation
                let rockX = obstacle.node.position.x
                let sceneX = min(rockX - obstacle.radius - 28, size.width - 30)
                let dx = sceneX - rockX
                warning.zRotation = -angle
                warning.position = CGPoint(x: dx * cos(angle), y: -dx * sin(angle))
                warning.isHidden = obstacle.node.position.x < ship.position.x
            }
        }
        var closeCallsPassed = 0   // CLOSE CALL: judged as a near miss, and the ship did not hit it
        var needlesPassed = 0      // THREAD THE NEEDLE: the same for the marked rocks
        obstacles.removeAll { obstacle in
            guard obstacle.node.position.x < -obstacle.radius - 20 else { return false }
            if obstacle.nearMiss { closeCallsPassed += 1 }
            if obstacle.needle { needlesPassed += 1 }
            obstacle.node.removeFromParent()
            return true
        }
        if closeCallsPassed > 0, state == .playing { countCloseCalls(closeCallsPassed) }
        if needlesPassed > 0, state == .playing { awardMedal(.threadTheNeedle) }
        // Spawn after the existing rocks moved, so a new rock is exactly where the beat plan put it.
        if state == .playing {
            if rocksHandedOver { spawnRockOnBeat() } else { replayRecordedRocks() }
        }
    }

    // MARK: - Missiles

    private func clearMissiles() {
        for missile in missiles {
            missile.warning.removeFromParent()
            missile.head.removeFromParent()
        }
        missiles.removeAll()
    }

    /// Picks a lane near the ship that is open ground-to-ceiling across the whole screen, and shows the warning.
    private func spawnMissileWarning() {
        var floorTop: CGFloat = 0
        var ceilBottom = size.height
        for x in stride(from: CGFloat(0), through: size.width + 200, by: 50) {
            let t = terrain(at: x)
            floorTop = max(floorTop, t.floorY)
            ceilBottom = min(ceilBottom, t.ceilY)
        }
        let low = floorTop + 30, high = ceilBottom - 30
        // No missile while a high pass is on the screen or coming (the same as having no open lane).
        guard low < high, !segments.contains(where: { $0.isPass }) else { missileTimer = 1; return }   // try again soon
        let y = min(max(ship.position.y + CGFloat.random(in: -70...70), low), high)
        showMissileWarning(atY: y, timeLeft: missileWarnTime)
    }

    /// Shows the warning for a missile in the lane at height `y`; it launches when `timeLeft` has run out.
    private func showMissileWarning(atY y: CGFloat, timeLeft: CGFloat) {
        let gold = UIColor(red: 1, green: 0.75, blue: 0.1, alpha: 1)

        let warning = SKNode()
        warning.zPosition = 3.7   // above the dark layer, so it shows in Blackout and Eclipse too
        let indicator = SKNode()
        indicator.position = CGPoint(x: size.width - 40, y: y)
        let ring = SKShapeNode(circleOfRadius: 17)
        ring.strokeColor = gold
        ring.lineWidth = 3
        indicator.addChild(ring)
        let mark = SKLabelNode(text: "!")
        mark.fontName = "AvenirNext-Heavy"
        mark.fontSize = 22
        mark.fontColor = gold
        mark.verticalAlignmentMode = .center
        mark.horizontalAlignmentMode = .center
        indicator.addChild(mark)
        let arrowPath = CGMutablePath()
        arrowPath.move(to: CGPoint(x: -30, y: 0))
        arrowPath.addLine(to: CGPoint(x: -150, y: 0))
        arrowPath.move(to: CGPoint(x: -140, y: 8))
        arrowPath.addLine(to: CGPoint(x: -150, y: 0))
        arrowPath.addLine(to: CGPoint(x: -140, y: -8))
        let arrow = SKShapeNode(path: arrowPath)
        arrow.strokeColor = .white
        arrow.lineWidth = 2
        indicator.addChild(arrow)
        indicator.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.2), .fadeAlpha(to: 1, duration: 0.2)])))
        warning.addChild(indicator)
        addChild(warning)

        // The missile itself: a white square with a soft glow, hidden until it launches.
        let head = SKSpriteNode(color: .white, size: CGSize(width: 22, height: 22))
        let glow = SKSpriteNode(texture: glowTexture, size: CGSize(width: 90, height: 90))
        glow.blendMode = .add
        glow.alpha = 0.6
        head.addChild(glow)
        head.zPosition = 3.6
        head.isHidden = true
        addChild(head)
        missiles.append(Missile(warning: warning, head: head, y: y, timeLeft: timeLeft))
    }

    func updateMissiles(dt: CGFloat) {
        guard state == .playing else {
            if !missiles.isEmpty { clearMissiles() }   // crash, finish or reset: nothing stays
            return
        }
        // No missiles in Sprint (its rocks are timed to the beat) or while racing a ghost (it never met them).
        if mode != .sprint, activeRace == nil, runTime > 0 {
            missileTimer -= dt
            if missileTimer <= 0 {
                missileTimer = CGFloat.random(in: 8...13) * (1 - 0.4 * progress)
                spawnMissileWarning()
            }
        }

        // Seeded run: the warnings come from the list of the course (the same for all players).
        if isVersusRun, let course = versusCourse, runTime > 0 {
            while nextMissileIndex < course.missiles.count, CGFloat(course.missiles[nextMissileIndex].time) <= runTime {
                let planned = course.missiles[nextMissileIndex]
                nextMissileIndex += 1
                // A late frame must not make the warning longer.
                showMissileWarning(atY: CGFloat(planned.y), timeLeft: missileWarnTime - (runTime - CGFloat(planned.time)))
            }
        }

        let speed = max(1300, size.width * 1.7) * 1.2   // 20% faster than the first version
        let hitRadius: CGFloat = 12 + shipRadius * 0.8
        var index = 0
        while index < missiles.count {
            var missile = missiles[index]
            if !missile.flying {
                missile.timeLeft -= dt
                if missile.timeLeft <= 0 {
                    missile.flying = true
                    missile.warning.removeFromParent()
                    missile.head.position = CGPoint(x: size.width + 30, y: missile.y)
                    missile.head.isHidden = false
                }
                missiles[index] = missile
                index += 1
                continue
            }
            let oldX = missile.head.position.x
            let newX = oldX - speed * dt
            missile.head.position.x = newX
            missile.head.zRotation += 9 * dt
            spawnMissileTrail(at: missile.head.position)

            // The missile moves up to ~30 points a frame, so test the whole stretch it covered.
            if abs(missile.y - ship.position.y) < hitRadius,
               ship.position.x > newX - hitRadius, ship.position.x < oldX + hitRadius {
                // The missile is used up. The ship survives if it still has a shield.
                missile.head.removeFromParent()
                missiles.remove(at: index)
                awardMedal(.directHit, showMoment: false)   // on the result screen, not during the run
                hitByMissile()
                if state != .playing { clearMissiles(); return }
                continue
            }
            if newX < -40 {
                missile.head.removeFromParent()
                missiles.remove(at: index)
                // EVASION: it left the screen without a hit.
                missilesEvaded += 1
                if missilesEvaded >= MedalRules.evasionMissiles { awardMedal(.evasion) }
                continue
            }
            missiles[index] = missile
            index += 1
        }
    }

    /// One tumbling square that stays where the missile was and fades out.
    private func spawnMissileTrail(at point: CGPoint) {
        let side = CGFloat.random(in: 6...16)
        let piece = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
        piece.position = CGPoint(x: point.x + 10, y: point.y + CGFloat.random(in: -4...4))
        piece.zRotation = CGFloat.random(in: 0..<(.pi))
        piece.alpha = 0.6
        piece.zPosition = 3.55
        addChild(piece)
        piece.run(.sequence([
            .group([.fadeOut(withDuration: 0.5),
                    .rotate(byAngle: CGFloat.random(in: -2...2), duration: 0.5),
                    .scale(to: 0.3, duration: 0.5)]),
            .removeFromParent()
        ]))
    }
}
