import SpriteKit
import UIKit

// MARK: - Markers and places

/// The record and crash markers, the finish line and the names of places on the journey.
extension GameScene {
    static func trophyPath() -> CGPath {
        let p = CGMutablePath()
        // Cup
        p.move(to: CGPoint(x: -6, y: 7)); p.addLine(to: CGPoint(x: 6, y: 7))
        p.addCurve(to: CGPoint(x: 0, y: -1), control1: CGPoint(x: 6, y: 1), control2: CGPoint(x: 3, y: -1))
        p.addCurve(to: CGPoint(x: -6, y: 7), control1: CGPoint(x: -3, y: -1), control2: CGPoint(x: -6, y: 1))
        // Handles
        p.move(to: CGPoint(x: 6, y: 5)); p.addQuadCurve(to: CGPoint(x: 6, y: 1), control: CGPoint(x: 10, y: 3))
        p.move(to: CGPoint(x: -6, y: 5)); p.addQuadCurve(to: CGPoint(x: -6, y: 1), control: CGPoint(x: -10, y: 3))
        // Stem and base
        p.move(to: CGPoint(x: 0, y: -1)); p.addLine(to: CGPoint(x: 0, y: -5))
        p.move(to: CGPoint(x: -4, y: -6)); p.addLine(to: CGPoint(x: 4, y: -6))
        return p
    }

    static func crossPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -6, y: -6)); p.addLine(to: CGPoint(x: 6, y: 6))
        p.move(to: CGPoint(x: -6, y: 6)); p.addLine(to: CGPoint(x: 6, y: -6))
        return p
    }

    /// A small flag on a pole (the finish line of Sprint).
    static func flagPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -4, y: -7)); p.addLine(to: CGPoint(x: -4, y: 7))
        p.move(to: CGPoint(x: -4, y: 7)); p.addLine(to: CGPoint(x: 7, y: 3)); p.addLine(to: CGPoint(x: -4, y: -1))
        return p
    }

    /// A dotted vertical line with a ringed icon in the middle.
    func buildMarker(_ marker: SKNode, line: SKShapeNode, color: UIColor, glyph: CGPath) {
        marker.zPosition = 3
        marker.isHidden = true

        line.strokeColor = color.withAlphaComponent(0.85)
        line.lineWidth = 3
        marker.addChild(line)

        let ring = makeRing(color: color, glyph: glyph, radius: 17)
        ring.name = "ring"
        marker.addChild(ring)
        addChild(marker)
    }

    private func makeRing(color: UIColor, glyph: CGPath, radius: CGFloat) -> SKShapeNode {
        let ring = SKShapeNode(circleOfRadius: radius)
        ring.strokeColor = color
        ring.lineWidth = 2.5
        ring.fillColor = UIColor.black.withAlphaComponent(0.55)
        let icon = SKShapeNode(path: glyph)
        icon.strokeColor = color
        icon.lineWidth = 2
        icon.lineCap = .round
        icon.lineJoin = .round
        icon.fillColor = .clear
        icon.setScale(radius / 17)
        ring.addChild(icon)
        return ring
    }

    /// Small icon on the right edge with the light-years left, shown while a marker is still ahead
    /// of the screen so the player can see it coming closer.
    func buildIndicator(_ indicator: SKNode, label: SKLabelNode, color: UIColor, glyph: CGPath) {
        indicator.zPosition = 4
        indicator.isHidden = true
        indicator.addChild(makeRing(color: color, glyph: glyph, radius: 13))
        label.fontName = "Menlo-Bold"
        label.fontSize = 11
        label.fontColor = color
        label.horizontalAlignmentMode = .right
        label.verticalAlignmentMode = .center
        label.position = CGPoint(x: -22, y: 0)
        indicator.addChild(label)
        addChild(indicator)
    }

    /// The x of something that lies `meters` into the run. Normally it moves with the LY counter (`distance`).
    /// In a seeded run it sits at its real scroll distance, so it moves with the walls, and still reaches
    /// the ship at the moment the counter reaches `meters`.
    private func markerX(atMeters meters: CGFloat) -> CGFloat {
        guard isVersusRun else { return ship.position.x + (meters - distance) * metersPerPoint }
        let time = meters * metersPerPoint / startSpeed   // when the counter gets there
        return ship.position.x + distanceScrolled(upTo: time) - courseOffset
    }

    /// `always`: stay visible until the marker is reached, also while the marker itself is on screen.
    private func updateIndicator(_ indicator: SKNode, label: SKLabelNode, atMeters meters: Int, row: CGFloat,
                                 always: Bool = false) {
        let remaining = CGFloat(meters) - distance
        let x = markerX(atMeters: CGFloat(meters))
        guard state == .playing, meters > 0, remaining > 0, always || x >= size.width - 30 else {
            indicator.isHidden = true
            return
        }
        indicator.isHidden = false
        let inset = max(34, safeInset(.right) + 24)
        indicator.position = CGPoint(x: size.width - inset, y: size.height / 2 + row * size.height * 0.14)
        // Light-years that remain: the difference of two results, because the scale is not linear.
        let remainingLY = lightYears(Double(meters), mode) - lightYears(Double(distance), mode)
        let text = "\(lightYearsText(remainingLY)) LY"
        if label.text != text { label.text = text }
        // Fades in and grows slightly as the marker gets closer (full strength within 150 m).
        let closeness = 1 - min(1, max(0, (remaining - 150) / 450))
        indicator.alpha = 0.45 + 0.55 * closeness
        indicator.setScale(0.9 + 0.25 * closeness)
    }

    func layoutMarkerLines() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -size.height / 2 - 60))
        path.addLine(to: CGPoint(x: 0, y: size.height / 2 + 60))
        let dashed = path.copy(dashingWithPhase: 0, lengths: [3, 12])
        recordLine.path = dashed
        crashLine.path = dashed
        finishLine.path = dashed
        for marker in placeMarkers { marker.line.path = dashed }
    }

    func buildPlaceMarkers() {
        for _ in 0..<4 {
            let node = SKNode()
            node.zPosition = 3
            node.isHidden = true
            let line = SKShapeNode()
            line.strokeColor = UIColor(white: 1, alpha: 0.8)
            line.lineWidth = 3
            node.addChild(line)
            let label = SKLabelNode()
            label.horizontalAlignmentMode = .left
            label.verticalAlignmentMode = .center
            label.position = CGPoint(x: 14, y: 0)   // beside the line, in the middle of the screen
            node.addChild(label)
            addChild(node)
            placeMarkers.append(PlaceMarker(node: node, line: line, label: label))
        }
        layoutMarkerLines()
    }

    /// Meters into the run where a place of the journey is, or nil when it is not in this run
    /// (the inverse of `lightYears(_:_:)`; the end of a level has its finish flag instead).
    private func meters(forLightYears ly: Double) -> Double? {
        let length = Double(GameScene.levelLength)
        let m = mode.meters(forLightYears: ly)
        if mode.isLevel, m <= 0 || m >= length { return nil }
        if mode == .sprint, m >= Double(sprintDistance) { return nil }
        return m
    }

    /// Shows the dotted lines of the next places that are ahead. The name in the corner follows when
    /// the ship crosses the line (see `updatePlaces`).
    private func updatePlaceMarkers() {
        var slot = 0
        if state == .playing {
            // Start with the place just passed: its line stays until it is off screen, without the name
            // (the name is sliding down to the corner).
            var i = max(0, nextPlaceIndex - 1)
            while i < journeyPlaces.count, slot < placeMarkers.count {
                guard let m = meters(forLightYears: journeyPlaces[i].lightYears) else {
                    if i < nextPlaceIndex { i += 1; continue }
                    break
                }
                let x = markerX(atMeters: CGFloat(m))
                if x > size.width + 40 { break }   // the later places are further away still
                if x > -20 {
                    if placeMarkers[slot].placeIndex != i {
                        placeMarkers[slot].placeIndex = i
                        let text = spaced(journeyPlaces[i].name, size: 15, weight: .bold)
                        placeMarkers[slot].label.attributedText = withoutTrailingKern(text)
                    }
                    placeMarkers[slot].label.isHidden = i < nextPlaceIndex
                    let node = placeMarkers[slot].node
                    node.position = CGPoint(x: x, y: size.height / 2)
                    node.isHidden = false
                    slot += 1
                }
                i += 1
            }
        }
        for k in slot..<placeMarkers.count { placeMarkers[k].node.isHidden = true }
    }

    /// Places a marker at a distance (in meters) in the scrolling tunnel and hides it off screen.
    private func positionMarker(_ marker: SKNode, atMeters meters: Int) {
        guard state == .playing, meters > 0 else { marker.isHidden = true; return }
        let x = markerX(atMeters: CGFloat(meters))
        guard x > -20, x < size.width + 20 else { marker.isHidden = true; return }
        marker.isHidden = false
        let t = terrain(at: x)
        marker.position = CGPoint(x: x, y: (t.floorY + t.ceilY) / 2)
        // The icon sits in the middle of the open space, while the line spans the whole screen height.
        marker.childNode(withName: "ring")?.position = .zero
        (marker.children.first as? SKShapeNode)?.position.y = size.height / 2 - marker.position.y
    }

    func updateMarkers() {
        updatePlaceMarkers()
        // In a level, a marker at or past the end of the level is hidden: the finish flag is there instead.
        let levelEnd = mode.isLevel ? Int(levelLength) : Int.max
        // A seeded run has no record and no crash marker (meters 0 hides them and their indicators).
        let bestMeters = isVersusRun ? 0 : activeBest
        let record = bestMeters >= levelEnd ? 0 : bestMeters
        positionMarker(recordMarker, atMeters: record)
        // Hide the crash marker when it would sit on top of the record.
        let crashed = isVersusRun ? 0 : activeLastCrash
        let crashMeters = crashed == bestMeters || crashed >= levelEnd ? 0 : crashed
        positionMarker(crashMarker, atMeters: crashMeters)

        updateIndicator(recordIndicator, label: recordIndicatorLabel, atMeters: record, row: 1)
        updateIndicator(crashIndicator, label: crashIndicatorLabel, atMeters: crashMeters, row: -1)

        // The finish line and the light-years that remain: the end of a level, or Sprint. Meters 0 hides both
        // in the other modes. Sprint shows its indicator always, a level only while the line is off screen.
        let finishMeters = mode == .sprint ? Int(sprintDistance)
            : (isVersusRun ? (versusCourse?.raceMeters ?? 0) : (mode.isLevel ? Int(levelLength) : 0))
        positionMarker(finishMarker, atMeters: finishMeters)
        updateIndicator(finishIndicator, label: finishIndicatorLabel, atMeters: finishMeters, row: 0,
                        always: mode == .sprint)

        // Near the black hole the counter runs in its own way, so the flag and the lines go away.
        let shown = 1 - DebrisPassage.smooth(blackHoleTime ?? 0, BlackHolePassage.counterSlows, BlackHolePassage.counterSlows + 3)
        for marker in [recordMarker, crashMarker, finishMarker] { marker.alpha = shown }
        for marker in placeMarkers { marker.node.alpha = shown }
        for indicator in [recordIndicator, crashIndicator, finishIndicator] { indicator.alpha *= shown }
    }

    // MARK: - Names of places

    /// The text of a place name (the MILKY WAY CENTER one is gold).
    private func placeText(_ shown: String, finalName: String) -> NSAttributedString {
        let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let text = NSMutableAttributedString(attributedString: spaced(shown, size: 15, weight: .bold))
        if finalName == "MILKY WAY CENTER" {
            text.addAttribute(.foregroundColor, value: gold, range: NSRange(location: 0, length: text.length))
        }
        return withoutTrailingKern(text)
    }

    /// Shows the name of a place. In the middle (beside the dotted line) the name shows and fades away. In the
    /// bottom right corner the name stays until the next place replaces it: the first name fades in there, a
    /// later one is written over the old one with flipping letters (as "THE JOURNEY" turns into "THE DATES").
    private func showPlaceName(_ name: String) {
        // Blackout: above the dark layer (3.5) but fainter, so a rock stays visible through the letters.
        let highest = isBlackout ? placeAlphaBlackout : placeAlpha
        let zPosition: CGFloat = isBlackout ? 3.6 : 2.5
        let room = size.width * 0.5
        let previous = currentPlaceName
        currentPlaceName = name

        // The middle: where the name stands beside the dotted line. It does not move; it fades away.
        // A place with a medal shows its name under the medal instead (see showNextMedalMoment).
        placeMiddleLabel.removeAllActions()
        placeMiddleLabel.alpha = 0
        placeMiddleLabel.isHidden = true
        if Medal.place(named: name) == nil || isVersusRun {
            placeMiddleLabel.attributedText = placeText(name, finalName: name)
            placeMiddleLabel.zPosition = zPosition
            placeMiddleLabel.setScale(1)
            let width = placeMiddleLabel.frame.width
            if width > room { placeMiddleLabel.setScale(room / width) }
            placeMiddleLabel.position = CGPoint(x: ship.position.x + 14 + placeMiddleLabel.frame.width - size.width / 2, y: 0)
            placeMiddleLabel.alpha = 1
            placeMiddleLabel.isHidden = false
            placeMiddleLabel.run(.sequence([
                .fadeAlpha(to: 0, duration: placeMiddleFade),
                .run { [weak self] in self?.placeMiddleLabel.isHidden = true }
            ]))
        }

        // The corner.
        placeLabel.removeAllActions()
        placeLabel.attributedText = placeText(name, finalName: name)
        placeLabel.zPosition = zPosition
        placeLabel.setScale(1)
        if placeLabel.frame.width > room { placeLabel.setScale(room / placeLabel.frame.width) }
        placeLabel.position = CGPoint(x: size.width / 2 - 24, y: -size.height / 2 + 28)
        placeLabel.isHidden = false
        if let previous, placeLabel.alpha > 0.05 {
            placeLabel.alpha = highest
            scramblePlaceName(from: previous, to: name)
        } else {
            placeLabel.alpha = 0
            placeLabel.run(.fadeAlpha(to: highest, duration: 0.5))
        }
    }

    /// The letters of the old name flip through random ones and settle one by one, from left to right
    /// (the same steps as the header of the journey screen).
    private func scramblePlaceName(from old: String, to target: String) {
        let from = Array(old)
        let to = Array(target)
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let frames = 18
        var steps: [SKAction] = []
        for frame in 1...frames {
            // Each position settles at its own frame, from left to right.
            let length = from.count + (to.count - from.count) * frame / frames
            var shown = ""
            for i in 0..<length {
                let settled = frame * max(to.count, 1) / frames > i
                if settled, i < to.count { shown.append(to[i]) }
                else if i < to.count, to[i] == " " { shown.append(" ") }
                else { shown.append(letters.randomElement() ?? "X") }
            }
            let text = placeText(shown, finalName: target)
            steps.append(.run { [weak self] in self?.placeLabel.attributedText = text })
            steps.append(.wait(forDuration: 0.035))
        }
        let final = placeText(target, finalName: target)
        steps.append(.run { [weak self] in self?.placeLabel.attributedText = final })
        placeLabel.run(.sequence(steps), withKey: "scramble")
    }

    /// A crash or a finish: the name goes away quickly.
    func fadeOutPlaceName() {
        milestoneLabel.removeAllActions()
        milestoneLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        placeLabel.removeAllActions()
        placeLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        placeMiddleLabel.removeAllActions()
        placeMiddleLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        currentPlaceName = nil
    }

    func hidePlaceNameNow() {
        milestoneLabel.removeAllActions()
        milestoneLabel.alpha = 0
        milestoneLabel.isHidden = true
        placeLabel.removeAllActions()
        placeLabel.alpha = 0
        placeLabel.isHidden = true
        placeMiddleLabel.removeAllActions()
        placeMiddleLabel.alpha = 0
        placeMiddleLabel.isHidden = true
        currentPlaceName = nil
    }

    /// Shows the next place when the ship reaches it. Only the next one is checked, not the whole list.
    func updatePlaces() {
        guard state == .playing, nextPlaceIndex < journeyPlaces.count else { return }
        let reached = lightYears(Double(distance), mode)
        var latest: Int?
        // The special modes pass the same places on another scale: only the five levels give place medals.
        let givesMedals = mode.isLevel
        while nextPlaceIndex < journeyPlaces.count, reached >= journeyPlaces[nextPlaceIndex].lightYears {
            if givesMedals, let medal = Medal.place(named: journeyPlaces[nextPlaceIndex].name) {
                awardMedal(medal)
            }
            latest = nextPlaceIndex
            nextPlaceIndex += 1
        }
        if let latest { showPlaceName(journeyPlaces[latest].name) }
    }

    /// The five levels only: every 520 LY the distance shows in the middle of the screen for a moment.
    /// The level's own last point is skipped, because the level ends there.
    func updateMilestones() {
        guard state == .playing, GameMode.levels.contains(mode) else { return }
        let reached = lightYears(Double(distance), mode)
        let end = GameMode.journeyLightYears
        let passed = Int(max(0, reached) / milestoneLY + 1e-6)
        guard passed > lastMilestone else { return }
        lastMilestone = passed
        // Near the black hole the counter runs in its own way, and nothing hides the hole.
        if let blackHoleTime, blackHoleTime > BlackHolePassage.counterSlows { return }
        let value = Double(passed) * milestoneLY
        guard value < end - 1 else { return }
        // A medal is on the screen or waits: the milestone is skipped (the counter went on above).
        guard medalShowing == nil else { return }
        let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let text = NSMutableAttributedString(attributedString: spaced("\(Int(value))", size: 48, weight: .light))
        text.append(spaced(" LY", size: 48, weight: .light, color: gold))
        milestoneLabel.removeAllActions()
        milestoneLabel.attributedText = text
        milestoneLabel.zPosition = isBlackout ? 3.6 : 2.5
        milestoneLabel.isHidden = false
        milestoneLabel.run(.sequence([
            .fadeAlpha(to: 0.85, duration: 0.2),
            .wait(forDuration: 1.8),
            .fadeAlpha(to: 0, duration: 0.5)
        ]))
    }
}
