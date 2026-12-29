import SpriteKit
import UIKit

#if DEBUG
extension Notification.Name {
    /// Posted by the debug menu on the landing screen.
    static let debugResetScore = Notification.Name("debugResetScore")
}
#endif

/// What the player picks on the landing screen: one of five levels or one of three special modes.
/// A ghost race is a variant of `.adrift`. The raw values are saved ("landing.mode"), so `adrift`
/// keeps the old raw value "normal".
enum GameMode: String, CaseIterable {
    case adrift = "normal"
    case astray, forsaken, eclipse, comet
    case blackout, oneLife, sprint

    var title: String {
        switch self {
        case .adrift: "ADRIFT"
        case .astray: "ASTRAY"
        case .forsaken: "FORSAKEN"
        case .eclipse: "ECLIPSE"
        case .comet: "COMET"
        case .blackout: "BLACKOUT"
        case .oneLife: "ONE LIFE"
        case .sprint: "SPRINT"
        }
    }

    /// The short line under the name on the landing screen.
    var line: String {
        switch self {
        case .adrift: "LET GO OF HOME"
        case .astray: "NO WAY BACK"
        case .forsaken: "NO ONE IS COMING"
        case .eclipse: "YOUR LIGHT IS ALL YOU HAVE"
        case .comet: "OUTRUN THE SILENCE"
        case .blackout: "PULSING LIGHT"
        case .oneLife: "NO SHIELD"
        case .sprint: "\(lightYearsText(lightYears(Double(GameMode.sprintMeters), .sprint))) LY"
        }
    }

    /// The length of Sprint in meters.
    static let sprintMeters = 3000

    /// One of the five levels (the journey), not a special mode.
    var isLevel: Bool { GameMode.levels.contains(self) }

    /// Every level is the whole journey (0 LY to the Milky Way center); the levels differ in difficulty.
    static let journeyLightYears: Double = 26000

    /// How far (LY) the player must get in the previous level to unlock each level after the first:
    /// ASTRAY at 5200, FORSAKEN at 7800, ECLIPSE at 10400 and COMET at 13000 LY.
    static let unlockLightYears: [Double] = [5200, 7800, 10400, 13000]

    /// The level before this one and the light-years needed in it to unlock this level;
    /// `nil` when nothing is needed (ADRIFT and the special modes).
    var unlockRequirement: (previous: GameMode, lightYears: Double)? {
        guard let index = GameMode.levels.firstIndex(of: self), index > 0 else { return nil }
        return (GameMode.levels[index - 1], GameMode.unlockLightYears[index - 1])
    }

    /// UserDefaults key that remembers a level as unlocked for good ("unlocked.astray", ...).
    var unlockedKey: String { "unlocked.\(rawValue)" }

    /// Whether the player may play this mode: it was saved as unlocked (see `migrateUnlocks`), or the saved best
    /// result in ANY level reaches the limit on the current scale.
    var isUnlocked: Bool {
        guard let requirement = unlockRequirement else { return true }
        if UserDefaults.standard.bool(forKey: unlockedKey) { return true }
        return GameMode.levels.contains { level in
            guard let key = level.bestKey else { return false }
            let meters = UserDefaults.standard.integer(forKey: key)
            return lightYears(Double(meters), level) + 1e-6 >= requirement.lightYears
        }
    }

    /// One time only (call at the start of the app, before the landing screen reads the levels): the scale
    /// from meters to light-years got a slow start, so the same saved meters now give fewer LY. A level that
    /// was open with the OLD linear scale (LY = 26000 * meters / 36000, best of any level) is saved as unlocked, so it stays open.
    static func migrateUnlocks() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "unlocksMigrated") else { return }
        // The best of any level counts (the unlock can happen from any level).
        let bestMeters = levels.compactMap(\.bestKey).map { Double(defaults.integer(forKey: $0)) }.max() ?? 0
        let oldLightYears = journeyLightYears * bestMeters / Double(GameScene.levelLength)
        for (index, level) in levels.enumerated() where index > 0 {
            if oldLightYears + 1e-6 >= unlockLightYears[index - 1] { defaults.set(true, forKey: level.unlockedKey) }
        }
        defaults.set(true, forKey: "unlocksMigrated")
    }

    /// Text for a locked level, e.g. "REACH 5200 LY TO UNLOCK".
    var unlockText: String? {
        unlockRequirement.map { "REACH \(Int($0.lightYears)) LY TO UNLOCK" }
    }

    /// The five levels, then the three special modes.
    static let levels: [GameMode] = [.adrift, .astray, .forsaken, .eclipse, .comet]
    static let specials: [GameMode] = [.blackout, .oneLife, .sprint]

    /// UserDefaults key of the high score (meters). Sprint has none: its result is a time.
    var bestKey: String? {
        switch self {
        case .adrift: "bestDistance"
        case .sprint: nil
        default: "\(rawValue)BestDistance"
        }
    }

    /// UserDefaults key of the distance of the last crash. Sprint has none.
    var lastCrashKey: String? {
        switch self {
        case .adrift: "lastCrashDistance"
        case .sprint: nil
        default: "\(rawValue)LastCrashDistance"
        }
    }

    /// Hundredths of a second as "47.82".
    static func formatTime(_ hundredths: Int) -> String {
        String(format: "%d.%02d", hundredths / 100, hundredths % 100)
    }
}

// MARK: - Journey scale (display only: the game itself counts meters)

/// The scale of the five levels. They all start at 0 LY and end at 26000 LY (`levelLength` meters), but the
/// start is slow: below `slowStartMeters` the LY grow with the cube of the meters (the rate starts at 0), after
/// that they are linear. Both parts have the same value and rate at `slowStartMeters`, so there is no jump.
/// `lightYears` and `GameMode.meters(forLightYears:)` must always be changed together.
private enum JourneyScale {
    static let length = Double(GameScene.levelLength)        // L
    static let slowStart = Double(GameScene.slowStartMeters) // K
    /// LY per meter after the slow start.
    static let rate = GameMode.journeyLightYears / (length - 2 * slowStart / 3)   // V
    /// The LY at the end of the slow start.
    static let slowStartLightYears = rate * slowStart / 3
}

/// Light-years from home for a distance in meters. The five levels all start at 0 LY with a slow start
/// (see `JourneyScale`) and reach 26000 LY at `levelLength` meters; the special modes are squared.
/// The scale is not linear, so a difference must be made from two results, never from meters.
func lightYears(_ meters: Double, _ mode: GameMode) -> Double {
    let m = max(0, meters)   // distance is below 0 at the start of a ghost race
    switch mode {
    case .adrift, .astray, .forsaken, .eclipse, .comet:
        let m = min(m, JourneyScale.length)
        let k = JourneyScale.slowStart
        if m < k { return JourneyScale.rate * m * m * m / (3 * k * k) }
        return JourneyScale.rate * (m - 2 * k / 3)
    case .blackout, .oneLife, .sprint:
        let part = m / 100
        return part * part
    }
}

extension GameMode {
    /// The distance in meters for a number of light-years: the exact inverse of `lightYears(_:_:)` (not limited
    /// to the length of a level).
    func meters(forLightYears ly: Double) -> Double {
        switch self {
        case .adrift, .astray, .forsaken, .eclipse, .comet:
            let k = JourneyScale.slowStart
            if ly < JourneyScale.slowStartLightYears { return cbrt(3 * k * k * ly / JourneyScale.rate) }
            return ly / JourneyScale.rate + 2 * k / 3
        case .blackout, .oneLife, .sprint:
            return 100 * ly.squareRoot()
        }
    }
}

/// The number of a light-year result: one decimal below 10 ("4.2"), else a whole number rounded down ("153").
/// The small epsilon keeps floating-point errors from showing 5199 instead of 5200.
func lightYearsText(_ value: Double) -> String {
    let v = max(0, value) + 1e-6
    if v < 10 {
        let tenths = Int(v * 10)
        return "\(tenths / 10).\(tenths % 10)"
    }
    return "\(Int(v))"
}

/// How far along the journey (0...100, rounded down). Only meaningful for the five levels.
func journeyPercent(_ lightYears: Double) -> Int {
    Int(lightYears * 100 / GameMode.journeyLightYears + 1e-6)
}

/// Real places in space, in light-years from home. The name shows when the ship passes it.
let journeyPlaces: [(lightYears: Double, name: String)] = [
    (4.2, "PROXIMA CENTAURI"), (25, "VEGA"), (66, "ALDEBARAN"), (153, "HYADES"), (250, "SPICA"),
    (444, "PLEIADES"), (550, "ANTARES"), (650, "HELIX NEBULA"), (980, "PTOLEMY CLUSTER"), (1267, "ORION NEBULA"),
    (1800, "KEPLER-452B"), (2570, "RING NEBULA"), (4000, "BUTTERFLY NEBULA"), (5200, "LAGOON NEBULA"),
    (6500, "CRAB NEBULA"), (7500, "CARINA NEBULA"), (10000, "MESSIER 22"), (11000, "CASSIOPEIA A"),
    (13000, "MESSIER 71"), (15000, "MESSIER 10"), (16700, "47 TUCANAE"), (17000, "OMEGA CENTAURI"),
    (20000, "WESTERLUND 2"), (22200, "MESSIER 62"), (25000, "HERCULES CLUSTER"), (26000, "MILKY WAY CENTER")
]

/// First playable step: a ship flies through an endless neon tunnel.
/// Drag up and down anywhere on the screen to steer. Speed increases all the time.
final class GameScene: SKScene {

    // MARK: - Tuning (change these values to test the feel)

    private let segmentSpacing: CGFloat = CourseRules.segmentSpacing      // distance between tunnel points
    private let midSpeedTime: CGFloat = CourseRules.midSpeedTime      // seconds into the run when midSpeed is reached
    private let maxSpeedTime: CGFloat = CourseRules.maxSpeedTime        // seconds into the run when maxSpeed is reached
    private let dragSensitivity: CGFloat = 1.6    // 1.0 = ship follows finger exactly
    private let shipRadius: CGFloat = CourseRules.shipRadius
    private let nearMissDistance: CGFloat = 14
    /// The end of a run in a level (meters): the Milky Way center, 26000 LY (7920 m = 5200 LY).
    /// The run goes on until the ship crashes or gets here.
    static let levelLength: CGFloat = 36000
    /// The first meters of a level count the light-years slowly (30 s in ADRIFT); see `JourneyScale`.
    static let slowStartMeters: CGFloat = 1350
    private var levelLength: CGFloat { GameScene.levelLength }
    // The name of a place on the journey: fade in, stay, fade out (seconds), and its highest alpha.
    private let placeMiddleFade: TimeInterval = 1.2  // the name in the middle fades away in this time
    private let placeHold: TimeInterval = 1.8
    private let placeFadeOut: TimeInterval = 0.35
    private let placeAlpha: CGFloat = 0.6
    private let placeAlphaBlackout: CGFloat = 0.45

    // Music clock and rocks on the beat (GameMusic.m4a: 170 BPM, beats 0...499 are used in each loop)
    private let beatInterval: TimeInterval = CourseRules.beatInterval
    private let beatsPerLoop = CourseRules.beatsPerLoop
    private let musicSnapThreshold: TimeInterval = 0.1  // bigger difference to the track: jump to the track
    private let musicCorrection: TimeInterval = 0.1     // smaller difference: fix this share per frame
    private let firstRockMinSeconds: TimeInterval = 2   // the first rock is at least this far away
    private let rockSpawnOffset: CGFloat = CourseRules.rockSpawnOffset          // rocks appear this far right of the screen edge
    private let terrainLookahead: CGFloat = CourseRules.terrainLookahead         // terrain is generated this far right of the screen edge
    private let lateProgress: CGFloat = CourseRules.lateProgress            // from this progress on, rocks come closer together

    // Blackout mode: speeds are these fractions of (distance to the right edge / time between two lights),
    // so a part of the tunnel is always lit before it reaches the ship. Never above the normal speeds.
    private let blackoutStartFraction: CGFloat = 0.6    // at the start of a run
    private let blackoutMidFraction: CGFloat = 0.7      // at midSpeedTime
    private let blackoutMaxFraction: CGFloat = 0.8      // at maxSpeedTime
    // Blackout light (seconds), on every even beat from 0 to 498
    private let lightRiseTime: TimeInterval = 0.08      // 0 -> 1 before the beat
    private let lightFallTime: TimeInterval = 0.30      // 1 -> 0 after the beat
    private let lightLoopFallTime: TimeInterval = 0.63  // after beat 498 the next light is 0.33 s later than usual
    private let lightStartHold: CGFloat = 1.0           // full light until this runTime
    private let lightStartEnd: CGFloat = 3.0            // minimum light has faded to 0 at this runTime
    private let crashLightTime: CGFloat = 0.4           // light rises to 1 after a crash
    private let dimLightLevel: CGFloat = 0.25           // constant light when SCREEN FLASHES is off

    // Eclipse mode: dark for the whole run, lit only by the beam of the ship.
    private let eclipseDarkAlpha: CGFloat = 0.70            // dark layer, backgrounds classic and calm
    private let eclipseNightSkyDarkAlpha: CGFloat = 0.25    // dark layer, nightSky (already dark)
    private let eclipseWallSaturation: CGFloat = 0.3
    private let eclipseWallBrightness: CGFloat = 0.03
    private let eclipseWallEdgeSaturation: CGFloat = 0.25
    private let eclipseWallEdgeBrightness: CGFloat = 0.085
    private let eclipseRockWhite: CGFloat = 0.95
    private let eclipseBeamHalfAngles: [CGFloat] = [42, 23]  // degrees
    private let eclipseBeamAlpha: CGFloat = 0.055            // each triangle
    private let eclipseBeamFollow: CGFloat = 0.35            // share of the ship rotation the beam follows
    private let eclipseNoseOffset: CGFloat = 12              // points from the ship center to its nose
    private let eclipseGlowSize: CGFloat = 110
    private let eclipseGlowAlpha: CGFloat = 0.35
    private let eclipseGlowOffset: CGFloat = 12              // points in front of the ship center
    private let eclipseBeamFadeTime: TimeInterval = 0.4      // beam fades out after a crash

    // Ghost race
    private let ghostLead: CGFloat = 60                 // the ghost flies this many points in front of the player
    private let ghostEndFade: CGFloat = 0.4             // seconds to fade out at the end of its path
    private let raceMinWait: TimeInterval = 0.5         // shortest flat lead-in before a race (seconds)

    // Sprint mode: fly sprintDistance meters as fast as possible. Skimming the ground or the ceiling gives a boost.
    private let sprintDistance = CGFloat(GameMode.sprintMeters)   // meters
    private let sprintBoostMax: CGFloat = 0.25          // extra speed at full boost (share of the normal speed)
    private let sprintSkimDistance: CGFloat = 36        // points to the ground/ceiling that count as skimming
    private let sprintBoostHold: CGFloat = 0.35         // seconds the boost stays active after moving away
    private let sprintBoostRise: CGFloat = 0.15         // seconds from 0 to 1 while active
    private let sprintBoostFall: CGFloat = 0.4          // seconds from 1 to 0 when not active
    private let sprintRockBoost: CGFloat = 0.5         // boost level after hitting a small rock (weaker than skimming)
    private let sprintRockBoostTime: CGFloat = 0.8      // seconds for that boost to fade to 0
    private let sprintStreakMax = 3                    // near misses in a row that give the streak boost
    private let sprintStreakBoost: CGFloat = 0.10       // extra speed (share) while the streak is at its maximum
    private let sprintStreakRamp: CGFloat = 0.15        // seconds for that extra speed to switch on or off
    private let sprintStreakMissesAllowed = 1           // rocks that can be passed without a near miss, in a row
    // Sprint harvest: a near miss with a missing shield point pulls energy out of the rock (see `startHarvest`).
    private let harvestSquares = 10                    // squares that come out of one rock
    private let harvestHang: CGFloat = 0.25            // seconds: the squares break free and slow down
    private let harvestStagger: CGFloat = 0.25         // seconds between the first and the last square leaving
    private let harvestPull: CGFloat = 0.4             // seconds for one square to fly to the ship
    private let sprintSplitMeters = [500, 1000, 1500, 2000, 2500, 3000]   // run time is noted when passing these
    private let sprintFinishScroll: CGFloat = 0.3       // scroll speed after the finish (share)
    private let sprintFinishSlowTime: CGFloat = 0.6     // seconds to slow down to that speed
    private let sprintRockFadeTime: TimeInterval = 0.3  // rocks fade out at the finish
    private let sprintResultDelay: TimeInterval = 0.7   // seconds from the finish to the result screen
    private let sprintSampleSpacing: CGFloat = 16       // largest gap between terrain samples in the room check

    // MARK: - State

    private enum State { case ready, playing, crashed, finished }
    private var state: State = .ready
    private var canRestart = false

    // Pause: a button in the top left while playing, and a screen with a RESUME button.
    private var isGamePaused = false
    private let pauseButton = SKShapeNode()
    private let pausePanel = SKNode()
    private let pauseDim = SKSpriteNode(color: .black, size: .zero)
    private let pauseTitle = SKLabelNode()
    private let resumeButton = SKShapeNode()
    private let resumeLabel = SKLabelNode()

    /// One point of the terrain: how high the ground reaches up from the bottom edge,
    /// and how far the ceiling hangs down from the top edge.
    private struct Segment {
        var x: CGFloat
        var floorH: CGFloat
        var ceilH: CGFloat
        /// The edge heights without the sharp teeth, so the teeth do not pile up along the terrain.
        var floorBase: CGFloat? = nil
        var ceilBase: CGFloat? = nil
        /// True for the points of a high pass (no rocks and no missiles there). Not part of a ghost run.
        var isPass = false
        // Only for the picture (sharp edges): random numbers per edge point, and the drawn result, which is
        // worked out once when both neighbors exist. Not part of the collision, the Versus course or a ghost run.
        var floorCut: CGFloat = .random(in: 0...1)
        var floorShift: CGFloat = .random(in: -1...1)
        var ceilCut: CGFloat = .random(in: 0...1)
        var ceilShift: CGFloat = .random(in: -1...1)
        var floorLook: EdgeLook? = nil
        var ceilLook: EdgeLook? = nil
    }
    /// The drawn version of one edge point: height and x offset, whether it is a tip, and the extra notch
    /// (x offset from this point, height) between this tip and the next one, if both are tips.
    private struct EdgeLook {
        var height: CGFloat
        var dx: CGFloat
        var isTip: Bool
        var notch: CGPoint? = nil
        var notchDone = false
    }
    /// Sharp tunnel walls. The drawn edge is never nearer to the open space than the collision line.
    private enum WallLook {
        static let tipLower: CGFloat = 3            // tips are drawn this much deeper (the sharp miter corner reaches farther)
        static let valleyBase: CGFloat = 0.05       // valley depth = H * (valleyBase + valleySpread * cut) ...
        static let valleySpread: CGFloat = 0.07
        static let valleyMaxFraction: CGFloat = 0.65 // ... but at most this part of the wall height
        static let valleyShift: CGFloat = 10        // sideways move of a valley, at full depth
        static let notchBase: CGFloat = 0.05        // notch between two tips: H * (notchBase + notchSpread * cut)
        static let notchSpread: CGFloat = 0.04
        static let notchShift: CGFloat = 6
        static let leftExtension: CGFloat = 40      // the wall path starts this far left of the first point
    }
    private var sharpEdgesShown = BackgroundStyle.hasSharpEdges
    private var segments: [Segment] = []
    // The terrain is made of straight slopes that change direction now and then (zigzags).
    private var floorSlope: CGFloat = 0
    private var floorRun = 0
    private var ceilSlope: CGFloat = 0
    private var ceilRun = 0
    // Terrain comes in sections: each has its own height range for the ground and ceiling.
    private var sectionLeft = 0
    private var floorBand: ClosedRange<CGFloat> = 0...0
    private var toothPhase = false
    // High pass: the points of the current pass that are not used yet, and the seconds of normal tunnel before the next one.
    private var passPoints: [(floor: Double, ceil: Double)] = []
    private var passWait: Double = 0
    private var isWallTest = false   // debug menu WALL TEST, read once when the run starts
    private let toothHeight: CGFloat = CourseRules.toothHeight   // tallest wall tooth, as a part of the screen height
    private var ceilBand: ClosedRange<CGFloat> = 0...0

    // Floating rocks in the open space between ground and ceiling.
    private struct Obstacle {
        let node: SKShapeNode
        let radius: CGFloat
        let spin: CGFloat
        /// Diagonal drift: points up (+) or down (-) for each point the rock moves to the left.
        var driftY: CGFloat = 0
        /// Sprint only: the beat on which the rock reaches the ship.
        var targetBeat: Int? = nil
        /// Sprint: the smallest clearance to the ship so far, and whether the rock was already counted for the streak.
        var minClearance: CGFloat = .greatestFiniteMagnitude
        var judged = false
        /// The judgement: the rock passed the ship with its smallest clearance below `nearMissDistance`.
        /// Counted for CLOSE CALL only after the rock is gone, so a rock that the ship hits later never counts.
        var nearMiss = false
        /// THREAD THE NEEDLE: the rock was between ship and wall with almost no space. Counted when the rock is
        /// gone and the ship did not hit it.
        var needle = false
    }
    private var obstacles: [Obstacle] = []
    // Missiles: a "!" and an arrow show a lane at the right edge, then after a short wait a white
    // square shoots along the lane with a trail of squares. A hit kills at once, shield or not.
    private struct Missile {
        let warning: SKNode          // the "!", the arrow and the dotted lane
        let head: SKSpriteNode
        let y: CGFloat
        var timeLeft: CGFloat        // warning time left; when it is 0 the missile flies
        var flying = false
    }
    private var missiles: [Missile] = []
    private var missileTimer: CGFloat = 15   // seconds until the next warning
    private let missileWarnTime: CGFloat = 1.8
    private var nextRockBeat = 0   // beat (0...499) on which the next rock reaches the ship
    private var musicTime: TimeInterval = 0   // position in the current loop of the song

    // Shield / life: two points. Small rock = 1, large rock = 2, walls = instant death.
    private let maxShield = 2
    private let largeObstacleRadius: CGFloat = 40
    private var shieldPoints = 2
    private var shieldRegenTimer: CGFloat = 0

    /// Sprint: energy pulled out of a rock that the ship passed at a very short distance. After
    /// `harvestHang + harvestStagger + harvestPull` seconds it gives one shield point.
    private struct HarvestSquare {
        let node: SKSpriteNode
        let start: CGPoint            // where it breaks free, on the side of the rock that faces the ship
        let offset: CGPoint           // its waiting point, relative to the ship
        let startColor: UIColor
        let spin: CGFloat             // radians per second
        let phase: CGFloat            // for the slow drift while it waits
        let curve: CGFloat            // sideways bend of the pull, in points
        let pullStart: CGFloat        // seconds after the start of the harvest
        var isPulling = false
        var pullFrom = CGPoint.zero
    }
    private struct Harvest {
        let rock: SKNode              // the harvest ends without a reward if the ship hits this rock
        var age: CGFloat = 0
        var squares: [HarvestSquare]
    }
    private var harvests: [Harvest] = []
    private let shieldHUD = SKNode()
    private let shieldHUDFrame = SKShapeNode()
    private var shieldHUDBlocks: [SKShapeNode] = []
    private let shieldHUDDead = SKShapeNode()

    // The game mode (set before startGame, back to .adrift when going back to the lobby).
    // The HUD texts belong to a mode, so a change forces them to be written again.
    private var mode: GameMode = .adrift {
        didSet {
            if mode != oldValue {
                shownScore = ""
                shownBest = ""
                updateEclipseVisibility()
            }
        }
    }
    private var isBlackout: Bool { mode == .blackout }
    private var isEclipse: Bool { mode == .eclipse }
    // Eclipse only: a constant dark layer, the light beam (two triangles) and a glow at the ship.
    private let eclipseDark = SKSpriteNode(color: .black, size: .zero)
    private let eclipseBeams: [SKShapeNode] = [SKShapeNode(), SKShapeNode()]
    private let eclipseGlow = SKSpriteNode(color: .white, size: .zero)
    /// 0 = dark, 1 = full light. Worked out on every frame by `updateLight`.
    private var light: CGFloat = 1
    private var crashLightFrom: CGFloat = 1
    private var crashLightTimer: CGFloat = 0
    private let darkness = SKSpriteNode(color: .black, size: .zero)
    private let moonShade = SKSpriteNode(color: .black, size: .zero)   // slightly darker world at a dark moon (see updateMoon)

    /// Distance from the ship to the right edge, per time between two lights.
    private var blackoutSpeedBase: CGFloat {
        (size.width - size.width * 0.25) / CGFloat(2 * beatInterval)
    }
    /// The values of the current mode. Only the levels astray, forsaken and comet differ from ADRIFT.
    private var tuning: LevelTuning { LevelTuning.forMode(mode) }
    // The speeds of the current mode.
    private var startSpeed: CGFloat {
        isBlackout ? min(tuning.startSpeed, blackoutStartFraction * blackoutSpeedBase) : tuning.startSpeed
    }
    private var midSpeed: CGFloat {
        isBlackout ? min(tuning.midSpeed, blackoutMidFraction * blackoutSpeedBase) : tuning.midSpeed
    }
    private var maxSpeed: CGFloat {
        isBlackout ? min(tuning.maxSpeed, blackoutMaxFraction * blackoutSpeedBase) : tuning.maxSpeed
    }

    private var speedValue: CGFloat = 0
    /// The speed from `speed(at:)` without the Sprint boost. Colors, terrain and rock sizes use this.
    private var baseSpeedValue: CGFloat = 0
    // Sprint boost: 0...1, always 0 in the other modes.
    private var boost: CGFloat = 0
    private var boostHold: CGFloat = 0
    private var skimBoost: CGFloat = 0   // the part from skimming the ground or ceiling
    // Sprint streak: near misses of rocks in a row. One rock can be passed without a near miss for free.
    private var streak = 0
    private var streakMisses = 0         // rocks passed without a near miss since the last near miss
    private var streakBoost: CGFloat = 0 // 0...1, the extra speed while the streak is at its maximum
    private var shownStreak = -1
    private var rockBoost: CGFloat = 0   // the part from hitting a small rock; `boost` is the larger of the two
    private var finishTimer: CGFloat = 0
    private var finishedTime = 0   // Sprint only: hundredths of a second
    /// Sprint: the run time (hundredths of a second) at each of `sprintSplitMeters` passed so far in this run.
    private var splitTimes: [Int] = []
    private var distance: CGFloat = 0
    private var runTime: CGFloat = 0   // seconds since the run started
    private var lastTime: TimeInterval = 0
    private var lastTouchY: CGFloat?
    private var pendingDrag: CGFloat = 0
    private var shipVelocityY: CGFloat = 0
    private var shake: CGFloat = 0
    private var edgeFlash: CGFloat = 0
    private var nearMissCooldown: CGFloat = 0
    private var isSetUp = false
    /// The text of the CONTINUE button on the result screen (NEXT: ASTRAY after a completed level).
    private var continueTitle = "PLAY AGAIN"
    private var hasLeftLanding = false

    // Game over screen (drawn on the camera)
    private let gameOverPanel = SKNode()
    private let goScore = SKLabelNode()
    private let goSub = SKLabelNode()
    private let goUnit = SKLabelNode()         // under the big number: "LIGHT-YEARS FROM HOME" (not in Sprint)
    private let goMode = SKLabelNode()         // the name of the mode, small, at the top
    private let goSplitTable = SKNode()        // Sprint: split times of this run and the best ones, as a small table
    private let goContinueButton = SKShapeNode()
    private let goContinueLabel = SKLabelNode()
    private let goGhostButton = SKShapeNode()
    private let goGhostLabel = SKLabelNode()
    private let lobbyIcon = SKShapeNode()
    /// Set by the app so the landing screen can be shown again.
    var onReturnToLobby: (() -> Void)?

    // High score and last crash distance of every mode (meters). Kept in memory (loaded once in setUp)
    // and written to UserDefaults only when a value changes. Sprint has neither: its result is a time.
    private var bests: [GameMode: Int] = [:]
    private var lastCrashes: [GameMode: Int] = [:]
    // Sprint: the best time in hundredths of a second (0 = no time yet).
    private var sprintBestTime = 0 {
        didSet { if sprintBestTime != oldValue { UserDefaults.standard.set(sprintBestTime, forKey: "sprintBestTime") } }
    }

    private func setBest(_ value: Int, for mode: GameMode) {
        guard !isVersusRun, let key = mode.bestKey, bests[mode, default: 0] != value else { return }
        bests[mode] = value
        UserDefaults.standard.set(value, forKey: key)
    }

    private func setLastCrash(_ value: Int, for mode: GameMode) {
        guard !isVersusRun, let key = mode.lastCrashKey, lastCrashes[mode, default: 0] != value else { return }
        lastCrashes[mode] = value
        UserDefaults.standard.set(value, forKey: key)
    }

    /// The high score and last crash distance of the current mode. Sprint has none (its result is a time).
    private var activeBest: Int {
        get { bests[mode, default: 0] }
        set { setBest(newValue, for: mode) }
    }
    private var activeLastCrash: Int {
        get { lastCrashes[mode, default: 0] }
        set { setLastCrash(newValue, for: mode) }
    }
    // Ghost race. `ghost` is the best recorded run (loaded once in setUp), `activeRace` is the copy
    // being raced right now (nil in normal runs) and `recording` is the run being recorded.
    private var ghost: GhostRun?
    private var isGhostRace = false
    private var activeRace: GhostRun?
    private var recording: GhostRun?
    private var recNextMeter = 0
    private var recPrevDistance: CGFloat = 0
    private var recPrevY: CGFloat = 0
    // Versus (seeded run): every phone makes the same course from one seed, in a fixed 800 x 400 play area.
    // `versusSeed` is nil in all normal runs and in the ghost race.
    private var versusSeed: UInt64?
    private var versusCourse: VersusCourse?
    private var nextMissileIndex = 0
    private var isVersusRun: Bool { versusSeed != nil }
    // Network race (a race from the Versus waiting room). It is a seeded run whose clock is the shared race clock.
    /// Where the session gets the values of the race from, and where it hears about the end of the player's run.
    weak var raceReporter: VersusRaceReporter?
    private var isNetworkRace = false
    private var networkStartAt: TimeInterval = 0       // the start of the race, on the clock of CACurrentMediaTime
    private var clockCorrection: TimeInterval?         // CACurrentMediaTime() minus the time of update(), made once
    private var networkTime: CGFloat = 0               // the shared race clock; goes on after the run of the player ends
    private var versusHits = 0                         // rocks and missiles that hit the ship in this run
    private var reportTimer: CGFloat = 0
    private var songSyncDue: TimeInterval?             // the time of update() for the next measure of the song
    private var songSyncStep = 0                       // 0 = first measure, 1 = measure again, 2 = done
    private var opponentShips: [Int: OpponentShip] = [:]
    private let countdownLabel = SKLabelNode(fontNamed: "Menlo-Bold")
    private let flyingLabel = SKLabelNode(fontNamed: "Menlo")
    private var shownCountdown = 0
    private var shownFlying = ""
    /// Opponents are shown where they were this long ago, so that they fly correctly around the rocks and walls.
    private let opponentDelay: CGFloat = 0.1
    #if DEBUG
    private let versusInfoLabel = SKLabelNode(fontNamed: "Menlo")   // level, seed and fingerprint
    #endif
    private var terrainReplayIndex = 0
    private var rockReplayIndex = 0
    private var rocksHandedOver = true
    private var minNewRockCourseX: CGFloat?   // first new rock after the recorded ones must be beyond this
    private var raceLeadIn: CGFloat = 0       // seconds of flat lead-in at the start of the race
    private var ghostEndTimer: CGFloat = 0
    private var ghostHitIndex = 0
    private var ghostDeathShown = false
    private let ghostShip = SKShapeNode()
    #if DEBUG
    private var resetScoreObserver: NSObjectProtocol?
    #endif
    // What the HUD labels currently show, so the text is only set when the numbers change.
    private var shownScore = ""
    private var shownBest = ""

    // Markers in the tunnel: the high score (trophy) and where the last run ended (cross).
    private let recordMarker = SKNode()
    private let recordLine = SKShapeNode()
    private let crashMarker = SKNode()
    // Places of the journey: a white dotted line with the name beside it, for the next few places ahead.
    private struct PlaceMarker {
        let node: SKNode
        let line: SKShapeNode
        let label: SKLabelNode
        var placeIndex = -1   // which entry of `journeyPlaces` the label shows now
    }
    private var placeMarkers: [PlaceMarker] = []
    private let crashLine = SKShapeNode()
    private let finishMarker = SKNode()
    private let finishLine = SKShapeNode()
    private let finishIndicator = SKNode()
    private let finishIndicatorLabel = SKLabelNode()
    private let recordIndicator = SKNode()
    private let recordIndicatorLabel = SKLabelNode()
    private let crashIndicator = SKNode()
    private let crashIndicatorLabel = SKLabelNode()
    private let metersPerPoint: CGFloat = CourseRules.metersPerPoint   // matches `distance += speed * dt / 20`

    // MARK: - Nodes

    private let topWall = SKShapeNode()
    private let bottomWall = SKShapeNode()
    private let ship = SKNode()
    private let shipBody = SKShapeNode()
    /// Current neon color of the ship: used for the explosion and the GLOW exhaust.
    private var shipGlowColor = UIColor.white
    /// Translucent hexagon drawn around the ship.
    private let shield = SKShapeNode()
    private let trail = SKEmitterNode()
    /// Smoke from a damaged ship: flat squares in black, grey and dark grey (one emitter for each shade).
    private let smokeEmitters: [SKEmitterNode] = [SKEmitterNode(), SKEmitterNode(), SKEmitterNode()]
    // Flat exhaust (wedge styles): a unit triangle (length 1, height 1) scaled each frame.
    private let flame = SKNode()
    private let flameOuter = SKShapeNode()
    private let flameCore = SKShapeNode()
    private let debris = SKEmitterNode()
    // Mixed style: three streams that shed single flat shapes (sprites, so every shape and color
    // can be picked per piece). `mixedTrail` marks where they start; the pieces live in `mixedLayer`.
    private let mixedTrail = SKNode()
    private let mixedLayer = SKNode()
    private let mixedStreamAngles: [CGFloat] = [-0.4, 0, 0.4]   // radians from straight back
    // Only a few of the seven shapes are in play at a time; one of them is swapped every few seconds.
    private var mixedShapePool: [MixedShape] = [.dash, .heart, .plus, .crescent]
    private var mixedPoolTimer: CGFloat = 2
    private var mixedLastShape: MixedShape?
    private var mixedStreamActive = [false, true, false]        // is the stream shedding right now?
    private var mixedStreamTimers: [CGFloat] = [0.4, 0.5, 0.2]  // seconds until the stream starts or stops
    private var mixedEmitTimers: [CGFloat] = [0, 0, 0]          // seconds until the stream sheds its next piece
    private lazy var mixedTextures: [MixedShape: SKTexture] =
        Dictionary(uniqueKeysWithValues: MixedShape.allCases.map { ($0, $0.texture()) })
    private var trailConfig = TrailConfig.current
    private var flameFlicker: CGFloat = 1
    private var flameFlickerTimer: CGFloat = 0
    private var flameSlide: CGFloat = 0   // the flame's vertical offset from the ship's center
    private var flameSwing: CGFloat = 0   // the flame's angle relative to the ship
    private let cam = SKCameraNode()
    private var speedLines: [SKSpriteNode] = []
    private var backgroundStyle = BackgroundStyle.current

    // Parallax: faded distant ridges behind the terrain, plus drifting squares and light beams.
    private struct ParallaxLayer {
        let node: SKShapeNode
        let speedFactor: CGFloat      // fraction of the scroll speed
        let verticalFactor: CGFloat   // how much the layer follows the ship's height
        let brightness: CGFloat
        var offset: CGFloat = 0
        /// The two looks of the ridge (same phases); a tap on SHARP EDGES only swaps node.path.
        var sharpPath: CGPath? = nil
        var oldPath: CGPath? = nil
    }
    private var parallaxLayers: [ParallaxLayer] = []

    private struct Drifter {
        let node: SKSpriteNode
        let speedFactor: CGFloat
        let baseY: CGFloat
        let verticalFactor: CGFloat
        var isSquare = false          // one of the classic background's drifting squares and diamonds
    }
    private var drifters: [Drifter] = []
    private var squaresShown = BackgroundStyle.showsSquares

    // The sun (background element `.sun`). All values in one place; sizes are fractions of the scene size.
    private let sunDiameter: CGFloat = 0.37        // of the scene height
    private let sunCenterY: CGFloat = 0.55         // of the scene height
    private let sunStartX: CGFloat = 0.75          // of the scene width
    private let sunSpeedFactor: CGFloat = 0.02     // fraction of the scroll speed
    private let sunVerticalFactor: CGFloat = 0.015 // how much it follows the ship's height
    private let sunZ: CGFloat = -0.75              // behind the ridges (-0.5 and up)
    // The light over the rocks: a second disc at the sun's position, above the rock fill (3), below the orange
    // line of a large rock (3.2) and the "!" (3.3). On the sun it is invisible; on a rock it makes a pale circle.
    private let sunLightRatio: CGFloat = 0.565     // of the sun's diameter
    private let sunLightAlpha: CGFloat = 0.6
    private let sunLightZ: CGFloat = 3.1
    private var sunNode: SKSpriteNode?
    private var sunLight: SKSpriteNode?
    private var sunShown = BackgroundElement.sun.isShown
    private var wallHue: CGFloat = 0               // the hue of the wall fill (set in updateColors)
    private var shipCover: CGFloat = -1            // the cover last applied to the ship's edge (-1: not applied yet)
    private var sunCover: CGFloat = 0              // how much of the ship is in front of the sun
    private var solarEclipseCover: CGFloat = 0     // the same for the solar eclipse

    // The solar eclipse (background element `.solarEclipse`; NOT the level ECLIPSE). D = diameter, R = D / 2,
    // W = scene width. Everything moves from the parent's x position, so there is no timer and no saved state.
    private let solarEclipseDiameter: CGFloat = 0.42      // D, of the scene height
    private let solarEclipseCenterY: CGFloat = 0.55       // of the scene height
    private let solarEclipseStartX: CGFloat = 0.72        // of W
    private let solarEclipseSpeedFactor: CGFloat = 0.02   // fraction of the scroll speed
    private let solarEclipseVerticalFactor: CGFloat = 0.015
    private let solarEclipseZ: CGFloat = -0.765
    private let solarEclipseFullA: CGFloat = 0.585        // of W: the sun is fully covered between a and b
    private let solarEclipseFullB: CGFloat = 0.515        // of W
    private let solarEclipseSlide: CGFloat = 0.11         // of W: the moon's way in and out
    private let solarEclipseAngle: CGFloat = 0.35         // radians: the moon's line (y up), from the upper right
    private var solarEclipseNode: SKSpriteNode?           // the parent: a white disc
    private var solarEclipseOuter: SKSpriteNode?          // outer pale ring
    private var solarEclipseInner: SKSpriteNode?          // inner pale ring
    private var solarEclipseMoon: SKSpriteNode?
    private var solarEclipseDiamond: SKSpriteNode?
    private var solarEclipseShown = BackgroundElement.solarEclipse.isShown

    // The moon (background element `.moon`). Sizes are fractions of the scene size (H = height, W = width).
    private let moonDiameter: CGFloat = 0.93         // of H
    private let moonCenterY: CGFloat = 0.278         // of H (the lower part is below the screen)
    private let moonStartX: CGFloat = 0.75           // of W
    private let moonSpeedFactor: CGFloat = 0.010     // fraction of the scroll speed
    private let moonVerticalFactor: CGFloat = 0.01
    private let moonZClassic: CGFloat = -0.85        // behind the drifting squares (-0.8), in front of the light beams (-0.9)
    private let moonZOther: CGFloat = -0.78          // in front of the stars of the night sky (-0.8)
    private let moonLightTilt: CGFloat = -20 * .pi / 180   // zRotation of the light part
    private let moonPhaseStartX: CGFloat = 0.80      // of W: the phase is 0 (dark) at this x ...
    private let moonPhaseLength: CGFloat = 0.60      // of W: ... and a full cycle later it is 0 again
    private let moonShadeMost: CGFloat = 0.22        // the most shade at a dark moon
    private let moonShadeMostNight: CGFloat = 0.12   // the same in the night sky (already dark)
    private let moonShadeFade: CGFloat = 0.20        // of W: the shade fades in/out this far from the screen edges
    private var moonNode: SKSpriteNode?
    private var moonLight: SKShapeNode?
    private var moonShown = BackgroundElement.moon.isShown

    // The star Antares (background element `.antares`). H = scene height, W = scene width, r = radius of the star.
    // It is NOT a drifter: its x comes from the distance, so it passes one time, at the place ANTARES.
    private let antaresDiameter: CGFloat = 1.25         // of H
    private let antaresCenterY: CGFloat = 0.52          // of H
    private let antaresVerticalFactor: CGFloat = 0.015  // how much it follows the ship's height
    private let antaresZ: CGFloat = -0.776
    private let antaresMiddleX: CGFloat = 0.45          // of W: where it is when the ship is at the place
    private let antaresPerMeter: CGFloat = 0.0022       // of W for each meter of distance to the place
    private let antaresGasPulse: CGFloat = 0.015        // the gas discs get this much larger and smaller ...
    private let antaresGasRate: CGFloat = 0.035         // ... with this rate (per meter of distance)
    // The nine shapes on the star: a small simulation, only for the look (units of r).
    private let antaresBlobSpeed = 0.018                // r per second
    private let antaresBlobEdge = 0.74                  // the circle the shapes stay inside
    private let antaresBlobGap = 0.008                  // the gap between two shapes
    private let antaresBlobPush = 0.5
    private struct AntaresBlob {
        let start: SIMD2<Double>      // the position at the start
        var c: SIMD2<Double>          // position (from the center of the innermost circle)
        var v: SIMD2<Double>
        var angle: Double
        let rx: Double, ry: Double, p: Double, heading: Double, spin: Double
        let radius: Double            // sqrt(rx * ry)
        let node: SKShapeNode
    }
    private var antaresNode: SKSpriteNode?
    private var antaresGas: [SKSpriteNode] = []
    private var antaresBlobs: [AntaresBlob] = []
    private var antaresShown = BackgroundElement.antares.isShown
    private var antaresWasHidden = true     // the shapes start again when the star is shown again
    private var antaresNear: CGFloat = 0    // 0...1: how red the world is (see updateColors)

    // The Ring Nebula (background element `.ringNebula`). W, H = scene width and height. Not a drifter: its position
    // comes from the distance of the run (D = points to the place), so it passes one time, at the place RING NEBULA.
    private let ringNebulaX: CGFloat = 0.62             // of W: x when D = 0 ...
    private let ringNebulaSpeed: CGFloat = 0.055        // ... and how much x follows D
    private let ringNebulaY: CGFloat = 0.53             // of H
    private let ringNebulaVerticalFactor: CGFloat = 0.015
    private let ringNebulaZ: CGFloat = -0.79
    private let ringNebulaTilt: CGFloat = 28 * .pi / 180  // zRotation of the disc ...
    private let ringNebulaSquash: CGFloat = 0.77          // ... and its yScale: the ring is an ellipse
    private var ringNode: SKNode?
    private var ringSprites: [SKSpriteNode] = []          // 4 thread bands, then the squares (they turn slowly)
    private var ringCenterStar: SKShapeNode?
    private var ringNebulaShown = BackgroundElement.ringNebula.isShown
    private var ringNebulaNear: CGFloat = 0               // 0...1: how much the sky has the color of the nebula
    private var ringNebulaPreviewD: CGFloat?              // the preview in the state .ready: D, counted down by the scroll
    private var ringNebulaCover: CGFloat = 0              // how much of the ship is in front of the ring

    // The mothership (background element `.mothership`): the run starts inside a huge old wreck and leaves it.
    // H = the scene height; a wall panel is `mothershipPanelWidth` H wide (W), the exit piece 0.86 H.
    private let mothershipSpeedFactor: CGFloat = 0.6      // fraction of the scroll speed
    private let mothershipVerticalFactor: CGFloat = 0.08  // how much it follows the ship's height
    private let mothershipExitTime: CGFloat = 4.5         // run time (s) at which the exit edge is at the ship ...
    private let mothershipPanelWidth: CGFloat = 1.4       // ... W = 1.4 H
    private let mothershipZ: CGFloat = -0.05              // in front of the ridges and far elements, behind the walls (1)
    private var mothershipShown = BackgroundElement.mothership.isShown
    private var mothershipPanels: [SKSpriteNode] = []     // one for each panel type (A, B, C)
    private var mothershipExit: SKSpriteNode?
    private var mothershipHullX: CGFloat = 0              // x of the left edge of the exit piece
    private var mothershipTypeOffset = 0                  // panel k has the type (k + offset) mod 3
    private var mothershipGone = false                    // the exit piece is off the screen: all hidden until resetGame()
    private var mothershipTextures: [SKTexture] = []      // drawn the first time it shows, and again when H changes
    private var mothershipTexturesHeight: CGFloat = 0
    private let scoreLabel = SKLabelNode(fontNamed: "Menlo-Bold")
    private let bestLabel = SKLabelNode(fontNamed: "Menlo")
    private let streakLabel = SKLabelNode(fontNamed: "Menlo-Bold")   // Sprint: near misses in a row
    private let streakBig = SKLabelNode(fontNamed: "Menlo-Bold")     // the same, large and dimmed in the middle
    private let placeLabel = SKLabelNode()                           // the name of a place on the journey (bottom right corner)
    private let placeMiddleLabel = SKLabelNode()                     // the same name in the middle; it only fades away
    private var currentPlaceName: String?                            // the name in the corner (nil: none there)
    private var nextPlaceIndex = 0                                   // the next place in `journeyPlaces`
    private let milestoneLabel = SKLabelNode()                       // the distance in the middle, every 520 LY
    private var lastMilestone = 0                                    // the last multiple of 520 LY that was passed
    private let milestoneLY: Double = 520

    // Medals (see Medals.swift). A seeded (Versus) run never gives or shows one.
    private let medalFadeIn: TimeInterval = 0.2
    private let medalHold: TimeInterval = 1.8
    private let medalFadeOut: TimeInterval = 0.5
    private let medalAlpha: CGFloat = 0.85
    private let medalPictureSize: CGFloat = 64
    private let medalPictureRise: CGFloat = 62          // the picture's center is this far above the middle
    private let medalResultSize: CGFloat = 40           // result screen
    private let medalResultGap: CGFloat = 8
    private let medalResultMax = 4
    private let medalMoment = SKNode()                  // the picture and the text in the middle of the screen
    private let medalMomentPicture = SKSpriteNode()
    private let medalMomentLabel = SKLabelNode()
    private let medalMomentName = SKLabelNode()      // a place medal: the name of the place under the picture
    private var medalTextures: [Medal: SKTexture] = [:] // loaded one time in setUp
    private var medalShowing: Medal?                    // on the screen now
    private var medalQueue: [Medal] = []                // waiting for the one on the screen
    private var newMedals: [Medal] = []                 // earned for the first time in this run, newest first
    private let goMedals = SKNode()                     // result screen: the new medals, top right
    // Counters of the run (set in startGame)
    private var rockHits = 0                            // calls of hitObstacle
    private var closeCalls = 0                          // rocks passed at a very short distance
    private var shieldWasEmpty = false                  // the shield went to 0 in this run
    // Easter eggs (see EasterEggs.swift)
    private let goldenRecord = SKSpriteNode()           // the golden record, drawn one time in setUp
    private var recordLaunchTime: CGFloat?              // run time at which it comes in; nil = no record this run
    private var recordIsOut = false
    private var isAnswerRun = false                     // this crash shows THE ANSWER on the result screen
    private var missilesEvaded = 0                      // EVASION: missiles that left the screen without a hit
    private var emptyShieldLightYears = 0.0             // LAST LIGHT: LY flown with shieldPoints at 0
    private var medalLightYears = 0.0                   // LY at the last frame, for the difference
    private let colorChangeLY: Double = 1040                         // the colors change every 1040 LY
    private var shownHue: CGFloat?                                   // the hue on screen; nil = take the target at once
    /// One hue for each 1040 LY, in turn: purple, brown, olive, rust, slate, plum.
    private let journeyHues: [CGFloat] = [0.74, 0.07, 0.20, 0.99, 0.52, 0.85]
    private let flash = SKSpriteNode(color: .white, size: .zero)
    private lazy var glowTexture: SKTexture = GameScene.makeGlowTexture()
    private lazy var squareTexture: SKTexture = GameScene.makeSquareTexture()

    // Settings screen (drawn on the camera, above everything else)
    private let settingsPanel = SKNode()
    private let settingsBackground = SKSpriteNode(color: .black, size: .zero)
    private let settingsTitle = SKLabelNode()
    private let closeBox = SKShapeNode()
    private let shipsIcon = SKShapeNode()
    private let shipsIconShip = SKShapeNode()
    /// Set by the landing screen so it can come back when settings closes.
    var onSettingsClosed: (() -> Void)?
    private var toggleCells: [(setting: Setting, node: SKNode, fill: SKShapeNode)] = []
    private var isSettingsOpen = false

    // About screen (opened from the "i" button on the landing screen)
    /// The text on the about screen. Fill it in here.
    private let aboutText = """
        THE TUNNEL FOLDS SPACE.
        THE FARTHER YOU GO, THE MORE IT FOLDS.
        THERE IS NO WAY TO TURN AROUND.
        """
    /// Set by the landing screen so it can come back when the about screen closes.
    var onAboutClosed: (() -> Void)?
    private let aboutPanel = SKNode()
    private let aboutBackground = SKSpriteNode(color: .black, size: .zero)
    private let aboutTitle = SKLabelNode()
    private let aboutBody = SKLabelNode()
    private let aboutTribute = SKLabelNode()
    private let aboutCloseBox = SKShapeNode()
    private var isAboutOpen = false

    // High scores screen (opened from the landing screen)
    /// Set by the landing screen so it can come back when the high scores screen closes.
    var onScoresClosed: (() -> Void)?
    private let scoresPanel = SKNode()
    private let scoresBackground = SKSpriteNode(color: .black, size: .zero)
    private let scoresTitle = SKLabelNode()
    private let scoresCloseBox = SKShapeNode()
    /// The rows; rebuilt every time the screen opens, so they always show the latest numbers.
    private let scoresContent = SKNode()
    private var isScoresOpen = false
    /// One page per level and special mode (`GameMode.allCases`, in the order of the headers).
    private var scoresPage = GameMode.adrift
    /// Where the current touch on the high scores screen began (to tell a swipe from a tap).
    private var scoresTouchStart: CGPoint?
    /// Tap areas (in the panel's coordinates) that open a page: the dimmed names and the arrows.
    private var scoresHeaders: [(page: GameMode, rect: CGRect, shift: Int)] = []
    /// Sprint: the best time (hundredths of a second) for each split, 0 = none yet.
    private var sprintBestSplits: [Int] = [] {
        didSet { if sprintBestSplits != oldValue { UserDefaults.standard.set(sprintBestSplits, forKey: "sprintBestSplits") } }
    }

    // Ship selection screen
    private let shipSprite = SKSpriteNode()
    private let shipsPanel = SKNode()
    private let shipsBackground = SKSpriteNode(color: .black, size: .zero)
    private let shipsTitle = SKLabelNode()
    private let shipsCloseBox = SKShapeNode()
    private var shipCells: [(ship: Ship, node: SKNode, frame: SKShapeNode)] = []
    private var isShipsOpen = false

    // MARK: - Life cycle

    override func didMove(to view: SKView) {
        if !isSetUp {
            setUp()
            isSetUp = true
        }
        layout()
        resetGame()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        guard isSetUp, size.width > 1 else { return }
        layout()
        resetGame()
    }

    private func setUp() {
        anchorPoint = .zero
        view?.isMultipleTouchEnabled = false
        for mode in GameMode.allCases {
            if let key = mode.bestKey { bests[mode] = UserDefaults.standard.integer(forKey: key) }
            if let key = mode.lastCrashKey { lastCrashes[mode] = UserDefaults.standard.integer(forKey: key) }
        }
        sprintBestTime = UserDefaults.standard.integer(forKey: "sprintBestTime")
        sprintBestSplits = UserDefaults.standard.array(forKey: "sprintBestSplits") as? [Int] ?? []
        // The ghost is read from disk one time, here. No usable file means no ghost.
        ghost = GhostStore.load()
        UserDefaults.standard.set(ghost?.distance ?? 0, forKey: "ghostDistance")
        #if DEBUG
        // Debug menu: reset the best score, the last crash marker and the ghost.
        resetScoreObserver = NotificationCenter.default.addObserver(
            forName: .debugResetScore, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.clearGhost()
                for mode in GameMode.allCases {
                    self?.setBest(0, for: mode)
                    self?.setLastCrash(0, for: mode)
                }
                self?.sprintBestTime = 0
                self?.sprintBestSplits = []
                self?.applyShip()   // the medals are gone: a locked ship becomes MANTA at once
                self?.updateHUD()
            }
        }
        #endif

        addChild(cam)
        camera = cam

        // Ground and ceiling: a dark filled shape with a thick edge line.
        for wall in [topWall, bottomWall] {
            wall.lineWidth = 7
            wall.lineJoin = .miter
            wall.miterLimit = 10
            wall.zPosition = 1
            addChild(wall)
        }

        // Ship: a flat white triangle.
        shipBody.path = GameScene.dartPath(scale: 1)
        shipBody.fillColor = .white
        shipBody.strokeColor = .clear

        // Trail particles stay in the scene, so vertical moves leave a curve.
        trail.particleTexture = glowTexture
        trail.particleBirthRate = 240
        trail.particleLifetime = 0.45
        trail.particleLifetimeRange = 0.15
        trail.emissionAngle = .pi
        trail.particlePositionRange = CGVector(dx: 0, dy: 3)
        trail.particleAlpha = 0.8
        trail.particleAlphaSpeed = -1.8
        trail.particleScale = 0.32
        trail.particleScaleSpeed = -0.6
        trail.particleColorBlendFactor = 1
        trail.particleBlendMode = .add
        trail.position = CGPoint(x: -8, y: 0)
        trail.targetNode = self

        // Flat flame: yellow wedge with an orange core, pointing backward from the ship.
        let wedge = CGMutablePath()
        wedge.move(to: CGPoint(x: 0, y: 0.5))
        wedge.addLine(to: CGPoint(x: 0, y: -0.5))
        wedge.addLine(to: CGPoint(x: -1, y: 0))
        wedge.closeSubpath()
        for (node, color) in [(flameOuter, UIColor(red: 1, green: 0.82, blue: 0.12, alpha: 1)),
                              (flameCore, UIColor(red: 1, green: 0.5, blue: 0.1, alpha: 1))] {
            node.path = wedge
            node.fillColor = color
            node.strokeColor = .clear
            node.lineWidth = 0
        }
        flameCore.zPosition = 1
        flame.addChild(flameOuter)
        flame.addChild(flameCore)
        flame.zPosition = -1

        // Sparks shed from the tip of the flame: small flat squares that shrink away.
        debris.particleTexture = squareTexture
        debris.particleBirthRate = 28
        debris.particleLifetime = 0.45
        debris.particleLifetimeRange = 0.15
        debris.emissionAngle = .pi
        debris.emissionAngleRange = 0.6
        debris.particlePositionRange = CGVector(dx: 0, dy: 4)
        debris.particleAlpha = 0.7             // white, each piece with its own transparency (0.3 ... 1)
        debris.particleAlphaRange = 0.7
        debris.particleAlphaSpeed = -1.2
        debris.particleScale = 0.55            // and its own size (about 0.15 ... 0.95)
        debris.particleScaleRange = 0.8
        debris.particleScaleSpeed = -0.8
        debris.particleRotationRange = .pi
        debris.particleRotationSpeed = 4
        debris.particleColor = .white
        debris.particleColorBlendFactor = 1
        debris.particleBlendMode = .alpha
        debris.targetNode = self
        debris.zPosition = -1

        mixedLayer.zPosition = 4   // just behind the ship
        addChild(mixedLayer)

        // Smoke: the ship releases it while it is damaged (see updateShieldDisplay). The particles stay in the scene.
        let smokeShades: [UIColor] = [UIColor(white: 0.03, alpha: 1), UIColor(white: 0.5, alpha: 1), UIColor(white: 0.22, alpha: 1)]
        for (emitter, shade) in zip(smokeEmitters, smokeShades) {
            emitter.particleTexture = squareTexture
            emitter.particleBirthRate = 0
            emitter.particleLifetime = 1.1
            emitter.particleLifetimeRange = 0.4
            emitter.emissionAngle = .pi
            emitter.emissionAngleRange = 0.7
            emitter.particleSpeed = 60
            emitter.particleSpeedRange = 30
            emitter.particlePositionRange = CGVector(dx: 6, dy: 6)
            emitter.particleColor = shade
            emitter.particleColorBlendFactor = 1
            emitter.particleAlpha = 0.9
            emitter.particleAlphaSpeed = -0.8
            emitter.particleScale = 0.7
            emitter.particleScaleRange = 0.4
            emitter.particleScaleSpeed = 0.25   // the smoke grows a little as it drifts away
            emitter.particleRotationRange = .pi
            emitter.particleRotationSpeed = 2
            emitter.particleBlendMode = .alpha
            emitter.zPosition = -0.5
            emitter.targetNode = self
            ship.addChild(emitter)
        }
        ship.addChild(trail)
        ship.addChild(mixedTrail)
        ship.addChild(flame)
        ship.addChild(debris)
        ship.addChild(shipBody)
        ship.addChild(shipSprite)
        hullSplit.zPosition = 0.5
        ship.addChild(hullSplit)
        buildWindow()
        buildCracks()
        buildLiquid()

        // Shield: a soft, pale hexagon with a faint fill, on top of the ship.
        shield.strokeColor = UIColor(white: 1, alpha: 0.55)
        shield.fillColor = .clear   // the inside is the liquid (see buildLiquid)
        shield.lineWidth = 2
        shield.lineJoin = .round
        shield.zPosition = 1
        ship.addChild(shield)
        ship.zPosition = 5
        addChild(ship)

        // Ghost ship: see-through outline, just behind the player's ship. No glow, exhaust or collision.
        ghostShip.strokeColor = UIColor(white: 1, alpha: 0.6)
        ghostShip.fillColor = UIColor(white: 1, alpha: 0.15)
        ghostShip.lineWidth = 1.5
        ghostShip.glowWidth = 0
        ghostShip.zPosition = 4.5
        ghostShip.isHidden = true
        addChild(ghostShip)

        // Speed lines behind the walls, so you only see them in the tunnel.
        for _ in 0..<16 {
            let line = SKSpriteNode(color: .white, size: CGSize(width: 50, height: 1.5))
            line.zPosition = -1
            line.blendMode = .add
            line.userData = ["factor": CGFloat.random(in: 1.2...2.2)]
            addChild(line)
            speedLines.append(line)
        }

        // HUD on the camera, so it does not move with the shake.
        scoreLabel.fontSize = 22
        scoreLabel.horizontalAlignmentMode = .right
        bestLabel.fontSize = 14
        bestLabel.horizontalAlignmentMode = .right
        bestLabel.alpha = 0.7
        streakLabel.fontSize = 14
        streakLabel.horizontalAlignmentMode = .right
        for label in [scoreLabel, bestLabel, streakLabel] {
            label.fontColor = .white
            label.zPosition = 100
            cam.addChild(label)
            label.isHidden = true   // hidden on the landing screen until the player taps Play
        }

        // Big dimmed "1x" / "2x" / "3x" where the eye is, behind the rocks (3) and the ship (5).
        streakBig.horizontalAlignmentMode = .center
        streakBig.verticalAlignmentMode = .center
        streakBig.alpha = 0.25
        streakBig.zPosition = 2.5
        streakBig.isHidden = true
        cam.addChild(streakBig)

        // The name of a place: one line near the bottom edge, behind the rocks (3) and the ship (5).
        placeLabel.horizontalAlignmentMode = .right
        placeLabel.verticalAlignmentMode = .center
        placeLabel.zPosition = 2.5
        placeLabel.alpha = 0
        placeLabel.isHidden = true
        cam.addChild(placeLabel)
        placeMiddleLabel.horizontalAlignmentMode = .right
        placeMiddleLabel.verticalAlignmentMode = .center
        placeMiddleLabel.zPosition = 2.5
        placeMiddleLabel.alpha = 0
        placeMiddleLabel.isHidden = true
        cam.addChild(placeMiddleLabel)

        // The distance, every 520 LY: in the middle, behind the rocks (3) and the ship (5).
        milestoneLabel.horizontalAlignmentMode = .center
        milestoneLabel.verticalAlignmentMode = .center
        milestoneLabel.position = CGPoint(x: 0, y: 0)
        milestoneLabel.zPosition = 2.5
        milestoneLabel.alpha = 0
        milestoneLabel.isHidden = true
        cam.addChild(milestoneLabel)

        // A medal in the run: the picture above the middle, the distance or the title at the height of the
        // milestone. Same z as the milestone (rocks and ship in front). The pictures are loaded here, one time.
        for (medal, image) in MedalArt.images { medalTextures[medal] = SKTexture(image: image) }
        medalMomentPicture.size = CGSize(width: medalPictureSize, height: medalPictureSize)
        medalMomentPicture.position = CGPoint(x: 0, y: medalPictureRise)
        medalMomentLabel.horizontalAlignmentMode = .center
        medalMomentLabel.verticalAlignmentMode = .center
        medalMomentLabel.position = milestoneLabel.position
        medalMomentName.horizontalAlignmentMode = .center
        medalMomentName.verticalAlignmentMode = .center
        medalMoment.addChild(medalMomentPicture)
        medalMoment.addChild(medalMomentName)
        medalMoment.addChild(medalMomentLabel)
        medalMoment.zPosition = 2.5
        medalMoment.alpha = 0
        medalMoment.isHidden = true
        cam.addChild(medalMoment)

        buildGoldenRecord()
        buildNetworkRaceUI()

        #if DEBUG
        versusInfoLabel.fontSize = 10
        versusInfoLabel.fontColor = UIColor(white: 1, alpha: 0.6)
        versusInfoLabel.horizontalAlignmentMode = .left
        versusInfoLabel.verticalAlignmentMode = .bottom
        versusInfoLabel.zPosition = 100
        versusInfoLabel.isHidden = true
        cam.addChild(versusInfoLabel)
        #endif

        flash.alpha = 0
        flash.zPosition = 90
        flash.blendMode = .add
        cam.addChild(flash)

        // Blackout: a black layer over the tunnel (z 3.5), under the ship (5), the exhaust (4),
        // the distance indicators (4), explosions (6) and the HUD.
        darkness.zPosition = 3.5
        darkness.isHidden = true
        cam.addChild(darkness)

        // Moon: a black layer that gets a little darker when the moon is dark. Above the background, walls, rocks
        // and middle texts (so they all get darker together), below the missiles (3.55), ship (5) and HUD (100).
        moonShade.zPosition = 3.4
        moonShade.alpha = 0
        moonShade.isHidden = true
        cam.addChild(moonShade)

        // Eclipse: constant dark layer behind the walls (1) and rocks (3), in front of the background.
        eclipseDark.zPosition = 0
        eclipseDark.isHidden = true
        cam.addChild(eclipseDark)
        // The beam is in the scene (not on the ship, which has z 5): behind the walls, so they block the light.
        for beam in eclipseBeams {
            beam.fillColor = UIColor(white: 1, alpha: eclipseBeamAlpha)
            beam.strokeColor = .clear
            beam.lineWidth = 0
            beam.blendMode = .alpha
            beam.zPosition = 0.1
            beam.isHidden = true
            addChild(beam)
        }
        eclipseGlow.texture = glowTexture
        eclipseGlow.size = CGSize(width: eclipseGlowSize, height: eclipseGlowSize)
        eclipseGlow.color = .white
        eclipseGlow.colorBlendFactor = 1
        eclipseGlow.alpha = eclipseGlowAlpha
        eclipseGlow.zPosition = 4.4
        eclipseGlow.isHidden = true
        addChild(eclipseGlow)

        buildShieldHUD()
        buildPauseUI()
        buildSettingsPanel()
        buildShipsPanel()
        buildScoresPanel()
        buildAboutPanel()
        buildGameOverPanel()
        applyShip()

        let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let red = UIColor(red: 1, green: 0.35, blue: 0.35, alpha: 1)
        buildMarker(recordMarker, line: recordLine, color: gold, glyph: GameScene.trophyPath())
        buildMarker(crashMarker, line: crashLine, color: red, glyph: GameScene.crossPath())
        buildPlaceMarkers()
        buildIndicator(recordIndicator, label: recordIndicatorLabel, color: gold, glyph: GameScene.trophyPath())
        buildIndicator(crashIndicator, label: crashIndicatorLabel, color: red, glyph: GameScene.crossPath())
        buildMarker(finishMarker, line: finishLine, color: .white, glyph: GameScene.flagPath())
        buildIndicator(finishIndicator, label: finishIndicatorLabel, color: .white, glyph: GameScene.flagPath())
    }

    // MARK: - Shield HUD

    /// Top-left indicator: a frame with two blocks. Both filled = full shield, one = half,
    /// none = empty frame, and a cross when the ship is destroyed.
    private func buildShieldHUD() {
        shieldHUD.zPosition = 100
        shieldHUD.isHidden = true
        cam.addChild(shieldHUD)

        let tint = UIColor(white: 1, alpha: 0.65)
        shieldHUDFrame.path = CGPath(rect: CGRect(x: -34, y: -14, width: 68, height: 28), transform: nil)
        shieldHUDFrame.strokeColor = tint
        shieldHUDFrame.fillColor = .clear
        shieldHUDFrame.lineWidth = 2
        shieldHUD.addChild(shieldHUDFrame)

        for i in 0..<maxShield {
            let block = SKShapeNode(rect: CGRect(x: -29 + CGFloat(i) * 30, y: -9, width: 28, height: 18))
            block.fillColor = tint
            block.strokeColor = .clear
            shieldHUD.addChild(block)
            shieldHUDBlocks.append(block)
        }

        let cross = CGMutablePath()
        cross.move(to: CGPoint(x: -9, y: -9)); cross.addLine(to: CGPoint(x: 9, y: 9))
        cross.move(to: CGPoint(x: -9, y: 9)); cross.addLine(to: CGPoint(x: 9, y: -9))
        shieldHUDDead.path = cross
        shieldHUDDead.strokeColor = UIColor(red: 1, green: 0.35, blue: 0.35, alpha: 1)
        shieldHUDDead.lineWidth = 3
        shieldHUDDead.lineCap = .round
        shieldHUDDead.isHidden = true
        shieldHUD.addChild(shieldHUDDead)
    }

    /// Shows the current shield on the HUD and on the ship itself.
    private func updateShieldDisplay(dead: Bool = false) {
        for (i, block) in shieldHUDBlocks.enumerated() { block.isHidden = dead || i >= shieldPoints }
        shieldHUDFrame.isHidden = dead
        shieldHUDDead.isHidden = !dead
        // The bubble around the ship fades as the shield gets weaker.
        // With no points left (but not in One life) only a thin, faint membrane is left: it holds the
        // liquid while it fills up again.
        let membrane = shieldPoints == 0 && mode != .oneLife
        shield.isHidden = shieldPoints == 0 && !membrane
        shield.lineWidth = membrane ? 1 : 2
        shield.alpha = membrane ? 0.4 : (shieldPoints >= maxShield ? 1 : 0.55)
        liquidCrop.isHidden = mode == .oneLife
        liquidCrop.alpha = membrane ? 1 : shield.alpha

        // Cracks in the hull: some after one lost point, more after two (never in One life).
        let damage = mode == .oneLife ? 0 : min(2, maxShield - shieldPoints)
        crackMinor.isHidden = damage < 1
        crackMore.isHidden = damage < 2

        // Smoke while the ship is damaged; with full health it stops and the ship is normal again.
        let smokeRate: CGFloat = Setting.particles.isOn && !dead ? (damage >= 2 ? 16 : 9) : 0
        for emitter in smokeEmitters { emitter.particleBirthRate = damage >= 1 ? smokeRate : 0 }

        // At one point left, the bubble and the remaining HUD block blink as a warning.
        shield.removeAction(forKey: "blink")
        liquidCrop.removeAction(forKey: "blink")
        shieldHUD.removeAction(forKey: "blink")
        shieldHUD.alpha = 1
        if shieldPoints == 1 && !dead {
            let blink = SKAction.repeatForever(SKAction.sequence([
                SKAction.fadeAlpha(to: 0.15, duration: 0.25),
                SKAction.fadeAlpha(to: 1, duration: 0.25)
            ]))
            shield.run(blink, withKey: "blink")
            liquidCrop.run(blink, withKey: "blink")
            shieldHUD.run(blink, withKey: "blink")
        }

        // With no shield left (not in One life, which never has one): the ship, the HUD frame blink
        // and the phone keeps pulsing until the shield is back or the run ends.
        removeAction(forKey: "noShieldHaptic")
        ship.removeAction(forKey: "noShieldBlink")
        ship.alpha = 1
        if shieldPoints == 0 && !dead && mode != .oneLife {
            ship.run(.repeatForever(.sequence([
                .fadeAlpha(to: 0.3, duration: 0.2),
                .fadeAlpha(to: 1, duration: 0.2)
            ])), withKey: "noShieldBlink")
            let blink = SKAction.repeatForever(SKAction.sequence([
                SKAction.fadeAlpha(to: 0.15, duration: 0.2),
                SKAction.fadeAlpha(to: 1, duration: 0.2)
            ]))
            shieldHUD.run(blink, withKey: "blink")
            let generator = UIImpactFeedbackGenerator(style: .rigid)
            let pulse = SKAction.repeatForever(SKAction.sequence([
                SKAction.run { generator.impactOccurred() },
                SKAction.wait(forDuration: 0.4)
            ]))
            run(pulse, withKey: "noShieldHaptic")
        }
    }

    private func resetShield() {
        shieldPoints = mode == .oneLife ? 0 : maxShield   // One life: no shield at all
        shieldRegenTimer = 0
        shieldLevel = shieldTargetLevel()   // the liquid starts full at once
        updateShieldDisplay()
        drawLiquid()
        smokeEmitters.forEach { $0.resetSimulation() }   // no smoke left from the last run
    }

    /// Called when the ship hits a rock: the rock breaks and the shield takes the damage.
    private func hitObstacle(at index: Int) {
        let obstacle = obstacles.remove(at: index)
        rockHits += 1   // UNTOUCHED needs none of these
        versusHits += 1
        recording?.hits.append(GhostRun.Hit(meter: distance, isLarge: obstacle.radius > largeObstacleRadius))
        let damage = obstacle.radius > largeObstacleRadius ? 2 : 1
        let position = obstacle.node.position
        obstacle.node.removeFromParent()
        // A harvest from this same rock ends here, without a reward.
        if let index = harvests.firstIndex(where: { $0.rock === obstacle.node }) {
            harvests[index].squares.forEach { $0.node.removeFromParent() }
            harvests.remove(at: index)
        }

        guard shieldPoints > 0 else { crash(); return }
        streak = 0   // a hit ends the streak
        streakMisses = 0
        // Sprint: a small rock gives a weaker boost than skimming. Large rocks give none.
        if mode == .sprint && damage == 1 {
            rockBoost = sprintRockBoost
            boost = max(boost, rockBoost)
        }
        shieldPoints = max(0, shieldPoints - damage)
        if shieldPoints == 0 { shieldWasEmpty = true }   // SECOND WIND: the full shield is gone
        shieldRegenTimer = 0
        updateShieldDisplay()

        shake = max(shake, CGFloat(6 * damage))
        if Setting.flashes.isOn && !isBlackout && !isEclipse {   // no full-screen flash in Blackout or Eclipse
            flash.removeAllActions()
            flash.alpha = 0.35
            flash.run(SKAction.fadeAlpha(to: 0, duration: 0.25))
        }
        if Setting.particles.isOn { spawnExplosion(at: position) }
        UIImpactFeedbackGenerator(style: damage > 1 ? .heavy : .medium).impactOccurred()
    }

    /// Called when a missile hits the ship: it takes 2 shield points (a large rock's damage) instead of killing.
    /// With no shield left (and always in One life) the hit still destroys the ship.
    private func hitByMissile() {
        versusHits += 1
        guard shieldPoints > 0 else { crash(); return }
        streak = 0
        streakMisses = 0
        shieldPoints = max(0, shieldPoints - 2)
        if shieldPoints == 0 { shieldWasEmpty = true }   // SECOND WIND: the full shield is gone
        shieldRegenTimer = 0
        updateShieldDisplay()
        shake = max(shake, 12)
        if Setting.flashes.isOn && !isBlackout && !isEclipse {
            flash.removeAllActions()
            flash.alpha = 0.35
            flash.run(SKAction.fadeAlpha(to: 0, duration: 0.25))
        }
        if Setting.particles.isOn { spawnExplosion(at: ship.position) }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
    }

    // MARK: - Record and crash markers

    private static func trophyPath() -> CGPath {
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

    private static func crossPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -6, y: -6)); p.addLine(to: CGPoint(x: 6, y: 6))
        p.move(to: CGPoint(x: -6, y: 6)); p.addLine(to: CGPoint(x: 6, y: -6))
        return p
    }

    /// A small flag on a pole (the finish line of Sprint).
    private static func flagPath() -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -4, y: -7)); p.addLine(to: CGPoint(x: -4, y: 7))
        p.move(to: CGPoint(x: -4, y: 7)); p.addLine(to: CGPoint(x: 7, y: 3)); p.addLine(to: CGPoint(x: -4, y: -1))
        return p
    }

    /// A dotted vertical line with a ringed icon in the middle.
    private func buildMarker(_ marker: SKNode, line: SKShapeNode, color: UIColor, glyph: CGPath) {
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
    private func buildIndicator(_ indicator: SKNode, label: SKLabelNode, color: UIColor, glyph: CGPath) {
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

    private func layoutMarkerLines() {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -size.height / 2 - 60))
        path.addLine(to: CGPoint(x: 0, y: size.height / 2 + 60))
        let dashed = path.copy(dashingWithPhase: 0, lengths: [3, 12])
        recordLine.path = dashed
        crashLine.path = dashed
        finishLine.path = dashed
        for marker in placeMarkers { marker.line.path = dashed }
    }

    private func buildPlaceMarkers() {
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

    private func updateMarkers() {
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
    }

    // MARK: - Ship selection

    private static func dartPath(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 13 * scale, y: 0))
        path.addLine(to: CGPoint(x: -9 * scale, y: 7.5 * scale))
        path.addLine(to: CGPoint(x: -5 * scale, y: 0))
        path.addLine(to: CGPoint(x: -9 * scale, y: -7.5 * scale))
        path.closeSubpath()
        return path
    }

    /// Shows the selected ship (image or vector) and moves the engine trail to its tail.
    /// Also called from the landing screen after the player picks a ship.
    func applyShip() {
        let selected = Ship.selected
        if let name = selected.textureName {
            let texture = SKTexture(imageNamed: name)
            let aspect = texture.size().height / max(texture.size().width, 1)
            shipSprite.texture = texture
            shipSprite.size = CGSize(width: selected.spriteWidth, height: selected.spriteWidth * aspect)
            shipSprite.isHidden = false
            shipBody.isHidden = true
        } else {
            shipSprite.isHidden = true
            shipBody.path = selected.path(scale: 1)
            shipBody.isHidden = false
        }

        // The ships button in settings shows the selected ship, scaled to fit and centered.
        let outline = selected.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let fit = 28 / max(bounds.width, bounds.height, 1)
        var transform = CGAffineTransform(scaleX: fit, y: fit)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        shipsIconShip.path = outline.copy(using: &transform)

        // The shield follows the shape of the selected ship.
        let shieldMargin: CGFloat = 4
        let shieldPath = selected.shieldPath(margin: shieldMargin)
        shield.path = shieldPath
        shipCover = -1   // the edge colors are set again in the next updateSun()
        // The liquid fills the shape of the shield.
        shieldBounds = shieldPath.boundingBoxOfPath
        let liquidMask = SKShapeNode(path: shieldPath)
        liquidMask.fillColor = .white
        liquidMask.strokeColor = .clear
        liquidCrop.maskNode = liquidMask
        updateCracks(for: selected)
        drawLiquid()

        // The trail starts a little behind the back of the shield, leaving a gap.
        let trailGap: CGFloat = 8
        updateHullSplit(for: selected)
        updateWindowHull(for: selected)
        trail.position = CGPoint(x: shieldPath.boundingBoxOfPath.minX - trailGap, y: 0)
        flame.position = trail.position
        mixedTrail.position = trail.position
        applyTrailStyle()
    }

    // MARK: - Hull cracks

    /// Cracks on the hull show how much shield is gone: a few after one lost point, more after two.
    /// Clipped to the hull outline, so they never stick out past the edge.
    private let crackCrop = SKCropNode()
    private let crackMinor = SKShapeNode()
    private let crackMore = SKShapeNode()

    private func buildCracks() {
        crackCrop.zPosition = 0.8
        ship.addChild(crackCrop)
        for crack in [crackMinor, crackMore] {
            crack.strokeColor = UIColor(white: 0.05, alpha: 0.9)
            crack.lineWidth = 0.9
            crack.lineCap = .round
            crack.lineJoin = .round
            crack.isHidden = true
            crackCrop.addChild(crack)
        }
    }

    /// Draws the cracks for the selected ship (the points are parts of the hull's width and height).
    private func updateCracks(for selected: Ship) {
        let outline = selected.path(scale: 1)
        let b = outline.boundingBoxOfPath
        func point(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
            CGPoint(x: b.minX + fx * b.width, y: b.minY + fy * b.height)
        }
        let mask = SKShapeNode(path: outline)
        mask.fillColor = .white
        mask.strokeColor = .clear
        crackCrop.maskNode = mask

        let minor = CGMutablePath()
        minor.move(to: point(0.34, 1.05))
        minor.addLine(to: point(0.40, 0.74))
        minor.addLine(to: point(0.35, 0.56))
        minor.addLine(to: point(0.46, 0.40))
        crackMinor.path = minor

        let more = CGMutablePath()
        more.move(to: point(0.62, -0.05))
        more.addLine(to: point(0.56, 0.24))
        more.addLine(to: point(0.67, 0.42))
        more.addLine(to: point(0.60, 0.58))
        more.move(to: point(0.46, 0.40))
        more.addLine(to: point(0.30, 0.30))
        more.move(to: point(0.40, 0.74))
        more.addLine(to: point(0.58, 0.84))
        more.move(to: point(0.67, 0.42))
        more.addLine(to: point(0.82, 0.36))
        crackMore.path = more
    }

    // MARK: - Shield liquid

    /// The inside of the shield is a liquid that fills up as the shield comes back: its level follows the
    /// shield points plus the progress towards the next one, so it is full exactly when the point is back.
    private let liquidCrop = SKCropNode()
    private let liquid = SKShapeNode()
    private var shieldBounds = CGRect(x: -12, y: -10, width: 24, height: 20)
    private var shieldLevel: CGFloat = 1        // 0...1: how full the shield is (shown)
    private var liquidWave: CGFloat = 0
    private var liquidDrawnFull = false

    private func buildLiquid() {
        liquidCrop.zPosition = 0.9
        liquid.fillColor = UIColor(white: 0.25, alpha: 0.4)   // dark grey, 60% transparent
        liquid.strokeColor = UIColor(white: 0.9, alpha: 0.45)
        liquid.lineWidth = 1
        liquidCrop.addChild(liquid)
        ship.addChild(liquidCrop)
    }

    /// How full the shield should be: the points plus the way to the next one.
    /// Even with no points left a thin membrane holds the shield's shape, so the liquid starts filling at once.
    private func shieldTargetLevel() -> CGFloat {
        guard mode != .oneLife else { return 0 }
        var points = CGFloat(shieldPoints)
        if shieldPoints < maxShield, let interval = tuning.shieldRegen, interval > 0 {
            points += min(1, shieldRegenTimer / interval)
        }
        return min(1, points / CGFloat(maxShield))
    }

    /// Moves the shown level to the real one (a hit drops it quickly, the refill follows the timer exactly).
    private func updateShieldLiquid(dt: CGFloat) {
        let target = shieldTargetLevel()
        if target < shieldLevel {
            shieldLevel += (target - shieldLevel) * min(1, dt * 10)
            if shieldLevel - target < 0.002 { shieldLevel = target }
        } else {
            // A new shield point makes the level jump up: the liquid rises to it (quickly) instead of snapping.
            shieldLevel = min(target, shieldLevel + dt * 1.5)
        }
        if shieldLevel >= 0.999 {
            if !liquidDrawnFull { drawLiquid() }   // full: a still, flat fill
            return
        }
        liquidWave += dt * 6
        drawLiquid()
    }

    /// Draws the liquid up to the current level, with a gently moving surface.
    private func drawLiquid() {
        let b = shieldBounds
        liquidDrawnFull = shieldLevel >= 0.999
        liquid.isHidden = shieldLevel <= 0.001
        guard !liquid.isHidden else { return }
        let left = b.minX - 6, right = b.maxX + 6, bottom = b.minY - 6
        let path = CGMutablePath()
        if liquidDrawnFull {
            path.addRect(CGRect(x: left, y: bottom, width: right - left, height: b.maxY + 6 - bottom))
        } else {
            let surface = b.minY + shieldLevel * b.height
            let steps = 16
            path.move(to: CGPoint(x: left, y: bottom))
            for i in 0...steps {
                let x = left + (right - left) * CGFloat(i) / CGFloat(steps)
                let y = surface + 1.1 * sin(x * 0.55 + liquidWave)
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: right, y: bottom))
            path.closeSubpath()
        }
        liquid.path = path
        // The stroke would also run along the sides and the bottom, which are outside the shield shape.
    }

    // MARK: - Hull split

    /// Clipped to the hull outline: a grey back section plus a thin dark line where it meets the front.
    private let hullSplit = SKCropNode()
    /// The rolling band of CHEVRON (nil for the other ships).
    private var shipBand: ShipBand?
    private var shipPaint: ShipPaintNode?

    private func updateHullSplit(for selected: Ship) {
        let outline = selected.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let splitX = bounds.minX + bounds.width * selected.splitShare

        let mask = SKShapeNode(path: outline)
        mask.fillColor = .white
        mask.strokeColor = .clear
        hullSplit.maskNode = mask
        hullSplit.removeAllChildren()
        shipBand = nil
        shipPaint = nil

        if selected.hasBand {
            // A ship with a band has no grey section and no dark line.
            let band = ShipBand(scale: 1)
            band.update(phase: bandRolls ? windowPhase : 0)
            shipBand = band
            hullSplit.addChild(band)
            return
        }
        if let paint = selected.paint {
            // A painted ship has no grey section and no dark line. The mask of hullSplit keeps the paint in the hull.
            let node = ShipPaintNode(paint: paint, scale: 1)
            node.update(phase: bandRolls ? windowPhase : 0)
            shipPaint = node
            hullSplit.addChild(node)
            return
        }

        let back = SKSpriteNode(color: UIColor(white: 0.62, alpha: 1),
                                size: CGSize(width: splitX - bounds.minX + 2, height: bounds.height + 4))
        back.anchorPoint = CGPoint(x: 1, y: 0.5)
        back.position = CGPoint(x: splitX, y: 0)
        hullSplit.addChild(back)

        let line = SKSpriteNode(color: UIColor(white: 0.3, alpha: 1),
                                size: CGSize(width: 1.6, height: bounds.height + 4))
        line.position = CGPoint(x: splitX, y: 0)
        line.zPosition = 1
        hullSplit.addChild(line)
    }

    // MARK: - Cockpit window

    private let windowRadius: CGFloat = 2.6
    private var windowX: CGFloat = 2.5
    private let windowSpinRate: CGFloat = 0.025   // radians per point of vertical travel
    private let bandRolls = true                  // false: the red parts of the ships do not move
    /// Clipped to the hull outline, so the window never sticks out past the edge.
    private let windowCrop = SKCropNode()
    private let windowNode = SKNode()
    private var windowPhase: CGFloat = 0
    private var windowTravel: CGFloat = 3         // how far the window moves up/down the hull

    /// A round window painted on the hull. The ship rolls around its length, so the window
    /// travels up and down the body, gets squashed as it nears the edge, and disappears
    /// round the back before coming around again.
    private func buildWindow() {
        let r = windowRadius
        let glass = SKShapeNode(circleOfRadius: r)
        glass.fillColor = UIColor(red: 0.08, green: 0.1, blue: 0.14, alpha: 1)
        glass.strokeColor = UIColor(red: 0.55, green: 0.85, blue: 1, alpha: 1)
        glass.lineWidth = 0.7
        windowNode.addChild(glass)

        windowCrop.addChild(windowNode)
        windowCrop.zPosition = 1
        ship.addChild(windowCrop)
        updateWindow()
    }

    /// Re-clips the window to the current ship and works out how far it can travel.
    private func updateWindowHull(for selected: Ship) {
        let mask = SKShapeNode(path: selected.path(scale: 1))
        mask.fillColor = .white
        mask.strokeColor = .clear
        windowCrop.maskNode = mask
        windowCrop.isHidden = !selected.hasWindow
        windowX = selected.windowX
        windowTravel = max(0, selected.halfHeight(at: windowX) - 0.5)
        updateWindow()
    }

    private func updateWindow() {
        let facing = cos(windowPhase)                     // > 0: on the side facing us
        windowNode.isHidden = facing < 0.08
        windowNode.position = CGPoint(x: windowX, y: windowTravel * sin(windowPhase))
        windowNode.yScale = max(facing, 0.08)             // squashed as it turns away
    }

    /// A larger picture of a ship, used on the selection screen.
    private func makePreview(of ship: Ship) -> SKNode {
        if let name = ship.textureName {
            let texture = SKTexture(imageNamed: name)
            let aspect = texture.size().height / max(texture.size().width, 1)
            let sprite = SKSpriteNode(texture: texture)
            sprite.size = CGSize(width: 110, height: 110 * aspect)
            return sprite
        }
        let shape = SKShapeNode(path: ship.path(scale: 3.2))
        shape.fillColor = .white
        shape.strokeColor = .clear
        if ship.hasBand {
            let band = ShipBand(scale: 3.2)
            band.zPosition = 1
            shape.addChild(band)
        }
        if let paint = ship.paint {
            let node = ShipPaintNode(paint: paint, scale: 3.2)   // at rest all the paint is inside the hull
            node.zPosition = 1
            shape.addChild(node)
        }
        return shape
    }

    private func buildShipsPanel() {
        shipsPanel.zPosition = 200
        shipsPanel.isHidden = true
        cam.addChild(shipsPanel)

        shipsPanel.addChild(shipsBackground)
        shipsTitle.verticalAlignmentMode = .center
        shipsPanel.addChild(shipsTitle)

        shipsCloseBox.strokeColor = .white
        shipsCloseBox.fillColor = .clear
        shipsCloseBox.lineWidth = 2
        let x = CGMutablePath()
        x.move(to: CGPoint(x: -11, y: -11)); x.addLine(to: CGPoint(x: 11, y: 11))
        x.move(to: CGPoint(x: -11, y: 11)); x.addLine(to: CGPoint(x: 11, y: -11))
        let cross = SKShapeNode(path: x)
        cross.strokeColor = .white
        cross.lineWidth = 1.5
        shipsCloseBox.addChild(cross)
        shipsPanel.addChild(shipsCloseBox)

        for ship in Ship.allCases {
            let node = SKNode()
            let frame = SKShapeNode(rectOf: CGSize(width: 150, height: 100))
            frame.lineWidth = 2
            frame.fillColor = .clear
            let preview = makePreview(of: ship)
            preview.name = "preview"
            let label = SKLabelNode()
            label.name = "title"
            label.attributedText = spaced(ship.title, size: 14, weight: .regular)
            label.verticalAlignmentMode = .top
            label.position = CGPoint(x: 0, y: -66)
            node.addChild(frame)
            node.addChild(preview)
            node.addChild(label)
            shipsPanel.addChild(node)
            shipCells.append((ship, node, frame))
        }
    }

    private func layoutShipsPanel() {
        let total = shipCells.count
        let titleY = size.height * (total > 14 ? 0.4 : 0.3)   // three rows need more space
        shipsBackground.size = CGSize(width: size.width + 80, height: size.height + 80)
        shipsTitle.attributedText = spaced("SELECT SHIP", size: min(size.height * 0.1, 40), weight: .light)
        shipsTitle.position = CGPoint(x: 0, y: titleY)

        let inset = max(24, safeInset(.left) + 8)
        shipsCloseBox.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        shipsCloseBox.position = CGPoint(x: -size.width / 2 + inset + 22, y: size.height / 2 - 52)

        // One row for up to five ships, two rows for up to 14, otherwise three rows (first row on top).
        let rows = total > 14 ? 3 : total > 5 ? 2 : 1
        let columns = (total + rows - 1) / rows
        let cellWidth = min(size.width * 0.25, 190, (size.width - inset * 2) / CGFloat(columns))
        let top = titleY - min(size.height * 0.1, 40) / 2 - 14
        let bottom = -size.height / 2 + 22
        let rowHeight = min(170, (top - bottom) / CGFloat(rows))
        let cellScale = min(1, cellWidth / 160, rowHeight / 142)
        let areaCenterY = (top + bottom) / 2
        for (i, cell) in shipCells.enumerated() {
            let row = i / columns
            let inRow = min(columns, total - row * columns)   // the last row may be short; it is centered
            let column = i - row * columns
            let rowCenterY = areaCenterY + (CGFloat(rows - 1) / 2 - CGFloat(row)) * rowHeight
            cell.node.setScale(cellScale)
            // The cell spans 50 above to 80 below its node, so its middle is 15 * scale below the node.
            cell.node.position = CGPoint(x: (CGFloat(column) - CGFloat(inRow - 1) / 2) * cellWidth,
                                         y: rowCenterY + 15 * cellScale)
        }
    }

    private func refreshShipCells() {
        let selected = Ship.selected
        for cell in shipCells {
            let isSelected = cell.ship == selected
            // The lock is read each time (the screen opens, a ship is picked), so a new medal counts at once.
            let isLocked = !cell.ship.isUnlocked
            cell.frame.strokeColor = UIColor.white.withAlphaComponent(isSelected ? 1 : 0.3)
            cell.frame.fillColor = UIColor.white.withAlphaComponent(isSelected ? 0.12 : 0)
            // A locked ship: its outline only (white, 0.22), and a dimmer name.
            (cell.node.childNode(withName: "preview") as? SKShapeNode)?.alpha = isLocked ? 0.22 : 1
            cell.node.childNode(withName: "title")?.alpha = isLocked ? 0.5 : 1
        }
    }

    /// A short, small shake of a cell that cannot be chosen.
    private func shakeShipCell(_ node: SKNode) {
        node.removeAction(forKey: "shake")
        let x = node.position.x
        node.run(.sequence([
            .moveTo(x: x - 4, duration: 0.04), .moveTo(x: x + 4, duration: 0.07),
            .moveTo(x: x - 3, duration: 0.06), .moveTo(x: x, duration: 0.04)
        ]), withKey: "shake")
    }

    private func openShips() {
        // Reached from the settings screen: swap settings out for the ship screen.
        isSettingsOpen = false
        settingsPanel.isHidden = true
        isShipsOpen = true
        layoutShipsPanel()
        refreshShipCells()
        shipsPanel.isHidden = false
    }

    private func closeShips() {
        isShipsOpen = false
        shipsPanel.isHidden = true
        openSettings()
    }

    private func handleShipsTap(at point: CGPoint) {
        if shipsCloseBox.frame.insetBy(dx: -16, dy: -16).contains(point) {
            closeShips()
            return
        }
        for cell in shipCells {
            let s = cell.node.xScale
            let area = CGRect(x: cell.node.position.x - 75 * s, y: cell.node.position.y - 80 * s,
                              width: 150 * s, height: 130 * s)
            if area.contains(point) {
                guard cell.ship.isUnlocked else {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    shakeShipCell(cell.node)
                    return
                }
                Ship.selected = cell.ship
                applyShip()
                refreshShipCells()
                return
            }
        }
    }

    // MARK: - About screen

    private func buildAboutPanel() {
        aboutPanel.zPosition = 200
        aboutPanel.isHidden = true
        cam.addChild(aboutPanel)

        aboutPanel.addChild(aboutBackground)
        aboutTitle.verticalAlignmentMode = .center
        aboutPanel.addChild(aboutTitle)

        aboutBody.numberOfLines = 0
        aboutBody.verticalAlignmentMode = .top
        aboutBody.horizontalAlignmentMode = .center
        aboutPanel.addChild(aboutBody)

        aboutTribute.verticalAlignmentMode = .center
        aboutTribute.horizontalAlignmentMode = .center
        aboutTribute.alpha = 0.6
        aboutPanel.addChild(aboutTribute)

        aboutCloseBox.strokeColor = .white
        aboutCloseBox.fillColor = .clear
        aboutCloseBox.lineWidth = 2
        let x = CGMutablePath()
        x.move(to: CGPoint(x: -11, y: -11)); x.addLine(to: CGPoint(x: 11, y: 11))
        x.move(to: CGPoint(x: -11, y: 11)); x.addLine(to: CGPoint(x: 11, y: -11))
        let cross = SKShapeNode(path: x)
        cross.strokeColor = .white
        cross.lineWidth = 1.5
        aboutCloseBox.addChild(cross)
        aboutPanel.addChild(aboutCloseBox)
    }

    private func layoutAboutPanel() {
        aboutBackground.size = CGSize(width: size.width + 80, height: size.height + 80)
        aboutTitle.attributedText = spaced("ABOUT", size: min(size.height * 0.1, 40), weight: .light)
        aboutTitle.position = CGPoint(x: 0, y: size.height * 0.3)

        aboutBody.preferredMaxLayoutWidth = size.width * 0.7
        // Secret: after TURN AROUND the third line tells that there is one way.
        var text = aboutText
        if MedalStore.shared.has(.turnAround) {
            text = text.replacingOccurrences(of: "THERE IS NO WAY TO TURN AROUND.",
                                             with: "THERE IS ONE WAY TO TURN AROUND.")
        }
        aboutBody.attributedText = text.isEmpty ? nil : NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 14, weight: .regular),
            .foregroundColor: UIColor.white,
            .paragraphStyle: { let s = NSMutableParagraphStyle(); s.alignment = .center; s.lineSpacing = 4; return s }()
        ])
        aboutBody.position = CGPoint(x: 0, y: size.height * 0.18)

        // A tribute near the bottom of the screen, small and quiet.
        aboutTribute.attributedText = spaced("A TRIBUTE TO “ALONE” BY LASER DOG", size: 10, weight: .regular)
        aboutTribute.position = CGPoint(x: 0, y: -size.height * 0.34)
        fit(aboutTribute, toWidth: size.width * 0.9)

        let inset = max(24, safeInset(.left) + 8)
        aboutCloseBox.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        aboutCloseBox.position = CGPoint(x: -size.width / 2 + inset + 22, y: size.height / 2 - 52)
    }

    /// Called from the landing screen's "i" button.
    func openAbout() {
        isAboutOpen = true
        layoutAboutPanel()
        aboutPanel.isHidden = false
    }

    private func closeAbout() {
        isAboutOpen = false
        aboutPanel.isHidden = true
        onAboutClosed?()
    }

    /// Hundredths of a second as "47.82".
    private static func formatTime(_ hundredths: Int) -> String {
        GameMode.formatTime(hundredths)
    }

    // MARK: - High scores screen

    private func buildScoresPanel() {
        scoresPanel.zPosition = 200
        scoresPanel.isHidden = true
        cam.addChild(scoresPanel)

        scoresPanel.addChild(scoresBackground)
        scoresTitle.verticalAlignmentMode = .center
        scoresPanel.addChild(scoresTitle)
        scoresPanel.addChild(scoresContent)

        scoresCloseBox.strokeColor = .white
        scoresCloseBox.fillColor = .clear
        scoresCloseBox.lineWidth = 2
        let x = CGMutablePath()
        x.move(to: CGPoint(x: -11, y: -11)); x.addLine(to: CGPoint(x: 11, y: 11))
        x.move(to: CGPoint(x: -11, y: 11)); x.addLine(to: CGPoint(x: 11, y: -11))
        let cross = SKShapeNode(path: x)
        cross.strokeColor = .white
        cross.lineWidth = 1.5
        scoresCloseBox.addChild(cross)
        scoresPanel.addChild(scoresCloseBox)
    }

    private func scoresLabel(_ text: String, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat = 1,
                             align: SKLabelHorizontalAlignmentMode, at point: CGPoint) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = spaced(text, size: size, weight: weight)
        label.horizontalAlignmentMode = align
        label.verticalAlignmentMode = .center
        label.alpha = alpha
        label.position = point
        return label
    }

    /// A white horizontal strip whose opacity follows `stops` (position 0...1, opacity), used as a mask.
    private func scoresFadeTexture(stops: [(CGFloat, CGFloat)]) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 4)).image { ctx in
            let colors = stops.map { UIColor(white: 1, alpha: $0.1).cgColor } as CFArray
            let locations = stops.map { $0.0 }
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locations) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 256, y: 0), options: [])
            }
        }
        return SKTexture(image: image)
    }

    /// `shift`: how many steps the carousel just moved (0 = no animation).
    private func layoutScoresPanel(shift: Int = 0) {
        scoresBackground.size = CGSize(width: size.width + 80, height: size.height + 80)
        scoresTitle.attributedText = spaced("HIGH SCORES", size: min(size.height * 0.1, 40), weight: .light)
        scoresTitle.position = CGPoint(x: 0, y: size.height / 2 - 52)   // level with the close button

        let inset = max(24, safeInset(.left) + 8)
        scoresCloseBox.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        scoresCloseBox.position = CGPoint(x: -size.width / 2 + inset + 22, y: size.height / 2 - 52)

        scoresContent.removeAllChildren()
        scoresHeaders.removeAll()
        let chrome = SKNode()   // the header and the arrows; the page below fades in on a change
        scoresContent.addChild(chrome)

        // Header: a carousel of the modes. It wraps around, so there are always modes on both sides.
        // The open one is big and bright in the middle; towards the left and right edge the names get
        // smaller, dimmer and blurrier (the blur is a second copy that a gradient mask fades in at the edges).
        // `shift` is how many steps the carousel moved: the names slide from where they were.
        let pages = GameMode.allCases
        let index = pages.firstIndex(of: scoresPage) ?? 0
        let headerY = size.height * 0.17
        let stripWidth = min(size.width * 0.9, 820)
        let stepX = stripWidth / 6
        let scales: [CGFloat] = [1, 0.67, 0.6, 0.55, 0.5]
        let alphas: [CGFloat] = [1, 0.7, 0.55, 0.4, 0]

        func addStrip(to parent: SKNode) {
            for offset in -4...4 {
                let label = scoresLabel(pages[(index + offset + pages.count * 2) % pages.count].title, size: 18,
                                        weight: .bold, align: .center, at: .zero)
                let from = min(4, abs(offset + shift))
                let to = abs(offset)
                // The letter spacing adds an empty gap after the last letter; shift back by half of it, so the
                // names are really centered and the left and right margins are equal.
                let kernGap = 18 * 0.35 / 2
                label.position = CGPoint(x: CGFloat(offset + shift) * stepX + kernGap * scales[from], y: 0)
                label.setScale(scales[from])
                label.alpha = alphas[from]
                parent.addChild(label)
                let duration: TimeInterval = shift == 0 ? 0 : 0.28
                let move = SKAction.move(to: CGPoint(x: CGFloat(offset) * stepX + kernGap * scales[to], y: 0),
                                         duration: duration)
                let look = SKAction.group([.scale(to: scales[to], duration: duration),
                                           .fadeAlpha(to: alphas[to], duration: duration)])
                for action in [move, look] { action.timingMode = .easeInEaseOut }
                label.run(.group([move, look]))
            }
        }
        // Gradient masks: the sharp names fade out towards the edges, the blurred ones fade in there.
        func addCrop(blur radius: CGFloat, curve: [(CGFloat, CGFloat)]) {
            let crop = SKCropNode()
            crop.position = CGPoint(x: 0, y: headerY)
            // The mask is as wide as four steps each side of the middle; t = 0 is the middle, t = 1 the end.
            // `curve` is the opacity of this layer at t (the same on both sides).
            let stops = curve.reversed().map { (0.5 - $0.0 / 2, $0.1) } + curve.dropFirst().map { (0.5 + $0.0 / 2, $0.1) }
            crop.maskNode = SKSpriteNode(texture: scoresFadeTexture(stops: stops),
                                         size: CGSize(width: stripWidth + stepX * 2, height: 60))
            if radius > 0 {
                let effect = SKEffectNode()
                effect.filter = CIFilter(name: "CIGaussianBlur", parameters: ["inputRadius": radius])
                addStrip(to: effect)
                crop.addChild(effect)
            } else {
                addStrip(to: crop)
            }
            chrome.addChild(crop)
        }
        // From the middle of the names next to the open one (t = 0.25) and out to the edge, the names get
        // blurrier and blurrier: four layers (sharp, then more and more blur) that cross-fade into each other.
        // A neighbor name spans about t = 0.16 ... 0.34, so its outer half is already visibly blurred.
        addCrop(blur: 0, curve: [(0, 1), (0.25, 1), (0.32, 0), (1, 0)])
        addCrop(blur: 1.2, curve: [(0, 0), (0.25, 0), (0.32, 1), (0.45, 0), (1, 0)])
        addCrop(blur: 2.2, curve: [(0, 0), (0.32, 0), (0.45, 1), (0.65, 0), (1, 0)])
        addCrop(blur: 3.5, curve: [(0, 0), (0.45, 0), (0.65, 1), (0.85, 0), (1, 0)])
        addCrop(blur: 5, curve: [(0, 0), (0.65, 0), (0.85, 1), (1, 0)])
        // Tap a name to go there.
        for offset in -3...3 where offset != 0 {
            scoresHeaders.append((pages[(index + offset + pages.count) % pages.count],
                                  CGRect(x: CGFloat(offset) * stepX - stepX / 2, y: headerY - 22, width: stepX, height: 44),
                                  offset))
        }

        // The big number (the page body) and the arrows share this height, on every page.
        let bodyY = -size.height * 0.07

        // Arrows at the left and right edges of the screen, level with the big number. They go one step.
        let arrowInset = max(24, safeInset(.left) + 8) + 22
        for (side, step) in [(CGFloat(-1), -1), (CGFloat(1), 1)] {
            let arrow = scoresLabel(side < 0 ? "‹" : "›", size: 64, weight: .ultraLight, alpha: 0.85, align: .center,
                                    at: CGPoint(x: side * (size.width / 2 - arrowInset), y: bodyY))
            chrome.addChild(arrow)
            scoresHeaders.append((pages[(index + step + pages.count) % pages.count],
                                  CGRect(x: side * (size.width / 2 - arrowInset) - 36, y: bodyY - 60, width: 72, height: 120),
                                  step))
        }

        // After a change the page itself fades in (this runs when the function ends, whichever way).
        defer {
            if shift != 0 {
                for node in scoresContent.children where node !== chrome {
                    node.alpha = 0
                    node.run(.fadeAlpha(to: 1, duration: 0.28))
                }
            }
        }

        // The page: the best result big. Sprint shows its best time, with the best time of each split below.
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let bigSize = min(size.height * 0.2, 72)
        let big = SKLabelNode()
        big.horizontalAlignmentMode = .center
        big.verticalAlignmentMode = .center
        if scoresPage == .sprint {
            big.attributedText = sprintBestTime > 0
                ? styled([("\(GameScene.formatTime(sprintBestTime)) ", .white), ("S", accent)], size: bigSize, weight: .light)
                : styled([("--", .white)], size: bigSize, weight: .light)
        } else {
            let meters = bests[scoresPage, default: 0]
            let ly = lightYearsText(lightYears(Double(meters), scoresPage))
            big.attributedText = meters > 0
                ? styled([("\(ly) ", .white), ("LY", accent)], size: bigSize, weight: .light)
                : styled([("--", .white)], size: bigSize, weight: .light)
        }
        big.position = CGPoint(x: 0, y: bodyY)
        scoresContent.addChild(big)

        guard scoresPage == .sprint else { return }
        let columnWidth = min(size.width * 0.8, 480) / CGFloat(sprintSplitMeters.count)
        let splitsY = bodyY - size.height * 0.2   // keeps its distance to the time above
        scoresContent.addChild(scoresLabel("BEST SPLITS", size: 9, weight: .regular, alpha: 0.6, align: .center,
                                           at: CGPoint(x: 0, y: splitsY + 34)))
        for (i, meters) in sprintSplitMeters.enumerated() {
            let cx = (CGFloat(i) - CGFloat(sprintSplitMeters.count - 1) / 2) * columnWidth
            let time = i < sprintBestSplits.count && sprintBestSplits[i] > 0
                ? GameScene.formatTime(sprintBestSplits[i]) : "--"
            let header = "\(lightYearsText(lightYears(Double(meters), .sprint))) LY"
            scoresContent.addChild(scoresLabel(header, size: 9, weight: .regular, alpha: 0.6,
                                               align: .center, at: CGPoint(x: cx, y: splitsY + 8)))
            scoresContent.addChild(scoresLabel(time, size: 12, weight: .bold,
                                               align: .center, at: CGPoint(x: cx, y: splitsY - 12)))
        }
    }

    /// Touch handling for the high scores screen: a swipe changes the page, a tap on a header opens it.
    private func endScoresTouch(at point: CGPoint) {
        guard let start = scoresTouchStart else { return }
        scoresTouchStart = nil
        let dx = point.x - start.x
        let pages = GameMode.allCases
        if abs(dx) > 40, abs(dx) > abs(point.y - start.y) {
            // Swipe left shows the next page, swipe right the previous one.
            guard let index = pages.firstIndex(of: scoresPage) else { return }
            // The carousel wraps around.
            let step = dx < 0 ? 1 : -1
            scoresPage = pages[(index + step + pages.count) % pages.count]
            layoutScoresPanel(shift: step)
        } else if let header = scoresHeaders.first(where: { $0.rect.contains(start) }),
                  header.page != scoresPage {
            scoresPage = header.page
            layoutScoresPanel(shift: header.shift)
        }
    }

    /// Called from the landing screen's high scores icon.
    func openScores() {
        isScoresOpen = true
        scoresPage = .adrift
        scoresTouchStart = nil
        layoutScoresPanel()
        scoresPanel.isHidden = false
    }

    private func closeScores() {
        isScoresOpen = false
        scoresPanel.isHidden = true
        onScoresClosed?()
    }

    // MARK: - Settings screen

    private func spaced(_ text: String, size: CGFloat, weight: UIFont.Weight,
                        color: UIColor = .white) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = size * 0.9
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .kern: size * 0.35,
            .paragraphStyle: style
        ])
    }

    private func buildSettingsPanel() {
        settingsPanel.zPosition = 200
        settingsPanel.isHidden = true
        cam.addChild(settingsPanel)

        settingsPanel.addChild(settingsBackground)
        settingsTitle.verticalAlignmentMode = .center
        settingsPanel.addChild(settingsTitle)

        // Close button: a square with an X.
        closeBox.strokeColor = .white
        closeBox.fillColor = .clear
        closeBox.lineWidth = 2
        let x = CGMutablePath()
        x.move(to: CGPoint(x: -11, y: -11)); x.addLine(to: CGPoint(x: 11, y: 11))
        x.move(to: CGPoint(x: -11, y: 11)); x.addLine(to: CGPoint(x: 11, y: -11))
        let cross = SKShapeNode(path: x)
        cross.strokeColor = .white
        cross.lineWidth = 1.5
        closeBox.addChild(cross)
        settingsPanel.addChild(closeBox)

        // Ships button (top right): a square showing a small ship.
        shipsIcon.strokeColor = .white
        shipsIcon.fillColor = .clear
        shipsIcon.lineWidth = 2
        // The picture inside shows the ship that is in use (see `applyShip`).
        shipsIconShip.fillColor = .white
        shipsIconShip.strokeColor = .clear
        shipsIcon.addChild(shipsIconShip)
        settingsPanel.addChild(shipsIcon)


        for setting in Setting.allCases {
            let node = SKNode()
            let outer = SKShapeNode(rectOf: CGSize(width: 30, height: 30))
            outer.strokeColor = .white
            outer.fillColor = .clear
            outer.lineWidth = 2
            let fill = SKShapeNode(rectOf: CGSize(width: 18, height: 18))
            fill.fillColor = .white
            fill.strokeColor = .clear
            let label = SKLabelNode()
            label.numberOfLines = 0
            label.attributedText = spaced(setting.title, size: 11, weight: .regular)
            label.verticalAlignmentMode = .top
            label.position = CGPoint(x: 0, y: -28)
            node.addChild(outer)
            node.addChild(fill)
            node.addChild(label)
            settingsPanel.addChild(node)
            toggleCells.append((setting, node, fill))
        }
    }

    private func layoutSettingsPanel() {
        settingsBackground.size = CGSize(width: size.width + 80, height: size.height + 80)
        settingsTitle.attributedText = spaced("SETTINGS", size: min(size.height * 0.14, 56), weight: .light)
        settingsTitle.position = CGPoint(x: 0, y: size.height * 0.15)

        let inset = max(24, safeInset(.left) + 8)
        closeBox.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        closeBox.position = CGPoint(x: -size.width / 2 + inset + 22, y: size.height / 2 - 52)
        shipsIcon.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        shipsIcon.position = CGPoint(x: size.width / 2 - inset - 22, y: size.height / 2 - 52)

        let cellWidth = min(size.width * 0.17, 150)
        let count = CGFloat(toggleCells.count)
        for (i, cell) in toggleCells.enumerated() {
            let x = (CGFloat(i) - (count - 1) / 2) * cellWidth
            cell.node.position = CGPoint(x: x, y: -size.height * 0.2)
        }
    }

    private func refreshToggles() {
        for cell in toggleCells { cell.fill.isHidden = !cell.setting.isOn }
    }

    /// Called from the landing screen's settings icon.
    func openSettings() {
        isSettingsOpen = true
        layoutSettingsPanel()
        refreshToggles()
        settingsPanel.isHidden = false
    }

    private func closeSettings() {
        isSettingsOpen = false
        settingsPanel.isHidden = true
        applyTrailSetting()
        onSettingsClosed?()
    }

    /// Sets up the emitters and the flame for the chosen exhaust style (see `TrailConfig`).
    private func applyTrailStyle() {
        trailConfig = TrailConfig.current
        let style = trailConfig.style
        let usesEmitter = style == .glow || style == .flatParticles

        if style == .flatParticles {
            // Rolling flat squares: they change size along the tail and fade out far behind the ship.
            trail.particleTexture = squareTexture
            trail.particleLifetime = 0.9
            trail.particleLifetimeRange = 0.3
            trail.particlePositionRange = CGVector(dx: 0, dy: 5)
            trail.particleAlpha = 1
            trail.particleAlphaSpeed = 0
            trail.particleAlphaSequence = GameScene.fadeSequence()
            trail.particleScale = 1
            trail.particleScaleRange = 0
            trail.particleScaleSpeed = 0
            trail.particleScaleSequence = GameScene.sizeSequence(peak: 1.1)
            trail.particleRotation = 0
            trail.particleRotationRange = .pi
            trail.particleRotationSpeed = 5
            trail.particleColor = UIColor(red: 1, green: 0.82, blue: 0.12, alpha: 1)
            trail.particleBlendMode = .alpha
        } else {
            trail.particleTexture = glowTexture
            trail.particleLifetime = 0.45
            trail.particleLifetimeRange = 0.15
            trail.particlePositionRange = CGVector(dx: 0, dy: 3)
            trail.particleAlpha = 0.8
            trail.particleAlphaSpeed = -1.8
            trail.particleAlphaSequence = nil
            trail.particleScale = 0.32
            trail.particleScaleRange = 0
            trail.particleScaleSpeed = -0.6
            trail.particleScaleSequence = nil
            trail.particleRotation = 0
            trail.particleRotationRange = 0
            trail.particleRotationSpeed = 0
            trail.particleBlendMode = .add
        }

        trail.isHidden = !usesEmitter
        mixedLayer.removeAllChildren()
        flame.isHidden = !style.usesFlame
        flameCore.isHidden = !trailConfig.core
        debris.isHidden = !(style.usesFlame && trailConfig.debris)
        trail.resetSimulation()
        debris.resetSimulation()
        applyTrailSetting()
    }

    private func applyTrailSetting() {
        let on = Setting.particles.isOn && state != .crashed
        let style = trailConfig.style
        let usesEmitter = style == .glow || style == .flatParticles
        trail.particleBirthRate = on && usesEmitter ? (style == .glow ? 240 : 60) : 0
        debris.particleBirthRate = on && style.usesFlame && trailConfig.debris ? 28 : 0
        flame.alpha = on ? 1 : 0
    }

    /// Mixed style: three separate streams, each in its own direction. A stream sheds in short
    /// bursts with random pauses in between, so the three never run as one continuous stream and
    /// their order is random. Every piece gets a random shape (from the current pool, never the
    /// same as the piece before it), a random color and its own way of fading out.
    private func updateMixedTrail(dt: CGFloat) {
        guard Setting.particles.isOn, state != .crashed else { return }

        // Swap one shape in the pool for one that is not in it.
        mixedPoolTimer -= dt
        if mixedPoolTimer <= 0 {
            mixedPoolTimer = CGFloat.random(in: 1.5...3)
            if let outgoing = mixedShapePool.indices.randomElement(),
               let incoming = MixedShape.allCases.filter({ !mixedShapePool.contains($0) }).randomElement() {
                mixedShapePool[outgoing] = incoming
            }
        }

        for i in mixedStreamTimers.indices {
            mixedStreamTimers[i] -= dt
            if mixedStreamTimers[i] <= 0 {
                mixedStreamActive[i].toggle()
                if mixedStreamActive[i] {
                    mixedStreamTimers[i] = CGFloat.random(in: 0.35...0.9)
                    mixedEmitTimers[i] = 0
                } else {
                    mixedStreamTimers[i] = CGFloat.random(in: 0.3...1.1)   // pause
                }
            }
            guard mixedStreamActive[i] else { continue }
            mixedEmitTimers[i] -= dt
            if mixedEmitTimers[i] <= 0 {
                mixedEmitTimers[i] = CGFloat.random(in: 0.1...0.18)
                shedMixedPiece(fromStream: i)
            }
        }
    }

    /// One flat shape that flies back from the ship, rolling, growing by 45-100% and fading out.
    private func shedMixedPiece(fromStream stream: Int) {
        let candidates = mixedShapePool.filter { $0 != mixedLastShape }
        let shape = candidates.randomElement() ?? mixedShapePool[0]
        mixedLastShape = shape
        let piece = SKSpriteNode(texture: mixedTextures[shape])
        piece.color = MixedShape.palette.randomElement() ?? .white
        piece.colorBlendFactor = 1
        piece.zRotation = CGFloat.random(in: 0...(2 * .pi))
        let startScale = CGFloat.random(in: 0.8...1.2)
        piece.setScale(startScale)
        let origin = ship.convert(mixedTrail.position, to: self)
        piece.position = CGPoint(x: origin.x, y: origin.y + CGFloat.random(in: -3...3))
        mixedLayer.addChild(piece)

        let life = TimeInterval.random(in: 0.6...0.9)
        // A little jitter on top of the stream's angle, so the pieces scatter.
        let angle = mixedStreamAngles[stream] + CGFloat.random(in: -0.1...0.1)
        let travel = speedValue * CGFloat.random(in: 0.6...1.0) * CGFloat(life)
        let roll = CGFloat.random(in: 3...6) * (Bool.random() ? 1 : -1) * CGFloat(life)
        let endScale = startScale * CGFloat.random(in: 1.45...2.0)

        // Each piece fades out in its own way.
        var scale = SKAction.scale(to: endScale, duration: life)
        let fade: SKAction
        switch Int.random(in: 0..<4) {
        case 0:   // solid for half its life, then a smooth fade
            fade = .sequence([.wait(forDuration: life * 0.5), .fadeOut(withDuration: life * 0.5)])
        case 1:   // starts fading almost at once, slowly
            fade = .sequence([.wait(forDuration: life * 0.1), .fadeOut(withDuration: life * 0.9)])
        case 2:   // stays solid, then blinks out
            let blink = SKAction.sequence([.fadeAlpha(to: 0.15, duration: life * 0.06),
                                           .fadeAlpha(to: 1, duration: life * 0.06)])
            fade = .sequence([.wait(forDuration: life * 0.5), .repeat(blink, count: 3), .fadeOut(withDuration: 0.01)])
        default:  // no fade: it grows, then shrinks to nothing
            scale = .sequence([.scale(to: endScale, duration: life * 0.6),
                               .scale(to: 0.01, duration: life * 0.4)])
            fade = .wait(forDuration: life)
        }
        piece.run(.sequence([
            .group([
                .moveBy(x: -cos(angle) * travel, y: sin(angle) * travel, duration: life),
                scale,
                .rotate(byAngle: roll, duration: life),
                fade
            ]),
            .removeFromParent()
        ]))
    }

    /// Size over a flat particle's life: small, then bigger, then small again.
    private static func sizeSequence(peak: CGFloat) -> SKKeyframeSequence {
        SKKeyframeSequence(keyframeValues: [peak * 0.4, peak, peak * 0.25], times: [0, 0.4, 1])
    }

    /// Opacity over a flat particle's life: solid for the first half, then fading out to nothing.
    private static func fadeSequence() -> SKKeyframeSequence {
        SKKeyframeSequence(keyframeValues: [1, 1, 0], times: [0, 0.5, 1])
    }

    /// Picks up debug-menu changes, then sizes the flame: it grows with speed, flickers, and in
    /// the beat style kicks longer on every beat of the music.
    private func updateFlame(dt: CGFloat) {
        // Only the debug menu changes these, and it is only reachable while the scene is ready.
        if state == .ready {
            if TrailConfig.current != trailConfig { applyTrailStyle() }
            if BackgroundStyle.current != backgroundStyle { buildLandscape() }
            // Only swaps the ridge paths; the landscape is not rebuilt, so nothing jumps. The walls read the property.
            if BackgroundStyle.hasSharpEdges != sharpEdgesShown {
                sharpEdgesShown = BackgroundStyle.hasSharpEdges
                for layer in parallaxLayers { layer.node.path = sharpEdgesShown ? layer.sharpPath : layer.oldPath }
            }
            // Only hide or show the squares; the landscape is not rebuilt, so the ridges stay put.
            if BackgroundStyle.showsSquares != squaresShown {
                squaresShown = BackgroundStyle.showsSquares
                for drifter in drifters where drifter.isSquare { drifter.node.isHidden = !squaresShown }
            }
            // Same for the sun: only isHidden changes (updateSun applies it to the sun and its light).
            // The moon: only isHidden changes. Turned on, it starts at its place again (it may be off the screen).
            if BackgroundElement.moon.isShown != moonShown {
                moonShown = BackgroundElement.moon.isShown
                moonNode?.isHidden = !moonShown
                if moonShown { moonNode?.position.x = size.width * moonStartX }
                updateMoon()   // the light part's path for the new position
            }
            // The mothership: only isHidden changes (updateMothership applies it); the textures are drawn the first time.
            if BackgroundElement.mothership.isShown != mothershipShown {
                mothershipShown = BackgroundElement.mothership.isShown
                if mothershipShown { prepareMothershipTextures() }
                for sprite in mothershipPanels + [mothershipExit].compactMap({ $0 }) {
                    sprite.isHidden = !mothershipShown || mothershipGone
                }
            }
            // Antares: updateAntares reads `antaresShown` (no UserDefaults in each frame).
            antaresShown = BackgroundElement.antares.isShown
            // The Ring Nebula: turned on, it goes past one time (the preview); turned off, it is gone.
            if BackgroundElement.ringNebula.isShown != ringNebulaShown {
                ringNebulaShown = BackgroundElement.ringNebula.isShown
                if ringNebulaShown {
                    prepareRingNebula()
                    ringNebulaPreviewD = 0
                } else {
                    ringNebulaPreviewD = nil
                }
            }
            if BackgroundElement.sun.isShown != sunShown {
                sunShown = BackgroundElement.sun.isShown
                sunNode?.isHidden = !sunShown || isEclipse
                sunLight?.isHidden = !sunShown || isEclipse
            }
            // The solar eclipse: only isHidden changes. Turned on, it starts at its place again (it may be off the screen).
            if BackgroundElement.solarEclipse.isShown != solarEclipseShown {
                solarEclipseShown = BackgroundElement.solarEclipse.isShown
                solarEclipseNode?.isHidden = !solarEclipseShown || isEclipse
                if solarEclipseShown { solarEclipseNode?.position.x = size.width * solarEclipseStartX }
            }
        }
        if trailConfig.style == .mixed {
            updateMixedTrail(dt: dt)
            return
        }
        guard trailConfig.style.usesFlame else { return }

        flameFlickerTimer -= dt
        if flameFlickerTimer <= 0 {
            flameFlickerTimer = 0.05
            flameFlicker = CGFloat.random(in: 0.85...1.15)
        }
        var length = (12 + 14 * progress) * flameFlicker * (1 + 0.6 * boost)   // boost: up to 60 percent longer
        // React to steering: the flame lags behind the ship's tilt (it swings against it),
        // and stretches a little while the ship is moving up or down.
        let steer = min(1, abs(shipVelocityY) / (size.height * 1.5))
        let swingTarget = -ship.zRotation * 0.7
        flameSwing += (swingTarget - flameSwing) * min(1, dt * 7)
        flame.zRotation = flameSwing
        // It also slides opposite to the vertical movement, then drifts back to the center.
        let slideTarget = max(-9, min(9, -shipVelocityY * 0.03))
        flameSlide += (slideTarget - flameSlide) * min(1, dt * 7)
        flame.position.y = flameSlide
        length *= 1 + 0.5 * steer
        if trailConfig.style == .beatWedge {
            // 1 right on the beat, falling to 0 before the next one.
            let phase = musicTime.truncatingRemainder(dividingBy: beatInterval) / beatInterval
            let pulse = CGFloat(pow(1 - phase, 3))
            length *= 1 + 0.5 * pulse
        }
        let height = 8 + 2 * progress
        flameOuter.xScale = length
        flameOuter.yScale = height
        flameCore.xScale = length * 0.55
        flameCore.yScale = height * 0.5
        // Sparks start a little behind the tip of the flame.
        let tip = length + 8
        debris.position = CGPoint(x: flame.position.x - tip * cos(flameSwing),
                                  y: flame.position.y - tip * sin(flameSwing))
        debris.particleSpeed = speedValue * 0.8
        debris.particleSpeedRange = speedValue * 0.2
    }

    private func handleSettingsTap(at point: CGPoint) {
        if closeBox.frame.insetBy(dx: -16, dy: -16).contains(point) {
            closeSettings()
            return
        }
        if shipsIcon.frame.insetBy(dx: -16, dy: -16).contains(point) {
            openShips()
            return
        }
        for cell in toggleCells {
            let area = CGRect(x: cell.node.position.x - 60, y: cell.node.position.y - 70,
                              width: 120, height: 100)
            if area.contains(point) {
                cell.setting.isOn.toggle()
                refreshToggles()
                if cell.setting == .music { MusicPlayer.shared.settingsChanged() }
                if cell.setting == .soundEffects { MusicPlayer.shared.soundEffectsChanged() }
                if cell.setting == .particles { applyTrailSetting() }
                return
            }
        }
    }

    private func layout() {
        cam.position = CGPoint(x: size.width / 2, y: size.height / 2)
        flash.size = CGSize(width: size.width + 80, height: size.height + 80)
        darkness.size = flash.size
        moonShade.size = flash.size
        eclipseDark.size = flash.size
        // The beam paths are made once per layout: long triangles from the nose to the right.
        let beamLength = 2 * size.width
        for (beam, degrees) in zip(eclipseBeams, eclipseBeamHalfAngles) {
            let angle = degrees * .pi / 180
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: beamLength * cos(angle), y: beamLength * sin(angle)))
            path.addLine(to: CGPoint(x: beamLength * cos(angle), y: -beamLength * sin(angle)))
            path.closeSubpath()
            beam.path = path
        }
        let margin = max(24, safeInset(.left) + 8)
        let rightMargin = max(24, safeInset(.right) + 8)
        // The pause button is in the top right corner; the distance texts sit to the left of it.
        let textRight = size.width / 2 - rightMargin - 34 - 14
        scoreLabel.position = CGPoint(x: textRight, y: size.height / 2 - 40)
        bestLabel.position = CGPoint(x: textRight, y: size.height / 2 - 60)
        streakLabel.position = CGPoint(x: textRight, y: size.height / 2 - 82)
        flyingLabel.position = CGPoint(x: 0, y: size.height / 2 - 28)
        streakBig.fontSize = min(size.height * 0.26, 110)
        streakBig.position = CGPoint(x: 0, y: size.height * 0.27)   // high up, not in front of the ship
        shieldHUD.position = CGPoint(x: -size.width / 2 + margin + 34, y: size.height / 2 - 34)
        pauseButton.position = CGPoint(x: size.width / 2 - rightMargin - 17, y: size.height / 2 - 34)
        pauseDim.size = CGSize(width: size.width + 80, height: size.height + 80)
        pauseTitle.attributedText = spaced("PAUSED", size: min(size.height * 0.1, 40), weight: .light)
        pauseTitle.position = CGPoint(x: 0, y: size.height * 0.15)
        resumeLabel.attributedText = spaced("RESUME", size: 14, weight: .bold)
        resumeButton.position = CGPoint(x: 0, y: -size.height * 0.08)
        placeLabel.position = CGPoint(x: size.width / 2 - 24, y: -size.height / 2 + 28)   // bottom right
        #if DEBUG
        versusInfoLabel.position = CGPoint(x: -size.width / 2 + max(12, safeInset(.left) + 8), y: -size.height / 2 + 8)
        #endif
        layoutSettingsPanel()
        layoutShipsPanel()
        layoutScoresPanel()
        layoutAboutPanel()
        layoutGameOverPanel()
        layoutMarkerLines()
        ship.position = CGPoint(x: size.width * 0.25, y: size.height / 2)
        buildLandscape()
        for line in speedLines {
            line.position = CGPoint(x: CGFloat.random(in: 0...size.width),
                                    y: CGFloat.random(in: 0...size.height))
        }
    }

    // MARK: - Game flow

    private func resetGame() {
        state = .ready
        removeAction(forKey: "showResult")   // a pending result screen must not show after a reset
        updateEclipseVisibility()
        canRestart = false
        // A run that is cut short leaves no ghost behind.
        recording = nil
        activeRace = nil
        rocksHandedOver = true
        minNewRockCourseX = nil
        ghostShip.isHidden = true
        speedValue = startSpeed * 0.6
        baseSpeedValue = speedValue
        resetSprintState()
        distance = 0
        runTime = 0
        mothershipHullX = size.width + mothershipPanelWidth * size.height   // the ship starts inside the mothership
        mothershipTypeOffset = 0
        mothershipGone = false
        shake = 0
        edgeFlash = 0
        lastTouchY = nil
        pendingDrag = 0
        ship.isHidden = false
        ship.position = CGPoint(x: size.width * 0.25, y: size.height / 2)
        ship.zRotation = 0
        trail.resetSimulation()
        debris.resetSimulation()
        mixedLayer.removeAllChildren()
        applyTrailSetting()
        resetTunnel()
        scoreLabel.isHidden = !hasLeftLanding
        bestLabel.isHidden = !hasLeftLanding
        shieldHUD.isHidden = !hasLeftLanding || mode == .oneLife   // no shield indicator in One life
        resetShield()
        gameOverPanel.isHidden = true
        hidePlaceNameNow()
        clearMedalMoments()
        hideGoldenRecord()
        recordLaunchTime = nil
        newMedals.removeAll()
        updateHUD()
        MusicPlayer.shared.stopThrusters()
        if hasLeftLanding { MusicPlayer.shared.menu() }
    }

    /// Called when the player taps Play on the landing screen: shows the HUD and starts
    /// the run straight away (no second tap needed), switching to the game music.
    /// `seed`: a seeded (Versus) run in a fixed play area; the mode must then be one of the levels.
    func leaveLanding(mode: GameMode = .adrift, ghostRace: Bool = false, seed: UInt64? = nil) {
        let mode = seed != nil && !mode.isLevel ? GameMode.adrift : mode
        self.mode = mode
        versusSeed = seed
        versusCourse = nil
        if seed != nil { enterFixedPlayArea() }   // before startGame: a new size resets the game
        isGhostRace = ghostRace && mode == .adrift && seed == nil   // a ghost race is only possible in ADRIFT
        hasLeftLanding = true
        scoreLabel.isHidden = false
        bestLabel.isHidden = false
        shieldHUD.isHidden = mode == .oneLife
        startGame()
    }

    private func startGame() {
        state = .playing
        updateEclipseVisibility()
        speedValue = startSpeed
        baseSpeedValue = startSpeed
        resetSprintState()
        distance = 0
        runTime = 0
        resetShield()
        // Medal counters of the run
        rockHits = 0
        versusHits = 0
        closeCalls = 0
        shieldWasEmpty = false
        isAnswerRun = false
        prepareGoldenRecord()
        missilesEvaded = 0
        emptyShieldLightYears = 0
        medalLightYears = 0
        newMedals.removeAll()
        clearMedalMoments()
        // The first place that is farther than the start of this run (0 LY, or the start of the level).
        let startLightYears = lightYears(0, mode)
        nextPlaceIndex = journeyPlaces.firstIndex { $0.lightYears > startLightYears } ?? journeyPlaces.count
        lastMilestone = Int(startLightYears / milestoneLY + 1e-6)
        shownHue = nil
        missileTimer = CGFloat.random(in: 14...20)
        MusicPlayer.shared.game()
        MusicPlayer.shared.startThrusters()
        // The game track may only have started playing now: take its position straight away.
        if let track = MusicPlayer.shared.gameTrackTime { musicTime = track }
        nextRockBeat = firstBeat(multipleOf: 4, atLeast: firstRockMinSeconds)

        // Race the ghost only if there is one that was flown on a screen of this size.
        // The ghost belongs to ADRIFT only.
        if let seed = versusSeed {
            beginVersusRun(seed: seed)
        } else if mode == .adrift, isGhostRace, let ghost, ghost.hasSize(of: size) {
            beginRace(against: ghost)
        } else {
            activeRace = nil
            rocksHandedOver = true
            // Other modes are not recorded, so the saved ghost is never touched.
            if mode == .adrift { startRecording() } else { recording = nil }
        }
        recNextMeter = 0
        recPrevDistance = distance
        recPrevY = ship.position.y
        alignMothershipExit()
        antaresWasHidden = true   // the shapes on the star start again with the run
    }

    // MARK: - Versus (seeded run)

    /// The play area of a seeded run: always 800 x 400 points, scaled to fit the screen with black bars.
    private func enterFixedPlayArea() {
        scaleMode = .aspectFit
        // A new size calls didChangeSize, which resets the game.
        size = CGSize(width: VersusCourse.areaWidth, height: VersusCourse.areaHeight)
    }

    /// Back to the normal play area: the scene is as large as the view again.
    private func leaveFixedPlayArea() {
        scaleMode = .resizeFill
        if let view { size = view.bounds.size }
    }

    /// View points per scene point: 1 in all normal runs, the aspect-fit scale in a seeded run.
    private var viewScale: CGFloat {
        guard isVersusRun, let view, size.width > 0, size.height > 0 else { return 1 }
        return min(view.bounds.width / size.width, view.bounds.height / size.height)
    }

    private enum Side { case left, right }

    /// The safe-area inset of the view on one side, in scene points. In a seeded run the black bar counts as
    /// safe area already, so it is subtracted and the rest is changed from view points to scene points.
    private func safeInset(_ side: Side) -> CGFloat {
        guard let view else { return 0 }
        let inset = side == .left ? view.safeAreaInsets.left : view.safeAreaInsets.right
        guard isVersusRun else { return inset }
        let scale = viewScale
        let bar = max(0, (view.bounds.width - size.width * scale) / 2)
        return max(0, inset - bar) / scale
    }

    /// Makes the course for this seed and level (once per run) and starts it with the ghost race replay:
    /// the lead-in, the alignment with the beat, the terrain and the rocks.
    private func beginVersusRun(seed: UInt64) {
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
    private func updateVersusInfo() {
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
    private func completeVersusRace() {
        beginFinish { [weak self] in
            guard let self else { return }
            if self.isNetworkRace {
                self.raceReporter?.raceFinished(hits: self.versusHits)   // the results page of Versus shows the rest
            } else {
                self.showVersusComplete()
            }
        }
    }

    /// Boost and finish values are zero at the start of every run.
    private func resetSprintState() {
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

    // MARK: - Ghost race

    /// How far the tunnel has scrolled, in points. In a seeded run this is exact (from the run time alone);
    /// in all other runs it follows `distance`, so that the saved ghost keeps working.
    private var courseOffset: CGFloat {
        isVersusRun ? distanceScrolled(upTo: runTime) : distance * metersPerPoint
    }

    /// Starts a new recording from the terrain that exists right now.
    private func startRecording() {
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
    private func beginRace(against run: GhostRun) {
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

    /// After the last recorded point the generator takes over and starts a new section.
    private func restartTerrainSection() {
        sectionLeft = 0
        floorRun = 0
        ceilRun = 0
        passPoints.removeAll()
        passWait = firstPassWait()
    }

    /// Seconds of normal tunnel before the first high pass of a run (1 s in the WALL TEST of a debug build).
    private func firstPassWait() -> Double {
        isWallTest ? 1 : Double.random(in: HighPass.firstWait)
    }

    /// Adds the ship's y for every full meter that distance has passed (interpolated inside a frame).
    private func recordFlight() {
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
    private func finishRecording(meters: Int) {
        guard var run = recording else { return }
        recording = nil
        guard meters > 0 else { return }
        if let old = ghost, old.hasSize(of: size), meters <= old.distance { return }
        run.distance = meters
        ghost = run
        UserDefaults.standard.set(meters, forKey: "ghostDistance")
        GhostStore.save(run)
    }

    /// Deletes the ghost in memory, its file and its distance.
    private func clearGhost() {
        ghost = nil
        activeRace = nil
        UserDefaults.standard.set(0, forKey: "ghostDistance")
        GhostStore.delete()
    }

    /// A see-through burst (expanding ring plus sparks) where the ghost hit a rock or died.
    private func showGhostBurst(at point: CGPoint, size scale: CGFloat, color: UIColor) {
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
    private func updateGhostShip(dt: CGFloat) {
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

    private func crash() {
        state = .crashed
        canRestart = false
        shake = 18
        MusicPlayer.shared.crash()
        MusicPlayer.shared.stopThrusters()
        ship.isHidden = true
        stopHarvests(fade: true)   // no reward
        applyTrailSetting()
        updateShieldDisplay(dead: true)
        fadeOutPlaceName()
        clearMedalMoments()

        if isEclipse {
            // The glow goes at once, the beam fades out.
            eclipseGlow.isHidden = true
            for beam in eclipseBeams {
                beam.removeAllActions()
                beam.run(SKAction.fadeAlpha(to: 0, duration: eclipseBeamFadeTime))
            }
        }

        if Setting.flashes.isOn && !isBlackout && !isEclipse {   // no full-screen flash in Blackout or Eclipse
            flash.removeAllActions()
            flash.alpha = 0.9
            flash.run(SKAction.fadeAlpha(to: 0, duration: 0.35))
        }

        if Setting.particles.isOn { spawnExplosion(at: ship.position) }
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()

        ghostShip.isHidden = true
        boost = 0
        boostHold = 0
        skimBoost = 0
        rockBoost = 0
        streak = 0
        streakMisses = 0
        streakBoost = 0
        let score = max(0, Int(distance))   // negative during the lead-in of a ghost race
        // Sprint has no distance record: its activeBest and activeLastCrash do nothing.
        finishRecording(meters: score)
        // A seeded run is not recorded: no last crash, no best.
        if !isVersusRun { activeLastCrash = score }
        let previousBest = isVersusRun ? 0 : activeBest
        let isNewBest = !isVersusRun && mode != .sprint && score > previousBest
        if isNewBest { activeBest = score }
        // SO CLOSE: the crash is less than 50 LY before a best of 1000 LY or more that was not beaten.
        // Sprint has no best distance.
        if !isVersusRun, mode != .sprint, !isNewBest {
            let bestLY = lightYears(Double(previousBest), mode)
            let missing = bestLY - lightYears(Double(score), mode)
            if bestLY + 1e-6 >= MedalRules.soCloseBestLightYears, missing < MedalRules.soCloseMissingLightYears {
                awardMedal(.soClose, showMoment: false)
            }
        }
        logRun(meters: score)
        // THE ANSWER: the result screen shows 42 LY.
        isAnswerRun = !isVersusRun && EasterEggs.isTheAnswer(lightYears: lightYears(Double(score), mode))
        if isAnswerRun { awardMedal(.theAnswer, showMoment: false) }
        updateHUD()

        run(SKAction.sequence([
            SKAction.wait(forDuration: 0.7),
            SKAction.run { [weak self] in
                // The game may have been reset meanwhile (e.g. size change, back to the lobby):
                // then the result screen must not appear on top of the landing screen.
                guard let self, self.state == .crashed else { return }
                if self.isNetworkRace {
                    self.raceReporter?.raceOut(meters: score, hits: self.versusHits)
                    return
                }
                self.showGameOver(score: score, previousBest: previousBest, isNewBest: isNewBest)
                self.canRestart = true
            }
        ]), withKey: "showResult")
    }

    /// Sprint: the ship reached the finish line. The time is worked out from `runTime`, backing up the
    /// part of this frame that went past the line.
    private func finishRun() {
        let exact = runTime - (distance - sprintDistance) * metersPerPoint / speedValue
        finishedTime = Int((exact * 100).rounded())
        let previousBest = sprintBestTime
        let isNewBest = previousBest == 0 || finishedTime < previousBest
        if isNewBest { sprintBestTime = finishedTime }
        if finishedTime < MedalRules.sprintHundredths { awardMedal(.sprint, showMoment: false) }
        logRun(meters: GameMode.sprintMeters)

        beginFinish { [weak self] in
            guard let self else { return }
            self.showFinished(time: self.finishedTime, previousBest: previousBest, isNewBest: isNewBest)
        }
    }

    /// A level: the ship reached its end (`levelLength`). The best result is saved if it is better; the last
    /// crash distance does not change. In ADRIFT a complete run can become the ghost.
    private func completeLevel() {
        recordFlight()   // while still playing: the recorded path then reaches the end of the level
        let length = Int(levelLength)
        if mode == .adrift { finishRecording(meters: length) }
        if length > activeBest { activeBest = length }
        if let medal = Medal.level(mode) { awardMedal(medal, showMoment: false) }
        awardMedal(.oldFriend, showMoment: false)
        // PAST SELF: a ghost that completed the level cannot be passed, so completing it too is enough.
        if let race = activeRace, !isVersusRun, race.distance >= length { awardMedal(.pastSelf, showMoment: false) }
        logRun(meters: length)
        let completed = mode
        beginFinish { [weak self] in self?.showLevelComplete(mode: completed) }
    }

    /// What Sprint and a completed level have in common: the ship flies on by itself, the scroll slows down
    /// (see `update`), the rocks fade out, the thrusters stop, the music gets quiet and the phone gives a
    /// success pulse. `present` shows the result screen after `sprintResultDelay`.
    private func beginFinish(present: @escaping () -> Void) {
        state = .finished
        canRestart = false
        stopHarvests(fade: true)   // no reward
        boost = 0
        boostHold = 0
        skimBoost = 0
        rockBoost = 0
        streak = 0
        streakMisses = 0
        streakBoost = 0
        finishTimer = 0
        lastTouchY = nil
        pendingDrag = 0
        ghostShip.isHidden = true
        fadeOutPlaceName()
        clearMedalMoments()

        // Rocks fade out, no new ones come.
        for obstacle in obstacles {
            obstacle.node.run(.sequence([.fadeOut(withDuration: sprintRockFadeTime), .removeFromParent()]))
        }
        obstacles.removeAll()

        removeAction(forKey: "noShieldHaptic")   // no pulse on the result screen
        MusicPlayer.shared.stopThrusters()
        MusicPlayer.shared.menu()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        updateHUD()

        run(SKAction.sequence([
            SKAction.wait(forDuration: sprintResultDelay),
            SKAction.run { [weak self] in
                guard let self, self.state == .finished else { return }
                present()
                self.canRestart = true
            }
        ]))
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
    private func fadeOutPlaceName() {
        milestoneLabel.removeAllActions()
        milestoneLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        placeLabel.removeAllActions()
        placeLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        placeMiddleLabel.removeAllActions()
        placeMiddleLabel.run(.fadeAlpha(to: 0, duration: 0.2))
        currentPlaceName = nil
    }

    private func hidePlaceNameNow() {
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
    private func updatePlaces() {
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
    private func updateMilestones() {
        guard state == .playing, GameMode.levels.contains(mode) else { return }
        let reached = lightYears(Double(distance), mode)
        let end = GameMode.journeyLightYears
        let passed = Int(max(0, reached) / milestoneLY + 1e-6)
        guard passed > lastMilestone else { return }
        lastMilestone = passed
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

    // MARK: - Easter eggs

    /// Draws the golden record one time: a flat gold disc, two thin darker rings, a small dark hole and three short
    /// dark lines on one side (so that the turning can be seen). Drawn large, then made one texture.
    private func buildGoldenRecord() {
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
    private func prepareGoldenRecord() {
        hideGoldenRecord()
        recordLaunchTime = nil
        guard !isVersusRun, mode != .blackout, mode != .eclipse else { return }
        #if DEBUG
        if EasterEggs.isTesting { recordLaunchTime = CGFloat(EasterEggs.testRecordSeconds); return }
        #endif
        guard Int.random(in: 0..<EasterEggs.recordOneIn) == 0 else { return }
        recordLaunchTime = CGFloat(Double.random(in: EasterEggs.recordEarliest...EasterEggs.recordLatest))
    }

    private func hideGoldenRecord() {
        recordIsOut = false
        goldenRecord.isHidden = true
    }

    /// Comes in from the right edge one time, crosses slowly and turns. It is not a drifter (they come back).
    private func updateGoldenRecord(scrolled: CGFloat, dt: CGFloat) {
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
    private func awardMedal(_ medal: Medal, showMoment: Bool = true) {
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
    private func clearMedalMoments() {
        medalQueue.removeAll()
        medalShowing = nil
        medalMoment.removeAllActions()
        medalMoment.alpha = 0
        medalMoment.isHidden = true
    }

    /// The medals that depend on the distance or on the run so far (places, levels and Sprint are given where
    /// they happen). Cheap: one light-year calculation per frame.
    private func updateMedals() {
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
    private func countCloseCalls(_ count: Int) {
        closeCalls += count
        if closeCalls >= MedalRules.closeCallRocks { awardMedal(.closeCall) }
        if mode == .oneLife, closeCalls >= MedalRules.nervesOfSteelRocks { awardMedal(.nervesOfSteel) }
    }

    /// A run ended (crash, completed level, Sprint finish) with a distance larger than 0: it goes into the
    /// logbook, and the logbook medals are checked. A seeded run does not count. They show on the result screen.
    private func logRun(meters: Int) {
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
    private func layoutNewMedals() {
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

    // MARK: - Game over screen

    private func buildGameOverPanel() {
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

    private func layoutGameOverPanel() {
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
    private func fit(_ label: SKLabelNode, toWidth maxWidth: CGFloat) {
        label.setScale(1)
        let width = label.frame.width
        if width > maxWidth { label.setScale(maxWidth / width) }
    }

    /// The same text without the empty gap that the letter spacing adds after the last letter,
    /// so that centered text is really in the middle.
    private func withoutTrailingKern(_ text: NSAttributedString) -> NSAttributedString {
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
    private func styled(_ parts: [(String, UIColor)], size: CGFloat, weight: UIFont.Weight) -> NSAttributedString {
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
    private func showFinished(time: Int, previousBest: Int, isNewBest: Bool) {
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

    private func showGameOver(score: Int, previousBest: Int, isNewBest: Bool) {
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
    private func showLevelComplete(mode completed: GameMode) {
        let accent = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
        let ly = lightYears(Double(levelLength), completed)
        goScore.attributedText = withoutTrailingKern(styled([("\(journeyPercent(ly))%", .white)],
                                                            size: min(size.height * 0.22, 90), weight: .light))
        goUnit.attributedText = withoutTrailingKern(spaced("YOU REACHED THE MILKY WAY CENTER", size: 11,
                                                           weight: .regular, color: accent))
        goUnit.isHidden = false
        goSub.attributedText = styled([(lightYearsText(ly) + " ", .white), ("LY", accent), (" from home", .white)],
                                      size: 16, weight: .regular)
        continueTitle = "PLAY AGAIN"
        presentGameOverPanel()
    }

    /// Result of a completed race: RACE COMPLETE and the distance in light-years.
    private func showVersusComplete() {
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
    private func returnToLobby() {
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

    private func buildPauseUI() {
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

    private func pauseGame() {
        guard state == .playing, !isGamePaused else { return }
        isGamePaused = true
        lastTouchY = nil
        pendingDrag = 0
        pausePanel.isHidden = false
        isPaused = true                  // stops the actions too (blinking, haptic pulse, ...)
        MusicPlayer.shared.pauseAll()    // music and thrusters
    }

    private func resumeGame() {
        guard isGamePaused else { return }
        isGamePaused = false
        pausePanel.isHidden = true
        isPaused = false
        lastTime = 0                     // no big time step after the pause
        MusicPlayer.shared.resumeAll()
    }

    // MARK: - Touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let view else { return }
        if isGamePaused {
            resumeGame()   // RESUME, or a tap anywhere
            return
        }
        if state == .playing, !pauseButton.isHidden,
           pauseButton.frame.insetBy(dx: -14, dy: -14).contains(touch.location(in: cam)) {
            pauseGame()
            return
        }
        if isSettingsOpen {
            handleSettingsTap(at: touch.location(in: cam))
            return
        }
        if isShipsOpen {
            handleShipsTap(at: touch.location(in: cam))
            return
        }
        if isScoresOpen {
            let point = touch.location(in: cam)
            if scoresCloseBox.frame.insetBy(dx: -16, dy: -16).contains(point) {
                closeScores()
            } else {
                scoresTouchStart = point   // decided in touchesEnded: swipe or header tap
            }
            return
        }
        if isAboutOpen {
            if aboutCloseBox.frame.insetBy(dx: -16, dy: -16).contains(touch.location(in: cam)) { closeAbout() }
            return
        }
        switch state {
        case .ready:
            // On the landing screen the game only starts with PLAY (leaveLanding). A touch that
            // gets through the SwiftUI screens on top of the scene (e.g. the journey screen) must not start it.
            guard hasLeftLanding else { return }
            startGame()
            lastTouchY = touch.location(in: view).y
        case .playing:
            lastTouchY = touch.location(in: view).y
        case .crashed, .finished:
            guard canRestart, !isNetworkRace else { return }   // a network race has no PLAY AGAIN and no lobby icon
            if lobbyIcon.frame.insetBy(dx: -16, dy: -16).contains(touch.location(in: cam)) {
                returnToLobby()
            } else {
                // Only the PLAY AGAIN button starts a normal run and only RACE GHOST races the ghost.
                // A tap anywhere else does nothing.
                let point = touch.location(in: cam)
                let hitsContinue = !goContinueButton.isHidden
                    && goContinueButton.frame.insetBy(dx: -12, dy: -12).contains(point)
                let hitsGhost = !goGhostButton.isHidden
                    && goGhostButton.frame.insetBy(dx: -12, dy: -12).contains(point)
                guard hitsContinue || hitsGhost else { return }
                if state == .finished, mode.isLevel {
                    // The center was reached: the same level starts again.
                    isGhostRace = false
                } else {
                    isGhostRace = hitsGhost && !hitsContinue
                }
                resetGame()
                startGame()
                lastTouchY = touch.location(in: view).y
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard state == .playing, !isGamePaused, let touch = touches.first, let view, let last = lastTouchY else { return }
        // View coordinates: y goes down, so invert. View coordinates also ignore camera shake.
        let y = touch.location(in: view).y
        let direction: CGFloat = Setting.invertedControls.isOn ? -1 : 1
        // A seeded run is scaled to the screen: the finger distance is changed to scene points.
        pendingDrag += -(y - last) * dragSensitivity * direction / viewScale
        lastTouchY = y
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isScoresOpen, let touch = touches.first { endScoresTouch(at: touch.location(in: cam)) }
        lastTouchY = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastTouchY = nil
    }

    // MARK: - Update

    override func update(_ currentTime: TimeInterval) {
        guard isSetUp, size.width > 1 else { return }
        if isGamePaused { return }   // frozen: nothing moves, and the clock does not run
        let dt = CGFloat(lastTime == 0 ? 0 : min(currentTime - lastTime, 1.0 / 30.0))
        lastTime = currentTime
        pauseButton.isHidden = state != .playing || isNetworkRace   // no pause in a network race
        if isNetworkRace, clockCorrection == nil {
            // update() and CACurrentMediaTime() should be the same clock; if not, the difference is corrected.
            let difference = CACurrentMediaTime() - currentTime
            clockCorrection = abs(difference) < 0.1 ? 0 : difference
        }
        updateShieldLiquid(dt: dt)

        updateMusicClock(dt: dt)
        // `step` is dt, except during the lead-in of a ghost race, where it is nudged a little so that
        // the first rock lands on the beat. Distance and scrolling use the same step.
        var step = dt
        var versusScroll: CGFloat?   // seeded run: the scroll of this frame, exact
        if state == .playing, isNetworkRace, networkLag(currentTime) > 3 {
            crash()   // more than 3 s late: out at the current distance
        }
        if state == .playing {
            let offsetBefore = courseOffset
            if isNetworkRace {
                step = networkStep(dt: dt, currentTime: currentTime)
            } else if runTime < 0 {
                step += leadInCorrection(dt: dt)
            }
            runTime += step
            baseSpeedValue = speed(at: runTime)
            // Sprint: the boost changes the real speed; baseSpeedValue stays without it.
            speedValue = baseSpeedValue * (mode == .sprint ? 1 + sprintBoostMax * boost + sprintStreakBoost * streakBoost : 1)
            // Outside sprint the LY counter runs at a constant rate, however fast the game gets.
            distance += (mode == .sprint ? speedValue : startSpeed) * step / 20
            if isVersusRun {
                // The scroll of the frame is the difference of the exact scroll at the new and the old run time.
                versusScroll = courseOffset - offsetBefore
            }
            if mode == .sprint {
                // Note the exact time at each split, backing up the part of this frame that went past it.
                while splitTimes.count < sprintSplitMeters.count, distance >= CGFloat(sprintSplitMeters[splitTimes.count]) {
                    let past = distance - CGFloat(sprintSplitMeters[splitTimes.count])
                    let time = Int(((runTime - past * metersPerPoint / speedValue) * 100).rounded())
                    splitTimes.append(time)
                    recordBestSplit(at: splitTimes.count - 1, time: time)
                }
                if distance >= sprintDistance { finishRun() }
            } else if isVersusRun {
                // The end of the race (not of the level): no collision check in this frame.
                let end = CGFloat(versusCourse?.raceMeters ?? Int(levelLength))
                if distance >= end {
                    distance = end
                    completeVersusRace()
                }
            } else if mode.isLevel, distance >= levelLength {
                // The end of the level: no collision check in this frame.
                distance = levelLength
                completeLevel()
            }
            updatePlaces()
            updateMilestones()
            updateMedals()
        }
        var scrollSpeed = state == .crashed ? speedValue * 0.15 : speedValue
        if state == .finished {
            finishTimer += dt
            scrollSpeed *= 1 - (1 - sprintFinishScroll) * min(1, finishTimer / sprintFinishSlowTime)
        }
        updateLight(dt: dt)

        let scrolled = versusScroll ?? scrollSpeed * step
        scrollTunnel(by: scrolled)
        updateShip(dt: dt)
        recordFlight()
        updateGhostShip(dt: dt)
        if isNetworkRace { updateNetworkRace(dt: dt, currentTime: currentTime) }
        updateEclipse()
        updateSpeedLines(speed: scrollSpeed, dt: dt)
        updateParallax(scrolled: scrolled)
        updateMothership(scrolled: scrolled)
        updateMoon()
        updateAntares(dt: dt)
        updateRingNebula(scrolled: scrolled)
        updateSun()
        updateSolarEclipse()
        updateShipEdge()
        updateGoldenRecord(scrolled: scrolled, dt: dt)
        updateObstacles(scrolled: scrolled, dt: dt)
        updateMissiles(dt: dt)
        updateColors()
        updateCamera(dt: dt)
        rebuildWalls()

        updateMarkers()

        if state == .playing {
            checkCollision(dt: dt)
            if state == .playing { updateHarvests(dt: dt) }
            updateHUD()
        }
    }

    /// Lead-in of a ghost race (runTime < 0): how far the first recorded rock is from an even beat when it
    /// arrives (-period/2 ... period/2), turned into a small change of the step: at most 25 percent of dt.
    /// The audio position can be a bit off right after the track starts, so this is checked on every frame.
    private func leadInCorrection(dt: CGFloat) -> CGFloat {
        guard let first = activeRace?.firstRockTime else { return 0 }
        let period = 2 * beatInterval
        var arrival = musicTime - TimeInterval(runTime) + first
        if arrival >= MusicPlayer.shared.gameTrackDuration { arrival -= MusicPlayer.shared.gameTrackDuration }
        var error = arrival.truncatingRemainder(dividingBy: period)
        if error > period / 2 { error -= period }
        if error < -period / 2 { error += period }
        // Late arrival: the run clock must go a little faster, and the other way around.
        let limit = 0.25 * dt
        return max(-limit, min(limit, CGFloat(error)))
    }

    private func updateShip(dt: CGFloat) {
        let oldY = ship.position.y
        switch state {
        case .ready, .finished:
            // Auto pilot: follow the middle of the open space until the player touches.
            let t = terrain(at: ship.position.x)
            let target = (t.floorY + t.ceilY) / 2
            ship.position.y += (target - ship.position.y) * min(1, dt * 6)
        case .playing:
            ship.position.y = min(max(ship.position.y + pendingDrag, 0), size.height)
        case .crashed:
            break
        }
        pendingDrag = 0

        if dt > 0 {
            let vy = (ship.position.y - oldY) / dt
            shipVelocityY += (vy - shipVelocityY) * min(1, dt * 12)
            ship.zRotation = atan2(shipVelocityY, max(speedValue, 1)) * 0.8
            // Ship going up: the window's surface rolls down, and the other way around.
            windowPhase -= shipVelocityY * windowSpinRate * dt
            if abs(shipVelocityY) < 25 {
                // Not moving: ease back to the nearest resting spot (window in the middle).
                let rest = (windowPhase / (2 * .pi)).rounded() * 2 * .pi
                windowPhase += (rest - windowPhase) * min(1, dt * 6)
            }
            updateWindow()
            shipBand?.update(phase: bandRolls ? windowPhase : 0)
            shipPaint?.update(phase: bandRolls ? windowPhase : 0)
            if state == .playing {
                // Full pitch shift at about 1.5 screen heights per second.
                MusicPlayer.shared.updateThrusters(intensity: Float(shipVelocityY / (size.height * 1.5)))
            }
        }
        trail.particleSpeed = speedValue
        for emitter in smokeEmitters { emitter.particleSpeed = speedValue * 0.8 }
        updateFlame(dt: dt)
    }

    private func checkCollision(dt: CGFloat) {
        nearMissCooldown = max(0, nearMissCooldown - dt)
        var smallestClearance = CGFloat.greatestFiniteMagnitude
        var nearestSurface = CGFloat.greatestFiniteMagnitude   // Sprint: ground or ceiling that is really there
        // THREAD THE NEEDLE: the same, but ground and ceiling apart (only where they are really there)
        var groundClearance = CGFloat.greatestFiniteMagnitude
        var ceilingClearance = CGFloat.greatestFiniteMagnitude
        for dx in [-shipRadius, 0, shipRadius * 1.4] {
            let t = terrain(at: ship.position.x + dx)
            let clearance = min(ship.position.y - t.floorY, t.ceilY - ship.position.y) - shipRadius * 0.8
            smallestClearance = min(smallestClearance, clearance)
            // In open sections they are outside the screen: the screen edge gives no boost.
            if t.floorY > 0 {
                let ground = ship.position.y - t.floorY - shipRadius * 0.8
                nearestSurface = min(nearestSurface, ground)
                groundClearance = min(groundClearance, ground)
            }
            if t.ceilY < size.height {
                let ceiling = t.ceilY - ship.position.y - shipRadius * 0.8
                nearestSurface = min(nearestSurface, ceiling)
                ceilingClearance = min(ceilingClearance, ceiling)
            }
        }
        if mode == .sprint { updateBoost(dt: dt, skimming: nearestSurface < sprintSkimDistance) }
        // Walls kill straight away, no matter how much shield is left.
        if smallestClearance < 0 {
            crash()
            return
        }

        // Rocks only damage the shield.
        var hitIndex: Int?
        for (i, obstacle) in obstacles.enumerated() {
            let dx = obstacle.node.position.x - ship.position.x
            let dy = obstacle.node.position.y - ship.position.y
            let clearance = (dx * dx + dy * dy).squareRoot() - obstacle.radius * 0.88 - shipRadius * 0.8
            if clearance < 0 { hitIndex = i; break }
            smallestClearance = min(smallestClearance, clearance)
            judgeRock(at: i, clearance: clearance)   // all modes: CLOSE CALL; the Sprint streak follows from it
            // THREAD THE NEEDLE: rock and wall close on opposite sides of the ship, in the same frame.
            if clearance < MedalRules.needleClearance {
                let rockIsAbove = obstacle.node.position.y > ship.position.y
                let wall = rockIsAbove ? groundClearance : ceilingClearance
                if wall < MedalRules.needleClearance { obstacles[i].needle = true }
            }
        }
        if let hitIndex {
            hitObstacle(at: hitIndex)
            return
        }

        // One shield point comes back every few seconds (never in FORSAKEN, never in One life).
        if mode != .oneLife && shieldPoints < maxShield, let regenInterval = tuning.shieldRegen {
            shieldRegenTimer += dt
            if shieldRegenTimer >= regenInterval {
                shieldRegenTimer = 0
                addShieldPoint()
            }
        }

        if smallestClearance < nearMissDistance && nearMissCooldown == 0 {
            nearMissCooldown = 0.35
            if Setting.flashes.isOn && !isBlackout { edgeFlash = 1 }
            shake = max(shake, 4)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// Keeps the best time ever for each split, also from runs that crashed later. 0 = no time yet.
    /// Written to UserDefaults only when a split improves (at most a few times per run).
    private func recordBestSplit(at index: Int, time: Int) {
        var best = sprintBestSplits
        while best.count < sprintSplitMeters.count { best.append(0) }
        guard best[index] == 0 || time < best[index] else { return }
        best[index] = time
        sprintBestSplits = best
    }

    // MARK: - Sprint harvest

    /// One shield point back, never above the maximum. Used by the timer and by a harvest.
    private func addShieldPoint() {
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
    private func updateHarvests(dt: CGFloat) {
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
    private func stopHarvests(fade: Bool) {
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
    private func judgeRock(at index: Int, clearance: CGFloat) {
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
    private func updateBoost(dt: CGFloat, skimming: Bool) {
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

    // MARK: - Terrain

    /// Speed in points per second, depending only on seconds since the run started:
    /// linear 0 s → midSpeedTime (startSpeed → midSpeed), then linear → maxSpeedTime
    /// (midSpeed → maxSpeed), and maxSpeed after that.
    private func speed(at runTime: CGFloat) -> CGFloat {
        CGFloat(speedProfile.speed(at: Double(runTime)))
    }

    /// The speed curve of the current mode (shared with the course maker).
    private var speedProfile: SpeedProfile {
        SpeedProfile(start: Double(startSpeed), mid: Double(midSpeed), max: Double(maxSpeed))
    }

    /// How far right of the screen edge the terrain is generated. Sprint needs more: the room check
    /// for a rock also covers where a boost carries the walls relative to it.
    private var terrainReach: CGFloat {
        guard mode == .sprint else { return terrainLookahead }
        return terrainLookahead + (sprintBoostMax + sprintStreakBoost) * (size.width + rockSpawnOffset) + segmentSpacing
    }

    private var progress: CGFloat {
        // Sprint: without the boost, so colors, terrain and rock sizes do not change with each boost.
        let current = mode == .sprint ? baseSpeedValue : speedValue
        return min(1, max(0, (current - startSpeed) / max(maxSpeed - startSpeed, 1)))
    }

    private func resetTunnel() {
        segments.removeAll()
        floorSlope = 0; floorRun = 0
        ceilSlope = 0; ceilRun = 0
        // Start with a calm stretch of low ground and open sky.
        sectionLeft = 14
        isWallTest = BackgroundStyle.hasWallTest && !isVersusRun   // same course on all phones in Versus
        passPoints.removeAll()
        passWait = firstPassWait()
        floorBand = (size.height * 0.05)...(size.height * 0.12)
        ceilBand = (-size.height * 0.08)...(-size.height * 0.08)
        var x = -segmentSpacing
        var previous = Segment(x: x - segmentSpacing, floorH: size.height * 0.08, ceilH: -size.height * 0.08)
        while x < size.width + terrainReach {
            var s = nextSegment(after: previous)
            s.x = x
            segments.append(s)
            previous = s
            x += segmentSpacing
        }
        for obstacle in obstacles { obstacle.node.removeFromParent() }
        obstacles.removeAll()
        nextRockBeat = firstBeat(multipleOf: 4, atLeast: firstRockMinSeconds)
    }

    /// Moves one edge of the terrain along a straight slope, picking a new slope every few points.
    private func stepEdge(_ value: CGFloat, slope: inout CGFloat, run: inout Int,
                          lower: CGFloat, upper: CGFloat) -> CGFloat {
        // Outside the wanted band (a new section started): climb or drop quickly into it.
        let maxSlope = tuning.maxSlope
        let steep = segmentSpacing * maxSlope
        if value < lower { return min(lower, value + steep) }
        if value > upper { return max(upper, value - steep) }
        if run <= 0 {
            slope = CGFloat.random(in: -maxSlope...maxSlope) * segmentSpacing
            run = Int.random(in: 2...6)
        }
        run -= 1
        var v = value + slope
        if v < lower {
            v = lower
            slope = abs(slope)
        } else if v > upper {
            v = upper
            slope = -abs(slope)
        }
        return v
    }

    private func nextSegment(after last: Segment) -> Segment {
        let h = size.height
        // The open space between ground and ceiling never gets smaller than this.
        let minOpen = max(shipRadius * 9, h * tuning.minOpen)

        let speed = Double(self.speed(at: runTime))
        if passPoints.isEmpty, state == .playing { passWait -= Double(segmentSpacing) / speed }
        if passPoints.isEmpty, sectionLeft <= 0 {
            if passWait <= 0, state == .playing, !isBlackout, mode != .sprint, missiles.isEmpty {
                // A high pass starts from the smooth heights of the last point.
                passPoints = HighPass.points(height: Double(h), width: Double(size.width), speed: speed,
                                             ease: tuning.passEase,
                                             floor: Double(last.floorBase ?? last.floorH),
                                             ceil: Double(last.ceilBase ?? last.ceilH),
                                             random: { Double.random(in: 0..<1) })
            } else {
                startSection()
            }
        }

        let f: CGFloat
        var c: CGFloat
        let inPass = !passPoints.isEmpty
        if inPass {
            let p = passPoints.removeFirst()
            f = CGFloat(p.floor); c = CGFloat(p.ceil)
        } else {
            sectionLeft -= 1
            f = stepEdge(last.floorBase ?? last.floorH, slope: &floorSlope, run: &floorRun,
                         lower: floorBand.lowerBound, upper: floorBand.upperBound)
            c = stepEdge(last.ceilBase ?? last.ceilH, slope: &ceilSlope, run: &ceilRun,
                         lower: ceilBand.lowerBound, upper: ceilBand.upperBound)
            c = min(c, max(0, h - minOpen - f))
        }
        // Sharp teeth: every second point of a visible wall is pushed out a little (floor and ceiling
        // on opposite points). The walk above continues from the smooth value.
        toothPhase.toggle()
        let tooth = h * toothHeight
        let floorTooth = (toothPhase && f > 1) ? tooth * CGFloat.random(in: 0.4...1) : 0
        let ceilTooth = (!toothPhase && c > 1) ? tooth * CGFloat.random(in: 0.4...1) : 0
        if inPass, passPoints.isEmpty {
            // The pass is over: a new section starts, and the next pass comes after the gap.
            sectionLeft = 0; floorRun = 0; ceilRun = 0
            passWait = isWallTest ? Double.random(in: 2...3) : Double.random(in: tuning.passGap)
        }
        return Segment(x: last.x + segmentSpacing, floorH: f + floorTooth, ceilH: c + ceilTooth,
                       floorBase: f, ceilBase: c, isPass: inPass)
    }

    /// Picks what the next stretch of terrain looks like: ground only, ceiling only,
    /// both, or neither (open space), each with its own height.
    private func startSection() {
        let h = size.height
        sectionLeft = Int.random(in: 10...36)
        let hidden = -h * 0.08   // below/above the screen edge, so nothing is visible
        func band(maxFraction: CGFloat) -> ClosedRange<CGFloat> {
            let top = h * CGFloat.random(in: 0.1...maxFraction)
            return (top * 0.55)...top
        }
        // Higher terrain becomes possible as you speed up.
        let floorBandNew = band(maxFraction: 0.3 + 0.12 * progress)
        let ceilBandNew = band(maxFraction: 0.24 + 0.1 * progress)
        let none = hidden...hidden

        // One number from 0 to 9: the first `groundSections` numbers are ground only, then ceiling only,
        // then both, and the rest is open space (ADRIFT: 0-3, 4-6, 7-8, 9).
        let t = tuning
        let roll = Int.random(in: 0..<10)
        if roll < t.groundSections {                                         // ground only
            floorBand = floorBandNew; ceilBand = none
        } else if roll < t.groundSections + t.ceilingSections {              // ceiling only
            floorBand = none; ceilBand = ceilBandNew
        } else if roll < t.groundSections + t.ceilingSections + t.bothSections {   // both
            floorBand = floorBandNew; ceilBand = ceilBandNew
        } else {                                                             // open space
            floorBand = none; ceilBand = none
        }
    }

    private func scrollTunnel(by amount: CGFloat) {
        for i in segments.indices { segments[i].x -= amount }
        while segments.count > 2 && segments[1].x < 0 { segments.removeFirst() }
        while let last = segments.last, last.x < size.width + terrainReach {
            // A ghost race takes its points from the recorded course first; then the generator continues.
            if let race = activeRace, terrainReplayIndex < race.floorH.count {
                segments.append(Segment(x: last.x + segmentSpacing, floorH: race.floorH[terrainReplayIndex],
                                        ceilH: race.ceilH[terrainReplayIndex]))
                terrainReplayIndex += 1
                if terrainReplayIndex >= race.floorH.count { restartTerrainSection() }
            } else if isVersusRun {
                // The course has ended (this only shows after the finish): the walls go on flat.
                segments.append(Segment(x: last.x + segmentSpacing, floorH: last.floorH, ceilH: last.ceilH))
            } else {
                let next = nextSegment(after: last)
                segments.append(next)
                if state == .playing {
                    recording?.floorH.append(next.floorH)
                    recording?.ceilH.append(next.ceilH)
                }
            }
        }
    }

    /// The y of the ground surface and of the ceiling surface at a given x.
    private func terrain(at x: CGFloat) -> (floorY: CGFloat, ceilY: CGFloat) {
        guard let first = segments.first, let last = segments.last, segments.count > 1 else {
            return (size.height * 0.1, size.height)
        }
        let x = min(max(x, first.x), last.x)
        for i in 0..<(segments.count - 1) {
            let a = segments[i], b = segments[i + 1]
            if x >= a.x && x <= b.x {
                let t = (x - a.x) / (b.x - a.x)
                let floorH = a.floorH + (b.floorH - a.floorH) * t
                let ceilH = a.ceilH + (b.ceilH - a.ceilH) * t
                return (floorH, size.height - ceilH)
            }
        }
        return (size.height * 0.1, size.height)
    }

    // MARK: - Obstacles

    /// Outline points of a rock (sharp corners; mitered joins are applied where the rock is drawn).
    private static func asteroidOutline(radius: CGFloat) -> [CGPoint] {
        let count = Int.random(in: 7...9)
        return (0..<count).map { i in
            let angle = 2 * CGFloat.pi * CGFloat(i) / CGFloat(count) + CGFloat.random(in: -0.2...0.2)
            let r = radius * CGFloat.random(in: 0.7...1.1)
            return CGPoint(x: cos(angle) * r, y: sin(angle) * r)
        }
    }

    private static func closedPath(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Part one of adding a rock: pick the random values (and check there is room) for a rock just
    /// off the right edge. Nothing is added to the scene here.
    private enum SpawnPlan { case rock(GhostRun.Rock), noRoom, onScreen }

    private let shieldScale: CGFloat = CourseRules.shieldScale
    private let rockDriftChance: CGFloat = CourseRules.rockDriftChance   // chance that a rock drifts (doubles at full speed)
    private let rockDriftSpeed: CGFloat = CourseRules.rockDriftSpeed    // a drifting rock moves this many times faster than the terrain
    private var pendingDrift: Bool?              // whether the next rock drifts; chosen once per rock

    /// `forceSmall`: the second rock of a pair (FORSAKEN) is always small.
    private func planObstacle(atX x: CGFloat, forceSmall: Bool = false, drifting: Bool = false) -> SpawnPlan {
        // Large rocks are rare, big and wrapped in a shield; small rocks are small.
        let isLarge = !forceSmall && CGFloat.random(in: 0..<1) < tuning.largeRock
        let rockRadius = isLarge ? CGFloat.random(in: 50...(58 + 14 * progress)) : CGFloat.random(in: 16...(22 + 8 * progress))
        // The shield counts as part of a large rock for room and collisions.
        let radius = isLarge ? rockRadius * shieldScale : rockRadius
        // A rock must never pop up on the visible screen.
        guard x - radius >= size.width else { return .onScreen }
        // No rocks in a high pass.
        if hasPass(from: x - radius - segmentSpacing, to: x + radius + segmentSpacing) { return .noRoom }

        // The highest ground and lowest ceiling under the rock.
        var floorTop: CGFloat = 0
        var ceilBottom = size.height
        if mode == .sprint {
            // A boost moves the rock to the right in relation to the walls, so check the whole range it
            // can pass over: samples at most sprintSampleSpacing apart, plus every terrain point in it.
            let from = x - radius
            let to = x + radius + (sprintBoostMax + sprintStreakBoost) * (x - ship.position.x) + segmentSpacing
            let count = max(1, Int(((to - from) / sprintSampleSpacing).rounded(.up)))
            for i in 0...count {
                let t = terrain(at: from + (to - from) * CGFloat(i) / CGFloat(count))
                floorTop = max(floorTop, t.floorY)
                ceilBottom = min(ceilBottom, t.ceilY)
            }
            for s in segments where s.x >= from && s.x <= to {
                floorTop = max(floorTop, s.floorH)
                ceilBottom = min(ceilBottom, size.height - s.ceilH)
            }
        } else {
            for dx in [-radius, -radius / 2, 0, radius / 2, radius] {
                let t = terrain(at: x + dx)
                floorTop = max(floorTop, t.floorY)
                ceilBottom = min(ceilBottom, t.ceilY)
            }
        }
        // Leave at least 90 points free around the rock, so one side is always passable.
        guard ceilBottom - floorTop >= radius * 2 + 90 else { return .noRoom }

        let outline = GameScene.asteroidOutline(radius: rockRadius)
        let y = CGFloat.random(in: (floorTop + radius + 10)...(ceilBottom - radius - 10))
        let spin = CGFloat.random(in: -0.6...0.6)
        // A drifting rock flies one straight diagonal line, faster than the terrain scrolls, so it also
        // crosses the terrain diagonally towards the ground or the ceiling. Try a few slopes and use the
        // first one that stays clear of the walls until the rock leaves the screen.
        var drift: CGFloat?
        if drifting {
            for _ in 0..<8 {
                let slope = CGFloat.random(in: 0.2...0.45) * (Bool.random() ? 1 : -1)
                if isDriftPathClear(x: x, y: y, radius: radius, slope: slope) { drift = slope; break }
            }
            if drift == nil { return .noRoom }
        }
        return .rock(GhostRun.Rock(courseX: x - ship.position.x + courseOffset, y: y, radius: rockRadius,
                                   isLarge: isLarge, spin: spin, outline: outline, drift: drift))
    }

    /// Whether any point of a high pass lies between the screen x values `from` and `to`.
    private func hasPass(from: CGFloat, to: CGFloat) -> Bool {
        segments.contains { $0.isPass && $0.x >= from && $0.x <= to }
    }

    /// Checks the whole flight of a drifting rock against the terrain. The terrain scrolls at speed 1 and the
    /// rock at `rockDriftSpeed`, so seen from the terrain the rock moves left by (rockDriftSpeed - 1) of the
    /// scrolled distance and up or down by slope * rockDriftSpeed of it.
    private func isDriftPathClear(x: CGFloat, y: CGFloat, radius: CGFloat, slope: CGFloat) -> Bool {
        let margin: CGFloat = 8
        let end = (x + radius + 20) / rockDriftSpeed
        var s: CGFloat = 0
        while s <= end {
            let px = x - (rockDriftSpeed - 1) * s
            let py = y + slope * rockDriftSpeed * s
            if hasPass(from: px - radius, to: px + radius) { return false }
            for dx in [-radius, 0, radius] {
                let t = terrain(at: px + dx)
                if py - radius < t.floorY + margin || py + radius > t.ceilY - margin { return false }
            }
            s += 16
        }
        return true
    }

    /// Part two: builds the rock's node from given values and adds it at screen position x.
    private func makeObstacle(_ rock: GhostRun.Rock, atX x: CGFloat, targetBeat: Int? = nil) {
        let isLarge = rock.isLarge
        let radius = isLarge ? rock.radius * shieldScale : rock.radius
        let rockPath = GameScene.closedPath(through: rock.outline)
        let node = SKShapeNode(path: rockPath)
        node.lineWidth = 5
        node.lineJoin = .miter
        node.miterLimit = 10
        if isLarge {
            // Orange/yellow shield line around the rock, like the ship's.
            var scale = CGAffineTransform(scaleX: shieldScale, y: shieldScale)
            let shieldNode = SKShapeNode(path: rockPath.copy(using: &scale) ?? rockPath)
            shieldNode.strokeColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 0.9)
            shieldNode.fillColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 0.12)
            shieldNode.lineWidth = 2
            shieldNode.lineJoin = .round
            shieldNode.zPosition = 0.2   // small, so it stays under the dark layer (z 3.5) in Blackout
            node.addChild(shieldNode)
        }
        // Warning mark in front of the rock while it is still on its way to the ship. Large rocks have it;
        // in COMET every rock has it, because a rock is on the screen for a very short time there.
        // Small rocks get no orange shield line.
        if isLarge || mode == .comet {
            let warning = SKLabelNode(text: "!")
            warning.name = "warning"
            warning.fontName = "AvenirNext-Heavy"
            warning.fontSize = 34
            warning.fontColor = UIColor(red: 1, green: 0.7, blue: 0.1, alpha: 1)
            warning.verticalAlignmentMode = .center
            warning.horizontalAlignmentMode = .center
            warning.zPosition = 0.3
            warning.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.25), .fadeAlpha(to: 1, duration: 0.25)])))
            node.addChild(warning)
        }
        node.zPosition = 3
        node.position = CGPoint(x: x, y: rock.y)
        addChild(node)
        obstacles.append(Obstacle(node: node, radius: radius, spin: rock.spin, driftY: rock.drift ?? 0, targetBeat: targetBeat))
    }

    /// Ghost race: the recorded rocks come back where and when they were, without a room check.
    /// When none are left, the beat planner takes over again.
    private func replayRecordedRocks() {
        guard let race = activeRace else { rocksHandedOver = true; return }
        let spawnDistance = size.width + rockSpawnOffset - ship.position.x
        while rockReplayIndex < race.rocks.count {
            let rock = race.rocks[rockReplayIndex]
            let ahead = rock.courseX - courseOffset
            guard ahead <= spawnDistance else { return }
            var placed = rock
            var x = ship.position.x + ahead
            if isVersusRun, let drift = rock.drift {
                // The frame can be late: the rock should have appeared exactly `spawnDistance` in front of the
                // ship. A drifting rock moves 1.6 times faster than the tunnel, so it has gone on from there.
                let late = spawnDistance - ahead
                x -= (rockDriftSpeed - 1) * late
                placed.y += drift * rockDriftSpeed * late
            }
            makeObstacle(placed, atX: x)
            rockReplayIndex += 1
        }
        // A seeded course has no more rocks after its last one: the beat planner does not take over.
        if isVersusRun { return }
        // All recorded rocks are out: plan the next ones from the even beat at or just before the music
        // position, and keep the first new rock at least one beat interval behind the last recorded one.
        rocksHandedOver = true
        minNewRockCourseX = race.rocks.last.map { $0.courseX + CGFloat(beatInterval) * speedValue }
        nextRockBeat = min(beatsPerLoop - 2, Int(musicTime / beatInterval) / 2 * 2)
        skipToReachableBeat(spawnDistance: spawnDistance)
    }

    private func updateObstacles(scrolled: CGFloat, dt: CGFloat) {
        for index in obstacles.indices {
            let obstacle = obstacles[index]
            let oldX = obstacle.node.position.x
            // Sprint: a rock on its way floats toward the ship at its own speed and arrives on its beat.
            // The music clock was already updated this frame. After the beat it moves with the tunnel.
            var remaining: TimeInterval = 0
            var onBeatPath = false
            if state == .playing, mode == .sprint, let beat = obstacle.targetBeat {
                remaining = timeUntilBeat(beat)
                onBeatPath = !hasBeatPassed(remaining) && remaining + TimeInterval(dt) > 0
            }
            if onBeatPath {
                let shipX = ship.position.x
                obstacle.node.position.x = shipX + (obstacle.node.position.x - shipX)
                    * CGFloat(remaining / (remaining + TimeInterval(dt)))
            } else {
                obstacle.node.position.x -= scrolled * (obstacle.driftY != 0 ? rockDriftSpeed : 1)
            }
            if obstacle.driftY != 0 {
                // One straight diagonal line: up or down by the distance the rock moved to the left.
                obstacle.node.position.y += obstacle.driftY * (oldX - obstacle.node.position.x)
            }
            obstacle.node.zRotation += obstacle.spin * dt
            if let warning = obstacle.node.childNode(withName: "warning") {
                // The "!" sits in front of the rock (towards the ship), upright whatever the rock's
                // rotation. While the rock is still off screen it waits at the right edge.
                let angle = obstacle.node.zRotation
                let rockX = obstacle.node.position.x
                let sceneX = min(rockX - obstacle.radius - 28, size.width - 30)
                let dx = sceneX - rockX
                warning.zRotation = -angle
                warning.position = CGPoint(x: dx * cos(angle), y: -dx * sin(angle))
                warning.isHidden = obstacle.node.position.x < ship.position.x
            }
        }
        var closeCallsPassed = 0   // CLOSE CALL: judged as a near miss, and the ship did not hit it
        var needlesPassed = 0      // THREAD THE NEEDLE: the same for the marked rocks
        obstacles.removeAll { obstacle in
            guard obstacle.node.position.x < -obstacle.radius - 20 else { return false }
            if obstacle.nearMiss { closeCallsPassed += 1 }
            if obstacle.needle { needlesPassed += 1 }
            obstacle.node.removeFromParent()
            return true
        }
        if closeCallsPassed > 0, state == .playing { countCloseCalls(closeCallsPassed) }
        if needlesPassed > 0, state == .playing { awardMedal(.threadTheNeedle) }
        // Spawn after the existing rocks moved, so a new rock is exactly where the beat plan put it.
        if state == .playing {
            if rocksHandedOver { spawnRockOnBeat() } else { replayRecordedRocks() }
        }
    }

    // MARK: - Missiles

    private func clearMissiles() {
        for missile in missiles {
            missile.warning.removeFromParent()
            missile.head.removeFromParent()
        }
        missiles.removeAll()
    }

    /// Picks a lane near the ship that is open ground-to-ceiling across the whole screen, and shows the warning.
    private func spawnMissileWarning() {
        var floorTop: CGFloat = 0
        var ceilBottom = size.height
        for x in stride(from: CGFloat(0), through: size.width + 200, by: 50) {
            let t = terrain(at: x)
            floorTop = max(floorTop, t.floorY)
            ceilBottom = min(ceilBottom, t.ceilY)
        }
        let low = floorTop + 30, high = ceilBottom - 30
        // No missile while a high pass is on the screen or coming (the same as having no open lane).
        guard low < high, !segments.contains(where: { $0.isPass }) else { missileTimer = 1; return }   // try again soon
        let y = min(max(ship.position.y + CGFloat.random(in: -70...70), low), high)
        showMissileWarning(atY: y, timeLeft: missileWarnTime)
    }

    /// Shows the warning for a missile in the lane at height `y`; it launches when `timeLeft` has run out.
    private func showMissileWarning(atY y: CGFloat, timeLeft: CGFloat) {
        let gold = UIColor(red: 1, green: 0.75, blue: 0.1, alpha: 1)

        let warning = SKNode()
        warning.zPosition = 3.7   // above the dark layer, so it shows in Blackout and Eclipse too
        let indicator = SKNode()
        indicator.position = CGPoint(x: size.width - 40, y: y)
        let ring = SKShapeNode(circleOfRadius: 17)
        ring.strokeColor = gold
        ring.lineWidth = 3
        indicator.addChild(ring)
        let mark = SKLabelNode(text: "!")
        mark.fontName = "AvenirNext-Heavy"
        mark.fontSize = 22
        mark.fontColor = gold
        mark.verticalAlignmentMode = .center
        mark.horizontalAlignmentMode = .center
        indicator.addChild(mark)
        let arrowPath = CGMutablePath()
        arrowPath.move(to: CGPoint(x: -30, y: 0))
        arrowPath.addLine(to: CGPoint(x: -150, y: 0))
        arrowPath.move(to: CGPoint(x: -140, y: 8))
        arrowPath.addLine(to: CGPoint(x: -150, y: 0))
        arrowPath.addLine(to: CGPoint(x: -140, y: -8))
        let arrow = SKShapeNode(path: arrowPath)
        arrow.strokeColor = .white
        arrow.lineWidth = 2
        indicator.addChild(arrow)
        indicator.run(.repeatForever(.sequence([.fadeAlpha(to: 0.35, duration: 0.2), .fadeAlpha(to: 1, duration: 0.2)])))
        warning.addChild(indicator)
        addChild(warning)

        // The missile itself: a white square with a soft glow, hidden until it launches.
        let head = SKSpriteNode(color: .white, size: CGSize(width: 22, height: 22))
        let glow = SKSpriteNode(texture: glowTexture, size: CGSize(width: 90, height: 90))
        glow.blendMode = .add
        glow.alpha = 0.6
        head.addChild(glow)
        head.zPosition = 3.6
        head.isHidden = true
        addChild(head)
        missiles.append(Missile(warning: warning, head: head, y: y, timeLeft: timeLeft))
    }

    private func updateMissiles(dt: CGFloat) {
        guard state == .playing else {
            if !missiles.isEmpty { clearMissiles() }   // crash, finish or reset: nothing stays
            return
        }
        // No missiles in Sprint (its rocks are timed to the beat) or while racing a ghost (it never met them).
        if mode != .sprint, activeRace == nil, runTime > 0 {
            missileTimer -= dt
            if missileTimer <= 0 {
                missileTimer = CGFloat.random(in: 8...13) * (1 - 0.4 * progress)
                spawnMissileWarning()
            }
        }

        // Seeded run: the warnings come from the list of the course (the same for all players).
        if isVersusRun, let course = versusCourse, runTime > 0 {
            while nextMissileIndex < course.missiles.count, CGFloat(course.missiles[nextMissileIndex].time) <= runTime {
                let planned = course.missiles[nextMissileIndex]
                nextMissileIndex += 1
                // A late frame must not make the warning longer.
                showMissileWarning(atY: CGFloat(planned.y), timeLeft: missileWarnTime - (runTime - CGFloat(planned.time)))
            }
        }

        let speed = max(1300, size.width * 1.7) * 1.2   // 20% faster than the first version
        let hitRadius: CGFloat = 12 + shipRadius * 0.8
        var index = 0
        while index < missiles.count {
            var missile = missiles[index]
            if !missile.flying {
                missile.timeLeft -= dt
                if missile.timeLeft <= 0 {
                    missile.flying = true
                    missile.warning.removeFromParent()
                    missile.head.position = CGPoint(x: size.width + 30, y: missile.y)
                    missile.head.isHidden = false
                }
                missiles[index] = missile
                index += 1
                continue
            }
            let oldX = missile.head.position.x
            let newX = oldX - speed * dt
            missile.head.position.x = newX
            missile.head.zRotation += 9 * dt
            spawnMissileTrail(at: missile.head.position)

            // The missile moves up to ~30 points a frame, so test the whole stretch it covered.
            if abs(missile.y - ship.position.y) < hitRadius,
               ship.position.x > newX - hitRadius, ship.position.x < oldX + hitRadius {
                // The missile is used up. The ship survives if it still has a shield.
                missile.head.removeFromParent()
                missiles.remove(at: index)
                awardMedal(.directHit, showMoment: false)   // on the result screen, not during the run
                hitByMissile()
                if state != .playing { clearMissiles(); return }
                continue
            }
            if newX < -40 {
                missile.head.removeFromParent()
                missiles.remove(at: index)
                // EVASION: it left the screen without a hit.
                missilesEvaded += 1
                if missilesEvaded >= MedalRules.evasionMissiles { awardMedal(.evasion) }
                continue
            }
            missiles[index] = missile
            index += 1
        }
    }

    /// One tumbling square that stays where the missile was and fades out.
    private func spawnMissileTrail(at point: CGPoint) {
        let side = CGFloat.random(in: 6...16)
        let piece = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
        piece.position = CGPoint(x: point.x + 10, y: point.y + CGFloat.random(in: -4...4))
        piece.zRotation = CGFloat.random(in: 0..<(.pi))
        piece.alpha = 0.6
        piece.zPosition = 3.55
        addChild(piece)
        piece.run(.sequence([
            .group([.fadeOut(withDuration: 0.5),
                    .rotate(byAngle: CGFloat.random(in: -2...2), duration: 0.5),
                    .scale(to: 0.3, duration: 0.5)]),
            .removeFromParent()
        ]))
    }

    // MARK: - Blackout light

    private func smoothstep(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    /// Light from the music alone: peaks on every even beat from 0 to 498 (none on beat 500),
    /// rises in `lightRiseTime` before the beat and falls in `lightFallTime` after it.
    private func beatLight() -> CGFloat {
        let period = 2 * beatInterval
        let duration = MusicPlayer.shared.gameTrackDuration
        let lastIndex = (beatsPerLoop - 2) / 2   // the last lit beat is 498
        let index = max(0, Int(musicTime / period))
        var value = 0.0
        if index <= lastIndex {
            let after = musicTime - Double(index) * period
            // After beat 498 the next light is beat 0 of the next loop, so the fade is longer.
            let fall = index == lastIndex ? lightLoopFallTime : lightFallTime
            if after < fall { value = 1 - smoothstep(after / fall) }
        }
        // Time until the next lit beat; after beat 498 that is beat 0 at the end of the loop.
        let nextTime = index + 1 <= lastIndex ? Double(index + 1) * period : duration
        let until = nextTime - musicTime
        if until < lightRiseTime { value = max(value, smoothstep(1 - until / lightRiseTime)) }
        return CGFloat(value)
    }

    /// Full light at the start of a run, fading linearly to nothing.
    private func startMinimumLight() -> CGFloat {
        if runTime <= lightStartHold { return 1 }
        if runTime >= lightStartEnd { return 0 }
        return 1 - (runTime - lightStartHold) / (lightStartEnd - lightStartHold)
    }

    /// Works out `light` for this frame and shows it on the dark layer. Normal mode and the
    /// ready state are always fully lit.
    private func updateLight(dt: CGFloat) {
        var value: CGFloat = 1
        if isBlackout {
            switch state {
            case .ready, .finished:
                break
            case .playing:
                let beat = Setting.flashes.isOn ? beatLight() : dimLightLevel
                value = max(startMinimumLight(), beat)
                crashLightFrom = value   // a crash in this frame starts from here
                crashLightTimer = 0
            case .crashed:
                // Light up so the player sees what was hit, and stay lit.
                crashLightTimer += dt
                value = crashLightFrom + (1 - crashLightFrom) * min(1, crashLightTimer / crashLightTime)
            }
        }
        light = value
        darkness.alpha = 1 - value
        darkness.isHidden = value >= 0.999
    }

    // MARK: - Eclipse light

    /// Shows or hides the dark layer, the beam and the glow. Only Eclipse shows them; a crashed ship has
    /// no glow and its beam fades out (see `crash`). Called when the mode changes, and from resetGame and startGame.
    private func updateEclipseVisibility() {
        let on = isEclipse
        let crashed = state == .crashed
        eclipseDark.isHidden = !on
        eclipseDark.alpha = backgroundStyle == .nightSky ? eclipseNightSkyDarkAlpha : eclipseDarkAlpha
        eclipseGlow.isHidden = !on || crashed
        for beam in eclipseBeams {
            beam.removeAllActions()
            beam.alpha = 1
            beam.isHidden = !on || crashed
        }
    }

    /// Every frame: the dark layer follows the background style; the beam and glow follow the ship.
    private func updateEclipse() {
        guard isEclipse else { return }
        eclipseDark.alpha = backgroundStyle == .nightSky ? eclipseNightSkyDarkAlpha : eclipseDarkAlpha
        guard state != .crashed else { return }
        let c = cos(ship.zRotation), s = sin(ship.zRotation)
        let nose = CGPoint(x: ship.position.x + eclipseNoseOffset * c, y: ship.position.y + eclipseNoseOffset * s)
        for beam in eclipseBeams {
            beam.position = nose
            beam.zRotation = eclipseBeamFollow * ship.zRotation
        }
        eclipseGlow.position = CGPoint(x: ship.position.x + eclipseGlowOffset * c,
                                       y: ship.position.y + eclipseGlowOffset * s)
    }

    // MARK: - Music clock and beats

    /// Keeps `musicTime` (position in the current loop of the song) in step with the game track.
    /// Runs in every state, so the time is already right when a run starts.
    private func updateMusicClock(dt: CGFloat) {
        let duration = MusicPlayer.shared.gameTrackDuration
        func wrapped(_ time: TimeInterval) -> TimeInterval {
            let t = time.truncatingRemainder(dividingBy: duration)
            return t < 0 ? t + duration : t
        }
        musicTime = wrapped(musicTime + TimeInterval(dt))
        // Music off: the clock simply runs on dt.
        guard let track = MusicPlayer.shared.gameTrackTime else { return }
        // Shortest difference, also across the loop point.
        var difference = track - musicTime
        if difference > duration / 2 { difference -= duration }
        if difference < -duration / 2 { difference += duration }
        if abs(difference) > musicSnapThreshold {
            musicTime = wrapped(track)
        } else {
            musicTime = wrapped(musicTime + difference * musicCorrection)
        }
    }

    /// Seconds from now until the given beat, also across the loop point (0 up to the song length).
    /// A result of more than half the song length means the beat has just passed.
    private func timeUntilBeat(_ beat: Int) -> TimeInterval {
        let time = Double(beat) * beatInterval - musicTime
        return time < 0 ? time + MusicPlayer.shared.gameTrackDuration : time
    }

    private func hasBeatPassed(_ timeUntil: TimeInterval) -> Bool {
        timeUntil > MusicPlayer.shared.gameTrackDuration / 2
    }

    /// The first beat that is a multiple of `step` and at least `seconds` away.
    private func firstBeat(multipleOf step: Int, atLeast seconds: TimeInterval) -> Int {
        var best = 0
        var bestTime = TimeInterval.greatestFiniteMagnitude
        for beat in stride(from: 0, to: beatsPerLoop, by: step) {
            let time = timeUntilBeat(beat)
            if time >= seconds, !hasBeatPassed(time), time < bestTime {
                best = beat
                bestTime = time
            }
        }
        return best
    }

    /// Distance in points that the tunnel scrolls from the start of the run until `time` seconds in
    /// (the area under `speed(at:)`, using the same breakpoints).
    private func distanceScrolled(upTo time: CGFloat) -> CGFloat {
        CGFloat(speedProfile.distance(upTo: Double(time)))
    }

    /// Distance the tunnel scrolls during the next `seconds` of the run.
    private func distanceScrolled(over seconds: TimeInterval) -> CGFloat {
        distanceScrolled(upTo: runTime + CGFloat(seconds)) - distanceScrolled(upTo: runTime)
    }

    /// How many beats until the rock after the one that was just placed on `placedBeat`.
    /// All rocks are on even beats, except the second rock of a pair (FORSAKEN) on the odd beat after one.
    private func rockBeatGap(placedBeat: Int) -> Int {
        // After the second rock of a pair: one beat, so the sequence is back on an even beat.
        if placedBeat % 2 != 0 { return 1 }
        let t = tuning
        // A pair is possible from midSpeedTime on. Chance 0 (the other levels) rolls nothing.
        let pairChance = runTime < midSpeedTime ? 0 : (progress < lateProgress ? t.pairMid : t.pairLate)
        if pairChance > 0, CGFloat.random(in: 0..<1) < pairChance { return 1 }
        let roll = CGFloat.random(in: 0..<1)
        if runTime < midSpeedTime { return roll < t.fourBeatEarly ? 4 : 2 }
        if progress < lateProgress { return roll < t.twoBeatMid ? 2 : 4 }
        return roll < t.twoBeatLate ? 2 : 4
    }

    /// Moves `nextRockBeat` to the next even beat that is still ahead and far enough away
    /// to appear off screen. Always gives an even beat: from an odd beat it starts at the even beat before it.
    private func skipToReachableBeat(spawnDistance: CGFloat) {
        var beat = nextRockBeat - nextRockBeat % 2
        for _ in 0..<(beatsPerLoop / 2) {
            beat = (beat + 2) % beatsPerLoop
            let time = timeUntilBeat(beat)
            let scrolled = distanceScrolled(over: time)
            if !hasBeatPassed(time), scrolled > spawnDistance {
                // After a ghost race's recorded rocks: stay clear of the last one.
                if let minimum = minNewRockCourseX, courseOffset + scrolled < minimum { continue }
                nextRockBeat = beat
                return
            }
        }
        nextRockBeat = firstBeat(multipleOf: 2, atLeast: firstRockMinSeconds)
    }

    /// Spawns the next rock once its beat is close enough that it starts just off screen,
    /// placed so that it reaches the ship exactly on the beat.
    private func spawnRockOnBeat() {
        let spawnDistance = size.width + rockSpawnOffset - ship.position.x
        let time = timeUntilBeat(nextRockBeat)
        if hasBeatPassed(time) {
            pendingDrift = nil
            skipToReachableBeat(spawnDistance: spawnDistance)
            return
        }
        let rockDistance = distanceScrolled(over: time)
        // A drifting rock is faster, so it starts further away to still reach the ship on its beat.
        // Not in Sprint, where rocks already move on their own.
        let drifting = pendingDrift ?? (mode != .sprint
            && CGFloat.random(in: 0..<1) < rockDriftChance * (1 + progress))
        pendingDrift = drifting
        let x = ship.position.x + rockDistance * (drifting ? rockDriftSpeed : 1)
        guard x - ship.position.x <= spawnDistance else { return }
        pendingDrift = nil
        // A rock on an odd beat is the second rock of a pair: always small.
        let placedBeat = nextRockBeat
        switch planObstacle(atX: x, forceSmall: placedBeat % 2 != 0, drifting: drifting) {
        case .rock(let rock):
            if recording != nil {
                if recording?.firstRockTime == nil, recording?.rocks.isEmpty == true {
                    recording?.firstRockTime = Double(runTime) + time
                }
                recording?.rocks.append(rock)
            }
            makeObstacle(rock, atX: x, targetBeat: mode == .sprint ? nextRockBeat : nil)
            minNewRockCourseX = nil
            nextRockBeat = (placedBeat + rockBeatGap(placedBeat: placedBeat)) % beatsPerLoop
        case .noRoom:
            // No room on an odd beat: the next beat (even), not two beats on.
            nextRockBeat = (placedBeat + (placedBeat % 2 != 0 ? 1 : 2)) % beatsPerLoop
        case .onScreen: skipToReachableBeat(spawnDistance: spawnDistance)
        }
    }

    /// The drawn look of one edge point (h = floorH or ceilH), worked out from its two neighbors.
    private func edgeLook(h: CGFloat, prev: CGFloat, next: CGFloat, cut: CGFloat, shift: CGFloat) -> EdgeLook {
        if h <= 1 { return EdgeLook(height: h, dx: 0, isTip: false) }                    // off the screen: unchanged
        if h >= (prev + next) / 2 { return EdgeLook(height: h - WallLook.tipLower, dx: 0, isTip: true) }
        let want = size.height * (WallLook.valleyBase + WallLook.valleySpread * cut)
        let depth = min(want, WallLook.valleyMaxFraction * h)
        return EdgeLook(height: h - depth, dx: WallLook.valleyShift * shift * depth / want, isTip: false)
    }

    /// The extra notch between a tip and the next tip: (x offset from the first point, height).
    private func notchPoint(h1: CGFloat, h2: CGFloat, cut: CGFloat, shift: CGFloat) -> CGPoint {
        let low = min(h1, h2)
        let depth = min(size.height * (WallLook.notchBase + WallLook.notchSpread * cut), WallLook.valleyMaxFraction * low)
        return CGPoint(x: segmentSpacing / 2 + WallLook.notchShift * shift, y: low - depth)
    }

    /// Fills in the sharp look of every point that has both neighbors and has no result yet. Done once per point,
    /// so a wall does not change its shape when the first segment is removed.
    private func updateWallLooks() {
        guard segments.count >= 3 else { return }
        for i in 1..<(segments.count - 1) {
            let a = segments[i - 1], b = segments[i], c = segments[i + 1]
            if b.floorLook == nil {
                segments[i].floorLook = edgeLook(h: b.floorH, prev: a.floorH, next: c.floorH, cut: b.floorCut, shift: b.floorShift)
            }
            if b.ceilLook == nil {
                segments[i].ceilLook = edgeLook(h: b.ceilH, prev: a.ceilH, next: c.ceilH, cut: b.ceilCut, shift: b.ceilShift)
            }
        }
        for i in 1..<(segments.count - 2) {
            let b = segments[i], c = segments[i + 1]
            if var look = b.floorLook, !look.notchDone, let next = c.floorLook {
                if look.isTip && next.isTip {
                    look.notch = notchPoint(h1: b.floorH, h2: c.floorH, cut: b.floorCut, shift: b.floorShift)
                }
                look.notchDone = true
                segments[i].floorLook = look
            }
            if var look = b.ceilLook, !look.notchDone, let next = c.ceilLook {
                if look.isTip && next.isTip {
                    look.notch = notchPoint(h1: b.ceilH, h2: c.ceilH, cut: b.ceilCut, shift: b.ceilShift)
                }
                look.notchDone = true
                segments[i].ceilLook = look
            }
        }
    }

    private func rebuildWalls() {
        guard let first = segments.first, let last = segments.last else { return }
        let top = CGMutablePath()
        let bottom = CGMutablePath()

        if sharpEdgesShown {
            updateWallLooks()
            // Start left of the first point, at the height of its drawn point: a valley can move to the right.
            let startX = first.x - WallLook.leftExtension
            let firstTop = size.height - (first.ceilLook?.height ?? first.ceilH)
            let firstBottom = first.floorLook?.height ?? first.floorH
            top.move(to: CGPoint(x: startX, y: size.height + 60))
            top.addLine(to: CGPoint(x: startX, y: firstTop))
            bottom.move(to: CGPoint(x: startX, y: -60))
            bottom.addLine(to: CGPoint(x: startX, y: firstBottom))
            for s in segments {
                // A point without a result yet is drawn at its normal position.
                let c = s.ceilLook, f = s.floorLook
                top.addLine(to: CGPoint(x: s.x + (c?.dx ?? 0), y: size.height - (c?.height ?? s.ceilH)))
                if let n = c?.notch { top.addLine(to: CGPoint(x: s.x + n.x, y: size.height - n.y)) }
                bottom.addLine(to: CGPoint(x: s.x + (f?.dx ?? 0), y: f?.height ?? s.floorH))
                if let n = f?.notch { bottom.addLine(to: CGPoint(x: s.x + n.x, y: n.y)) }
            }
        } else {
            top.move(to: CGPoint(x: first.x, y: size.height + 60))
            bottom.move(to: CGPoint(x: first.x, y: -60))
            for s in segments {
                let t = CGPoint(x: s.x, y: size.height - s.ceilH)
                let b = CGPoint(x: s.x, y: s.floorH)
                top.addLine(to: t)
                bottom.addLine(to: b)
            }
        }
        top.addLine(to: CGPoint(x: last.x, y: size.height + 60))
        bottom.addLine(to: CGPoint(x: last.x, y: -60))
        top.closeSubpath()
        bottom.closeSubpath()

        topWall.path = top
        bottomWall.path = bottom
    }

    // MARK: - Parallax landscape

    /// Builds the background: faded ridges along the top and bottom (far to near), drifting
    /// squares and soft diagonal light beams. Each ridge repeats seamlessly, so it scrolls forever.
    private func buildLandscape() {
        for layer in parallaxLayers { layer.node.removeFromParent() }
        parallaxLayers.removeAll()
        for drifter in drifters { drifter.node.removeFromParent() }
        drifters.removeAll()
        sunLight?.removeFromParent()
        sunLight = nil
        sunNode = nil
        solarEclipseNode = nil   // the parent is a drifter and was removed above; the parts go with it
        solarEclipseOuter = nil
        solarEclipseInner = nil
        solarEclipseMoon = nil
        solarEclipseDiamond = nil
        ringNode?.removeFromParent()      // not a drifter: its sprites and stars go with it
        ringNode = nil
        ringSprites.removeAll()
        ringCenterStar = nil
        antaresNode?.removeFromParent()   // not a drifter: its shapes and gas discs go with it
        antaresNode = nil
        antaresGas.removeAll()
        antaresBlobs.removeAll()
        antaresWasHidden = true
        moonNode = nil   // the disc is a drifter and was removed above; its light part goes with it
        moonLight = nil
        backgroundStyle = BackgroundStyle.current
        squaresShown = BackgroundStyle.showsSquares
        sharpEdgesShown = BackgroundStyle.hasSharpEdges
        sunShown = BackgroundElement.sun.isShown
        antaresShown = BackgroundElement.antares.isShown
        ringNebulaShown = BackgroundElement.ringNebula.isShown
        solarEclipseShown = BackgroundElement.solarEclipse.isShown
        moonShown = BackgroundElement.moon.isShown
        mothershipShown = BackgroundElement.mothership.isShown
        for line in speedLines { line.isHidden = backgroundStyle != .classic }

        // (speed factor, vertical factor, ridge height, brightness, wave counts)
        let specs: [(CGFloat, CGFloat, CGFloat, CGFloat, [Int])]
        var peakDistances: [CGFloat] = []   // average distance between two peaks per layer (sharp ridges); CALM has none
        switch backgroundStyle {
        case .classic:
            specs = [
                (0.10, 0.03, 0.34, 0.345, [2, 5, 11]),
                (0.22, 0.06, 0.28, 0.325, [3, 7, 17]),
                (0.38, 0.10, 0.22, 0.30, [4, 9, 23])
            ]
            peakDistances = [52, 64, 66]
        case .calm:
            // Two layers of low, smooth rolling hills.
            specs = [
                (0.08, 0.02, 0.24, 0.30, [1, 2, 3]),
                (0.16, 0.04, 0.17, 0.24, [2, 3, 5])
            ]
        case .nightSky:
            // Dark, sharp peaks that stand out against the sky like silhouettes.
            specs = [
                (0.06, 0.02, 0.36, 0.11, [2, 6, 13, 29]),
                (0.14, 0.04, 0.26, 0.07, [3, 8, 19, 37])
            ]
            peakDistances = [50, 66]
        }
        for isTop in [true, false] {
            for (index, spec) in specs.enumerated() {
                let node = SKShapeNode()
                node.lineWidth = 0
                node.strokeColor = .clear
                // Both looks of the ridge come from the same phases.
                let phases = spec.4.map { _ in CGFloat.random(in: 0..<(2 * .pi)) }
                let oldPath = ridgePath(isTop: isTop, height: size.height * spec.2, waves: spec.4, phases: phases,
                                        jagged: backgroundStyle != .calm)
                let sharpPath = peakDistances.isEmpty ? oldPath
                    : ridgePath(isTop: isTop, height: size.height * spec.2, waves: spec.4, phases: phases,
                                jagged: true, peakDistance: peakDistances[index])
                node.path = sharpEdgesShown ? sharpPath : oldPath
                // Behind the terrain (z 1); nearer layers are drawn later.
                node.zPosition = -0.5 + CGFloat(index) * 0.1
                addChild(node)
                parallaxLayers.append(ParallaxLayer(node: node, speedFactor: spec.0,
                                                    verticalFactor: spec.1, brightness: spec.3,
                                                    sharpPath: sharpPath, oldPath: oldPath))
            }
        }

        buildMothership()
        buildSun()
        buildRingNebula()
        buildAntares()
        buildMoon()
        buildSolarEclipse()

        if backgroundStyle == .calm { return }

        if backgroundStyle == .nightSky {
            // A big, soft moon glow low in the sky; it barely moves.
            let moon = SKSpriteNode(texture: glowTexture, size: CGSize(width: size.height * 1.1, height: size.height * 1.1))
            moon.color = UIColor(hue: 0.62, saturation: 0.25, brightness: 1, alpha: 1)
            moon.colorBlendFactor = 1
            moon.alpha = 0.22
            moon.blendMode = .add
            moon.zPosition = -0.95
            moon.position = CGPoint(x: size.width * 0.7, y: size.height * 0.62)
            addChild(moon)
            drifters.append(Drifter(node: moon, speedFactor: 0.01, baseY: moon.position.y, verticalFactor: 0))

            // Tiny stars, very slow, each twinkling on its own rhythm.
            for _ in 0..<45 {
                let side = CGFloat.random(in: 1.5...3.5)
                let star = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
                star.alpha = CGFloat.random(in: 0.3...0.8)
                star.zPosition = -0.8
                let y = CGFloat.random(in: 0...size.height)
                star.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: y)
                star.run(.repeatForever(.sequence([
                    .fadeAlpha(to: 0.15, duration: Double.random(in: 1.2...3)),
                    .fadeAlpha(to: 0.8, duration: Double.random(in: 1.2...3))
                ])))
                addChild(star)
                let factor = 0.02 + 0.08 * side / 3.5
                drifters.append(Drifter(node: star, speedFactor: factor, baseY: y, verticalFactor: factor * 0.3))
            }
            return
        }

        // A big pale crescent, very slow, like a huge planet ring far behind everything.
        let crescent = SKSpriteNode(texture: GameScene.makeCrescentTexture(), size: CGSize(width: size.height * 2.4, height: size.height * 2.4))
        crescent.alpha = 0.11
        crescent.zPosition = -0.95
        crescent.position = CGPoint(x: size.width * CGFloat.random(in: 0.2...0.6), y: size.height * 0.75)
        addChild(crescent)
        drifters.append(Drifter(node: crescent, speedFactor: 0.03, baseY: crescent.position.y, verticalFactor: 0.01))

        // Tilted pale slabs: wide, faint and very slow.
        for _ in 0..<2 {
            let beam = SKSpriteNode(color: .white, size: CGSize(width: size.width * CGFloat.random(in: 0.12...0.2),
                                                                  height: size.height * 2.5))
            beam.zRotation = 0.55
            beam.alpha = CGFloat.random(in: 0.05...0.09)
            beam.zPosition = -0.9
            beam.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: size.height / 2)
            addChild(beam)
            drifters.append(Drifter(node: beam, speedFactor: 0.04, baseY: size.height / 2, verticalFactor: 0))
        }

        // Drifting squares and diamonds: bigger ones are "closer", so they move faster.
        for _ in 0..<26 {
            let side = CGFloat.random(in: 6...30)
            let square = SKSpriteNode(color: .white, size: CGSize(width: side, height: side))
            square.zRotation = Bool.random() ? 0 : .pi / 4
            square.alpha = 0.08 + 0.22 * side / 30
            square.zPosition = -0.8
            let y = CGFloat.random(in: 0...size.height)
            square.position = CGPoint(x: CGFloat.random(in: 0...size.width), y: y)
            square.isHidden = !squaresShown
            addChild(square)
            let factor = 0.12 + 0.5 * side / 30
            drifters.append(Drifter(node: square, speedFactor: factor, baseY: y, verticalFactor: factor * 0.3, isSquare: true))
        }
    }

    /// A flat white disc, drawn at `diameter` points with the scale of the device, so the edge is sharp.
    private static func makeDiscTexture(diameter: CGFloat) -> SKTexture {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: diameter, height: diameter), format: format).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: diameter, height: diameter)).fill()
        }
        return SKTexture(image: image)
    }

    // MARK: - Ring Nebula

    /// The nebula: a tilted, squashed disc with five turning sprites (four bands of threads and the small squares),
    /// and a few stars that do not turn. Always created; the textures are drawn the first time it is shown.
    /// No random numbers (see `RingNebulaArt`).
    private func buildRingNebula() {
        let h = size.height
        let node = SKNode()
        node.zPosition = ringNebulaZ
        node.isHidden = true

        // The parent makes the ellipse, so a turning sprite follows it.
        let disc = SKNode()
        disc.zRotation = ringNebulaTilt
        disc.yScale = ringNebulaSquash
        node.addChild(disc)
        for (index, side) in RingNebulaArt.spriteSides.enumerated() {
            let sprite = SKSpriteNode(color: .clear, size: CGSize(width: CGFloat(side) * h, height: CGFloat(side) * h))
            sprite.zPosition = 0.001 * CGFloat(index)
            disc.addChild(sprite)
            ringSprites.append(sprite)
        }

        // A soft light behind the star in the middle, then the stars (white, 8 points, the first one straight up).
        let glow = SKSpriteNode(texture: glowTexture, size: CGSize(width: 0.10 * h, height: 0.10 * h))
        glow.color = UIColor(red: 0.75, green: 0.90, blue: 0.95, alpha: 1)
        glow.colorBlendFactor = 1
        glow.alpha = 0.35
        glow.zPosition = 0.005
        node.addChild(glow)
        for (index, star) in RingNebulaArt.stars.enumerated() {
            let radius = CGFloat(star.radius) * h
            let path = CGMutablePath()
            for k in 0..<8 {
                let angle = CGFloat.pi / 2 + CGFloat(k) * CGFloat.pi / 4
                let r = k % 2 == 0 ? radius : 0.22 * radius
                let point = CGPoint(x: r * cos(angle), y: r * sin(angle))
                if k == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            let shape = SKShapeNode(path: path)
            shape.fillColor = .white
            shape.strokeColor = .clear
            shape.lineWidth = 0
            shape.alpha = CGFloat(star.alpha)
            shape.position = CGPoint(x: CGFloat(star.x) * h, y: CGFloat(star.y) * h)
            shape.zPosition = 0.006
            node.addChild(shape)
            if index == 0 { ringCenterStar = shape }
        }
        addChild(node)
        ringNode = node
        if ringNebulaShown { prepareRingNebula() }
    }

    /// Draws the five textures the first time (and again when H changes) and gives them to the sprites.
    private func prepareRingNebula() {
        guard size.height > 1, ringSprites.count == 5 else { return }
        let textures = RingNebulaArt.textures(height: size.height)
        for (sprite, texture) in zip(ringSprites, textures) { sprite.texture = texture }
    }

    /// The position comes only from the distance (D = the points to the place), so there is no timer. Sets
    /// `ringNebulaNear` for the colors of the sky and `ringNebulaCover` for the edge of the ship.
    private func updateRingNebula(scrolled: CGFloat) {
        ringNebulaCover = 0
        guard let node = ringNode, ringSprites.count == 5 else { ringNebulaNear = 0; return }
        func hide() {
            node.isHidden = true
            ringNebulaNear = 0
        }
        guard ringNebulaShown, mode != .sprint else {
            ringNebulaPreviewD = nil
            hide()
            return
        }
        let d: CGFloat
        if state == .ready {
            // Only the preview (the toggle was just turned on) shows the nebula in this state.
            guard let preview = ringNebulaPreviewD else { hide(); return }
            d = preview - scrolled
            ringNebulaPreviewD = d
        } else {
            ringNebulaPreviewD = nil
            guard let ly = journeyPlaces.first(where: { $0.name == "RING NEBULA" })?.lightYears else { hide(); return }
            d = (CGFloat(mode.meters(forLightYears: ly)) - distance) * metersPerPoint
        }

        let w = size.width, h = size.height
        let x = ringNebulaX * w + ringNebulaSpeed * d
        let y = ringNebulaY * h - ringNebulaVerticalFactor * (ship.position.y - h / 2)
        let scale = 1 + 0.35 * (0.62 - x / w)
        let time = -d / 900 + 12   // the slow turning; it stops in a pause, because the scroll stops

        // The sky is ready before the nebula comes in.
        func f(_ v: CGFloat) -> CGFloat {
            let c = min(max(v, 0), 1)
            return c * c * (3 - 2 * c)
        }
        ringNebulaNear = f((w + 1.1 * h - x) / (0.6 * h)) * f((x + 1.25 * h) / (0.6 * h))
        if let preview = ringNebulaPreviewD, preview < 0, ringNebulaNear == 0, x < w / 2 {
            ringNebulaPreviewD = nil   // the preview has passed on the left side
        }

        let hidden = x > w + 0.6 * h || x < -0.75 * h
        node.isHidden = hidden
        if hidden { return }
        node.position = CGPoint(x: x, y: y)
        node.setScale(scale)
        for (sprite, turn) in zip(ringSprites, RingNebulaArt.turns) { sprite.zRotation = CGFloat(turn) * time }
        ringCenterStar?.setScale(1 + 0.12 * sin(1.8 * time))

        // The milestone and medal texts in the middle stay readable.
        let text = middleTextStrength() * min(max((0.45 * h * scale + 190 - abs(x - w / 2)) / 40, 0), 1)
        node.alpha = 1 - 0.55 * text

        // The ship is white and the ring is bright: a dark edge on the ship in front of the ring.
        var vx = (ship.position.x - x) / (scale * h)
        var vy = (ship.position.y - y) / (scale * h)
        let c = cos(ringNebulaTilt), s = sin(ringNebulaTilt)
        (vx, vy) = (vx * c + vy * s, -vx * s + vy * c)   // turned by -28 degrees
        vy /= ringNebulaSquash
        let rho = (vx * vx + vy * vy).squareRoot() / 0.24
        func clamp01(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        ringNebulaCover = 0.8 * clamp01((rho - 0.65) / 0.15) * clamp01((1.4 - rho) / 0.15) * node.alpha
    }

    // MARK: - Antares

    /// The star: one sprite with one flat-color texture, two gas discs, a small blue companion and nine shapes that
    /// move (see `updateAntares`). Always created; the toggle only hides it. No random numbers.
    private func buildAntares() {
        let h = size.height
        let r = h * antaresDiameter / 2
        let side = 2.1 * r   // a little larger than the star, so the edge is not cut

        let star = SKSpriteNode(texture: GameScene.makeAntaresTexture(radius: r), size: CGSize(width: side, height: side))
        star.zPosition = antaresZ
        star.isHidden = true
        star.position = CGPoint(x: size.width * antaresMiddleX, y: h * antaresCenterY)
        addChild(star)

        // Gas around the star (the diameters are fractions of the star's diameter).
        let gasColor = UIColor(hue: 0.02, saturation: 0.75, brightness: 0.85, alpha: 1)
        for (fraction, alpha, z) in [(1.38, 0.10, -0.002), (1.19, 0.16, -0.001)] as [(CGFloat, CGFloat, CGFloat)] {
            let diameter = 2 * r * fraction
            let gas = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: diameter), size: CGSize(width: diameter, height: diameter))
            gas.color = gasColor
            gas.colorBlendFactor = 1
            gas.alpha = alpha
            gas.zPosition = z
            star.addChild(gas)
            antaresGas.append(gas)
        }

        // Antares B: a small blue companion.
        let bDiameter = 0.044 * h
        let companion = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: bDiameter), size: CGSize(width: bDiameter, height: bDiameter))
        companion.color = UIColor(red: 0.80, green: 0.88, blue: 1.0, alpha: 1)
        companion.colorBlendFactor = 1
        companion.position = CGPoint(x: 1.20 * r, y: 0.42 * r)
        companion.zPosition = 0.001
        star.addChild(companion)

        // The nine shapes: (x, y, rx, ry, p, heading, spin). 1-5 dark, 6-9 light.
        let table: [(Double, Double, Double, Double, Double, Double, Double)] = [
            (-0.34, 0.38, 0.26, 0.18, 0.4, -0.6, 0.020), (-0.50, -0.10, 0.15, 0.21, 1.9, 0.9, -0.025),
            (0.08, -0.50, 0.29, 0.14, 3.1, 1.2, 0.015), (0.50, 0.10, 0.12, 0.18, 4.4, 3.6, -0.020),
            (0.02, 0.06, 0.11, 0.09, 2.6, 5.2, 0.035),
            (0.26, 0.42, 0.23, 0.15, 5.2, 4.2, -0.015), (-0.14, -0.18, 0.20, 0.13, 0.9, 0.4, 0.022),
            (0.44, -0.28, 0.17, 0.12, 2.2, 1.9, -0.028), (-0.10, 0.60, 0.09, 0.11, 3.7, 4.9, 0.030)
        ]
        let dark = UIColor(hue: 0.008, saturation: 0.82, brightness: 0.62, alpha: 1)
        let light = UIColor(hue: 0.050, saturation: 0.72, brightness: 0.86, alpha: 1)
        antaresBlobs = table.enumerated().map { index, t in
            let node = SKShapeNode()
            node.lineWidth = 0
            node.strokeColor = .clear
            node.fillColor = index < 5 ? dark : light
            node.alpha = index < 5 ? 0.40 : 0.34
            node.zPosition = 0.0001 * CGFloat(index + 1)
            // Their coordinates start at the center of the innermost circle, (-0.03, 0.04) in the star.
            node.position = CGPoint(x: -0.03 * r, y: 0.04 * r)
            star.addChild(node)
            return AntaresBlob(start: SIMD2(t.0, t.1), c: SIMD2(t.0, t.1), v: SIMD2(cos(t.5), sin(t.5)) * antaresBlobSpeed, angle: 0,
                               rx: t.2, ry: t.3, p: t.4, heading: t.5, spin: t.6, radius: (t.2 * t.3).squareRoot(), node: node)
        }
        antaresNode = star
        antaresWasHidden = true
    }

    /// The star's texture: three flat shapes (the outline is not a perfect circle), drawn at the scale of the device.
    /// Units of r, center (0, 0), y up.
    private static func makeAntaresTexture(radius r: CGFloat) -> SKTexture {
        let side = 2.1 * r
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let ctx = context.cgContext
            ctx.translateBy(x: side / 2, y: side / 2)
            ctx.scaleBy(x: 1, y: -1)   // y up
            func outline(_ q: CGFloat, center: CGPoint) -> CGPath {
                let path = CGMutablePath()
                for i in 0..<180 {
                    let a = 2 * CGFloat.pi * CGFloat(i) / 180
                    let d = q * (1 + 0.009 * sin(5 * a + 1) + 0.006 * sin(8 * a + 2.2)) * r
                    let p = CGPoint(x: center.x * r + d * cos(a), y: center.y * r + d * sin(a))
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                path.closeSubpath()
                return path
            }
            ctx.addPath(outline(1.00, center: .zero))
            ctx.setFillColor(UIColor(hue: 0.012, saturation: 0.82, brightness: 0.60, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.addPath(outline(1.00, center: .zero))
            ctx.clip()   // all that follows stays inside the star
            ctx.addPath(outline(0.92, center: .zero))
            ctx.setFillColor(UIColor(hue: 0.020, saturation: 0.80, brightness: 0.72, alpha: 1).cgColor)
            ctx.fillPath()
            ctx.addPath(outline(0.76, center: CGPoint(x: -0.03, y: 0.04)))
            ctx.setFillColor(UIColor(hue: 0.032, saturation: 0.77, brightness: 0.79, alpha: 1).cgColor)
            ctx.fillPath()
        }
        return SKTexture(image: image)
    }

    /// The position comes from the distance (not the scroll), so the star is in the middle when the ship crosses the
    /// dotted line of the place. Also sets `antaresNear` for updateColors, and moves the shapes.
    private func updateAntares(dt: CGFloat) {
        guard let star = antaresNode else { antaresNear = 0; return }
        let w = size.width, h = size.height
        let r = h * antaresDiameter / 2
        guard antaresShown, let ly = journeyPlaces.first(where: { $0.name == "ANTARES" })?.lightYears else {
            star.isHidden = true
            antaresNear = 0
            antaresWasHidden = true
            return
        }
        let place = CGFloat(mode.meters(forLightYears: ly))
        let x = w * (antaresMiddleX + antaresPerMeter * (place - distance))
        let y = antaresCenterY * h - (ship.position.y - h / 2) * antaresVerticalFactor
        star.position = CGPoint(x: x, y: y)

        let gasScale = 1 + antaresGasPulse * sin(antaresGasRate * distance)
        for gas in antaresGas { gas.setScale(gasScale) }

        // How red the world is: 0 far away, 1 when the star is in the middle (smooth).
        var near = max(0, min(1, (w + r - x) / (0.5 * w), (x + r) / (0.5 * w)))
        near = near * near * (3 - 2 * near)
        antaresNear = near

        let hidden = x > w + 1.4 * r || x < -1.4 * r
        star.isHidden = hidden
        if hidden {
            antaresWasHidden = true
            return
        }
        if antaresWasHidden {
            antaresWasHidden = false
            for i in antaresBlobs.indices {
                let t = antaresBlobs[i]
                antaresBlobs[i].c = t.start
                antaresBlobs[i].v = SIMD2(cos(t.heading), sin(t.heading)) * antaresBlobSpeed
                antaresBlobs[i].angle = 0
            }
        }
        stepAntaresBlobs(dt: Double(dt), r: Double(r))
    }

    /// One step of the small simulation (shapes push each other and the edge), then new outlines.
    private func stepAntaresBlobs(dt: Double, r: Double) {
        let n = antaresBlobs.count
        let speed = antaresBlobSpeed, push = antaresBlobPush
        func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
        func dot(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { a.x * b.x + a.y * b.y }

        var acceleration = [SIMD2<Double>](repeating: .zero, count: n)
        for i in 0..<n {
            let a = antaresBlobs[i]
            for j in 0..<n where j != i {
                let b = antaresBlobs[j]
                let delta = a.c - b.c
                let d = max(0.001, length(delta))
                let o = 0.95 * (a.radius + b.radius) - d
                if o > 0 {
                    // A large shape moves a small shape more than the other way round.
                    let rb2: Double = b.radius * b.radius
                    let ra2: Double = a.radius * a.radius
                    let strength: Double = push * o * 2 * rb2 / (ra2 + rb2)
                    acceleration[i] += delta / d * strength
                }
            }
            let distance = max(0.001, length(a.c))
            let o = distance + a.radius - antaresBlobEdge
            if o > 0 { acceleration[i] += a.c / distance * (-2 * push * o) }
        }
        for i in 0..<n {
            antaresBlobs[i].v += acceleration[i] * dt
            let now = max(0.0001, length(antaresBlobs[i].v))
            antaresBlobs[i].v = antaresBlobs[i].v * (1 + (speed / now - 1) * min(1, 0.8 * dt))
            antaresBlobs[i].c += antaresBlobs[i].v * dt
            antaresBlobs[i].angle += antaresBlobs[i].spin * dt
        }

        // New outlines: 18 corners, shortened so no shape overlaps another or leaves the circle.
        let corners = 18
        for i in 0..<n {
            let a = antaresBlobs[i]
            let path = CGMutablePath()
            for k in 0..<corners {
                let t = 2 * Double.pi * Double(k) / Double(corners)
                let f = 1 + 0.14 * sin(3 * t + a.p) + 0.08 * sin(5 * t + 2 * a.p)
                let px = a.rx * f * cos(t), py = a.ry * f * sin(t)
                let cosA = cos(a.angle), sinA = sin(a.angle)
                let corner = SIMD2(px * cosA - py * sinA, px * sinA + py * cosA)
                var l = max(0.0001, length(corner))
                let u = corner / l
                for j in 0..<n where j != i {
                    let b = antaresBlobs[j]
                    let delta = b.c - a.c
                    let d = max(0.001, length(delta))
                    let direction = delta / d
                    let h = max(0.01, (d * d + a.radius * a.radius - b.radius * b.radius) / (2 * d) - antaresBlobGap / 2)
                    let facing = dot(u, direction)
                    if facing > 0 { l = min(l, h / facing) }
                }
                let b = dot(a.c, u)
                l = min(l, -b + (max(0, b * b - dot(a.c, a.c) + antaresBlobEdge * antaresBlobEdge)).squareRoot())
                let point = a.c + u * l
                let p = CGPoint(x: point.x * r, y: point.y * r)
                if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            a.node.path = path
        }
    }

    // MARK: - Mothership

    /// The four sprites (three wall panels, one exit piece). Not drifters, because they must not come back. They keep
    /// no position of their own: `updateMothership` places them from `mothershipHullX`. No random numbers.
    private func buildMothership() {
        for sprite in mothershipPanels { sprite.removeFromParent() }
        mothershipExit?.removeFromParent()
        mothershipPanels.removeAll()
        let night = backgroundStyle == .nightSky
        func makeSprite() -> SKSpriteNode {
            let sprite = SKSpriteNode()
            sprite.anchorPoint = .zero
            sprite.zPosition = mothershipZ
            if night {
                sprite.color = UIColor(white: 0.5, alpha: 1)   // darker in the night background
                sprite.colorBlendFactor = 1
            } else {
                sprite.colorBlendFactor = 0
            }
            sprite.isHidden = !mothershipShown || mothershipGone
            addChild(sprite)
            return sprite
        }
        for _ in 0..<3 { mothershipPanels.append(makeSprite()) }
        mothershipExit = makeSprite()
        if mothershipShown { prepareMothershipTextures() }
        placeMothership()
    }

    /// Draws the textures the first time and again when H changes, and gives them to the sprites.
    private func prepareMothershipTextures() {
        let h = size.height
        guard h > 1 else { return }
        if mothershipTexturesHeight != h || mothershipTextures.count != MothershipArt.Piece.allCases.count {
            mothershipTextures = MothershipArt.Piece.allCases.map { MothershipArt.texture(of: $0, height: h) }
            mothershipTexturesHeight = h
        }
        for (index, sprite) in mothershipPanels.enumerated() { sprite.texture = mothershipTextures[index] }
        mothershipExit?.texture = mothershipTextures[MothershipArt.Piece.exit.rawValue]
    }

    /// Moves the hull with the scroll, keeps the ship inside it while the scene is ready, and hides it when it is gone.
    private func updateMothership(scrolled: CGFloat) {
        let w = mothershipPanelWidth * size.height
        guard w > 1 else { return }
        mothershipHullX -= scrolled * mothershipSpeedFactor   // also when the element is off
        if state == .ready {
            // Nothing jumps: panel k with type (k + offset) becomes panel k + 1 with offset - 1.
            while mothershipHullX < size.width + w {
                mothershipHullX += w
                mothershipTypeOffset = (mothershipTypeOffset + 2) % 3
            }
        }
        if mothershipHullX + CGFloat(MothershipArt.Piece.exit.width) * size.height < 0 { mothershipGone = true }
        placeMothership()
    }

    /// Puts the three panels and the exit piece at their places.
    private func placeMothership() {
        guard let exit = mothershipExit, mothershipPanels.count == 3 else { return }
        let h = size.height
        let w = mothershipPanelWidth * h
        let hidden = !mothershipShown || mothershipGone
        for sprite in mothershipPanels + [exit] { sprite.isHidden = hidden }
        if hidden { return }

        let y = -0.1 * h - (ship.position.y - h / 2) * mothershipVerticalFactor
        // For each type: the copy with the largest left edge that is still left of the screen's right edge.
        let first = max(0, Int(((mothershipHullX - size.width) / w).rounded(.down)))
        for type in 0..<3 {
            let k = first + (((type - (first + mothershipTypeOffset)) % 3) + 3) % 3
            let sprite = mothershipPanels[type]
            sprite.size = CGSize(width: w + 0.5, height: 1.2 * h)   // 0.5 wider: no gap between two pieces
            sprite.position = CGPoint(x: mothershipHullX - CGFloat(k + 1) * w, y: y)
        }
        exit.size = CGSize(width: CGFloat(MothershipArt.Piece.exit.width) * h, height: 1.2 * h)
        exit.position = CGPoint(x: mothershipHullX, y: y)
    }

    /// At the end of startGame: moves the hull by whole panels, so that the exit edge passes the ship between
    /// `mothershipExitTime` and about one second later. The visible wall does not jump.
    private func alignMothershipExit() {
        let h = size.height
        let w = mothershipPanelWidth * h
        guard w > 1 else { return }
        let target = ship.position.x
            + mothershipSpeedFactor * (distanceScrolled(upTo: mothershipExitTime) - distanceScrolled(upTo: runTime))
            - CGFloat(MothershipArt.exitEdge) * h
        let n = Int(((mothershipHullX - target) / w).rounded(.down))
        mothershipHullX -= CGFloat(n) * w
        mothershipTypeOffset = (((mothershipTypeOffset + n) % 3) + 3) % 3
        placeMothership()
    }

    /// 1 when the mothership is off or gone; otherwise 0...1 by how far `x` is to the right of its exit edge
    /// (0 at the edge and left of it, 1 at `fade` points to the right). For lights that are in front of the hull.
    private func mothershipClear(x: CGFloat, fade: CGFloat) -> CGFloat {
        guard mothershipShown, !mothershipGone else { return 1 }
        let exitX = mothershipHullX + CGFloat(MothershipArt.exitEdge) * size.height
        return min(max((x - exitX) / fade, 0), 1)
    }

    /// The moon: a dark disc (a drifter, so updateParallax moves it) with a light part as a child. No random numbers,
    /// so the Versus course stays the same. Always created; the toggle only sets isHidden. The colors are set in
    /// updateColors().
    private func buildMoon() {
        let diameter = size.height * moonDiameter
        let moon = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: diameter), size: CGSize(width: diameter, height: diameter))
        moon.colorBlendFactor = 1
        moon.zPosition = backgroundStyle == .classic ? moonZClassic : moonZOther
        moon.position = CGPoint(x: size.width * moonStartX, y: size.height * moonCenterY)
        moon.isHidden = !moonShown

        let light = SKShapeNode()
        light.strokeColor = .clear
        light.lineWidth = 0
        light.zPosition = 0.01
        light.zRotation = moonLightTilt
        moon.addChild(light)
        addChild(moon)
        drifters.append(Drifter(node: moon, speedFactor: moonSpeedFactor, baseY: moon.position.y, verticalFactor: moonVerticalFactor))
        moonNode = moon
        moonLight = light
        updateMoonLight()
    }

    /// The phase comes only from the moon's x: 0 = dark, a quarter = right half, a half = full, three quarters =
    /// left half, 1 = dark again. Returns t (0...1).
    private func moonCycle(x: CGFloat) -> CGFloat {
        min(max((moonPhaseStartX * size.width - x) / (moonPhaseLength * size.width), 0), 1)
    }

    /// Makes the light part's path again for the moon's x: the moon's edge on one side, then back along the shadow line.
    private func updateMoonLight() {
        guard let moon = moonNode, let light = moonLight else { return }
        let t = moonCycle(x: moon.position.x)
        light.isHidden = t <= 0 || t >= 1   // no area when dark
        if light.isHidden { return }
        let phase = 2 * .pi * t
        let side: CGFloat = phase <= .pi ? 1 : -1
        let r = moon.size.width / 2
        let steps = 64
        let path = CGMutablePath()
        for i in 0...steps {
            let a = -CGFloat.pi / 2 + CGFloat.pi * CGFloat(i) / CGFloat(steps)
            let p = CGPoint(x: side * r * cos(a), y: r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        for i in 0...steps {
            let a = CGFloat.pi / 2 - CGFloat.pi * CGFloat(i) / CGFloat(steps)
            path.addLine(to: CGPoint(x: side * r * cos(phase) * cos(a), y: r * sin(a)))
        }
        path.closeSubpath()
        light.path = path
    }

    /// Every frame: the light part's path, and the slight shade over the game while the moon is dark.
    private func updateMoon() {
        guard let moon = moonNode else { return }
        // Hidden moon (or BLACKOUT / ECLIPSE, which have their own dark layer): no shade.
        let shadeAllowed = moonShown && !isBlackout && !isEclipse
        if !moonShown {
            moonShade.isHidden = true
            return
        }
        updateMoonLight()
        guard shadeAllowed else {
            moonShade.isHidden = true
            return
        }
        let phase = 2 * .pi * moonCycle(x: moon.position.x)
        let w = size.width
        let r = moon.size.width / 2
        let x = moon.position.x
        let fade = moonShadeFade * w + r
        let near = max(0, min(1, (x + r) / fade, (w + r - x) / fade))
        let most = backgroundStyle == .nightSky ? moonShadeMostNight : moonShadeMost
        let alpha = most * (1 + cos(phase)) / 2 * near
        moonShade.alpha = alpha
        moonShade.isHidden = alpha <= 0.001
    }

    /// The sun (a drifter, so updateParallax moves it) and the light disc over the rocks. No random numbers here,
    /// so the Versus course stays the same. Both are always created; the toggle only sets isHidden.
    private func buildSun() {
        let diameter = size.height * sunDiameter
        let hidden = !sunShown || isEclipse

        let sun = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: diameter), size: CGSize(width: diameter, height: diameter))
        sun.zPosition = sunZ
        sun.position = CGPoint(x: size.width * sunStartX, y: size.height * sunCenterY)
        sun.isHidden = hidden
        addChild(sun)
        drifters.append(Drifter(node: sun, speedFactor: sunSpeedFactor, baseY: sun.position.y, verticalFactor: sunVerticalFactor))
        sunNode = sun

        let lightDiameter = diameter * sunLightRatio
        let light = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: lightDiameter), size: CGSize(width: lightDiameter, height: lightDiameter))
        light.zPosition = sunLightZ
        light.alpha = sunLightAlpha
        light.position = sun.position
        light.isHidden = hidden
        addChild(light)
        sunLight = light
        shipCover = -1
    }

    /// Copies the sun's position to its light, keeps the ship's edge and the middle text readable in front of it.
    private func updateSun() {
        guard let sun = sunNode, let light = sunLight else { return }
        let hidden = !sunShown || isEclipse   // the rocks are white in Eclipse
        sun.isHidden = hidden
        light.isHidden = hidden
        light.position = sun.position

        let radius = sun.size.width / 2
        // The ship is white: a dark edge while it is in front of the sun (not when the sun is hidden).
        var cover: CGFloat = 0
        if !hidden {
            let d = hypot(ship.position.x - sun.position.x, ship.position.y - sun.position.y)
            cover = min(max((radius + 16 - d) / 16, 0), 1)
        }

        // The milestone and medal texts are white: the sun gets dim while one shows, near the middle.
        let text = middleTextStrength()
        let near = min(max((radius + 190 - abs(sun.position.x - size.width / 2)) / 40, 0), 1)
        let sunAlpha: CGFloat = hidden ? 1 : 1 - 0.75 * text * near
        sun.alpha = sunAlpha
        // Not on the inside wall of the mothership: the light only shows to the right of its exit edge.
        let clear = mothershipClear(x: light.position.x - light.size.width / 2, fade: 30)
        light.alpha = sunLightAlpha * sunAlpha * (1 - text * near) * clear

        sunCover = cover * sunAlpha   // the edge itself is set in updateShipEdge()
    }

    /// How strongly the white milestone or medal text in the middle shows: 0...1 (0 when both are hidden).
    private func middleTextStrength() -> CGFloat {
        var textAlpha: CGFloat = 0
        if !milestoneLabel.isHidden { textAlpha = max(textAlpha, milestoneLabel.alpha) }
        if !medalMoment.isHidden { textAlpha = max(textAlpha, medalMoment.alpha) }
        return min(max(textAlpha / 0.85, 0), 1)
    }

    /// The ship is white, so it gets a dark edge while it is in front of a bright background element. Uses the
    /// largest cover of all elements, and changes the colors only when the cover changes.
    private func updateShipEdge() {
        let cover = max(sunCover, solarEclipseCover, ringNebulaCover)
        guard cover != shipCover else { return }
        shipCover = cover
        shipBody.strokeColor = UIColor(hue: wallHue, saturation: 0.2, brightness: 0.08, alpha: cover)
        shipBody.lineWidth = 1.5
        shield.strokeColor = UIColor(white: 1 - 0.8 * cover, alpha: 0.55)
    }

    /// The solar eclipse (not the level ECLIPSE): a parent disc (a drifter, so updateParallax moves it) with two pale
    /// rings, a dark moon and a diamond as children. No random numbers, so the Versus course stays the same.
    /// Always created; the toggle only sets isHidden.
    private func buildSolarEclipse() {
        let d = size.height * solarEclipseDiameter
        func disc(_ diameter: CGFloat, z: CGFloat) -> SKSpriteNode {
            let node = SKSpriteNode(texture: GameScene.makeDiscTexture(diameter: diameter), size: CGSize(width: diameter, height: diameter))
            node.zPosition = z
            return node
        }

        let parent = disc(d, z: solarEclipseZ)
        parent.colorBlendFactor = 1   // its color changes (see updateSolarEclipse)
        parent.color = .white
        parent.position = CGPoint(x: size.width * solarEclipseStartX, y: size.height * solarEclipseCenterY)
        parent.isHidden = !solarEclipseShown || isEclipse

        let outer = disc(d * 1.5, z: -0.008)
        outer.alpha = 0
        let inner = disc(d * 1.22, z: -0.005)
        inner.alpha = 0
        let moon = disc(d * 0.94, z: 0.003)
        moon.colorBlendFactor = 1
        moon.alpha = 0
        let diamond = SKSpriteNode(color: .white, size: CGSize(width: 1, height: 1))
        diamond.zRotation = .pi / 4
        diamond.zPosition = 0.006
        diamond.isHidden = true
        for part in [outer, inner, moon, diamond] { parent.addChild(part) }
        addChild(parent)

        drifters.append(Drifter(node: parent, speedFactor: solarEclipseSpeedFactor, baseY: parent.position.y,
                                verticalFactor: solarEclipseVerticalFactor))
        solarEclipseNode = parent
        solarEclipseOuter = outer
        solarEclipseInner = inner
        solarEclipseMoon = moon
        solarEclipseDiamond = diamond
        shipCover = -1
    }

    /// Everything here comes from the parent's x position: the moon slides in from the upper right, covers the disc
    /// between a and b, and leaves to the lower left.
    private func updateSolarEclipse() {
        guard let parent = solarEclipseNode, let outer = solarEclipseOuter, let inner = solarEclipseInner,
              let moon = solarEclipseMoon, let diamond = solarEclipseDiamond else { return }
        let hidden = !solarEclipseShown || isEclipse   // the rocks are white in the level ECLIPSE
        parent.isHidden = hidden
        solarEclipseCover = 0
        if hidden { return }

        func clamp(_ v: CGFloat) -> CGFloat { min(max(v, 0), 1) }
        let w = size.width
        let d = parent.size.width
        let r = d / 2
        let x = parent.position.x

        // The moon's offset along its line.
        let t: CGFloat
        if x > solarEclipseFullA * w { t = (x - solarEclipseFullA * w) / (solarEclipseSlide * w) }
        else if x < solarEclipseFullB * w { t = (x - solarEclipseFullB * w) / (solarEclipseSlide * w) }
        else { t = 0 }
        let sign: CGFloat = t > 0 ? 1 : (t < 0 ? -1 : 0)
        let offset = sign * 1.05 * d * t * t
        let direction = CGPoint(x: cos(solarEclipseAngle), y: sin(solarEclipseAngle))
        let distance = abs(offset)
        moon.position = CGPoint(x: offset * direction.x, y: offset * direction.y)
        moon.alpha = clamp((1.5 - distance / d) / 0.5)
        moon.color = GameScene.blend(backgroundColor, .black, 0.54)   // follows the color of the world

        let total = clamp(1 - distance / (0.25 * d))
        outer.alpha = 0.09 * total
        inner.alpha = 0.13 * total
        outer.setScale(0.86 + 0.14 * total)
        inner.setScale(0.86 + 0.14 * total)

        // The diamond: a bright bead on the edge away from the moon, only just before and after the full cover.
        let bead = clamp(1 - abs(distance - 0.04 * d) / (0.04 * d))
        diamond.isHidden = bead <= 0
        let halfDiagonal = 0.12 * d * bead
        diamond.size = CGSize(width: halfDiagonal * sqrt(2), height: halfDiagonal * sqrt(2))
        diamond.position = CGPoint(x: -sign * 0.97 * r * direction.x, y: -sign * 0.97 * r * direction.y)

        // The milestone and medal texts are white: the disc gets dim while one shows, near the middle.
        let near = clamp((r + 190 - abs(x - w / 2)) / 40)
        let dim = middleTextStrength() * near * (0.75 - 0.4 * total)
        parent.color = GameScene.blend(.white, backgroundColor, dim)   // not the alpha: the disc would show through the moon
        diamond.alpha = 1 - dim

        // The ship: an edge while it is in front of the bright disc, not in front of the dark moon.
        let shipX = ship.position.x, shipY = ship.position.y
        let d1 = hypot(shipX - x, shipY - parent.position.y)
        let d2 = hypot(shipX - (x + moon.position.x), shipY - (parent.position.y + moon.position.y))
        solarEclipseCover = clamp((r + 16 - d1) / 16) * (1 - clamp((0.47 * d - d2) / 16)) * (1 - total) * (1 - dim)
    }

    /// A ridge line two screen-widths long whose second half repeats the first.
    /// With `peakDistance` (the average distance between two peaks) and `jagged`, the ridge is made of straight lines
    /// between a few corner points; otherwise it is the old wave.
    private func ridgePath(isTop: Bool, height: CGFloat, waves: [Int], phases: [CGFloat], jagged: Bool = false,
                           peakDistance: CGFloat? = nil) -> CGPath {
        let width = size.width
        if jagged, let peakDistance, waves.count >= 2, phases.count >= 2 {
            return sharpRidgePath(isTop: isTop, height: height, waves: waves, phases: phases, peakDistance: peakDistance)
        }
        let overscan: CGFloat = 400   // extra fill so vertical parallax never shows a gap
        let edge = isTop ? size.height : 0
        let sign: CGFloat = isTop ? -1 : 1

        func ridgeY(_ x: CGFloat) -> CGFloat {
            var sum: CGFloat = 0
            for (i, k) in waves.enumerated() {
                let amplitude = 1 / CGFloat(i + 1)
                sum += amplitude * sin(2 * .pi * CGFloat(k) * x / width + phases[i])
            }
            // Jagged ridges get a small zigzag on top; the period divides the width, so the ridge repeats.
            if jagged {
                let period = width / (width / 44).rounded()
                let phase = x.truncatingRemainder(dividingBy: period) / period
                sum += 0.5 * (abs(phase - 0.5) * 4 - 1)
            }
            // Map roughly -1.8...1.8 to 0...height.
            let normalized = min(max((sum + 1.8) / 3.6, 0), 1)
            return edge + sign * height * normalized
        }

        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: edge - sign * overscan))
        var x: CGFloat = 0
        while x <= width * 2 {
            path.addLine(to: CGPoint(x: x, y: ridgeY(x)))
            x += 6
        }
        path.addLine(to: CGPoint(x: width * 2, y: edge - sign * overscan))
        path.closeSubpath()
        return path
    }

    /// The sharp ridge: peaks, valleys and some broken shoulders, joined by straight lines. The points for one width are
    /// used again + width, plus one peak before and one after, so the path covers 0 to 2 widths and repeats without a jump.
    private func sharpRidgePath(isTop: Bool, height: CGFloat, waves: [Int], phases: [CGFloat],
                                peakDistance: CGFloat) -> CGPath {
        let width = size.width
        let overscan: CGFloat = 400   // extra fill so vertical parallax never shows a gap
        let edge = isTop ? size.height : 0
        let sign: CGFloat = isTop ? -1 : 1
        let n = max(1, Int((width / peakDistance).rounded()))
        let step = width / CGFloat(n)

        func env(_ x: CGFloat) -> CGFloat {
            let a = sin(2 * .pi * CGFloat(waves[0]) * x / width + phases[0])
            let b = sin(2 * .pi * CGFloat(waves[1]) * x / width + phases[1])
            return min(max((a + 0.5 * b + 1.5) / 3, 0), 1)
        }

        var base: [(CGFloat, CGFloat)] = []   // for i in 0..<n
        var before: [(CGFloat, CGFloat)] = [] // the last peak of the width, one width to the left
        var after: [(CGFloat, CGFloat)] = []  // the first peak of the width, two widths to the right
        for i in 0..<n {
            let px = (CGFloat(i) + 0.3 + .random(in: -0.15...0.15)) * step
            let p = min(max(0.30 + 0.62 * env(px) + .random(in: -0.2...0.2), 0.18), 1)
            let vx = (CGFloat(i) + 0.85 + .random(in: -0.08...0.08)) * step
            let v = p * .random(in: 0.12...0.42)
            var pts: [(CGFloat, CGFloat)] = [(px, p)]
            if Double.random(in: 0..<1) < 0.6 {
                let t = CGFloat.random(in: 0.35...0.60)
                let sx = px + (vx - px) * t
                let b = p + (v - p) * t
                pts.append((sx - 0.05 * step, b - 0.10 * p))
                pts.append((sx + 0.06 * step, b + 0.02 * p))
            }
            pts.append((vx, v))
            if i == n - 1 { before = pts.map { ($0.0 - width, $0.1) } }
            if i == 0 { after = pts.map { ($0.0 + 2 * width, $0.1) } }
            base.append(contentsOf: pts)
        }
        let one = base
        let all = before + one + one.map { ($0.0 + width, $0.1) } + after

        let path = CGMutablePath()
        path.move(to: CGPoint(x: all[0].0, y: edge - sign * overscan))
        for pt in all {
            path.addLine(to: CGPoint(x: pt.0, y: edge + sign * height * pt.1))
        }
        path.addLine(to: CGPoint(x: all[all.count - 1].0, y: edge - sign * overscan))
        path.closeSubpath()
        return path
    }

    private func updateParallax(scrolled: CGFloat) {
        let width = size.width
        guard width > 1 else { return }
        // Looking up or down shifts far layers a little and near layers more.
        let shipOffset = ship.position.y - size.height / 2
        for i in parallaxLayers.indices {
            parallaxLayers[i].offset = (parallaxLayers[i].offset + scrolled * parallaxLayers[i].speedFactor)
                .truncatingRemainder(dividingBy: width)
            parallaxLayers[i].node.position = CGPoint(x: -parallaxLayers[i].offset,
                                                      y: -shipOffset * parallaxLayers[i].verticalFactor)
        }
        for drifter in drifters {
            let node = drifter.node
            node.position.x -= scrolled * drifter.speedFactor
            node.position.y = drifter.baseY - shipOffset * drifter.verticalFactor
            // Wrap around once fully off the left edge.
            let margin = max(node.size.width, node.size.height) + 40
            if node.position.x < -margin { node.position.x = size.width + margin }
        }
    }

    // MARK: - Effects

    private func updateSpeedLines(speed: CGFloat, dt: CGFloat) {
        let alpha = 0.12 + 0.5 * progress
        for line in speedLines {
            let factor = line.userData?["factor"] as? CGFloat ?? 1.5
            line.position.x -= speed * factor * dt
            line.alpha = alpha
            // Blackout: above the dark layer (3.5) so the darkness does not dim them, still under the ship.
            line.zPosition = isBlackout ? 3.6 : -1
            line.size.width = (30 + 90 * progress) * (1 + boost)   // boost: up to 2 times longer
            if line.position.x < -line.size.width {
                line.position = CGPoint(x: size.width + CGFloat.random(in: 0...200),
                                        y: CGFloat.random(in: 0...size.height))
            }
        }
    }

    private func updateColors() {
        // Hue moves from cyan to magenta/red as the speed increases.
        // The calm and night backgrounds keep one steady hue.
        let hue: CGFloat
        switch backgroundStyle {
        case .classic:
            // The five levels change hue every 1040 LY (fading over a second or two);
            // the special modes move from purple to red-brown as the speed increases.
            let target: CGFloat
            if GameMode.levels.contains(mode) {
                let step = Int(max(0, lightYears(Double(distance), mode)) / colorChangeLY + 1e-6)
                target = journeyHues[step % journeyHues.count]
            } else {
                target = (0.74 + 0.28 * progress).truncatingRemainder(dividingBy: 1)
            }
            var current = shownHue ?? target
            var diff = target - current
            diff -= diff.rounded()   // the short way around the color wheel
            current = (current + diff * 0.04 + 1).truncatingRemainder(dividingBy: 1)
            shownHue = current
            hue = current
        case .calm: hue = 0.55
        case .nightSky: hue = 0.70
        }
        wallHue = hue
        // The moon follows the hue of the background; it is darker than the ship and the texts.
        let isNight = backgroundStyle == .nightSky
        moonNode?.color = UIColor(hue: hue, saturation: isNight ? 0.40 : 0.25, brightness: isNight ? 0.25 : 0.45, alpha: 1)
        moonLight?.fillColor = UIColor(hue: hue, saturation: isNight ? 0.30 : 0.20, brightness: isNight ? 0.36 : 0.56, alpha: 1)
        let neon = UIColor(hue: hue, saturation: 0.85, brightness: 1, alpha: 1)
        // Open, muted space; the terrain is dark with a lighter edge line.
        var rockEdge = UIColor(hue: hue, saturation: 0.25, brightness: 0.28, alpha: 1)
        // Ring Nebula: the edge line of the walls and rocks gets its color too (not in ECLIPSE, see below).
        if ringNebulaNear > 0 {
            rockEdge = GameScene.blend(rockEdge, UIColor(hue: 0.536, saturation: 0.35, brightness: 0.28, alpha: 1), ringNebulaNear)
        }
        // Blackout: lighter edges, because the player only has a short time to read the shapes.
        var baseEdge = isBlackout ? GameScene.blend(rockEdge, .white, 0.5) : rockEdge
        // Eclipse: almost black walls; the near-miss flash still shows the edge for a short time.
        if isEclipse {
            baseEdge = UIColor(hue: hue, saturation: eclipseWallEdgeSaturation, brightness: eclipseWallEdgeBrightness, alpha: 1)
        }
        let edge = edgeFlash > 0 ? GameScene.blend(baseEdge, .white, edgeFlash) : baseEdge

        let backgroundBrightness: CGFloat = backgroundStyle == .nightSky ? 0.16 : 0.37
        backgroundColor = UIColor(hue: hue, saturation: backgroundStyle == .nightSky ? 0.55 : 0.3, brightness: backgroundBrightness, alpha: 1)
        // Near Antares the world turns red: the background and the ridges only (not `hue`, the walls or the rocks).
        let redSaturation: CGFloat = backgroundStyle == .nightSky ? 0.70 : 0.55
        if antaresNear > 0 {
            backgroundColor = GameScene.blend(backgroundColor,
                UIColor(hue: 0.015, saturation: redSaturation, brightness: backgroundBrightness * 1.06, alpha: 1), 0.8 * antaresNear)
        }
        // Ring Nebula: the sky has the color of the center of the nebula (after the red of Antares).
        if ringNebulaNear > 0 {
            backgroundColor = GameScene.blend(backgroundColor,
                UIColor(hue: 0.536, saturation: 0.60, brightness: backgroundStyle == .nightSky ? 0.19 : 0.30, alpha: 1), ringNebulaNear)
        }
        let fill = isEclipse
            ? UIColor(hue: hue, saturation: eclipseWallSaturation, brightness: eclipseWallBrightness, alpha: 1)
            : UIColor(hue: hue, saturation: 0.2, brightness: 0.08, alpha: 1)
        for wall in [topWall, bottomWall] {
            wall.fillColor = fill
            wall.strokeColor = edge
        }
        for layer in parallaxLayers {
            var ridgeColor = UIColor(hue: hue, saturation: 0.3, brightness: layer.brightness, alpha: 1)
            if antaresNear > 0 {
                ridgeColor = GameScene.blend(ridgeColor,
                    UIColor(hue: 0.015, saturation: 0.55, brightness: layer.brightness * 1.06, alpha: 1), 0.8 * antaresNear)
            }
            if ringNebulaNear > 0 {
                let brightness = layer.brightness * (backgroundStyle == .nightSky ? 1.0 : 0.80)
                ridgeColor = GameScene.blend(ridgeColor,
                    UIColor(hue: 0.536, saturation: 0.55, brightness: brightness, alpha: 1), ringNebulaNear)
            }
            layer.node.fillColor = ridgeColor
        }
        // Eclipse: solid white rocks, fill and edge, no glow.
        let eclipseRock = UIColor(white: eclipseRockWhite, alpha: 1)
        let rockFill = isEclipse ? eclipseRock : UIColor(hue: hue, saturation: 0.2, brightness: 0.07, alpha: 1)
        for obstacle in obstacles {
            obstacle.node.fillColor = rockFill
            obstacle.node.strokeColor = isEclipse ? eclipseRock : edge
        }
        shipGlowColor = neon
        if trailConfig.style == .glow { trail.particleColor = neon }
    }

    private func updateCamera(dt: CGFloat) {
        edgeFlash = max(0, edgeFlash - dt * 5)
        shake = max(0, shake - dt * 40)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        cam.position = CGPoint(x: center.x + CGFloat.random(in: -1...1) * shake,
                               y: center.y + CGFloat.random(in: -1...1) * shake)
    }

    private func spawnExplosion(at point: CGPoint) {
        let e = SKEmitterNode()
        e.particleTexture = glowTexture
        e.particleBirthRate = 4000
        e.numParticlesToEmit = 140
        e.particleLifetime = 0.9
        e.particleLifetimeRange = 0.4
        e.emissionAngleRange = .pi * 2
        e.particleSpeed = 280
        e.particleSpeedRange = 220
        e.particleAlpha = 1
        e.particleAlphaSpeed = -1.1
        e.particleScale = 0.35
        e.particleScaleRange = 0.2
        e.particleScaleSpeed = -0.35
        e.particleColor = shipGlowColor
        e.particleColorBlendFactor = 1
        e.particleBlendMode = .add
        e.position = point
        e.zPosition = 6
        addChild(e)
        e.run(SKAction.sequence([SKAction.wait(forDuration: 1.5), SKAction.removeFromParent()]))
    }

    private func updateHUD() {
        let streakVisible = mode == .sprint && state == .playing
        streakLabel.isHidden = !streakVisible
        streakBig.isHidden = !streakVisible || streak == 0
        if mode == .sprint {
            if streak != shownStreak {
                shownStreak = streak
                streakLabel.text = "NEAR MISS " + String(repeating: "●", count: streak)
                    + String(repeating: "○", count: sprintStreakMax - streak)
                let color = streak >= sprintStreakMax ? UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1) : .white
                streakLabel.fontColor = color
                if streak > 0 {
                    streakBig.text = "\(streak)x"
                    streakBig.fontColor = color
                    // A short pop each time the number changes.
                    streakBig.removeAction(forKey: "pop")
                    streakBig.setScale(1.25)
                    streakBig.run(.scale(to: 1, duration: 0.2), withKey: "pop")
                }
            }
            // The run time with one decimal, and the best time (0 = none).
            let tenths = state == .finished ? finishedTime / 10 : max(0, Int(runTime * 10))
            let scoreText = "\(tenths / 10).\(tenths % 10) s"
            if scoreText != shownScore {
                shownScore = scoreText
                scoreLabel.text = scoreText
            }
            let bestText = sprintBestTime > 0 ? "BEST \(GameScene.formatTime(sprintBestTime)) s" : "BEST --"
            if bestText != shownBest {
                shownBest = bestText
                bestLabel.text = bestText
            }
            return
        }
        // Light-years. They can change inside one meter, so the text itself is compared.
        let scoreText = "\(lightYearsText(lightYears(Double(distance), mode))) LY"
        if scoreText != shownScore {
            shownScore = scoreText
            scoreLabel.text = scoreText
        }
        // A seeded run has no best result.
        if isVersusRun {
            bestLabel.isHidden = true
            return
        }
        // 0 meters is not 0 LY in most levels: no best result shows "--".
        let best = activeBest
        let bestText = best > 0 ? "BEST \(lightYearsText(lightYears(Double(best), mode))) LY" : "BEST --"
        if bestText != shownBest {
            shownBest = bestText
            bestLabel.text = bestText
        }
    }

    // MARK: - Helpers

    private static func makeGlowTexture(size: CGFloat = 64) -> SKTexture {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { ctx in
            let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors, locations: [0, 1])!
            let c = CGPoint(x: size / 2, y: size / 2)
            ctx.cgContext.drawRadialGradient(gradient, startCenter: c, startRadius: 0,
                                             endCenter: c, endRadius: size / 2, options: [])
        }
        return SKTexture(image: image)
    }

    /// The shapes of the Mixed exhaust style, each with its own color.
    private enum MixedShape: CaseIterable {
        case dash, circle, plus, pentagon, heart, crescent, diamond

        /// Every piece picks one of these at random.
        static let palette: [UIColor] = [
            UIColor(red: 1, green: 0.55, blue: 0.15, alpha: 1),
            UIColor(red: 0.25, green: 0.85, blue: 1, alpha: 1),
            UIColor(red: 0.45, green: 0.95, blue: 0.4, alpha: 1),
            UIColor(red: 0.7, green: 0.5, blue: 1, alpha: 1),
            UIColor(red: 1, green: 0.35, blue: 0.5, alpha: 1),
            UIColor(red: 1, green: 0.9, blue: 0.25, alpha: 1),
            UIColor(red: 1, green: 0.45, blue: 0.9, alpha: 1)
        ]

        /// A white 16x16 picture of the shape (tinted by the emitter's color).
        func texture() -> SKTexture {
            let s: CGFloat = 16
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: s, height: s))
            let image = renderer.image { ctx in
                let c = ctx.cgContext
                c.setFillColor(UIColor.white.cgColor)
                func polygon(_ points: [CGPoint]) {
                    c.addLines(between: points)
                    c.closePath()
                    c.fillPath()
                }
                switch self {
                case .dash:
                    c.fill(CGRect(x: 1, y: 6, width: 14, height: 4))
                case .circle:
                    c.fillEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
                case .plus:
                    c.fill(CGRect(x: 6, y: 1, width: 4, height: 14))
                    c.fill(CGRect(x: 1, y: 6, width: 14, height: 4))
                case .pentagon:
                    polygon((0..<5).map { i in
                        let angle = -CGFloat.pi / 2 + CGFloat(i) * 2 * .pi / 5
                        return CGPoint(x: 8 + 7 * cos(angle), y: 8.5 + 7 * sin(angle))
                    })
                case .heart:
                    // Two round lobes on top of a triangle.
                    c.fillEllipse(in: CGRect(x: 1.2, y: 1.6, width: 7, height: 7))
                    c.fillEllipse(in: CGRect(x: 7.8, y: 1.6, width: 7, height: 7))
                    polygon([CGPoint(x: 1.4, y: 6.6), CGPoint(x: 14.6, y: 6.6), CGPoint(x: 8, y: 14.8)])
                case .crescent:
                    c.fillEllipse(in: CGRect(x: 1, y: 1, width: 14, height: 14))
                    c.setBlendMode(.clear)
                    c.fillEllipse(in: CGRect(x: 5, y: -0.5, width: 12, height: 12))
                case .diamond:
                    polygon([CGPoint(x: 8, y: 1), CGPoint(x: 15, y: 8), CGPoint(x: 8, y: 15), CGPoint(x: 1, y: 8)])
                }
            }
            return SKTexture(image: image)
        }
    }

    /// A small white square, used for flat particles (tinted by the emitter's color).
    /// A thick pale arc (the lower part of a ring), cut off at both ends.
    private static func makeCrescentTexture(size: CGFloat = 512) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { context in
            UIColor.white.setStroke()
            let path = UIBezierPath(arcCenter: CGPoint(x: size / 2, y: size / 2), radius: size * 0.38,
                                    startAngle: 0.05 * .pi, endAngle: 0.95 * .pi, clockwise: true)
            path.lineWidth = size * 0.1
            path.lineCapStyle = .butt
            path.stroke()
        }
        return SKTexture(image: image)
    }

    private static func makeSquareTexture(size: CGFloat = 8) -> SKTexture {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return SKTexture(image: image)
    }

    private static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
    }
}

// MARK: - Versus network race

/// One opponent: its node and the last positions that were received (the last second).
private final class OpponentShip {
    let slot: Int
    let color: UIColor
    let container = SKNode()
    let shape: SKShapeNode
    var times: [Double] = []
    var ys: [CGFloat] = []
    var lastY: CGFloat?

    init(_ opponent: VersusOpponent) {
        slot = opponent.slot
        color = opponent.color
        shape = SKShapeNode(path: opponent.ship.path(scale: 1))
        shape.strokeColor = opponent.color
        shape.fillColor = opponent.color.withAlphaComponent(0.12)
        shape.lineWidth = 1.5
        shape.glowWidth = 0
        shape.alpha = 0.55
        container.addChild(shape)
        let label = SKLabelNode(fontNamed: "Menlo")
        label.text = opponent.name
        label.fontSize = 9
        label.fontColor = opponent.color
        label.alpha = 0.6
        label.verticalAlignmentMode = .bottom
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: 0, y: 16)
        container.addChild(label)
        container.zPosition = 4.5   // below the ship of the player
        container.isHidden = true   // until the first position arrives
    }

    /// The height at a time: interpolated between the two samples around it, the last one if there is no newer one.
    func y(at time: Double) -> CGFloat? {
        guard let lastTime = times.last, let lastY = ys.last else { return nil }
        if time >= lastTime { return lastY }
        guard let firstTime = times.first, time > firstTime else { return ys.first }
        var i = times.count - 1
        while i > 0, times[i - 1] > time { i -= 1 }   // times[i-1] <= time < times[i]
        let a = times[i - 1], b = times[i]
        let f = b > a ? CGFloat((time - a) / (b - a)) : 1
        return ys[i - 1] + (ys[i] - ys[i - 1]) * f
    }
}

extension GameScene: VersusRaceDisplay {
    private func buildNetworkRaceUI() {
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
    fileprivate func networkLag(_ currentTime: TimeInterval) -> CGFloat {
        runTime > 0 ? networkTarget(currentTime) - runTime : 0
    }

    /// The step of the run time of this frame. Before the start it is exactly what the clock asks for. After
    /// the start it is dt, with at most 25 percent of dt added or taken away to get back to the clock without a jump.
    fileprivate func networkStep(dt: CGFloat, currentTime: TimeInterval) -> CGFloat {
        let target = networkTarget(currentTime)
        if runTime < 0 { return max(0, target - runTime) }
        let limit = 0.25 * dt
        return dt + max(-limit, min(limit, target - (runTime + dt)))
    }

    /// Everything of a network race that happens after the normal frame: the clock of the others, the song,
    /// the countdown, the ships of the others and the values for the session.
    fileprivate func updateNetworkRace(dt: CGFloat, currentTime: TimeInterval) {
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
                opponent.shape.zRotation += (angle - opponent.shape.zRotation) * 0.3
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


/// The band of CHEVRON: one shape node per panel (and per rear part), made once. Only the paths change.
final class ShipBand: SKNode {
    private struct Piece {
        let node: SKShapeNode
        let from: CGFloat, to: CGFloat, start: CGFloat
    }
    private var pieces: [Piece] = []
    private let scaleFactor: CGFloat
    private var lastPhase: CGFloat?

    init(scale: CGFloat) {
        scaleFactor = scale
        super.init()
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        func makeNode(_ hex: UInt32) -> SKShapeNode {
            let node = SKShapeNode()
            node.fillColor = color(hex)
            node.strokeColor = .clear
            node.lineWidth = 0
            node.zPosition = CGFloat(children.count + 1) * 0.01
            addChild(node)
            return node
        }
        for panel in Ship.bandPanels {
            pieces.append(Piece(node: makeNode(panel.color), from: panel.from, to: panel.to, start: 0))
            if let rear = panel.rearColor {
                pieces.append(Piece(node: makeNode(rear), from: panel.from, to: panel.to, start: panel.rearStart))
            }
        }
        let edge = makeNode(Ship.bandEdge.color)
        let path = CGMutablePath()
        path.addLines(between: Ship.bandEdge.points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
        path.closeSubpath()
        edge.path = path
        update(phase: 0)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rolls the band to `phase` (radians). Does nothing if the phase barely changed.
    func update(phase: CGFloat) {
        if let last = lastPhase, abs(phase - last) < 0.002 { return }
        lastPhase = phase
        for piece in pieces {
            let path = Ship.bandPath(from: piece.from, to: piece.to, start: piece.start, end: 1,
                                     phase: phase, scale: scaleFactor)
            piece.node.path = path
            piece.node.isHidden = path == nil
        }
    }
}

/// The paint of a ship with rolling red parts (see ShipPaint.swift). It keeps its nodes and only changes their
/// paths and colors when the ship rolls.
final class ShipPaintNode: SKNode {
    private let paint: ShipPaint
    private let scaleFactor: CGFloat
    private var nodes: [SKShapeNode] = []
    private var lastPhase: CGFloat?

    init(paint: ShipPaint, scale: CGFloat) {
        self.paint = paint
        scaleFactor = scale
        super.init()
        update(phase: 0)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rolls the paint to `phase` (radians). Does nothing if the phase barely changed.
    func update(phase: CGFloat) {
        if let last = lastPhase, abs(phase - last) < 0.002 { return }
        lastPhase = phase
        let shapes = paint.shapes(phase: phase, scale: scaleFactor)
        while nodes.count < shapes.count {
            let node = SKShapeNode()
            node.strokeColor = .clear
            node.lineWidth = 0
            node.zPosition = CGFloat(nodes.count + 1) * 0.005   // the later layer is on top
            addChild(node)
            nodes.append(node)
        }
        for (i, node) in nodes.enumerated() {
            guard i < shapes.count else { node.isHidden = true; continue }
            let hex = shapes[i].color
            node.isHidden = false
            node.path = shapes[i].path
            node.fillColor = UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                                     blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
    }
}
