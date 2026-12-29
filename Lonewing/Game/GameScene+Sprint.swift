import SpriteKit
import UIKit

// MARK: - Sprint

/// Sprint mode: the boost, the streak, the shield harvest and the split times.
extension GameScene {
    /// Boost and finish values are zero at the start of every run.
    func resetSprintState() {
        boost = 0
        boostHold = 0
        skimBoost = 0
        rockBoost = 0
        streak = 0
        streakMisses = 0
        streakBoost = 0
        finishTimer = 0
        finishedTime = 0
        splitTimes.removeAll()
        stopHarvests(fade: false)
        shield.removeAction(forKey: "harvestPulse")
        shield.setScale(1)
    }

    /// Keeps the best time ever for each split, also from runs that crashed later. 0 = no time yet.
    /// Written to UserDefaults only when a split improves (at most a few times per run).
    func recordBestSplit(at index: Int, time: Int) {
        var best = sprintBestSplits
        while best.count < sprintSplitMeters.count { best.append(0) }
        guard best[index] == 0 || time < best[index] else { return }
        best[index] = time
        sprintBestSplits = best
    }

    // MARK: - Sprint harvest

    /// One shield point back, never above the maximum. Used by the timer and by a harvest.
    func addShieldPoint() {
        shieldPoints = min(maxShield, shieldPoints + 1)
        updateShieldDisplay()
        // SECOND WIND: the shield was gone in this run and is all back now.
        if shieldPoints == maxShield && shieldWasEmpty { awardMedal(.secondWind) }
    }

    /// Mixes two colors (t = 0 gives `a`, t = 1 gives `b`).
    private func blended(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var (r1, g1, b1, a1) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        var (r2, g2, b2, a2) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    /// Squares come out of the rock, wait behind the ship and are pulled into it. The rest happens in
    /// `updateHarvests`. With particles off there are no squares, but the point still comes at the same time.
    private func startHarvest(from obstacle: Obstacle) {
        var squares: [HarvestSquare] = []
        if Setting.particles.isOn {
            let rockPosition = obstacle.node.position
            let toShip = atan2(ship.position.y - rockPosition.y, ship.position.x - rockPosition.x)
            let side: CGFloat = rockPosition.y > ship.position.y ? 1 : -1   // the side where the rock was
            let rockColor = obstacle.node.strokeColor
            let last = max(1, harvestSquares - 1)
            for i in 0..<harvestSquares {
                let angle = toShip + CGFloat.random(in: -1.0...1.0)   // the side of the rock that faces the ship
                let distance = obstacle.radius * CGFloat.random(in: 0.75...0.95)
                let edgeLength = CGFloat.random(in: 5...9)
                let node = SKSpriteNode(color: blended(rockColor, .white, 0.5),
                                        size: CGSize(width: edgeLength, height: edgeLength))
                node.zPosition = 4.8   // under the ship (5): the squares vanish behind it
                node.zRotation = CGFloat.random(in: 0...(2 * .pi))
                addChild(node)
                let square = HarvestSquare(
                    node: node,
                    start: CGPoint(x: rockPosition.x + cos(angle) * distance, y: rockPosition.y + sin(angle) * distance),
                    offset: CGPoint(x: -CGFloat.random(in: 40...100), y: side * CGFloat.random(in: 25...60)),
                    startColor: blended(rockColor, .white, 0.5),
                    spin: CGFloat.random(in: 0.8...2.5) * (Bool.random() ? 1 : -1),
                    phase: CGFloat.random(in: 0...(2 * .pi)),
                    curve: CGFloat.random(in: 8...16) * (Bool.random() ? 1 : -1),
                    pullStart: harvestHang + harvestStagger * CGFloat(i) / CGFloat(last))
                node.position = square.start
                squares.append(square)
            }
        }
        harvests.append(Harvest(rock: obstacle.node, squares: squares))
    }

    /// Moves all squares by their harvest's age: break free, wait, pull. The ship moves while they fly, so
    /// the positions are calculated on every frame (no SKActions). Not called while paused.
    func updateHarvests(dt: CGFloat) {
        guard !harvests.isEmpty else { return }
        let total = harvestHang + harvestStagger + harvestPull
        var rewards = 0
        var index = harvests.count - 1
        while index >= 0 {
            harvests[index].age += dt
            let age = harvests[index].age
            var s = harvests[index].squares.count - 1
            while s >= 0 {
                var square = harvests[index].squares[s]
                // The waiting point follows the ship, with a slow drift; always on the screen.
                var wait = CGPoint(x: ship.position.x + square.offset.x + sin(age * 1.2 + square.phase) * 4,
                                   y: ship.position.y + square.offset.y + cos(age * 0.9 + square.phase * 1.3) * 3)
                wait.x = min(max(wait.x, 6), size.width - 6)
                wait.y = min(max(wait.y, 6), size.height - 6)
                if age < square.pullStart {
                    // Break free: away from the rock, slower and slower.
                    let p = min(1, age / harvestHang)
                    let e = 1 - (1 - p) * (1 - p)
                    square.node.position = CGPoint(x: square.start.x + (wait.x - square.start.x) * e,
                                                   y: square.start.y + (wait.y - square.start.y) * e)
                } else {
                    if !square.isPulling {
                        square.isPulling = true
                        square.pullFrom = wait
                    }
                    let q = min(1, (age - square.pullStart) / harvestPull)
                    if q >= 1 {
                        square.node.removeFromParent()
                        harvests[index].squares.remove(at: s)
                        s -= 1
                        continue
                    }
                    // Slow at first, then fast, on a small curve; it shrinks to 40 percent in the last part.
                    let f = q * q
                    let target = ship.position
                    let dx = target.x - square.pullFrom.x, dy = target.y - square.pullFrom.y
                    let length = max(1, (dx * dx + dy * dy).squareRoot())
                    let bend = sin(.pi * f) * square.curve
                    square.node.position = CGPoint(x: square.pullFrom.x + dx * f - dy / length * bend,
                                                   y: square.pullFrom.y + dy * f + dx / length * bend)
                    square.node.setScale(q > 0.6 ? 1 - 0.6 * (q - 0.6) / 0.4 : 1)
                    square.node.color = blended(square.startColor, .white, q)
                }
                square.node.zRotation += square.spin * dt   // they turn slowly
                harvests[index].squares[s] = square
                s -= 1
            }
            if age >= total && harvests[index].squares.isEmpty {
                harvests.remove(at: index)
                rewards += 1
            }
            index -= 1
        }
        for _ in 0..<rewards { completeHarvest() }
    }

    /// The last square has arrived: one shield point (unless the timer was faster), the outline swells a little.
    private func completeHarvest() {
        guard shieldPoints < maxShield else { return }
        addShieldPoint()
        if shieldPoints >= maxShield { shieldRegenTimer = 0 }   // full: the timer starts again from 0
        shield.removeAction(forKey: "harvestPulse")
        shield.run(.sequence([.scale(to: 1.15, duration: 0.1), .scale(to: 1, duration: 0.1)]), withKey: "harvestPulse")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    /// Ends all harvests without a reward. The squares fade out in 0.2 s, or go at once.
    func stopHarvests(fade: Bool) {
        for harvest in harvests {
            for square in harvest.squares {
                if fade {
                    square.node.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
                } else {
                    square.node.removeFromParent()
                }
            }
        }
        harvests.removeAll()
    }

    /// Remembers how close the rock came (all modes), and when it is behind the ship judges it one time:
    /// a near miss when its smallest clearance was below `nearMissDistance`. In Sprint the judgement
    /// goes on to the streak; the CLOSE CALL medal counts it later (see `updateObstacles`).
    func judgeRock(at index: Int, clearance: CGFloat) {
        obstacles[index].minClearance = min(obstacles[index].minClearance, clearance)
        guard !obstacles[index].judged, obstacles[index].node.position.x < ship.position.x else { return }
        obstacles[index].judged = true
        let isNearMiss = obstacles[index].minClearance < nearMissDistance
        obstacles[index].nearMiss = isNearMiss
        if mode == .sprint { trackStreak(nearMiss: isNearMiss) }
        // Sprint: a near miss while a shield point is missing (and not already on its way) starts a harvest.
        if mode == .sprint, isNearMiss, shieldPoints + harvests.count < maxShield {
            startHarvest(from: obstacles[index])
        }
    }

    /// Sprint streak: a near miss adds one (up to the maximum). One rock passed without a near miss is free;
    /// a second one in a row ends the streak. A hit ends it too (see `hitObstacle`).
    private func trackStreak(nearMiss: Bool) {
        if nearMiss {
            streak = min(sprintStreakMax, streak + 1)
            streakMisses = 0
        } else {
            streakMisses += 1
            if streakMisses > sprintStreakMissesAllowed {
                streak = 0
                streakMisses = 0
            }
        }
    }

    /// Sprint: the boost rises while skimming (and for `sprintBoostHold` after), then falls back to 0.
    func updateBoost(dt: CGFloat, skimming: Bool) {
        boostHold = skimming ? sprintBoostHold : max(0, boostHold - dt)
        if skimming || boostHold > 0 {
            if skimBoost == 0 { UIImpactFeedbackGenerator(style: .light).impactOccurred() }   // a boost starts
            skimBoost = min(1, skimBoost + dt / sprintBoostRise)
        } else {
            skimBoost = max(0, skimBoost - dt / sprintBoostFall)
        }
        rockBoost = max(0, rockBoost - sprintRockBoost * dt / sprintRockBoostTime)
        boost = max(skimBoost, rockBoost)
        // At the maximum streak a steady extra speed, switched on and off quickly.
        let streakTarget: CGFloat = streak >= sprintStreakMax ? 1 : 0
        let streakStep = dt / sprintStreakRamp
        streakBoost += max(-streakStep, min(streakStep, streakTarget - streakBoost))
    }
}
