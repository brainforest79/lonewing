import CoreGraphics
import Foundation

// MARK: - Space debris: when it passes

/// The scene SPACE DEBRIS (see `SpaceDebrisItem`): the walls, the ridges and the rocks go away, a giant piece of space
/// debris passes slowly, and then the tunnel comes back. This file has only the times and the effect on the course.
/// Never in a Versus run, so the Versus course and its fingerprints do not change.
struct DebrisPassage {
    /// Where the scene starts. (Between RING NEBULA at 2570 LY and BUTTERFLY NEBULA at 4000 LY.)
    static let startLightYears: Double = 2950
    /// DEBRIS TEST of the debug menu: the scene starts after this many seconds of the run.
    static let testStart: CGFloat = 8
    /// Not in BLACKOUT and ECLIPSE (too dark) and not in SPRINT (too short, and its walls give the boost).
    static let modes: [GameMode] = [.adrift, .astray, .forsaken, .comet, .oneLife]

    /// The rumble (spaceDebris.mp3) starts this many seconds before the scene. It is loudest 23 s later, when the
    /// debris is near, and ends when the debris is gone.
    static let soundLead: CGFloat = 6
    /// The game music gets quieter for the rumble: this part of its normal volume. (The volume of the rumble itself is
    /// `debrisRumbleVolume` in `MusicPlayer`.)
    static let musicLevel: CGFloat = 0.35
    /// The music fades down and up again in these seconds after the start of the scene.
    static let musicDown: ClosedRange<CGFloat> = -2...0.5
    static let musicUp: ClosedRange<CGFloat> = 22...25

    // Seconds after the start of the scene.
    private static let wallsGone: CGFloat = 1.55      // the last piece of the walls comes in at the right side
    private static let wallsBack: CGFloat = 24.3      // the first new piece of the walls comes in ...
    private static let wallsFull: CGFloat = 25.6      // ... and they have their normal height again
    private static let ridgesGone: ClosedRange<CGFloat> = -0.4...2.4
    private static let ridgesBack: ClosedRange<CGFloat> = 23.4...25.6

    /// The run time at which the scene starts.
    let start: CGFloat
    private let scrollStart: CGFloat, scrollGone: CGFloat, scrollBack: CGFloat, scrollFull: CGFloat

    /// `scrollUpTo`: the points that the tunnel scrolls from the start of a run until a run time.
    init(start: CGFloat, scrollUpTo: (CGFloat) -> CGFloat) {
        self.start = start
        scrollStart = scrollUpTo(start)
        scrollGone = scrollUpTo(start + Self.wallsGone)
        scrollBack = scrollUpTo(start + Self.wallsBack)
        scrollFull = scrollUpTo(start + Self.wallsFull)
    }

    /// How much of the wall height is left at a terrain point: 1 = normal, 0 = no walls.
    /// `scroll` is how far the tunnel has scrolled when the point comes in at the right side of the screen.
    func wallShare(atScroll scroll: CGFloat) -> CGFloat {
        1 - Self.smooth(scroll, scrollStart, scrollGone) + Self.smooth(scroll, scrollBack, scrollFull)
    }

    /// How far the ridges of the background are out of the screen: 0 = normal, 1 = gone.
    func ridgesAway(at runTime: CGFloat) -> CGFloat {
        let t = runTime - start
        return Self.smooth(t, Self.ridgesGone.lowerBound, Self.ridgesGone.upperBound)
            * (1 - Self.smooth(t, Self.ridgesBack.lowerBound, Self.ridgesBack.upperBound))
    }

    /// The part of its normal volume that the music has: 1 = normal.
    func musicShare(at runTime: CGFloat) -> CGFloat {
        let t = runTime - start
        let low = Self.smooth(t, Self.musicDown.lowerBound, Self.musicDown.upperBound)
            * (1 - Self.smooth(t, Self.musicUp.lowerBound, Self.musicUp.upperBound))
        return 1 - (1 - Self.musicLevel) * low
    }

    enum Recording { case open, closed, endsBefore }

    /// Whether a recorded course (ghost race) has the open space of this scene. `points` are the scroll values of the
    /// recorded points and whether each one is outside the screen (no wall).
    func check(_ points: [(scroll: CGFloat, isOpen: Bool)]) -> Recording {
        guard let last = points.last, last.scroll > scrollGone else { return .endsBefore }
        return points.allSatisfy { $0.scroll < scrollGone || $0.scroll > scrollBack || $0.isOpen } ? .open : .closed
    }

    /// 0 at `a`, 1 at `b`, with a soft start and end.
    static func smooth(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

extension GameScene {
    /// The scene of this run, or nil. Called at the end of startGame, when the mode and the ghost race are known.
    func planDebrisPassage() -> DebrisPassage? {
        guard BackgroundElement.spaceDebris.isShown, !isVersusRun, DebrisPassage.modes.contains(mode) else { return nil }
        // Outside Sprint the distance grows at a constant rate (see update), so the time follows from the place.
        let place = CGFloat(mode.meters(forLightYears: DebrisPassage.startLightYears)) * CGFloat(CourseRules.metersPerPoint) / startSpeed
        let passage = DebrisPassage(start: BackgroundElement.hasDebrisTest ? DebrisPassage.testStart : place,
                                    scrollUpTo: { self.distanceScrolled(upTo: $0) })
        guard let race = activeRace else { return passage }
        // A ghost race keeps its recorded walls. The debris only comes when they are open there too.
        let firstX = race.terrainStartX + ship.position.x - size.width
        let points = zip(race.floorH, race.ceilH).enumerated().map { index, heights in
            (scroll: firstX + CGFloat(index) * segmentSpacing, isOpen: heights.0 <= 0 && heights.1 <= 0)
        }
        return passage.check(points) == .closed ? nil : passage
    }

    /// The rumble of the debris and the lower music, every frame: they follow the run time. The rumble fades out when
    /// the run ends; the music then gets its volume from `MusicPlayer.crash`, `menu` or `lobby`.
    func updateDebrisSound() {
        guard let debrisPassage, state == .playing else {
            MusicPlayer.shared.stopDebrisRumble()
            return
        }
        MusicPlayer.shared.followDebrisRumble(at: TimeInterval(runTime - debrisPassage.start + DebrisPassage.soundLead))
        MusicPlayer.shared.lowerMusic(to: Float(debrisPassage.musicShare(at: runTime)))
    }

    /// How much of the wall height is left at the screen position `x` (at or past the right side): see `DebrisPassage`.
    func debrisWallShare(atX x: CGFloat) -> CGFloat {
        guard let debrisPassage, state == .playing else { return 1 }
        return debrisPassage.wallShare(atScroll: distanceScrolled(upTo: runTime) + x - size.width)
    }
}
