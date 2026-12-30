import SpriteKit
import UIKit

// MARK: - Versus race

/// Versus: the seeded run and the network race.
extension GameScene {
    /// The play area of a seeded run: always 800 x 400 points, scaled to fit the screen with black bars.
    func enterFixedPlayArea() {
        scaleMode = .aspectFit
        // A new size calls didChangeSize, which resets the game.
        size = CGSize(width: VersusCourse.areaWidth, height: VersusCourse.areaHeight)
    }

    /// Back to the normal play area: the scene is as large as the view again.
    func leaveFixedPlayArea() {
        scaleMode = .resizeFill
        if let view { size = view.bounds.size }
    }

    /// View points per scene point: 1 in all normal runs, the aspect-fit scale in a seeded run.
    var viewScale: CGFloat {
        guard isVersusRun, let view, size.width > 0, size.height > 0 else { return 1 }
        return min(view.bounds.width / size.width, view.bounds.height / size.height)
    }

    enum Side { case left, right }

    /// The safe-area inset of the view on one side, in scene points. In a seeded run the black bar counts as
    /// safe area already, so it is subtracted and the rest is changed from view points to scene points.
    func safeInset(_ side: Side) -> CGFloat {
        guard let view else { return 0 }
        let inset = side == .left ? view.safeAreaInsets.left : view.safeAreaInsets.right
        guard isVersusRun else { return inset }
        let scale = viewScale
        let bar = max(0, (view.bounds.width - size.width * scale) / 2)
        return max(0, inset - bar) / scale
    }

    /// Makes the course for this seed and level (once per run) and starts it with the ghost race replay:
    /// the lead-in, the alignment with the beat, the terrain and the rocks.
    func beginVersusRun(seed: UInt64) {
        let course: VersusCourse
        if let cached = versusCourse, cached.seed == seed, cached.level == mode {
            course = cached
        } else {
            course = VersusCourse.make(seed: seed, level: mode, tuning: tuning,
                                       raceMeters: VersusCourse.raceMeters(for: mode))
            versusCourse = course
        }
        beginRace(against: course.run)
        // A seeded run has no ghost and is never recorded.
        recording = nil
        ghostShip.isHidden = true
        nextMissileIndex = 0
        updateVersusInfo()
    }

    /// DEBUG: the line at the bottom left, e.g. "COMET 2 9F3A10C4".
    func updateVersusInfo() {
        #if DEBUG
        if let seed = versusSeed, let course = versusCourse {
            versusInfoLabel.text = "\(mode.title) \(seed) \(course.fingerprintText)"
            versusInfoLabel.isHidden = false
        } else {
            versusInfoLabel.isHidden = true
        }
        #endif
    }

    /// The race is over: the same screen as a completed level, but nothing is saved.
    func completeVersusRace() {
        beginFinish { [weak self] in
            guard let self else { return }
            if self.isNetworkRace {
                self.raceReporter?.raceFinished(hits: self.versusHits)   // the results page of Versus shows the rest
            } else {
                self.showVersusComplete()
            }
        }
    }
}

// MARK: - Versus network race

extension GameScene: VersusRaceDisplay {
    func buildNetworkRaceUI() {
        countdownLabel.fontSize = 120
        countdownLabel.fontColor = UIColor(white: 1, alpha: 0.9)
        countdownLabel.verticalAlignmentMode = .center
        countdownLabel.horizontalAlignmentMode = .center
        countdownLabel.zPosition = 95
        countdownLabel.isHidden = true
        cam.addChild(countdownLabel)
        flyingLabel.fontSize = 11
        flyingLabel.fontColor = UIColor(white: 1, alpha: 0.7)
        flyingLabel.verticalAlignmentMode = .center
        flyingLabel.horizontalAlignmentMode = .center
        flyingLabel.zPosition = 95
        flyingLabel.isHidden = true
        cam.addChild(flyingLabel)
    }

    /// Starts a race from the waiting room with the course that is ready. `startAt` is on the clock of
    /// CACurrentMediaTime() of this phone (the session has changed it from the clock of the host).
    func startVersusRace(course: VersusCourse, startAt: TimeInterval, opponents: [VersusOpponent]) {
        removeOpponentNodes(animated: false)
        isNetworkRace = true
        networkStartAt = startAt
        clockCorrection = nil
        reportTimer = 0
        songSyncDue = nil
        songSyncStep = 0
        shownCountdown = 0
        mode = course.level
        isGhostRace = false
        versusSeed = course.seed
        versusCourse = course
        enterFixedPlayArea()   // a new size resets the game ...
        resetGame()            // ... and when the size is right already, this does it
        hasLeftLanding = true
        scoreLabel.isHidden = false
        bestLabel.isHidden = false
        shieldHUD.isHidden = false
        for opponent in opponents {
            let ship = OpponentShip(opponent)
            opponentShips[opponent.slot] = ship
            addChild(ship.container)
        }
        startGame()   // uses versusCourse, which is ready: beginRace sets runTime to now - startAt
        networkTime = runTime
        setFlying(opponents.count + 1, of: opponents.count + 1)
    }

    /// The run time that the shared clock asks for now.
    private func networkTarget(_ currentTime: TimeInterval) -> CGFloat {
        CGFloat(currentTime + (clockCorrection ?? 0) - networkStartAt)
    }

    /// How many seconds this phone is late against the shared clock (0 during the lead-in).
    func networkLag(_ currentTime: TimeInterval) -> CGFloat {
        runTime > 0 ? networkTarget(currentTime) - runTime : 0
    }

    /// The step of the run time of this frame. Before the start it is exactly what the clock asks for. After
    /// the start it is dt, with at most 25 percent of dt added or taken away to get back to the clock without a jump.
    func networkStep(dt: CGFloat, currentTime: TimeInterval) -> CGFloat {
        let target = networkTarget(currentTime)
        if runTime < 0 { return max(0, target - runTime) }
        let limit = 0.25 * dt
        return dt + max(-limit, min(limit, target - (runTime + dt)))
    }

    /// Everything of a network race that happens after the normal frame: the clock of the others, the song,
    /// the countdown, the ships of the others and the values for the session.
    func updateNetworkRace(dt: CGFloat, currentTime: TimeInterval) {
        if state == .playing {
            networkTime = runTime
            // Without music the song clock follows the race clock (an even beat at run time 0).
            if MusicPlayer.shared.gameTrackTime == nil {
                let duration = MusicPlayer.shared.gameTrackDuration
                let t = TimeInterval(runTime).truncatingRemainder(dividingBy: duration)
                musicTime = t < 0 ? t + duration : t
            }
            reportTimer += dt
            if reportTimer >= 1.0 / 20 {
                reportTimer = reportTimer.truncatingRemainder(dividingBy: 1.0 / 20)
                raceReporter?.raceFrame(runTime: Double(runTime), y: Double(ship.position.y), hits: versusHits)
            }
        } else {
            networkTime = networkTarget(currentTime)   // the others fly on
        }
        updateCountdown()
        syncSong(currentTime: currentTime)
        updateOpponents(dt: dt)
    }

    /// 3, 2, 1 in the middle of the screen while the run time is between -3 and 0.
    private func updateCountdown() {
        var number = 0
        if state == .playing, runTime < 0 {
            let n = Int((-runTime).rounded(.up))
            if n >= 1 && n <= 3 { number = n }
        }
        guard number != shownCountdown else { return }
        shownCountdown = number
        countdownLabel.removeAllActions()
        if number == 0 {
            countdownLabel.isHidden = true
        } else {
            countdownLabel.text = "\(number)"
            countdownLabel.isHidden = false
            countdownLabel.setScale(1.25)
            countdownLabel.run(.scale(to: 1, duration: 0.25))
        }
    }

    // MARK: The song

    /// How far the song is from "an even beat at run time 0" (-0.353 ... 0.353 s): the song time at run time 0
    /// minus the nearest multiple of 2 beats. nil when the music is off.
    private func songError() -> TimeInterval? {
        guard let track = MusicPlayer.shared.gameTrackTime else { return nil }
        let duration = MusicPlayer.shared.gameTrackDuration
        var atZero = track - TimeInterval(runTime)   // run time is below 0 in the lead-in
        if atZero >= duration { atZero -= duration }   // the beats start again at 0 there (as in raceLeadInWait)
        let period = 2 * beatInterval
        var error = atZero.truncatingRemainder(dividingBy: period)
        if error > period / 2 { error -= period }
        if error < -period / 2 { error += period }
        return error
    }

    /// About 1 s after the game track started, the song is moved by the smallest step so that an even beat is at run
    /// time 0. It never restarts. Then it is measured again, and corrected one more time if it is more than 0.03 s
    /// off. Nothing changes after run time -0.5.
    private func syncSong(currentTime: TimeInterval) {
        guard songSyncStep < 2, state == .playing else { return }
        guard runTime < -0.5 else { songSyncStep = 2; return }
        guard let due = songSyncDue else {
            songSyncDue = currentTime + 1.0   // the track started with startGame()
            return
        }
        guard currentTime >= due else { return }
        if let error = songError() {
            if abs(error) > 0.03 { MusicPlayer.shared.shiftGameTrack(by: -error) }
        }
        songSyncStep += 1
        songSyncDue = currentTime + 0.5   // the shift takes 0.04 s; then measure again
    }

    // MARK: The other ships

    func opponentSample(slot: Int, runTime time: Double, y: Double) {
        guard isNetworkRace, let opponent = opponentShips[slot], time.isFinite, y.isFinite,
              time > (opponent.times.last ?? -.infinity) else { return }
        opponent.times.append(time)
        opponent.ys.append(CGFloat(y))
        // Only the last second is needed (and always the two samples around a time).
        while opponent.times.count > 2, opponent.times[1] < time - 1 {
            opponent.times.removeFirst()
            opponent.ys.removeFirst()
        }
    }

    private func updateOpponents(dt: CGFloat) {
        guard !opponentShips.isEmpty else { return }
        let time = networkTime - opponentDelay
        let scrollNow = distanceScrolled(upTo: networkTime)
        let x = max(30, ship.position.x - (scrollNow - distanceScrolled(upTo: time)))
        for opponent in opponentShips.values {
            guard let y = opponent.y(at: Double(time)) else { continue }
            opponent.container.isHidden = false
            opponent.container.position = CGPoint(x: x, y: y)
            // Tilt from the change of y, as the ghost ship does (the slope of the path).
            if let last = opponent.lastY, dt > 0 {
                let angle = atan2((y - last) / dt, max(speedValue, 1)) * 0.8
                opponent.shape.zRotation += (angle - opponent.shape.zRotation) * (1 - pow(0.7, dt * 120))
            }
            opponent.lastY = y
        }
    }

    /// An opponent crashed: a burst in its color at its place, then the ship is gone.
    func opponentOut(slot: Int) {
        guard let opponent = opponentShips.removeValue(forKey: slot) else { return }
        if !opponent.container.isHidden {
            showGhostBurst(at: opponent.container.position, size: 1.6, color: opponent.color)
        }
        opponent.container.removeFromParent()
    }

    /// An opponent finished or the connection was lost: the ship fades out.
    func opponentGone(slot: Int) {
        guard let opponent = opponentShips.removeValue(forKey: slot) else { return }
        opponent.container.run(.sequence([.fadeOut(withDuration: 0.5), .removeFromParent()]))
    }

    func removeOpponents() {
        removeOpponentNodes(animated: true)
        setFlying(0, of: 0)
    }

    private func removeOpponentNodes(animated: Bool) {
        for opponent in opponentShips.values {
            if animated {
                opponent.container.run(.sequence([.fadeOut(withDuration: 0.3), .removeFromParent()]))
            } else {
                opponent.container.removeFromParent()
            }
        }
        opponentShips = [:]
    }

    /// "FLYING 3 / 4" at the top center. The text only changes when the numbers change.
    func setFlying(_ flying: Int, of total: Int) {
        guard isNetworkRace, total > 0 else {
            shownFlying = ""
            flyingLabel.isHidden = true
            return
        }
        let text = "FLYING \(flying) / \(total)"
        guard text != shownFlying else { return }
        shownFlying = text
        flyingLabel.text = text
        flyingLabel.isHidden = false
    }

    /// The race is over for this phone: the same clean-up as going back to the lobby from a seeded run, without
    /// telling the landing screen. The opponents are removed.
    func endVersusRace() {
        removeOpponentNodes(animated: false)
        isNetworkRace = false
        shownCountdown = 0
        countdownLabel.removeAllActions()
        countdownLabel.isHidden = true
        shownFlying = ""
        flyingLabel.isHidden = true
        hasLeftLanding = false
        isGhostRace = false
        mode = .adrift
        versusSeed = nil
        versusCourse = nil
        updateVersusInfo()
        leaveFixedPlayArea()
        resetGame()
        MusicPlayer.shared.lobby()
    }
}
