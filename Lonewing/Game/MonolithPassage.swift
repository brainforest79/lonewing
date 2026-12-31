import CoreGraphics
import Foundation

// MARK: - Monolith: when it passes

/// The scene MONOLITH (see `MonolithItem`): the roof goes away, the ground gets low, and a monolith on a wide plain
/// passes behind the course. When the ship is near, the monolith starts to glow. The rocks and the missiles go on.
/// This file has only the times and the effect on the course. Never in a Versus run, so the Versus course and its
/// fingerprints do not change.
struct MonolithPassage {
    /// Where the scene starts. (Just before ORION NEBULA at 1267 LY; the space debris comes at 2950 LY.)
    static let startLightYears: Double = 1110
    /// MONOLITH TEST of the debug menu: the scene starts after this many seconds of the run.
    static let testStart: CGFloat = 8
    /// Not in BLACKOUT and ECLIPSE (too dark) and not in SPRINT (too short, and its walls give the boost).
    static let modes: [GameMode] = [.adrift, .astray, .forsaken, .comet, .oneLife]

    // The path of the monolith. One unit is 1/390 of the scene height. Times are seconds after the start of the scene.
    static let unitsPerHeight: CGFloat = 390
    static let speed: CGFloat = 40                    // units per second
    static let comesIn: CGFloat = 1.8                 // it starts `margin` units past the right side of the screen
    static let margin: CGFloat = 62
    static let shipPlace: CGFloat = 0.25              // of the scene width: the x of the ship
    private static let leaveMargin: CGFloat = 150     // the scene ends when it is this far past the left side
    /// The first spark comes this long before the monolith passes the ship: the flare grows for 3 seconds, and then
    /// two pulses of 3.3 seconds fit, so the flare is at its brightest when the ship passes.
    static let glowLead: CGFloat = 9.6

    /// The low ground of the scene: this part of the scene height, plus a little of the normal ground.
    private static let groundHeight: CGFloat = 0.07
    private static let groundShare: CGFloat = 0.12
    private static let wallsGone: CGFloat = 1.55      // the last piece of the normal walls comes in at the right side

    /// The time at which the monolith passes the ship.
    static func passTime(size: CGSize) -> CGFloat {
        let width = size.width / size.height * unitsPerHeight
        return comesIn + (width * (1 - shipPlace) + margin) / speed
    }

    /// The time at which the monolith is gone.
    static func endTime(size: CGSize) -> CGFloat {
        let width = size.width / size.height * unitsPerHeight
        return passTime(size: size) + (width * shipPlace + leaveMargin) / speed
    }

    /// The run time at which the scene starts and ends.
    let start: CGFloat
    let end: CGFloat
    private let scrollStart: CGFloat, scrollGone: CGFloat, scrollBack: CGFloat, scrollFull: CGFloat

    /// `scrollUpTo`: the points that the tunnel scrolls from the start of a run until a run time.
    init(start: CGFloat, size: CGSize, scrollUpTo: (CGFloat) -> CGFloat) {
        self.start = start
        end = start + Self.endTime(size: size)
        scrollStart = scrollUpTo(start)
        scrollGone = scrollUpTo(start + Self.wallsGone)
        scrollBack = scrollUpTo(end)
        scrollFull = scrollUpTo(end + 1.3)
    }

    /// How much of the normal walls is left at a terrain point: 1 = normal, 0 = no roof and low ground.
    /// `scroll` is how far the tunnel has scrolled when the point comes in at the right side of the screen.
    func wallShare(atScroll scroll: CGFloat) -> CGFloat {
        1 - DebrisPassage.smooth(scroll, scrollStart, scrollGone) + DebrisPassage.smooth(scroll, scrollBack, scrollFull)
    }

    /// The heights of a terrain point with this share of the normal walls.
    static func heights(floor: CGFloat, ceiling: CGFloat, share: CGFloat, sceneHeight h: CGFloat) -> (floor: CGFloat, ceiling: CGFloat) {
        let hidden = -h * 0.08
        let low = h * groundHeight + max(0, floor) * groundShare
        return (low + (floor - low) * share, hidden + (ceiling - hidden) * share)
    }

    /// Whether a recorded course (ghost race) fits this scene: no roof while the monolith passes. `points` are the
    /// scroll values of the recorded points and whether each one has no roof. A recording that ends before the scene
    /// fits too: the course after it is new.
    func fits(_ points: [(scroll: CGFloat, isOpen: Bool)]) -> Bool {
        points.allSatisfy { $0.scroll < scrollGone || $0.scroll > scrollBack || $0.isOpen }
    }
}

extension GameScene {
    /// The scene of this run, or nil. Called at the end of startGame, after `planDebrisPassage`.
    func planMonolithPassage() -> MonolithPassage? {
        guard BackgroundElement.monolith.isShown, !isVersusRun, MonolithPassage.modes.contains(mode),
              size.height > 1 else { return nil }
        // Outside Sprint the distance grows at a constant rate (see update), so the time follows from the place.
        let place = CGFloat(mode.meters(forLightYears: MonolithPassage.startLightYears)) * CGFloat(CourseRules.metersPerPoint) / startSpeed
        let passage = MonolithPassage(start: BackgroundElement.hasMonolithTest ? MonolithPassage.testStart : place,
                                      size: size, scrollUpTo: { self.distanceScrolled(upTo: $0) })
        // Never together with the space debris (30 seconds, see DebrisPassage). This happens only with the test buttons.
        if let debrisPassage, passage.start < debrisPassage.start + 30, debrisPassage.start < passage.end + 6 { return nil }
        guard let race = activeRace else { return passage }
        // A ghost race keeps its recorded walls. The monolith only comes when the roof is open there too.
        let firstX = race.terrainStartX + ship.position.x - size.width
        let points = race.ceilH.enumerated().map { index, ceiling in
            (scroll: firstX + CGFloat(index) * segmentSpacing, isOpen: ceiling <= 0)
        }
        return passage.fits(points) ? passage : nil
    }

    /// How much of the normal walls is left at the screen position `x` (at or past the right side): see `MonolithPassage`.
    /// Also after a crash: the run time stands still then, so the roof stays open while the monolith is there.
    func monolithWallShare(atX x: CGFloat) -> CGFloat {
        guard let monolithPassage else { return 1 }
        return monolithPassage.wallShare(atScroll: distanceScrolled(upTo: runTime) + x - size.width)
    }
}
