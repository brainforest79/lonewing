import SpriteKit
import UIKit

// MARK: - Medals

/// Medals in a run, and the easter eggs.
extension GameScene {
    /// Draws the golden record one time: a flat gold disc, two thin darker rings, a small dark hole and three short
    /// dark lines on one side (so that the turning can be seen). Drawn large, then made one texture.
    func buildGoldenRecord() {
        let scale: CGFloat = 4
        let radius = EasterEggs.recordDiameter / 2 * scale
        let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let dark = UIColor(red: 0.45, green: 0.32, blue: 0.04, alpha: 1)
        let art = SKNode()
        func circle(_ r: CGFloat, fill: UIColor?, stroke: UIColor?, width: CGFloat = 0) {
            let node = SKShapeNode(circleOfRadius: r)
            node.fillColor = fill ?? .clear
            node.strokeColor = stroke ?? .clear
            node.lineWidth = width
            art.addChild(node)
        }
        circle(radius, fill: gold, stroke: nil)
        circle(radius * 0.8, fill: nil, stroke: dark, width: scale * 0.5)
        circle(radius * 0.52, fill: nil, stroke: dark, width: scale * 0.5)
        circle(radius * 0.1, fill: dark, stroke: nil)
        let lines = CGMutablePath()
        for degrees in [-16.0, 0.0, 16.0] {   // on the left side
            let angle = CGFloat(degrees) * .pi / 180
            lines.move(to: CGPoint(x: -cos(angle) * radius * 0.28, y: sin(angle) * radius * 0.28))
            lines.addLine(to: CGPoint(x: -cos(angle) * radius * 0.46, y: sin(angle) * radius * 0.46))
        }
        let marks = SKShapeNode(path: lines)
        marks.strokeColor = dark
        marks.lineWidth = scale * 0.6
        marks.lineCap = .round
        art.addChild(marks)

        if let texture = view?.texture(from: art) {
            goldenRecord.texture = texture
            goldenRecord.size = CGSize(width: EasterEggs.recordDiameter, height: EasterEggs.recordDiameter)
        } else {
            art.setScale(1 / scale)   // no view: use the nodes themselves
            goldenRecord.addChild(art)
            goldenRecord.size = CGSize(width: EasterEggs.recordDiameter, height: EasterEggs.recordDiameter)
        }
        goldenRecord.alpha = EasterEggs.recordAlpha
        goldenRecord.zPosition = EasterEggs.recordZ
        goldenRecord.isHidden = true
        addChild(goldenRecord)
    }

    /// At the start of a run: 1 in 40 gets a golden record, at a random time. Never in Blackout, Eclipse or a
    /// seeded run. System random numbers (not the numbers of the Versus course).
    func prepareGoldenRecord() {
        hideGoldenRecord()
        recordLaunchTime = nil
        guard !isVersusRun, mode != .blackout, mode != .eclipse else { return }
        #if DEBUG
        if EasterEggs.isTesting { recordLaunchTime = CGFloat(EasterEggs.testRecordSeconds); return }
        #endif
        guard Int.random(in: 0..<EasterEggs.recordOneIn) == 0 else { return }
        recordLaunchTime = CGFloat(Double.random(in: EasterEggs.recordEarliest...EasterEggs.recordLatest))
    }

    func hideGoldenRecord() {
        recordIsOut = false
        goldenRecord.isHidden = true
    }

    /// Comes in from the right edge one time, crosses slowly and turns. It is not a drifter (they come back).
    func updateGoldenRecord(scrolled: CGFloat, dt: CGFloat) {
        if !recordIsOut {
            guard state == .playing, let launch = recordLaunchTime, runTime >= launch else { return }
            recordLaunchTime = nil   // one time
            recordIsOut = true
            goldenRecord.zRotation = 0
            let height = CGFloat.random(in: EasterEggs.recordLowestHeight...EasterEggs.recordHighestHeight)
            goldenRecord.position = CGPoint(x: size.width + EasterEggs.recordDiameter, y: size.height * height)
            goldenRecord.isHidden = false
            return
        }
        goldenRecord.position.x -= scrolled * EasterEggs.recordScrollFactor
        goldenRecord.zRotation += 2 * .pi / EasterEggs.recordTurnSeconds * dt
        if goldenRecord.position.x < -EasterEggs.recordDiameter { hideGoldenRecord() }
    }

    // MARK: - Medals

    /// Gives a medal. A seeded (Versus) run never does. The first time, the medal is also noted for the result
    /// screen. `showMoment`: also show it in the middle of the screen (a place medal shows in every run; the
    /// other medals only when they are new).
    func awardMedal(_ medal: Medal, showMoment: Bool = true) {
        guard !isVersusRun else { return }
        let store = MedalStore.shared
        if medal.group != .places && store.has(medal) { return }
        let isNew = store.award(medal)
        if isNew { newMedals.insert(medal, at: 0) }   // newest first
        if showMoment && (isNew || medal.group == .places) { queueMedalMoment(medal) }
    }

    /// A medal waits until the one on the screen is gone. A milestone on the screen is removed.
    private func queueMedalMoment(_ medal: Medal) {
        milestoneLabel.removeAllActions()
        milestoneLabel.alpha = 0
        milestoneLabel.isHidden = true
        medalQueue.append(medal)
        if medalShowing == nil { showNextMedalMoment() }
    }

    private func showNextMedalMoment() {
        guard !medalQueue.isEmpty else {
            medalShowing = nil
            medalMoment.removeAllActions()
            medalMoment.alpha = 0
            medalMoment.isHidden = true
            return
        }
        let medal = medalQueue.removeFirst()
        medalShowing = medal
        medalMomentPicture.texture = medalTextures[medal]
        if let ly = medal.placeLightYears, let name = medal.placeName {
            // A place: the picture, the name of the place under it and under that the distance.
            let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
            medalMomentName.attributedText = withoutTrailingKern(
                spaced(name, size: 18, weight: .bold, color: name == "MILKY WAY CENTER" ? gold : .white))
            medalMomentName.position = CGPoint(x: 0, y: 8)
            medalMomentName.isHidden = false
            fit(medalMomentName, toWidth: size.width * 0.9)
            let text = NSMutableAttributedString(attributedString: spaced(lightYearsText(ly), size: 40, weight: .light))
            text.append(spaced(" LY", size: 40, weight: .light, color: gold))
            medalMomentLabel.attributedText = text
            medalMomentLabel.position = CGPoint(x: 0, y: -30)
        } else {
            medalMomentName.isHidden = true
            medalMomentLabel.attributedText = withoutTrailingKern(spaced(medal.title, size: 20, weight: .bold))
            medalMomentLabel.position = milestoneLabel.position
        }
        fit(medalMomentLabel, toWidth: size.width * 0.9)   // a long title gets smaller
        // Blackout: above the dark layer (3.5), like the milestone.
        medalMoment.zPosition = isBlackout ? 3.6 : 2.5
        medalMoment.removeAllActions()
        medalMoment.alpha = 0
        medalMoment.isHidden = false
        // The actions stop while the game is paused, so the time of the medal stops too.
        medalMoment.run(.sequence([
            .fadeAlpha(to: medalAlpha, duration: medalFadeIn),
            .wait(forDuration: medalHold),
            .fadeAlpha(to: 0, duration: medalFadeOut),
            .run { [weak self] in self?.showNextMedalMoment() }
        ]), withKey: "medal")
    }

    /// A crash, a finish, a reset, the lobby, a new run: the medal and all that wait go away.
    func clearMedalMoments() {
        medalQueue.removeAll()
        medalShowing = nil
        medalMoment.removeAllActions()
        medalMoment.alpha = 0
        medalMoment.isHidden = true
    }

    /// The medals that depend on the distance or on the run so far (places, levels and Sprint are given where
    /// they happen). Cheap: one light-year calculation per frame.
    func updateMedals() {
        guard state == .playing, !isVersusRun else { return }
        let reached = lightYears(Double(distance), mode) + 1e-6
        // OLD FRIEND: 26000 LY in any mode (a level that ends gives it in `completeLevel`).
        if reached >= MedalRules.oldFriendLightYears { awardMedal(.oldFriend) }
        switch mode {
        case .blackout:
            if reached >= MedalRules.blackoutLightYears { awardMedal(.blackout) }
        case .oneLife:
            if reached >= MedalRules.oneLifeLightYears { awardMedal(.oneLife) }
        case .sprint:
            break
        case .adrift, .astray, .forsaken, .eclipse, .comet:
            if rockHits == 0 && reached >= MedalRules.untouchedLightYears { awardMedal(.untouched) }
        }
        // LAST LIGHT: the LY flown with an empty shield, added up over the run. The scale is not linear, so the
        // difference of two results is added for each frame.
        if mode.isLevel {
            let now = lightYears(Double(distance), mode)
            if shieldPoints == 0 { emptyShieldLightYears += max(0, now - medalLightYears) }
            medalLightYears = now
            if emptyShieldLightYears + 1e-6 >= MedalRules.lastLightLightYears { awardMedal(.lastLight) }
        }
        // A ghost race (a seeded run also has `activeRace`, but it never gets here).
        if let race = activeRace, distance > CGFloat(race.distance) { awardMedal(.pastSelf) }
    }

    /// Rocks that were passed at a very short distance and are gone now.
    func countCloseCalls(_ count: Int) {
        closeCalls += count
        if closeCalls >= MedalRules.closeCallRocks { awardMedal(.closeCall) }
        if mode == .oneLife, closeCalls >= MedalRules.nervesOfSteelRocks { awardMedal(.nervesOfSteel) }
    }

    /// A run ended (crash, completed level, Sprint finish) with a distance larger than 0: it goes into the
    /// logbook, and the logbook medals are checked. A seeded run does not count. They show on the result screen.
    func logRun(meters: Int) {
        guard !isVersusRun, meters > 0 else { return }
        let log = Logbook.shared
        log.recordRun(mode: mode, lightYears: lightYears(Double(meters), mode))
        if log.runs >= MedalRules.oneMoreTimeRuns { awardMedal(.oneMoreTime, showMoment: false) }
        if log.totalLightYears + 1e-6 >= MedalRules.lightYearsFromHomeTotal {
            awardMedal(.lightYearsFromHome, showMoment: false)
        }
        if log.hasAllModes { awardMedal(.wanderer, showMoment: false) }
    }

    /// Result screen: the new medals of this run in the top right corner, in line with the lobby button.
    func layoutNewMedals() {
        goMedals.removeAllChildren()
        let shown = Array(newMedals.prefix(medalResultMax))
        guard !shown.isEmpty else { return }
        let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let right = size.width / 2 - max(24, safeInset(.right) + 8)
        let centerY = size.height / 2 - 52   // the center of the lobby button
        let step = medalResultSize + medalResultGap
        let left = right - (CGFloat(shown.count) * medalResultSize + CGFloat(shown.count - 1) * medalResultGap)
        for (i, medal) in shown.enumerated() {
            let picture = SKSpriteNode(texture: medalTextures[medal],
                                       size: CGSize(width: medalResultSize, height: medalResultSize))
            picture.position = CGPoint(x: left + medalResultSize / 2 + CGFloat(i) * step, y: centerY)
            goMedals.addChild(picture)
            if medal.group == .levels {
                // The pictures of the levels have no outer rim: a full gold circle around it.
                let rim = SKShapeNode(circleOfRadius: medalResultSize * MedalArt.rimRadius)
                rim.strokeColor = gold
                rim.fillColor = .clear
                rim.lineWidth = medalResultSize * MedalArt.rimWidth
                rim.zPosition = 1
                picture.addChild(rim)
            }
        }
        let caption = SKLabelNode()
        caption.attributedText = withoutTrailingKern(spaced(newMedals.count > 1 ? "NEW MEDALS" : "NEW MEDAL",
                                                            size: 9, weight: .regular))
        // Centered under the medals of this run, whatever their number.
        caption.horizontalAlignmentMode = .center
        caption.verticalAlignmentMode = .center
        caption.alpha = 0.6
        caption.position = CGPoint(x: (left + right) / 2, y: centerY - medalResultSize / 2 - 9)
        goMedals.addChild(caption)
    }
}
