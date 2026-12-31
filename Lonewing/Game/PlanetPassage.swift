import SpriteKit
import UIKit

// MARK: - Living planet: when it comes

/// The scene LIVING PLANET (see `LivingPlanetItem`): the walls and the rocks go away. The ship flies through a forest of
/// green growths, and then over a dark, wet ground past a green planet with a ring. The planet knows that the ship is
/// there: its lights follow the ship, green threads take energy from it, and at the end the planet turns to look.
/// This file has only the times and the effect on the course. The loss of energy is only a picture and a sound: the
/// speed and the score do not change. Never in a Versus run, so the Versus course and its fingerprints do not change.
struct PlanetPassage {
    /// Where the scene starts. (170 s in ADRIFT; the space debris comes at 2950 LY and is gone 30 s later.)
    static let startLightYears: Double = 5000
    /// PLANET TEST of the debug menu: the scene starts after this many seconds of the run.
    static let testStart: CGFloat = 8
    /// Not in BLACKOUT and ECLIPSE (too dark) and not in SPRINT (too short, and its walls give the boost).
    static let modes: [GameMode] = [.adrift, .astray, .forsaken, .comet, .oneLife]

    // All times are seconds after the start of the scene.
    static let length: CGFloat = 60.5                          // then the normal walls come back
    static let forestEnds: ClosedRange<CGFloat> = 13.5...25    // the sky of the forest goes, the dark sky comes
    static let wakes: ClosedRange<CGFloat> = 23...28           // the surface starts to move
    static let lightsFollow: ClosedRange<CGFloat> = 27.5...30.5
    static let threadsRise: CGFloat = 34.5
    static let threadsTouch: CGFloat = 39
    static let threadsLetGo: CGFloat = 46.6
    static let turns: ClosedRange<CGFloat> = 44.6...53.4       // the planet turns to look at the ship
    static let recovered: CGFloat = 57.5

    /// livingPlanet.mp3 (heartbeat, low hum, threads) starts at this time of the scene. The heartbeats in it and the
    /// pulses of the lights use the same times (`heartbeats`).
    static let soundStart: CGFloat = 18
    /// The game music goes away and comes back. It runs on without sound, it does not start again.
    static let musicDown: ClosedRange<CGFloat> = 19...22.2
    static let musicUp: ClosedRange<CGFloat> = 59.4...62
    /// The engine gets quieter too: this part of its normal volume.
    static let engineLevel: CGFloat = 0.3
    static let heartbeats: [CGFloat] = [23.40, 25.75, 28.10, 30.45, 32.80, 35.15, 37.40, 39.44, 41.29, 43.09, 44.89, 46.69,
                                        48.49, 50.30, 52.35, 54.76, 57.31]

    /// The dark growths of the forest, which the ship must fly around: when each one is at the ship, whether it hangs
    /// from the roof, and its height in units (1/390 of the scene height). None near the planet.
    static let growths: [(time: CGFloat, hangs: Bool, height: CGFloat)] = [
        (3.4, false, 128), (4.9, true, 150), (6.4, false, 160), (8.0, true, 118), (9.4, false, 172), (10.9, false, 112),
        (12.4, true, 178), (13.9, false, 150), (15.4, true, 140), (17.0, false, 176), (18.8, true, 160), (20.6, false, 132)
    ]

    /// The low ground of the scene, as a part of the scene height. The picture of the near ground covers it.
    private static let groundHeight: CGFloat = 0.095
    private static let wallsGone: CGFloat = 1.55      // the last piece of the normal walls comes in at the right side

    /// The run time at which the scene starts and ends.
    let start: CGFloat
    let end: CGFloat
    private let scrollStart: CGFloat, scrollGone: CGFloat, scrollBack: CGFloat, scrollFull: CGFloat

    /// `scrollUpTo`: the points that the tunnel scrolls from the start of a run until a run time.
    init(start: CGFloat, scrollUpTo: (CGFloat) -> CGFloat) {
        self.start = start
        end = start + Self.length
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
        let hidden = -h * 0.08, low = h * groundHeight
        return (low + (floor - low) * share, hidden + (ceiling - hidden) * share)
    }

    /// How much energy the ship has lost at a time of the scene: 0 = none, 0.8 = the most.
    static func drain(at time: CGFloat) -> CGFloat {
        0.8 * DebrisPassage.smooth(time, threadsTouch, threadsLetGo - 0.6)
            * (1 - DebrisPassage.smooth(time, threadsLetGo + 1.5, recovered))
    }

    /// The light of the heartbeat at a time of the scene: a strong beat and a softer one, 0...1.
    static func beat(at time: CGFloat) -> CGFloat {
        var sum: CGFloat = 0
        for start in heartbeats where time > start - 0.2 && time < start + 1.6 {
            for (delay, strength) in [(CGFloat(0), CGFloat(1)), (0.36, 0.65)] {
                let since = time - start - delay
                sum += strength * (since < 0 ? exp(-(since / 0.045) * (since / 0.045)) : exp(-since / 0.17))
            }
        }
        return min(1, sum)
    }

    /// The part of its normal volume that the music has: 1 = normal, 0 = silent.
    func musicShare(at runTime: CGFloat) -> CGFloat {
        let t = runTime - start
        return 1 - DebrisPassage.smooth(t, Self.musicDown.lowerBound, Self.musicDown.upperBound)
            * (1 - DebrisPassage.smooth(t, Self.musicUp.lowerBound, Self.musicUp.upperBound))
    }

    /// Whether a recorded course (ghost race) fits this scene: no roof and low ground. `points` are the scroll values of
    /// the recorded points and whether each one is open. A recording that ends before the scene fits too.
    func fits(_ points: [(scroll: CGFloat, isOpen: Bool)]) -> Bool {
        points.allSatisfy { $0.scroll < scrollGone || $0.scroll > scrollBack || $0.isOpen }
    }
}

extension GameScene {
    /// The scene of this run, or nil. Called at the end of startGame, after the other two scenes with their own course.
    func planPlanetPassage() -> PlanetPassage? {
        guard BackgroundElement.livingPlanet.isShown, !isVersusRun, PlanetPassage.modes.contains(mode),
              size.height > 1 else { return nil }
        // Outside Sprint the distance grows at a constant rate (see update), so the time follows from the place.
        let place = CGFloat(mode.meters(forLightYears: PlanetPassage.startLightYears)) * CGFloat(CourseRules.metersPerPoint) / startSpeed
        let passage = PlanetPassage(start: BackgroundElement.hasPlanetTest ? PlanetPassage.testStart : place,
                                    scrollUpTo: { self.distanceScrolled(upTo: $0) })
        // Never together with the space debris (30 seconds) or the monolith.
        let others = [debrisPassage.map { ($0.start - 3, $0.start + 30) }, monolithPassage.map { ($0.start, $0.end + 3) }]
        for case let (from, to)? in others where passage.start < to && from < passage.end + 3 { return nil }
        guard let race = activeRace else { return passage }
        // A ghost race keeps its recorded walls. The planet only comes when they are open there too.
        let firstX = race.terrainStartX + ship.position.x - size.width
        let points = zip(race.floorH, race.ceilH).enumerated().map { index, heights in
            (scroll: firstX + CGFloat(index) * segmentSpacing, isOpen: heights.0 <= size.height * 0.11 && heights.1 <= 0)
        }
        return passage.fits(points) ? passage : nil
    }

    /// How much of the normal walls is left at the screen position `x` (at or past the right side): see `PlanetPassage`.
    /// Also after a crash: the run time stands still then, so the course stays open while the planet is there.
    func planetWallShare(atX x: CGFloat) -> CGFloat {
        guard let planetPassage else { return 1 }
        return planetPassage.wallShare(atScroll: distanceScrolled(upTo: runTime) + x - size.width)
    }

    /// The ship gets grey and green and its flame gets small while the planet takes its energy. Every frame.
    func updateShipDrain() {
        let drain = livingPlanet?.drain ?? 0
        guard drain != shownDrain else { return }
        shownDrain = drain
        if drain > 0, drainCover.parent == nil {
            drainCover.path = Ship.selected.path(scale: 1)
            drainCover.fillColor = UIColor(red: 0.3, green: 0.42, blue: 0.31, alpha: 1)
            drainCover.strokeColor = .clear
            drainCover.zPosition = 0.85   // over the hull and its paint, under the window
            ship.addChild(drainCover)
        } else if drain <= 0 {
            drainCover.removeFromParent()
        }
        let energy = 1 - drain
        drainCover.alpha = 0.85 * DebrisPassage.smooth(drain, 0.05, 0.8)
        flame.xScale = 0.3 + 0.7 * energy
        flame.yScale = 0.55 + 0.45 * energy
        mixedLayer.alpha = 0.3 + 0.7 * energy
        applyTrailSetting()
        trail.particleBirthRate *= 0.1 + 0.9 * energy
        debris.particleBirthRate *= 0.1 + 0.9 * energy
    }

    /// The sounds that belong to a scene (space debris, living planet, black hole), the lower music and the quieter engine, every
    /// frame: they follow the run time. The sounds fade out when the run ends; the music then gets its volume from
    /// `MusicPlayer.crash`, `menu` or `lobby`.
    func updateSceneSounds() {
        let player = MusicPlayer.shared
        let blackHoleTime = self.blackHoleTime
        if state == .finished, let blackHoleTime {
            // The other side of the black hole. The result screen starts the menu music.
            player.blackHoleSound.follow(at: TimeInterval(blackHoleTime - BlackHolePassage.soundStart))
            return
        }
        guard state == .playing, debrisPassage != nil || planetPassage != nil || blackHoleTime != nil else {
            player.stopSceneSounds()
            return
        }
        var share: CGFloat = 1
        if let debrisPassage {
            player.debrisRumble.follow(at: TimeInterval(runTime - debrisPassage.start + DebrisPassage.soundLead))
            if player.debrisRumble.hasStarted { share = min(share, debrisPassage.musicShare(at: runTime)) }
        }
        var engine: CGFloat = 1, drain: CGFloat = 0
        if let planetPassage {
            let time = runTime - planetPassage.start
            player.planetSound.follow(at: TimeInterval(time - PlanetPassage.soundStart))
            if player.planetSound.hasStarted {
                let music = planetPassage.musicShare(at: runTime)
                share = min(share, music)
                engine = PlanetPassage.engineLevel + (1 - PlanetPassage.engineLevel) * music
                drain = PlanetPassage.drain(at: time)
            }
        }
        if let time = blackHoleTime {
            player.blackHoleSound.follow(at: TimeInterval(time - BlackHolePassage.soundStart))
            // The game music goes over into its far version, at the same place of the track.
            share = min(share, BlackHolePassage.musicShare(at: time))
            let far = BlackHolePassage.farMusic(at: time)
            player.farMusic.setLevel(Float(far))
            if far > 0, let track = player.gameTrackTime { player.farMusic.follow(at: track) }
            let fall = DebrisPassage.smooth(time, 41, 47)
            engine = min(engine, (1 - 0.5 * DebrisPassage.smooth(time, 10, 22)) * (1 - fall))
            drain = max(drain, fall)
        }
        player.lowerMusic(to: Float(share))
        player.setEngine(level: Float(engine), rate: Float(1 - 0.3 * drain))
    }
}
