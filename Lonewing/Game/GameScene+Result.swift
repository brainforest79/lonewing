import SpriteKit
import UIKit

// MARK: - Result screen and pause

/// The result screen and the pause screen.
extension GameScene {
    func buildGameOverPanel() {
        gameOverPanel.zPosition = 150
        gameOverPanel.isHidden = true
        cam.addChild(gameOverPanel)

        for label in [goScore, goSub, goUnit, goMode] {
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            gameOverPanel.addChild(label)
        }
        goMode.alpha = 0.6

        // Two choices after a crash: keep playing a normal run, or race the ghost.
        for (button, label) in [(goContinueButton, goContinueLabel), (goGhostButton, goGhostLabel)] {
            button.lineWidth = 2
            button.fillColor = .clear
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            button.addChild(label)
            gameOverPanel.addChild(button)
        }

        // Lobby button (top left): a square with a left arrow.
        lobbyIcon.strokeColor = .white
        lobbyIcon.fillColor = .clear
        lobbyIcon.lineWidth = 2
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: 5, y: 11)); arrow.addLine(to: CGPoint(x: -6, y: 0))
        arrow.addLine(to: CGPoint(x: 5, y: -11))
        let chevron = SKShapeNode(path: arrow)
        chevron.strokeColor = .white
        chevron.lineWidth = 2
        lobbyIcon.addChild(chevron)
        gameOverPanel.addChild(lobbyIcon)
        gameOverPanel.addChild(goSplitTable)
        gameOverPanel.addChild(goMedals)
    }

    func layoutGameOverPanel() {
        // Sprint has a table of split times, so the result and the text under it move up to make room.
        let hasSplits = mode == .sprint && splitTimes.contains(where: { $0 > 0 })
        goScore.position = CGPoint(x: 0, y: size.height * (hasSplits ? 0.2 : 0.12))
        goSub.position = CGPoint(x: 0, y: size.height * (hasSplits ? 0.03 : -0.1))
        goUnit.position = CGPoint(x: 0, y: -size.height * 0.02)
        // Long texts shrink instead of touching each other or the screen edge.
        for label in [goScore, goSub, goUnit] { fit(label, toWidth: size.width * 0.9) }
        goMode.position = CGPoint(x: 0, y: size.height * 0.36)
        goMode.attributedText = spaced(mode.title, size: 13, weight: .regular)
        rebuildSplitTable(visible: hasSplits)
        layoutGameOverButtons()
        let inset = max(24, safeInset(.left) + 8)
        lobbyIcon.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        lobbyIcon.position = CGPoint(x: -size.width / 2 + inset + 22, y: size.height / 2 - 52)
        layoutNewMedals()
    }

    /// Both buttons side by side, or only CONTINUE in the middle when there is no ghost to race.
    func fit(_ label: SKLabelNode, toWidth maxWidth: CGFloat) {
        label.setScale(1)
        let width = label.frame.width
        if width > maxWidth { label.setScale(maxWidth / width) }
    }

    /// The same text without the empty gap that the letter spacing adds after the last letter,
    /// so that centered text is really in the middle.
    func withoutTrailingKern(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        if result.length > 0 { result.removeAttribute(.kern, range: NSRange(location: result.length - 1, length: 1)) }
        return result
    }

    private func layoutGameOverButtons() {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let canRaceGhost = canRaceGhostNow
        let rect = CGRect(x: -105, y: -22, width: 210, height: 44)
        for (button, label, title) in [(goContinueButton, goContinueLabel, continueTitle),
                                       (goGhostButton, goGhostLabel, "RACE GHOST")] {
            button.path = CGPath(roundedRect: rect, cornerWidth: 22, cornerHeight: 22, transform: nil)
            button.strokeColor = accent
            label.attributedText = styled([(title, accent)], size: 13, weight: .semibold)
            fit(label, toWidth: 190)
        }
        goGhostButton.isHidden = !canRaceGhost
        let y = -size.height * 0.3
        goContinueButton.position = CGPoint(x: canRaceGhost ? -125 : 0, y: y)
        goGhostButton.position = CGPoint(x: 125, y: y)
    }

    /// A ghost exists, was flown on this screen size, and this is ADRIFT (and the level is not complete).
    private var canRaceGhostNow: Bool {
        guard mode == .adrift, !isVersusRun, state != .finished, let ghost else { return false }
        return ghost.hasSize(of: size)
    }

    /// Spaced-out text where each part can have its own color (e.g. a yellow "M").
    func styled(_ parts: [(String, UIColor)], size: CGFloat, weight: UIFont.Weight) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let result = NSMutableAttributedString()
        for (text, color) in parts {
            result.append(NSAttributedString(string: text, attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: color,
                .kern: size * 0.3,
                .paragraphStyle: style
            ]))
        }
        return result
    }

    /// Result of a finished Sprint run: the time, and the difference to the best time.
    func showFinished(time: Int, previousBest: Int, isNewBest: Bool) {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        goScore.attributedText = styled([("\(GameScene.formatTime(time)) ", .white), ("S", accent)],
                                        size: min(size.height * 0.22, 90), weight: .light)
        goUnit.isHidden = true
        continueTitle = "PLAY AGAIN"
        if isNewBest {
            goSub.attributedText = styled([("new best time!", accent)], size: 16, weight: .regular)
        } else {
            goSub.attributedText = styled([(GameScene.formatTime(time - previousBest) + " ", .white), ("S", accent),
                                           (" from your best time", .white)], size: 16, weight: .regular)
        }
        presentGameOverPanel()
    }

    /// A small table under the result: a header with the distances, one row with the times of this run
    /// and one with the best time for each split. Splits not reached are "--".
    private func rebuildSplitTable(visible: Bool) {
        goSplitTable.removeAllChildren()
        guard visible else { return }
        let count = sprintSplitMeters.count
        let columnWidth = min(size.width * 0.12, 70)
        let titleX = -CGFloat(count) / 2 * columnWidth - 8   // row titles end just left of the first column
        func add(_ text: String, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat,
                 x: CGFloat, y: CGFloat, align: SKLabelHorizontalAlignmentMode = .center) {
            let label = SKLabelNode()
            label.attributedText = NSAttributedString(string: text, attributes: [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight),
                .foregroundColor: UIColor.white,
                .kern: size * 0.15
            ])
            label.horizontalAlignmentMode = align
            label.verticalAlignmentMode = .center
            label.alpha = alpha
            label.position = CGPoint(x: x, y: y)
            goSplitTable.addChild(label)
        }
        let headerY = -size.height * 0.07, runY = -size.height * 0.12, bestY = -size.height * 0.17
        add("TIME", size: 9, weight: .regular, alpha: 0.6, x: titleX, y: runY, align: .right)
        add("BEST", size: 9, weight: .regular, alpha: 0.6, x: titleX, y: bestY, align: .right)
        for (i, meters) in sprintSplitMeters.enumerated() {
            let x = (CGFloat(i) - CGFloat(count - 1) / 2) * columnWidth
            func time(_ times: [Int]) -> String {
                i < times.count && times[i] > 0 ? GameScene.formatTime(times[i]) : "--"
            }
            add("\(lightYearsText(lightYears(Double(meters), .sprint))) LY", size: 9, weight: .regular, alpha: 0.6,
                x: x, y: headerY)
            add(time(splitTimes), size: 12, weight: .semibold, alpha: i < splitTimes.count ? 1 : 0.4, x: x, y: runY)
            add(time(sprintBestSplits), size: 11, weight: .regular, alpha: 0.55, x: x, y: bestY)
        }
    }

    private func presentGameOverPanel() {
        layoutGameOverPanel()
        scoreLabel.isHidden = true
        bestLabel.isHidden = true
        shieldHUD.isHidden = true   // the lobby button takes its place
        gameOverPanel.isHidden = false
    }

    func showGameOver(score: Int, previousBest: Int, isNewBest: Bool) {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let bigSize = min(size.height * 0.22, 90)
        let ly = lightYears(Double(score), mode)
        continueTitle = "PLAY AGAIN"
        if isVersusRun {
            // No record in a seeded run: the distance, and how far the finish was.
            goScore.attributedText = withoutTrailingKern(styled([(lightYearsText(ly), .white)],
                                                                size: bigSize, weight: .light))
            goUnit.attributedText = withoutTrailingKern(spaced("LIGHT-YEARS FROM HOME", size: 11,
                                                               weight: .regular, color: accent))
            goUnit.isHidden = false
            let left = lightYears(Double(versusCourse?.raceMeters ?? 0), mode) - ly
            goSub.attributedText = styled([(lightYearsText(left) + " ", .white), ("LY", accent),
                                           (" to the finish", .white)], size: 16, weight: .regular)
            presentGameOverPanel()
            return
        }
        if mode == .sprint {
            // No time without a finish: show how far the finish line was.
            goScore.attributedText = styled([("\(lightYearsText(ly)) ", .white), ("LY", accent)],
                                            size: bigSize, weight: .light)
            goUnit.isHidden = true
            let left = lightYears(Double(sprintDistance), .sprint) - ly
            goSub.attributedText = styled([(lightYearsText(left) + " ", .white), ("LY", accent),
                                           (" to the finish", .white)], size: 16, weight: .regular)
            // Sprint hides goUnit: THE ANSWER takes the place of the text of goSub.
            if isAnswerRun { goSub.attributedText = styled([("THE ANSWER", accent)], size: 16, weight: .regular) }
        } else {
            goScore.attributedText = withoutTrailingKern(styled([(lightYearsText(ly), .white)],
                                                                size: bigSize, weight: .light))
            var unit = "LIGHT-YEARS FROM HOME"
            if mode.isLevel { unit += "  ·  \(journeyPercent(ly))%" }
            if isAnswerRun { unit = "THE ANSWER" }   // in place of the text and its percent
            goUnit.attributedText = withoutTrailingKern(spaced(unit, size: 11, weight: .regular, color: accent))
            goUnit.isHidden = false
            if isNewBest {
                goSub.attributedText = styled([("new high score!", accent)], size: 16, weight: .regular)
            } else {
                // The difference of two results in light-years (the scale is not linear).
                let missing = lightYears(Double(previousBest), mode) - ly
                goSub.attributedText = styled([(lightYearsText(missing) + " ", .white), ("LY", accent),
                                               (" to your high score!", .white)], size: 16, weight: .regular)
            }
        }
        presentGameOverPanel()
    }

    /// Result of a completed level: how much of the way to the center of the Milky Way is done.
    func showLevelComplete(mode completed: GameMode) {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let ly = lightYears(Double(levelLength), completed)
        goScore.attributedText = withoutTrailingKern(styled([("\(journeyPercent(ly))%", .white)],
                                                            size: min(size.height * 0.22, 90), weight: .light))
        goUnit.attributedText = withoutTrailingKern(spaced("YOU REACHED THE MILKY WAY CENTER", size: 11,
                                                           weight: .regular, color: accent))
        goUnit.isHidden = false
        goSub.attributedText = styled([(lightYearsText(ly) + " ", .white), ("LY", accent), (" from home", .white)],
                                      size: 16, weight: .regular)
        if blackHolePassage != nil {
            // After the black hole: only the distance, under the first star of the other side.
            goScore.attributedText = withoutTrailingKern(styled([(lightYearsText(ly), .white)],
                                                                size: min(size.height * 0.22, 90), weight: .light))
            goUnit.attributedText = withoutTrailingKern(spaced("LIGHT-YEARS FROM HOME", size: 11,
                                                               weight: .regular, color: accent))
            goSub.attributedText = NSAttributedString(string: "")
        }
        continueTitle = "PLAY AGAIN"
        presentGameOverPanel()
    }

    /// Result of a completed race: RACE COMPLETE and the distance in light-years.
    func showVersusComplete() {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let ly = lightYears(Double(versusCourse?.raceMeters ?? 0), mode)
        goScore.attributedText = styled([(lightYearsText(ly) + " ", .white), ("LY", accent)],
                                        size: min(size.height * 0.22, 90), weight: .light)
        goUnit.attributedText = withoutTrailingKern(spaced("RACE COMPLETE", size: 11, weight: .regular, color: accent))
        goUnit.isHidden = false
        goSub.attributedText = NSAttributedString(string: "")
        continueTitle = "PLAY AGAIN"
        presentGameOverPanel()
    }

    /// Back to the landing screen (lobby).
    func returnToLobby() {
        hasLeftLanding = false
        isGhostRace = false
        mode = .adrift
        if isVersusRun {
            versusSeed = nil
            versusCourse = nil
            updateVersusInfo()
            leaveFixedPlayArea()
        }
        resetGame()
        MusicPlayer.shared.lobby()
        onReturnToLobby?()
    }

    // MARK: - Pause

    func buildPauseUI() {
        // The button: a square with two bars, only visible while playing.
        pauseButton.path = CGPath(rect: CGRect(x: -17, y: -17, width: 34, height: 34), transform: nil)
        pauseButton.strokeColor = UIColor(white: 1, alpha: 0.7)
        pauseButton.fillColor = .clear
        pauseButton.lineWidth = 2
        pauseButton.zPosition = 100
        pauseButton.isHidden = true
        for x in [-5.0, 5.0] {
            let bar = SKShapeNode(rect: CGRect(x: x - 2, y: -8, width: 4, height: 16))
            bar.fillColor = UIColor(white: 1, alpha: 0.7)
            bar.strokeColor = .clear
            pauseButton.addChild(bar)
        }
        cam.addChild(pauseButton)

        // The pause screen: dimmed game, PAUSED and a RESUME button.
        pausePanel.zPosition = 150
        pausePanel.isHidden = true
        cam.addChild(pausePanel)
        pauseDim.alpha = 0.6
        pausePanel.addChild(pauseDim)
        pauseTitle.verticalAlignmentMode = .center
        pausePanel.addChild(pauseTitle)
        resumeButton.path = CGPath(roundedRect: CGRect(x: -100, y: -26, width: 200, height: 52),
                                   cornerWidth: 26, cornerHeight: 26, transform: nil)
        resumeButton.strokeColor = UIColor(red: 0.2, green: 0.9, blue: 1, alpha: 1)
        resumeButton.fillColor = .clear
        resumeButton.lineWidth = 2
        resumeLabel.verticalAlignmentMode = .center
        resumeButton.addChild(resumeLabel)
        pausePanel.addChild(resumeButton)
    }

    func pauseGame() {
        guard state == .playing, !isGamePaused else { return }
        isGamePaused = true
        lastTouchY = nil
        pendingDrag = 0
        pausePanel.isHidden = false
        isPaused = true                  // stops the actions too (blinking, haptic pulse, ...)
        MusicPlayer.shared.pauseAll()    // music and thrusters
    }

    /// The app is about to become inactive (a call, Control Center, the app switcher, the lock): pause a run.
    /// Nothing happens on the landing screen, after a crash or a finish, or in a network race.
    func pauseForInactiveApp() {
        guard !isNetworkRace else { return }
        pauseGame()   // only acts while playing
    }

    /// Ends the pause screen because the game is reset (for example after a change of the screen size).
    func endPauseForReset() {
        let wasPaused = isGamePaused
        isGamePaused = false
        pausePanel.isHidden = true
        isPaused = false
        if wasPaused {
            lastTime = 0
            MusicPlayer.shared.releasePause()
        }
    }

    func resumeGame() {
        guard isGamePaused else { return }
        isGamePaused = false
        pausePanel.isHidden = true
        isPaused = false
        lastTime = 0                     // no big time step after the pause
        MusicPlayer.shared.resumeAll()
    }
}
