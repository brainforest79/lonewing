import SpriteKit
import UIKit

// MARK: - Black hole: the end of a level

/// The final scene BLACK HOLE (see `BlackHoleItem`), at the center of the Milky Way: the walls and the rocks go away and
/// do not come back. A black hole bends the light around it. The music gets quiet and goes far away. The hole takes the
/// ship, all light goes out at 26000 LY, and one cold star shows on the other side, with the result.
/// This file has the times, the path of the camera and the effects on the course, the ship and the sound.
/// Never in a Versus run, so the Versus course and its fingerprints do not change.
struct BlackHolePassage {
    /// BLACK HOLE TEST of the debug menu: the scene starts after this many seconds of the run.
    static let testStart: CGFloat = 8

    // All times are seconds after the start of the scene.
    static let pull: CGFloat = 11                              // the rocks and the dust turn round and go to the hole
    static let takesShip: ClosedRange<CGFloat> = 27...41       // the player loses the control little by little
    static let reddens: ClosedRange<CGFloat> = 41...46.6       // the light of the ship gets red ...
    static let fades: ClosedRange<CGFloat> = 46.6...48.2       // ... and goes out
    static let hudFades: ClosedRange<CGFloat> = 45.2...47.2
    static let arrives: CGFloat = 48.6                         // 26000 LY: no light any more
    static let star: CGFloat = 51                              // the first light of the other side
    static let result: CGFloat = 53.2                          // the result screen starts to show
    static let resultFade: TimeInterval = 1.6

    /// From here the LY counter runs a little ahead and then slower and slower, up to 25999. Only on the screen: the
    /// score and the medals use the real distance.
    static let counterSlows: CGFloat = 20

    /// blackHole.mp3 (deep tone, air, the chord of the star) starts at this time of the scene.
    static let soundStart: CGFloat = 4
    /// The menu music comes back very slowly behind the result.
    static let menuMusicFade: TimeInterval = 8

    // The path of the camera. Distances are in radii of the hole, x is a part of the scene width, y is in units (1/390 of
    // the scene height) from the top.
    private static let farCurve = Curve([(0, 62), (10, 46), (20, 31), (28, 20), (34, 12.5), (39, 7.8), (42, 5.8), (44.5, 4.5),
                                         (46.5, 3.2), (48.4, 1.7), (60, 1.2)].map { ($0.0, CGFloat(log(Double($0.1)))) })
    private static let xCurve = Curve([(0, 0.770), (14, 0.737), (28, 0.699), (36, 0.616), (42, 0.527), (46, 0.502), (60, 0.5)])
    private static let yCurve = Curve([(0, 214), (20, 206), (34, 196), (44, 190), (60, 190)])
    private static let heightCurve = Curve([(0, 0.105), (20, 0.095), (34, 0.115), (42, 0.15), (47, 0.17), (60, 0.17)])
    private static let shipXCurve = Curve([(0, 0.25), (26, 0.25), (37, 0.3175), (43, 0.429), (46, 0.479), (48.6, 0.499), (60, 0.499)])
    private static let shipSizeCurve = Curve([(0, 1), (30, 1), (38, 0.8), (43, 0.47), (46, 0.26), (48.4, 0.07), (60, 0.05)])
    private static let farMusicCurve = Curve([(0, 0), (8, 0), (15, 0.85), (20, 0.75), (32, 0.45), (42, 0.25), (47, 0), (60, 0)])

    /// How far the camera is from the hole.
    static func distance(at time: CGFloat) -> CGFloat { CGFloat(exp(Double(farCurve.value(at: time)))) }
    /// The middle of the hole: x as a part of the scene width, y in units from the top.
    static func hole(at time: CGFloat) -> CGPoint { CGPoint(x: xCurve.value(at: time), y: yCurve.value(at: time)) }
    /// How high the camera is over the gas disc, in radians.
    static func height(at time: CGFloat) -> CGFloat { heightCurve.value(at: time) }
    /// The x of the ship as a part of the scene width, and its size (1 = normal).
    static func shipX(at time: CGFloat) -> CGFloat { shipXCurve.value(at: time) }
    static func shipSize(at time: CGFloat) -> CGFloat { shipSizeCurve.value(at: time) }

    /// The part of its normal volume that the game music has. It runs on without sound.
    static func musicShare(at time: CGFloat) -> CGFloat { 1 - DebrisPassage.smooth(time, 8, 18) }
    /// The volume of the far music (blackHoleMusic.mp3: the same track, but dull and with a long echo) at the same time.
    static func farMusic(at time: CGFloat) -> CGFloat { max(0, farMusicCurve.value(at: time)) }

    private static let wallsGone: CGFloat = 1.55      // the last piece of the walls comes in at the right side

    /// The run time at which the scene starts, and at which the ship gets to 26000 LY.
    let start: CGFloat
    let arrival: CGFloat
    let isTest: Bool
    private let scrollStart: CGFloat, scrollGone: CGFloat

    /// `scrollUpTo`: the points that the tunnel scrolls from the start of a run until a run time.
    init(start: CGFloat, isTest: Bool, scrollUpTo: (CGFloat) -> CGFloat) {
        self.start = start
        self.isTest = isTest
        arrival = start + Self.arrives
        scrollStart = scrollUpTo(start)
        scrollGone = scrollUpTo(start + Self.wallsGone)
    }

    /// How much of the wall height is left at a terrain point: 1 = normal, 0 = no walls. They do not come back.
    /// `scroll` is how far the tunnel has scrolled when the point comes in at the right side of the screen.
    func wallShare(atScroll scroll: CGFloat) -> CGFloat {
        1 - DebrisPassage.smooth(scroll, scrollStart, scrollGone)
    }

    /// A soft line through points that never goes past them (monotone cubic).
    struct Curve {
        private let points: [(time: CGFloat, value: CGFloat)]
        private let slopes: [CGFloat]

        init(_ points: [(CGFloat, CGFloat)]) {
            self.points = points.map { (time: $0.0, value: $0.1) }
            let n = points.count
            let steps = (0..<n - 1).map { points[$0 + 1].0 - points[$0].0 }
            let rises = (0..<n - 1).map { (points[$0 + 1].1 - points[$0].1) / steps[$0] }
            func end(_ h0: CGFloat, _ h1: CGFloat, _ d0: CGFloat, _ d1: CGFloat) -> CGFloat {
                let slope = ((2 * h0 + h1) * d0 - h0 * d1) / (h0 + h1)
                if slope * d0 <= 0 { return 0 }
                return d0 * d1 <= 0 && abs(slope) > 3 * abs(d0) ? 3 * d0 : slope
            }
            slopes = (0..<n).map { i in
                if i == 0 { return end(steps[0], steps[1], rises[0], rises[1]) }
                if i == n - 1 { return end(steps[n - 2], steps[n - 3], rises[n - 2], rises[n - 3]) }
                guard rises[i - 1] * rises[i] > 0 else { return 0 }
                let w1 = 2 * steps[i] + steps[i - 1], w2 = steps[i] + 2 * steps[i - 1]
                return (w1 + w2) / (w1 / rises[i - 1] + w2 / rises[i])
            }
        }

        func value(at time: CGFloat) -> CGFloat {
            guard let next = points.firstIndex(where: { $0.time > time }) else { return points[points.count - 1].value }
            guard next > 0 else { return points[0].value }
            let a = points[next - 1], b = points[next], h = b.time - a.time, s = (time - a.time) / h
            let s2 = s * s, s3 = s2 * s
            return a.value * (2 * s3 - 3 * s2 + 1) + b.value * (3 * s2 - 2 * s3)
                + h * (slopes[next - 1] * (s3 - 2 * s2 + s) + slopes[next] * (s3 - s2))
        }
    }
}

extension GameScene {
    /// The scene of this run, or nil. Called at the end of startGame, after the other scenes with their own course.
    /// It starts so that the ship gets to the hole exactly at the end of the level.
    func planBlackHolePassage() -> BlackHolePassage? {
        guard BackgroundElement.blackHole.isShown, !isVersusRun, mode.isLevel, size.height > 1 else { return nil }
        // Outside Sprint the distance grows at a constant rate (see update), so the time follows from the place.
        let place = levelLength * metersPerPoint / startSpeed - BlackHolePassage.arrives
        let isTest = BackgroundElement.hasBlackHoleTest
        let passage = BlackHolePassage(start: isTest ? BlackHolePassage.testStart : place, isTest: isTest,
                                       scrollUpTo: { self.distanceScrolled(upTo: $0) })
        // Never together with another scene. This happens only with the test buttons.
        let others = [debrisPassage.map { ($0.start - 3, $0.start + 30) }, monolithPassage.map { ($0.start, $0.end + 3) },
                      planetPassage.map { ($0.start, $0.end + 3) }]
        for case let (from, to)? in others where passage.start < to && from < passage.arrival { return nil }
        return passage
    }

    /// Seconds since the start of the scene (below 0 before it); nil when this run does not have it. After the finish the
    /// run time stands still, but the scene goes on.
    var blackHoleTime: CGFloat? {
        blackHolePassage.map { runTime - $0.start + (state == .finished ? finishTimer : 0) }
    }

    /// Lowers the walls of a terrain point (at or past the right side) for the scene. `isPass` keeps the rocks and the
    /// missiles away. Also in a ghost race, for the recorded points. Also after a crash: the run time stands still then.
    func openForBlackHole(_ segment: inout Segment) {
        guard let blackHolePassage else { return }
        let share = blackHolePassage.wallShare(atScroll: distanceScrolled(upTo: runTime) + segment.x - size.width)
        guard share < 1 else { return }
        let hidden = -size.height * 0.08
        segment.floorH = hidden + (segment.floorH - hidden) * share
        segment.ceilH = hidden + (segment.ceilH - hidden) * share
        segment.isPass = true
    }

    /// The light-years on the screen. The same as the real ones until the counter gets slower near the hole. (With BLACK
    /// HOLE TEST the counter shows the place where the scene normally is.)
    var shownLightYears: Double {
        guard let passage = blackHolePassage, runTime >= passage.start else { return lightYears(Double(distance), mode) }
        func real(_ time: CGFloat) -> Double {
            lightYears(Double(levelLength - (passage.arrival - time) * startSpeed / metersPerPoint), mode)
        }
        let slows = passage.start + BlackHolePassage.counterSlows
        guard runTime > slows else { return real(runTime) }
        let x = min(1, Double((runTime - slows) / (passage.arrival - slows))), from = real(slows)
        return min(from + (GameMode.journeyLightYears - from) * (x + x * x - x * x * x), GameMode.journeyLightYears - 1)
    }

    /// The hole takes the ship: the finger does less and less, the ship goes to the middle of the hole, gets small and
    /// red, and its light goes out. The flame, the smoke and the texts go too. Every frame, before the ship moves.
    func fallIntoBlackHole(dt: CGFloat) {
        guard state == .playing, let time = blackHoleTime, time > 0 else { return }
        // The bent light is much work for the device: 60 pictures per second are enough here.
        if normalFrameRate == nil, let view, view.preferredFramesPerSecond > 60 {
            normalFrameRate = view.preferredFramesPerSecond
            view.preferredFramesPerSecond = 60
        }
        let smooth = DebrisPassage.smooth
        let taken = smooth(time, BlackHolePassage.takesShip.lowerBound, BlackHolePassage.takesShip.upperBound)
        guard taken > 0 || time > 26 else { return }
        let middle = size.height * (1 - (BlackHolePassage.hole(at: time).y + 2) / 390)
        pendingDrag = pendingDrag * (1 - taken) + (middle - ship.position.y) * (1 - exp(-5 * taken * taken * dt))
        ship.position.x = size.width * BlackHolePassage.shipX(at: time)
        ship.setScale(BlackHolePassage.shipSize(at: time))

        let weak = smooth(time, 38, 43)
        guard weak > 0 else { return }
        let red = smooth(time, BlackHolePassage.reddens.lowerBound, BlackHolePassage.reddens.upperBound)
        applyTrailSetting()
        trail.particleBirthRate *= 1 - weak
        debris.particleBirthRate *= 1 - weak
        flame.alpha *= 1 - red
        mixedLayer.alpha = 1 - weak
        for emitter in smokeEmitters { emitter.particleBirthRate = 0 }
        guard red > 0 else { return }

        if infallCover.parent == nil {
            infallCover.path = Ship.selected.path(scale: 1)
            infallCover.strokeColor = .clear
            infallCover.zPosition = 0.86   // over the hull and its paint, under the window
            ship.addChild(infallCover)
            ship.removeAction(forKey: "noShieldBlink")   // no warnings any more
            removeAction(forKey: "noShieldHaptic")
            shieldHUD.removeAction(forKey: "blink")
        }
        shieldRegenTimer = 0
        infallCover.fillColor = BackgroundColors.blend(UIColor(red: 1, green: 0.77, blue: 0.47, alpha: 1),
                                                       UIColor(red: 0.8, green: 0.2, blue: 0.1, alpha: 1), smooth(red, 0.5, 1))
        infallCover.alpha = smooth(red, 0, 0.5)
        ship.alpha = 1 - smooth(time, BlackHolePassage.fades.lowerBound, BlackHolePassage.fades.upperBound)
        let texts = 1 - smooth(time, BlackHolePassage.hudFades.lowerBound, BlackHolePassage.hudFades.upperBound)
        scoreLabel.alpha = texts
        bestLabel.alpha = 0.7 * texts
        shieldHUD.alpha = texts
        pauseButton.alpha = texts
        placeLabel.alpha = min(placeLabel.alpha, texts)
    }

    /// In resetGame: the ship, the texts and the frame rate are normal again.
    func endBlackHoleFall() {
        blackHolePassage = nil
        infallCover.removeFromParent()
        ship.setScale(1)
        mixedLayer.alpha = 1
        scoreLabel.alpha = 1
        bestLabel.alpha = 0.7
        pauseButton.alpha = 1
        gameOverPanel.removeAllActions()
        gameOverPanel.alpha = 1
        if let normalFrameRate { view?.preferredFramesPerSecond = normalFrameRate }
        normalFrameRate = nil
    }

    /// The end of a run with BLACK HOLE TEST: only the picture. No best result, no medal, no ghost.
    func completeBlackHoleTest() {
        recording = nil
        beginFinish { [weak self] in
            guard let self else { return }
            self.showLevelComplete(mode: self.mode)
        }
    }

    /// The result screen shows slowly under the star, with the menu music far behind it.
    func fadeInBlackHoleResult() {
        gameOverPanel.alpha = 0
        gameOverPanel.run(.fadeIn(withDuration: BlackHolePassage.resultFade))
        MusicPlayer.shared.menu(fade: BlackHolePassage.menuMusicFade)
    }
}
