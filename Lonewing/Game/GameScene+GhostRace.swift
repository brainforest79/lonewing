import SpriteKit
import UIKit

// MARK: - Ghost race

/// The ghost race: recording a run and racing against the best one.
extension GameScene {
    /// How far the tunnel has scrolled, in points. In a seeded run this is exact (from the run time alone);
    /// in all other runs it follows `distance`, so that the saved ghost keeps working.
    var courseOffset: CGFloat {
        isVersusRun ? distanceScrolled(upTo: runTime) : distance * metersPerPoint
    }

    /// Starts a new recording from the terrain that exists right now.
    func startRecording() {
        let startX = (segments.first?.x ?? 0) - ship.position.x + courseOffset
        recording = GhostRun(sceneWidth: size.width, sceneHeight: size.height, ship: Ship.selected.rawValue,
                             distance: 0, terrainStartX: startX,
                             floorH: segments.map(\.floorH), ceilH: segments.map(\.ceilH),
                             rocks: [], firstRockTime: nil, flightY: [])
    }

    /// The shortest wait (at least `raceMinWait`) after which the first recorded rock reaches the ship
    /// exactly on an even beat. The start of the race is aligned with the song, not the other way around.
    private func raceLeadInWait(firstRockTime: Double?) -> TimeInterval {
        guard let firstRockTime else { return raceMinWait }
        let period = 2 * beatInterval
        let duration = MusicPlayer.shared.gameTrackDuration
        var wait = raceMinWait
        for _ in 0..<4 {
            var arrival = musicTime + wait + firstRockTime
            if arrival >= duration { arrival -= duration }   // the beats start again at 0 there
            let rest = arrival.truncatingRemainder(dividingBy: period)
            if rest < 1e-9 || period - rest < 1e-9 { break }
            wait += period - rest
        }
        return wait
    }

    /// Sets up a ghost race: recorded terrain, no rocks yet, a flat lead-in and the ship in the open space.
    func beginRace(against run: GhostRun) {
        activeRace = run
        // A network race starts at the shared moment; every other race waits for the beat.
        let wait = isNetworkRace ? max(0, networkStartAt - CACurrentMediaTime())
                                 : raceLeadInWait(firstRockTime: run.firstRockTime)
        raceLeadIn = CGFloat(wait)
        runTime = -raceLeadIn
        distance = runTime * startSpeed / metersPerPoint
        ghostEndTimer = 0
        ghostHitIndex = 0
        ghostDeathShown = false

        for obstacle in obstacles { obstacle.node.removeFromParent() }
        obstacles.removeAll()
        terrainReplayIndex = 0
        rockReplayIndex = 0
        rocksHandedOver = false
        minNewRockCourseX = nil

        // Recorded terrain, shifted by the lead-in. Left of its first point the ground is flat.
        let shipX = ship.position.x
        let firstX = run.terrainStartX - courseOffset + shipX
        segments.removeAll()
        var flatX = firstX - segmentSpacing
        var flat: [Segment] = []
        while true {
            flat.append(Segment(x: flatX, floorH: run.floorH[0], ceilH: run.ceilH[0]))
            if flatX <= -segmentSpacing { break }
            flatX -= segmentSpacing
        }
        segments = flat.reversed()
        var x = firstX
        while x < size.width + terrainLookahead, terrainReplayIndex < run.floorH.count {
            segments.append(Segment(x: x, floorH: run.floorH[terrainReplayIndex], ceilH: run.ceilH[terrainReplayIndex]))
            terrainReplayIndex += 1
            x += segmentSpacing
        }
        if terrainReplayIndex >= run.floorH.count { restartTerrainSection() }

        let t = terrain(at: shipX)
        ship.position.y = (t.floorY + t.ceilY) / 2
        shipVelocityY = 0
        pendingDrag = 0

        // The new recording begins as a copy of the course; only what comes after it is added.
        var copy = run
        copy.ship = Ship.selected.rawValue
        copy.distance = 0
        copy.flightY = []
        copy.hits = []
        recording = copy

        ghostShip.path = (Ship(rawValue: run.ship) ?? .dart).path(scale: 1)
        ghostShip.alpha = 0
        ghostShip.isHidden = false
    }

    /// After the last recorded point the generator takes over: it continues from the heights of that point, with a new
    /// section and a new waiting time.
    func restartTerrainSection() {
        guard let last = segments.last else { return }
        terrainWalker.continueAfter(floorH: Double(last.floorH), ceilH: Double(last.ceilH), random: &terrainRandom)
    }

    /// Adds the ship's y for every full meter that distance has passed (interpolated inside a frame).
    func recordFlight() {
        guard state == .playing, recording != nil else { return }
        let y = ship.position.y
        let reached = Int(distance.rounded(.down))
        while recNextMeter <= reached {
            let span = distance - recPrevDistance
            let t = span > 0 ? min(1, max(0, (CGFloat(recNextMeter) - recPrevDistance) / span)) : 1
            recording?.flightY.append(recPrevY + (y - recPrevY) * t)
            recNextMeter += 1
        }
        recPrevDistance = distance
        recPrevY = y
    }

    /// Ends the recording at a crash. It becomes the ghost if there is none, if the old ghost was
    /// flown on another screen size, or if this run went further.
    func finishRecording(meters: Int) {
        guard var run = recording else { return }
        recording = nil
        guard meters > 0 else { return }
        if let old = ghost, old.hasSize(of: size), meters <= old.distance { return }
        run.distance = meters
        ghost = run
        GhostStore.save(run)
    }

    /// Deletes the ghost in memory and its file.
    func clearGhost() {
        ghost = nil
        activeRace = nil
        GhostStore.delete()
    }

    /// A see-through burst (expanding ring plus sparks) where the ghost hit a rock or died.
    func showGhostBurst(at point: CGPoint, size scale: CGFloat, color: UIColor) {
        let ring = SKShapeNode(circleOfRadius: 14)
        ring.strokeColor = color.withAlphaComponent(0.8)
        ring.fillColor = .clear
        ring.lineWidth = 2
        ring.position = point
        ring.zPosition = 6
        addChild(ring)
        ring.run(.sequence([
            .group([.scale(to: 1 + 2.5 * scale, duration: 0.5), .fadeOut(withDuration: 0.5)]),
            .removeFromParent()
        ]))
        guard Setting.particles.isOn else { return }
        let e = SKEmitterNode()
        e.particleTexture = glowTexture
        e.particleBirthRate = 3000
        e.numParticlesToEmit = Int(50 * scale)
        e.particleLifetime = 0.7
        e.particleLifetimeRange = 0.3
        e.emissionAngleRange = .pi * 2
        e.particleSpeed = 160 * scale
        e.particleSpeedRange = 100
        e.particleAlpha = 0.6
        e.particleAlphaSpeed = -0.9
        e.particleScale = 0.25
        e.particleScaleSpeed = -0.25
        e.particleColor = color
        e.particleColorBlendFactor = 1
        e.particleBlendMode = .add
        e.position = point
        e.zPosition = 6
        addChild(e)
        e.run(.sequence([.wait(forDuration: 1.2), .removeFromParent()]))
    }

    /// Positions the ghost ship: it flies `ghostLead` points ahead of the player along its recorded path,
    /// and stays behind (scrolling away with the tunnel) when the path ends.
    func updateGhostShip(dt: CGFloat) {
        guard state == .playing, let race = activeRace, !race.flightY.isEmpty else {
            ghostShip.isHidden = true
            return
        }
        let lastMeter = CGFloat(race.flightY.count - 1)
        let meter = distance + ghostLead / metersPerPoint
        let reachedEnd = meter >= lastMeter

        var alpha: CGFloat = raceLeadIn > 0 ? min(1, max(0, (runTime + raceLeadIn) / raceLeadIn)) : 1
        var x = ship.position.x + ghostLead
        // Show every rock the ghost hit when it gets there, and show when it dies.
        let ghostPosition = CGPoint(x: ship.position.x + ghostLead, y: race.flightY(atMeter: meter))
        while ghostHitIndex < race.hits.count, race.hits[ghostHitIndex].meter <= meter {
            showGhostBurst(at: ghostPosition, size: race.hits[ghostHitIndex].isLarge ? 1.6 : 1,
                           color: UIColor(white: 1, alpha: 1))
            ghostHitIndex += 1
        }
        if reachedEnd {
            if !ghostDeathShown {
                ghostDeathShown = true
                // A ghost that completed the level did not crash: no red burst at the end of its path.
                if race.distance != Int(levelLength) {
                showGhostBurst(at: CGPoint(x: ship.position.x + ghostLead, y: race.flightY(atMeter: lastMeter)),
                               size: 2.4, color: UIColor(red: 1, green: 0.35, blue: 0.35, alpha: 1))
                }
            }
            x = ship.position.x + (lastMeter - distance) * metersPerPoint
            ghostEndTimer += dt
            alpha *= max(0, 1 - ghostEndTimer / ghostEndFade)
        }
        // The ghost goes out before the black hole takes the player's ship.
        if let blackHoleTime { alpha *= 1 - DebrisPassage.smooth(blackHoleTime, 20, 26) }
        ghostShip.isHidden = alpha <= 0 || x < -60
        guard !ghostShip.isHidden else { return }
        ghostShip.alpha = alpha

        // Tilt like the player's ship does: from the slope of the path 2 m before to 2 m after.
        let before = min(max(meter - 2, 0), lastMeter)
        let after = min(max(meter + 2, 0), lastMeter)
        var angle: CGFloat = 0
        if after > before {
            angle = atan2(race.flightY(atMeter: after) - race.flightY(atMeter: before),
                          (after - before) * metersPerPoint)
        }
        ghostShip.position = CGPoint(x: x, y: race.flightY(atMeter: meter))
        ghostShip.zRotation = angle * 0.8
    }
}
