import SpriteKit
import UIKit

#if DEBUG
extension Notification.Name {
    /// Posted by the debug menu on the landing screen.
    static let debugResetScore = Notification.Name("debugResetScore")
}
#endif

/// First playable step: a ship flies through an endless neon tunnel.
/// Drag up and down anywhere on the screen to steer. Speed increases all the time.
final class GameScene: SKScene {

    // MARK: - Tuning (change these values to test the feel)

    let segmentSpacing: CGFloat = CourseRules.segmentSpacing      // distance between tunnel points
    private let midSpeedTime: CGFloat = CourseRules.midSpeedTime      // seconds into the run when midSpeed is reached
    private let maxSpeedTime: CGFloat = CourseRules.maxSpeedTime        // seconds into the run when maxSpeed is reached
    private let dragSensitivity: CGFloat = 1.6    // 1.0 = ship follows finger exactly
    let shipRadius: CGFloat = CourseRules.shipRadius
    let nearMissDistance: CGFloat = 14
    /// The end of a run in a level (meters): the Milky Way center, 26000 LY (7920 m = 5200 LY).
    /// The run goes on until the ship crashes or gets here.
    static let levelLength: CGFloat = 36000
    /// The first meters of a level count the light-years slowly (30 s in ADRIFT); see `JourneyScale`.
    static let slowStartMeters: CGFloat = 1350
    var levelLength: CGFloat { GameScene.levelLength }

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

    // MARK: - State

    enum State { case ready, playing, crashed, finished }
    var state: State = .ready
    private var canRestart = false

    // Shield / life: two points. Small rock = 1, large rock = 2, walls = instant death.
    let maxShield = 2
    var shieldPoints = 2
    var shieldRegenTimer: CGFloat = 0

    let shieldHUD = SKNode()
    private let shieldHUDFrame = SKShapeNode()
    private var shieldHUDBlocks: [SKShapeNode] = []
    private let shieldHUDDead = SKShapeNode()

    // The game mode (set before startGame, back to .adrift when going back to the lobby).
    // The HUD texts belong to a mode, so a change forces them to be written again.
    var mode: GameMode = .adrift {
        didSet {
            if mode != oldValue {
                shownScore = ""
                shownBest = ""
                updateEclipseVisibility()
            }
        }
    }
    var isBlackout: Bool { mode == .blackout }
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

    /// Distance from the ship to the right edge, per time between two lights.
    private var blackoutSpeedBase: CGFloat {
        (size.width - size.width * 0.25) / CGFloat(2 * beatInterval)
    }
    /// The values of the current mode. Only the levels astray, forsaken and comet differ from ADRIFT.
    var tuning: LevelTuning { LevelTuning.forMode(mode) }
    // The speeds of the current mode.
    var startSpeed: CGFloat {
        isBlackout ? min(tuning.startSpeed, blackoutStartFraction * blackoutSpeedBase) : tuning.startSpeed
    }
    var midSpeed: CGFloat {
        isBlackout ? min(tuning.midSpeed, blackoutMidFraction * blackoutSpeedBase) : tuning.midSpeed
    }
    var maxSpeed: CGFloat {
        isBlackout ? min(tuning.maxSpeed, blackoutMaxFraction * blackoutSpeedBase) : tuning.maxSpeed
    }

    var speedValue: CGFloat = 0
    /// The speed from `speed(at:)` without the Sprint boost. Colors, terrain and rock sizes use this.
    var baseSpeedValue: CGFloat = 0
    var distance: CGFloat = 0
    var runTime: CGFloat = 0   // seconds since the run started
    var lastTime: TimeInterval = 0
    var lastTouchY: CGFloat?
    var pendingDrag: CGFloat = 0
    var shipVelocityY: CGFloat = 0
    private var shake: CGFloat = 0
    private var edgeFlash: CGFloat = 0
    private var nearMissCooldown: CGFloat = 0
    private var isSetUp = false
    var hasLeftLanding = false

    // High score and last crash distance of every mode (meters). Kept in memory (loaded once in setUp)
    // and written to UserDefaults only when a value changes. Sprint has neither: its result is a time.
    private var bests: [GameMode: Int] = [:]
    private var lastCrashes: [GameMode: Int] = [:]

    private func setBest(_ value: Int, for mode: GameMode) {
        guard !isVersusRun, SavedResults.hasDistanceResult(mode), bests[mode, default: 0] != value else { return }
        bests[mode] = value
        SavedResults.setBest(value, for: mode)
    }

    private func setLastCrash(_ value: Int, for mode: GameMode) {
        guard !isVersusRun, SavedResults.hasDistanceResult(mode), lastCrashes[mode, default: 0] != value else { return }
        lastCrashes[mode] = value
        SavedResults.setLastCrash(value, for: mode)
    }

    /// The high score and last crash distance of the current mode. Sprint has none (its result is a time).
    var activeBest: Int {
        get { bests[mode, default: 0] }
        set { setBest(newValue, for: mode) }
    }
    var activeLastCrash: Int {
        get { lastCrashes[mode, default: 0] }
        set { setLastCrash(newValue, for: mode) }
    }
    #if DEBUG
    private var resetScoreObserver: NSObjectProtocol?
    #endif
    // What the HUD labels currently show, so the text is only set when the numbers change.
    private var shownScore = ""
    private var shownBest = ""

    let metersPerPoint: CGFloat = CourseRules.metersPerPoint   // matches `distance += speed * dt / 20`

    // MARK: - Nodes

    let topWall = SKShapeNode()
    let bottomWall = SKShapeNode()
    let cam = SKCameraNode()
    var speedLines: [SKSpriteNode] = []
    var backgroundStyle = BackgroundStyle.current

    // Parallax: faded distant ridges behind the terrain, plus drifting squares and light beams.
    struct ParallaxLayer {
        let node: SKShapeNode
        let speedFactor: CGFloat      // fraction of the scroll speed
        let verticalFactor: CGFloat   // how much the layer follows the ship's height
        let brightness: CGFloat
        var offset: CGFloat = 0
        /// The two looks of the ridge (same phases); a tap on SHARP EDGES only swaps node.path.
        var sharpPath: CGPath? = nil
        var oldPath: CGPath? = nil
        /// How far it moves to leave the screen while the space debris passes (up for a top ridge, down for the others).
        var away: CGFloat = 0
    }
    var parallaxLayers: [ParallaxLayer] = []

    struct Drifter {
        let node: SKSpriteNode
        let speedFactor: CGFloat
        let baseY: CGFloat
        let verticalFactor: CGFloat
        var isSquare = false          // one of the classic background's drifting squares and diamonds
    }
    var drifters: [Drifter] = []
    var squaresShown = BackgroundStyle.showsSquares
    /// The painted walls, rocks and background (debug menu: PAINTED).
    let painted = PaintedLook()
    var paintedShown = BackgroundStyle.isPainted

    private var wallHue: CGFloat = 0               // the hue of the wall fill (set in updateColors)
    var shipCover: CGFloat = -1            // the cover last applied to the ship's edge (-1: not applied yet)

    /// The background elements (see `BackgroundItem`). The order is the order of the updates (the mothership comes
    /// before the sun) and of the tints (Antares comes before the Ring Nebula).
    let backgroundItems: [BackgroundItem] = [
        MothershipItem(), MoonItem(), AntaresItem(), RingNebulaItem(), SunItem(), SolarEclipseItem(),
        SpaceDebrisItem(), MonolithItem(), LivingPlanetItem(), BlackHoleItem()
    ]
    /// The scene SPACE DEBRIS of this run (see `DebrisPassage`); nil when it does not come.
    var debrisPassage: DebrisPassage?
    /// The scene MONOLITH of this run (see `MonolithPassage`); nil when it does not come.
    var monolithPassage: MonolithPassage?
    /// The scene LIVING PLANET of this run (see `PlanetPassage`); nil when it does not come.
    var planetPassage: PlanetPassage?
    /// The element of that scene: the ship can hit its growths, and it takes energy from the ship.
    private(set) lazy var livingPlanet = backgroundItems.lazy.compactMap { $0 as? LivingPlanetItem }.first
    let drainCover = SKShapeNode()     // the grey-green color of the ship while it loses energy
    var shownDrain: CGFloat = 0
    /// The final scene BLACK HOLE of this run (see `BlackHolePassage`); nil when it does not come.
    var blackHolePassage: BlackHolePassage?
    let infallCover = SKShapeNode()    // the red color of the ship near the black hole
    var normalFrameRate: Int?          // of the view, while the black hole makes it lower
    private lazy var backgroundScrollUpTo: (CGFloat) -> CGFloat = { [unowned self] time in self.distanceScrolled(upTo: time) }
    let scoreLabel = SKLabelNode(fontNamed: "Menlo-Bold")
    let bestLabel = SKLabelNode(fontNamed: "Menlo")
    private let streakLabel = SKLabelNode(fontNamed: "Menlo-Bold")   // Sprint: near misses in a row
    private let streakBig = SKLabelNode(fontNamed: "Menlo-Bold")     // the same, large and dimmed in the middle

    private let colorChangeLY: Double = 1040                         // the colors change every 1040 LY
    private var shownHue: CGFloat?                                   // the hue on screen; nil = take the target at once
    /// One hue for each 1040 LY, in turn: purple, brown, olive, rust, slate, plum.
    private let journeyHues: [CGFloat] = [0.74, 0.07, 0.20, 0.99, 0.52, 0.85]
    private let flash = SKSpriteNode(color: .white, size: .zero)
    lazy var glowTexture: SKTexture = GameScene.makeGlowTexture()
    lazy var squareTexture: SKTexture = GameScene.makeSquareTexture()

    /// Set by the app so it can come back when the select ship screen closes (it is opened from the settings screen).
    var onShipsClosed: (() -> Void)?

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

    // Ship selection screen
    private let shipsPanel = SKNode()
    private let shipsBackground = SKSpriteNode(color: .black, size: .zero)
    private let shipsTitle = SKLabelNode()
    private let shipsCloseBox = SKShapeNode()
    private var shipCells: [(ship: Ship, node: SKNode, frame: SKShapeNode)] = []
    private var isShipsOpen = false

    // MARK: - Terrain

    let terrainLookahead: CGFloat = CourseRules.terrainLookahead         // terrain is generated this far right of the screen edge
    /// One point of the terrain: how high the ground reaches up from the bottom edge,
    /// and how far the ceiling hangs down from the top edge.
    struct Segment {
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
        /// Only for the painted walls: finds this point again, and is the seed of its brush strokes.
        let paintID = UInt64.random(in: 0...UInt64.max)
    }
    /// The drawn version of one edge point: height and x offset, whether it is a tip, and the extra notch
    /// (x offset from this point, height) between this tip and the next one, if both are tips.
    struct EdgeLook {
        var height: CGFloat
        var dx: CGFloat
        var isTip: Bool
        var notch: CGPoint? = nil
        var notchDone = false
    }
    /// Sharp tunnel walls. The drawn edge is never nearer to the open space than the collision line.
    enum WallLook {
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
    var sharpEdgesShown = BackgroundStyle.hasSharpEdges
    var segments: [Segment] = []
    // The terrain generator (see `TerrainWalker`) with its own random numbers: a new seed for each run.
    var terrainRandom = SplitMix64(seed: 0)
    var terrainWalker: TerrainWalker = {
        var random = SplitMix64(seed: 0)   // only until the first resetTunnel
        return TerrainWalker(tuning: .adrift, height: 400, width: 800, random: &random)
    }()

    // MARK: - Rocks and missiles

    let rockSpawnOffset: CGFloat = CourseRules.rockSpawnOffset          // rocks appear this far right of the screen edge
    private let lateProgress: CGFloat = CourseRules.lateProgress            // from this progress on, rocks come closer together
    // Floating rocks in the open space between ground and ceiling.
    struct Obstacle {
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
    var obstacles: [Obstacle] = []
    // Missiles: a "!" and an arrow show a lane at the right edge, then after a short wait a white
    // square shoots along the lane with a trail of squares. A hit kills at once, shield or not.
    struct Missile {
        let warning: SKNode          // the "!", the arrow and the dotted lane
        let head: SKSpriteNode
        let y: CGFloat
        var timeLeft: CGFloat        // warning time left; when it is 0 the missile flies
        var flying = false
    }
    var missiles: [Missile] = []
    var missileTimer: CGFloat = 15   // seconds until the next warning
    let missileWarnTime: CGFloat = 1.8
    private let largeObstacleRadius: CGFloat = 40
    /// Part one of adding a rock: pick the random values (and check there is room) for a rock just
    /// off the right edge. Nothing is added to the scene here.
    enum SpawnPlan { case rock(GhostRun.Rock), noRoom, onScreen }

    let shieldScale: CGFloat = CourseRules.shieldScale
    let rockDriftChance: CGFloat = CourseRules.rockDriftChance   // chance that a rock drifts (doubles at full speed)
    let rockDriftSpeed: CGFloat = CourseRules.rockDriftSpeed    // a drifting rock moves this many times faster than the terrain
    var pendingDrift: Bool?              // whether the next rock drifts; chosen once per rock

    // MARK: - Music clock

    // Music clock and rocks on the beat (GameMusic.m4a: 170 BPM, beats 0...499 are used in each loop)
    let beatInterval: TimeInterval = CourseRules.beatInterval
    let beatsPerLoop = CourseRules.beatsPerLoop
    let musicSnapThreshold: TimeInterval = 0.1  // bigger difference to the track: jump to the track
    let musicCorrection: TimeInterval = 0.1     // smaller difference: fix this share per frame
    let firstRockMinSeconds: TimeInterval = 2   // the first rock is at least this far away
    var nextRockBeat = 0   // beat (0...499) on which the next rock reaches the ship
    var musicTime: TimeInterval = 0   // position in the current loop of the song

    // MARK: - Ghost race

    // Ghost race
    let ghostLead: CGFloat = 60                 // the ghost flies this many points in front of the player
    let ghostEndFade: CGFloat = 0.4             // seconds to fade out at the end of its path
    let raceMinWait: TimeInterval = 0.5         // shortest flat lead-in before a race (seconds)
    // Ghost race. `ghost` is the best recorded run (loaded once in setUp), `activeRace` is the copy
    // being raced right now (nil in normal runs) and `recording` is the run being recorded.
    var ghost: GhostRun?
    var isGhostRace = false
    var activeRace: GhostRun?
    var recording: GhostRun?
    var recNextMeter = 0
    var recPrevDistance: CGFloat = 0
    var recPrevY: CGFloat = 0
    var terrainReplayIndex = 0
    var rockReplayIndex = 0
    var rocksHandedOver = true
    var minNewRockCourseX: CGFloat?   // first new rock after the recorded ones must be beyond this
    var raceLeadIn: CGFloat = 0       // seconds of flat lead-in at the start of the race
    var ghostEndTimer: CGFloat = 0
    var ghostHitIndex = 0
    var ghostDeathShown = false
    let ghostShip = SKShapeNode()

    // MARK: - Versus race

    // Versus (seeded run): every phone makes the same course from one seed, in a fixed 800 x 400 play area.
    // `versusSeed` is nil in all normal runs and in the ghost race.
    var versusSeed: UInt64?
    var versusCourse: VersusCourse?
    var nextMissileIndex = 0
    var isVersusRun: Bool { versusSeed != nil }
    // Network race (a race from the Versus waiting room). It is a seeded run whose clock is the shared race clock.
    /// Where the session gets the values of the race from, and where it hears about the end of the player's run.
    weak var raceReporter: VersusRaceReporter?
    var isNetworkRace = false
    var networkStartAt: TimeInterval = 0       // the start of the race, on the clock of CACurrentMediaTime
    var clockCorrection: TimeInterval?         // CACurrentMediaTime() minus the time of update(), made once
    var networkTime: CGFloat = 0               // the shared race clock; goes on after the run of the player ends
    var versusHits = 0                         // rocks and missiles that hit the ship in this run
    var reportTimer: CGFloat = 0
    var songSyncDue: TimeInterval?             // the time of update() for the next measure of the song
    var songSyncStep = 0                       // 0 = first measure, 1 = measure again, 2 = done
    var opponentShips: [Int: OpponentShip] = [:]
    let countdownLabel = SKLabelNode(fontNamed: "Menlo-Bold")
    let flyingLabel = SKLabelNode(fontNamed: "Menlo")
    var shownCountdown = 0
    var shownFlying = ""
    /// Opponents are shown where they were this long ago, so that they fly correctly around the rocks and walls.
    let opponentDelay: CGFloat = 0.1
    #if DEBUG
    let versusInfoLabel = SKLabelNode(fontNamed: "Menlo")   // level, seed and fingerprint
    #endif

    // MARK: - Markers and places

    // The name of a place on the journey: fade in, stay, fade out (seconds), and its highest alpha.
    let placeMiddleFade: TimeInterval = 1.2  // the name in the middle fades away in this time
    private let placeHold: TimeInterval = 1.8
    private let placeFadeOut: TimeInterval = 0.35
    let placeAlpha: CGFloat = 0.6
    let placeAlphaBlackout: CGFloat = 0.45
    // Markers in the tunnel: the high score (trophy) and where the last run ended (cross).
    let recordMarker = SKNode()
    let recordLine = SKShapeNode()
    let crashMarker = SKNode()
    // Places of the journey: a white dotted line with the name beside it, for the next few places ahead.
    struct PlaceMarker {
        let node: SKNode
        let line: SKShapeNode
        let label: SKLabelNode
        var placeIndex = -1   // which entry of `journeyPlaces` the label shows now
    }
    var placeMarkers: [PlaceMarker] = []
    let crashLine = SKShapeNode()
    let finishMarker = SKNode()
    let finishLine = SKShapeNode()
    let finishIndicator = SKNode()
    let finishIndicatorLabel = SKLabelNode()
    let recordIndicator = SKNode()
    let recordIndicatorLabel = SKLabelNode()
    let crashIndicator = SKNode()
    let crashIndicatorLabel = SKLabelNode()
    let placeLabel = SKLabelNode()                           // the name of a place on the journey (bottom right corner)
    let placeMiddleLabel = SKLabelNode()                     // the same name in the middle; it only fades away
    var currentPlaceName: String?                            // the name in the corner (nil: none there)
    var nextPlaceIndex = 0                                   // the next place in `journeyPlaces`
    let milestoneLabel = SKLabelNode()                       // the distance in the middle, every 520 LY
    var lastMilestone = 0                                    // the last multiple of 520 LY that was passed
    let milestoneLY: Double = 520

    // MARK: - Medals

    // Medals (see Medals.swift). A seeded (Versus) run never gives or shows one.
    let medalFadeIn: TimeInterval = 0.2
    let medalHold: TimeInterval = 1.8
    let medalFadeOut: TimeInterval = 0.5
    let medalAlpha: CGFloat = 0.85
    private let medalPictureSize: CGFloat = 64
    private let medalPictureRise: CGFloat = 62          // the picture's center is this far above the middle
    let medalResultSize: CGFloat = 40           // result screen
    let medalResultGap: CGFloat = 8
    let medalResultMax = 4
    let medalMoment = SKNode()                  // the picture and the text in the middle of the screen
    let medalMomentPicture = SKSpriteNode()
    let medalMomentLabel = SKLabelNode()
    let medalMomentName = SKLabelNode()      // a place medal: the name of the place under the picture
    var medalTextures: [Medal: SKTexture] = [:] // loaded one time in setUp
    var medalShowing: Medal?                    // on the screen now
    var medalQueue: [Medal] = []                // waiting for the one on the screen
    var newMedals: [Medal] = []                 // earned for the first time in this run, newest first
    let goMedals = SKNode()                     // result screen: the new medals, top right
    // Counters of the run (set in startGame)
    var rockHits = 0                            // calls of hitObstacle
    var closeCalls = 0                          // rocks passed at a very short distance
    var shieldWasEmpty = false                  // the shield went to 0 in this run
    // Easter eggs (see EasterEggs.swift)
    let goldenRecord = SKSpriteNode()           // the golden record, drawn one time in setUp
    var recordLaunchTime: CGFloat?              // run time at which it comes in; nil = no record this run
    var recordIsOut = false
    var isAnswerRun = false                     // this crash shows THE ANSWER on the result screen
    var missilesEvaded = 0                      // EVASION: missiles that left the screen without a hit
    var emptyShieldLightYears = 0.0             // LAST LIGHT: LY flown with shieldPoints at 0
    var medalLightYears = 0.0                   // LY at the last frame, for the difference

    // MARK: - Result screen and pause

    // Pause: a button in the top left while playing, and a screen with a RESUME button.
    var isGamePaused = false
    let pauseButton = SKShapeNode()
    let pausePanel = SKNode()
    let pauseDim = SKSpriteNode(color: .black, size: .zero)
    let pauseTitle = SKLabelNode()
    let resumeButton = SKShapeNode()
    let resumeLabel = SKLabelNode()
    /// The text of the CONTINUE button on the result screen (NEXT: ASTRAY after a completed level).
    var continueTitle = "PLAY AGAIN"
    // Game over screen (drawn on the camera)
    let gameOverPanel = SKNode()
    let goScore = SKLabelNode()
    let goSub = SKLabelNode()
    let goUnit = SKLabelNode()         // under the big number: "LIGHT-YEARS FROM HOME" (not in Sprint)
    let goMode = SKLabelNode()         // the name of the mode, small, at the top
    let goSplitTable = SKNode()        // Sprint: split times of this run and the best ones, as a small table
    let goContinueButton = SKShapeNode()
    let goContinueLabel = SKLabelNode()
    let goGhostButton = SKShapeNode()
    let goGhostLabel = SKLabelNode()
    let lobbyIcon = SKShapeNode()
    /// Set by the app so the landing screen can be shown again.
    var onReturnToLobby: (() -> Void)?

    // MARK: - Ship look

    let ship = SKNode()
    let shipBody = SKShapeNode()
    /// Current neon color of the ship: used for the explosion and the GLOW exhaust.
    private var shipGlowColor = UIColor.white
    /// Translucent hexagon drawn around the ship.
    let shield = SKShapeNode()
    let shipSprite = SKSpriteNode()
    /// Cracks on the hull show how much shield is gone: a few after one lost point, more after two.
    /// Clipped to the hull outline, so they never stick out past the edge.
    let crackCrop = SKCropNode()
    let crackMinor = SKShapeNode()
    let crackMore = SKShapeNode()
    /// The inside of the shield is a liquid that fills up as the shield comes back: its level follows the
    /// shield points plus the progress towards the next one, so it is full exactly when the point is back.
    let liquidCrop = SKCropNode()
    let liquid = SKShapeNode()
    var shieldBounds = CGRect(x: -12, y: -10, width: 24, height: 20)
    var shieldLevel: CGFloat = 1        // 0...1: how full the shield is (shown)
    var liquidWave: CGFloat = 0
    var liquidDrawnFull = false
    /// Clipped to the hull outline: a grey back section plus a thin dark line where it meets the front.
    let hullSplit = SKCropNode()
    /// The rolling band of CHEVRON (nil for the other ships).
    var shipBand: ShipBand?
    var shipPaint: ShipPaintNode?
    let windowRadius: CGFloat = 2.6
    var windowX: CGFloat = 2.5
    private let windowSpinRate: CGFloat = 0.025   // radians per point of vertical travel
    let bandRolls = true                  // false: the red parts of the ships do not move
    /// Clipped to the hull outline, so the window never sticks out past the edge.
    let windowCrop = SKCropNode()
    let windowNode = SKNode()
    var windowPhase: CGFloat = 0
    var windowTravel: CGFloat = 3         // how far the window moves up/down the hull

    // MARK: - Exhaust

    let trail = SKEmitterNode()
    /// Smoke from a damaged ship: flat squares in black, grey and dark grey (one emitter for each shade).
    let smokeEmitters: [SKEmitterNode] = [SKEmitterNode(), SKEmitterNode(), SKEmitterNode()]
    // Flat exhaust (wedge styles): a unit triangle (length 1, height 1) scaled each frame.
    let flame = SKNode()
    let flameOuter = SKShapeNode()
    let flameCore = SKShapeNode()
    let debris = SKEmitterNode()
    // Mixed style: three streams that shed single flat shapes (sprites, so every shape and color
    // can be picked per piece). `mixedTrail` marks where they start; the pieces live in `mixedLayer`.
    let mixedTrail = SKNode()
    let mixedLayer = SKNode()
    let mixedStreamAngles: [CGFloat] = [-0.4, 0, 0.4]   // radians from straight back
    // Only a few of the seven shapes are in play at a time; one of them is swapped every few seconds.
    var mixedShapePool: [MixedShape] = [.dash, .heart, .plus, .crescent]
    var mixedPoolTimer: CGFloat = 2
    var mixedLastShape: MixedShape?
    var mixedStreamActive = [false, true, false]        // is the stream shedding right now?
    var mixedStreamTimers: [CGFloat] = [0.4, 0.5, 0.2]  // seconds until the stream starts or stops
    var mixedEmitTimers: [CGFloat] = [0, 0, 0]          // seconds until the stream sheds its next piece
    lazy var mixedTextures: [MixedShape: SKTexture] =
        Dictionary(uniqueKeysWithValues: MixedShape.allCases.map { ($0, $0.texture()) })
    var trailConfig = TrailConfig.current
    var flameFlicker: CGFloat = 1
    var flameFlickerTimer: CGFloat = 0
    var flameSlide: CGFloat = 0   // the flame's vertical offset from the ship's center
    var flameSwing: CGFloat = 0   // the flame's angle relative to the ship
    /// The shapes of the Mixed exhaust style, each with its own color.
    enum MixedShape: CaseIterable {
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

    // MARK: - Sprint

    // Sprint mode: fly sprintDistance meters as fast as possible. Skimming the ground or the ceiling gives a boost.
    let sprintDistance = CGFloat(GameMode.sprintMeters)   // meters
    let sprintBoostMax: CGFloat = 0.25          // extra speed at full boost (share of the normal speed)
    private let sprintSkimDistance: CGFloat = 36        // points to the ground/ceiling that count as skimming
    let sprintBoostHold: CGFloat = 0.35         // seconds the boost stays active after moving away
    let sprintBoostRise: CGFloat = 0.15         // seconds from 0 to 1 while active
    let sprintBoostFall: CGFloat = 0.4          // seconds from 1 to 0 when not active
    let sprintRockBoost: CGFloat = 0.5         // boost level after hitting a small rock (weaker than skimming)
    let sprintRockBoostTime: CGFloat = 0.8      // seconds for that boost to fade to 0
    let sprintStreakMax = 3                    // near misses in a row that give the streak boost
    let sprintStreakBoost: CGFloat = 0.10       // extra speed (share) while the streak is at its maximum
    let sprintStreakRamp: CGFloat = 0.15        // seconds for that extra speed to switch on or off
    let sprintStreakMissesAllowed = 1           // rocks that can be passed without a near miss, in a row
    // Sprint harvest: a near miss with a missing shield point pulls energy out of the rock (see `startHarvest`).
    let harvestSquares = 10                    // squares that come out of one rock
    let harvestHang: CGFloat = 0.25            // seconds: the squares break free and slow down
    let harvestStagger: CGFloat = 0.25         // seconds between the first and the last square leaving
    let harvestPull: CGFloat = 0.4             // seconds for one square to fly to the ship
    let sprintSplitMeters = [500, 1000, 1500, 2000, 2500, 3000]   // run time is noted when passing these
    private let sprintFinishScroll: CGFloat = 0.3       // scroll speed after the finish (share)
    private let sprintFinishSlowTime: CGFloat = 0.6     // seconds to slow down to that speed
    private let sprintRockFadeTime: TimeInterval = 0.3  // rocks fade out at the finish
    private let sprintResultDelay: TimeInterval = 0.7   // seconds from the finish to the result screen
    let sprintSampleSpacing: CGFloat = 16       // largest gap between terrain samples in the room check
    /// Sprint: energy pulled out of a rock that the ship passed at a very short distance. After
    /// `harvestHang + harvestStagger + harvestPull` seconds it gives one shield point.
    struct HarvestSquare {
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
    struct Harvest {
        let rock: SKNode              // the harvest ends without a reward if the ship hits this rock
        var age: CGFloat = 0
        var squares: [HarvestSquare]
    }
    var harvests: [Harvest] = []
    // Sprint boost: 0...1, always 0 in the other modes.
    var boost: CGFloat = 0
    var boostHold: CGFloat = 0
    var skimBoost: CGFloat = 0   // the part from skimming the ground or ceiling
    // Sprint streak: near misses of rocks in a row. One rock can be passed without a near miss for free.
    var streak = 0
    var streakMisses = 0         // rocks passed without a near miss since the last near miss
    var streakBoost: CGFloat = 0 // 0...1, the extra speed while the streak is at its maximum
    private var shownStreak = -1
    var rockBoost: CGFloat = 0   // the part from hitting a small rock; `boost` is the larger of the two
    var finishTimer: CGFloat = 0
    var finishedTime = 0   // Sprint only: hundredths of a second
    /// Sprint: the run time (hundredths of a second) at each of `sprintSplitMeters` passed so far in this run.
    var splitTimes: [Int] = []
    // Sprint: the best time in hundredths of a second (0 = no time yet).
    private var sprintBestTime = 0 {
        didSet { if sprintBestTime != oldValue { SavedResults.sprintBestTime = sprintBestTime } }
    }
    /// Sprint: the best time (hundredths of a second) for each split, 0 = none yet.
    var sprintBestSplits: [Int] = [] {
        didSet { if sprintBestSplits != oldValue { SavedResults.sprintBestSplits = sprintBestSplits } }
    }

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
        loadSavedResults()
        observeAppActivity()

        addChild(cam)
        camera = cam

        buildWalls()
        buildExhaust()
        buildSmoke()
        buildShip()
        buildGhostShip()
        buildSpeedLines()
        buildHUD()
        buildMiddleTexts()
        buildGoldenRecord()
        buildNetworkRaceUI()
        buildVersusInfoLabel()
        buildFlash()
        buildDarkLayers()

        buildShieldHUD()
        buildPauseUI()
        buildShipsPanel()
        buildScoresPanel()
        buildGameOverPanel()
        applyShip()
        buildMarkers()
    }

    /// The saved best scores, the Sprint times and the ghost are read one time, here.
    private func loadSavedResults() {
        for mode in GameMode.allCases {
            if SavedResults.hasDistanceResult(mode) {
                bests[mode] = SavedResults.best(mode)
                lastCrashes[mode] = SavedResults.lastCrash(mode)
            }
        }
        sprintBestTime = SavedResults.sprintBestTime
        sprintBestSplits = SavedResults.sprintBestSplits
        // The ghost is read from disk one time, here. No usable file means no ghost.
        ghost = GhostStore.load()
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
    }

    /// A run pauses when the app becomes inactive. When it is active again, the game stays paused until a tap.
    private func observeAppActivity() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pauseForInactiveApp() }
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isGamePaused else { return }
                self.isPaused = true   // SpriteKit may have set it back to false
            }
        }
    }

    /// Ground and ceiling: a dark filled shape with a thick edge line.
    private func buildWalls() {
        for wall in [topWall, bottomWall] {
            wall.lineWidth = 7
            wall.lineJoin = .miter
            wall.miterLimit = 10
            wall.zPosition = 1
            addChild(wall)
        }
    }

    /// The exhaust nodes: the trail, the flat flame, the sparks and the layer of the mixed style.
    private func buildExhaust() {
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
    }

    /// Smoke: the ship releases it while it is damaged (see updateShieldDisplay). The particles stay in the scene.
    private func buildSmoke() {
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
    }

    /// The ship: the white dart, the exhaust, the hull parts and the shield, in this order.
    private func buildShip() {
        shipBody.path = GameScene.dartPath(scale: 1)
        shipBody.fillColor = .white
        shipBody.strokeColor = .clear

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
    }

    /// Ghost ship: see-through outline, just behind the player's ship. No glow, exhaust or collision.
    private func buildGhostShip() {
        ghostShip.strokeColor = UIColor(white: 1, alpha: 0.6)
        ghostShip.fillColor = UIColor(white: 1, alpha: 0.15)
        ghostShip.lineWidth = 1.5
        ghostShip.glowWidth = 0
        ghostShip.zPosition = 4.5
        ghostShip.isHidden = true
        addChild(ghostShip)
    }

    /// Speed lines behind the walls, so you only see them in the tunnel.
    private func buildSpeedLines() {
        for _ in 0..<16 {
            let line = SKSpriteNode(color: .white, size: CGSize(width: 50, height: 1.5))
            line.zPosition = -1
            line.blendMode = .add
            line.userData = ["factor": CGFloat.random(in: 1.2...2.2)]
            addChild(line)
            speedLines.append(line)
        }
    }

    /// HUD on the camera, so it does not move with the shake.
    private func buildHUD() {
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
    }

    /// The texts in the middle: the streak, the name of a place, the distance and the medal.
    private func buildMiddleTexts() {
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
    }

    /// DEBUG only: level, seed and fingerprint of a seeded run.
    private func buildVersusInfoLabel() {
        #if DEBUG
        versusInfoLabel.fontSize = 10
        versusInfoLabel.fontColor = UIColor(white: 1, alpha: 0.6)
        versusInfoLabel.horizontalAlignmentMode = .left
        versusInfoLabel.verticalAlignmentMode = .bottom
        versusInfoLabel.zPosition = 100
        versusInfoLabel.isHidden = true
        cam.addChild(versusInfoLabel)
        #endif
    }

    private func buildFlash() {
        flash.alpha = 0
        flash.zPosition = 90
        flash.blendMode = .add
        cam.addChild(flash)
    }

    /// The dark layers (Blackout, Moon, Eclipse) and the beam and the glow of the Eclipse.
    private func buildDarkLayers() {
        // Blackout: a black layer over the tunnel (z 3.5), under the ship (5), the exhaust (4),
        // the distance indicators (4), explosions (6) and the HUD.
        darkness.zPosition = 3.5
        darkness.isHidden = true
        cam.addChild(darkness)

        // Moon: its dark layer (z 3.4) goes on the camera, above the background, walls, rocks and middle texts.
        for item in backgroundItems { item.attach(to: cam) }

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
    }

    /// The record, crash, place and finish markers and the indicators at the edge.
    private func buildMarkers() {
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

    // MARK: - Shield HUD and hits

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
    func updateShieldDisplay(dead: Bool = false) {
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
    func hitByMissile() {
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

    /// The close button of a panel: the same dimmed square with an X as the SwiftUI screens (`PanelCloseButton`).
    private func styleCloseBox(_ box: SKShapeNode) {
        box.path = CGPath(rect: CGRect(x: -22, y: -22, width: 44, height: 44), transform: nil)
        box.strokeColor = UIColor(white: 1, alpha: 0.35)
        box.fillColor = .clear
        box.lineWidth = 1.5
        let x = CGMutablePath()
        x.move(to: CGPoint(x: -7, y: -7)); x.addLine(to: CGPoint(x: 7, y: 7))
        x.move(to: CGPoint(x: -7, y: 7)); x.addLine(to: CGPoint(x: 7, y: -7))
        let cross = SKShapeNode(path: x)
        cross.strokeColor = UIColor(white: 1, alpha: 0.55)
        cross.lineWidth = 2
        box.addChild(cross)
    }

    /// Top left, where `PanelCloseButton` is: 20 points from the safe area, 12 from the top.
    private func placeCloseBox(_ box: SKShapeNode) {
        box.position = CGPoint(x: -size.width / 2 + safeInset(.left) + 42, y: size.height / 2 - 34)
    }

    // MARK: - Select ship screen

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

        styleCloseBox(shipsCloseBox)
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
        placeCloseBox(shipsCloseBox)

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

    func openShips() {
        // Reached from the settings screen (SwiftUI), which is closed by then.
        isShipsOpen = true
        layoutShipsPanel()
        refreshShipCells()
        shipsPanel.isHidden = false
    }

    private func closeShips() {
        isShipsOpen = false
        shipsPanel.isHidden = true
        onShipsClosed?()
    }

    private func handleShipsTap(at point: CGPoint) {
        if shipsCloseBox.frame.insetBy(dx: -16, dy: -16).contains(point) {
            Haptics.tap()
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

    /// Hundredths of a second as "47.82".
    static func formatTime(_ hundredths: Int) -> String {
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

        styleCloseBox(scoresCloseBox)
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
        scoresTitle.position = CGPoint(x: 0, y: size.height / 2 - 34)   // level with the close button
        placeCloseBox(scoresCloseBox)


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

    // MARK: - Spaced text

    func spaced(_ text: String, size: CGFloat, weight: UIFont.Weight,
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

    /// Size over a flat particle's life: small, then bigger, then small again.
    static func sizeSequence(peak: CGFloat) -> SKKeyframeSequence {
        SKKeyframeSequence(keyframeValues: [peak * 0.4, peak, peak * 0.25], times: [0, 0.4, 1])
    }

    /// Opacity over a flat particle's life: solid for the first half, then fading out to nothing.
    static func fadeSequence() -> SKKeyframeSequence {
        SKKeyframeSequence(keyframeValues: [1, 1, 0], times: [0, 0.5, 1])
    }

    // MARK: - Debug toggles

    /// Picks up debug-menu changes (trail style, background style, sharp edges, squares and the background elements).
    func checkDebugToggles() {
        // Only the debug menu changes these, and it is only reachable while the scene is ready.
        if state == .ready {
            if TrailConfig.current != trailConfig { applyTrailStyle() }
            if BackgroundStyle.current != backgroundStyle { buildLandscape() }
            paintedShown = BackgroundStyle.isPainted   // updateParallax turns it on or off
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
            // The background elements: only isHidden changes (see the elements).
            let world = makeBackgroundWorld()
            for item in backgroundItems { item.applyToggle(world) }
        }
    }

    // MARK: - Layout

    private func layout() {
        cam.position = CGPoint(x: size.width / 2, y: size.height / 2)
        flash.size = CGSize(width: size.width + 80, height: size.height + 80)
        darkness.size = flash.size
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
        layoutShipsPanel()
        layoutScoresPanel()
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

    func resetGame() {
        endPauseForReset()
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
        debrisPassage = nil
        monolithPassage = nil
        planetPassage = nil
        endBlackHoleFall()
        let backgroundWorld = makeBackgroundWorld()
        for item in backgroundItems { item.reset(backgroundWorld) }   // the ship starts inside the mothership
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

    func startGame() {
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
        debrisPassage = planDebrisPassage()
        monolithPassage = planMonolithPassage()
        planetPassage = planPlanetPassage()
        blackHolePassage = planBlackHolePassage()
        if debrisPassage != nil { MusicPlayer.shared.debrisRumble.prepare() }
        if planetPassage != nil { MusicPlayer.shared.planetSound.prepare() }
        if blackHolePassage != nil {
            MusicPlayer.shared.blackHoleSound.prepare()
            MusicPlayer.shared.farMusic.prepare()
        }
        let backgroundWorld = makeBackgroundWorld()
        for item in backgroundItems { item.start(backgroundWorld) }   // aligns the mothership; the shapes on Antares start again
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
    /// success pulse. `present` shows the result screen after `sprintResultDelay`. After the black hole it is dark and
    /// silent first: the ship is gone, and the pulse, the music and the result come later.
    func beginFinish(present: @escaping () -> Void) {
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
        let hasBlackHole = blackHolePassage != nil
        if hasBlackHole {
            ship.isHidden = true
        } else {
            MusicPlayer.shared.menu()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        updateHUD()

        run(SKAction.sequence([
            SKAction.wait(forDuration: hasBlackHole ? TimeInterval(BlackHolePassage.result - BlackHolePassage.arrives)
                                                    : sprintResultDelay),
            SKAction.run { [weak self] in
                guard let self, self.state == .finished else { return }
                present()
                if hasBlackHole {
                    self.fadeInBlackHoleResult()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
                self.canRestart = true
            }
        ]), withKey: "showResult")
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
        if isShipsOpen {
            handleShipsTap(at: touch.location(in: cam))
            return
        }
        if isScoresOpen {
            let point = touch.location(in: cam)
            if scoresCloseBox.frame.insetBy(dx: -16, dy: -16).contains(point) {
                Haptics.tap()
                closeScores()
            } else {
                scoresTouchStart = point   // decided in touchesEnded: swipe or header tap
            }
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
        if isGamePaused {
            // Frozen: nothing moves, and the clock does not run. SpriteKit can set isPaused back to false when the
            // app becomes active again, so it is set again here (the actions must stay stopped).
            if !isPaused { isPaused = true }
            return
        }
        let dt = CGFloat(lastTime == 0 ? 0 : min(currentTime - lastTime, 1.0 / 30.0))
        lastTime = currentTime
        pauseButton.isHidden = state != .playing || isNetworkRace   // no pause in a network race
        if isNetworkRace, clockCorrection == nil {
            // update() and CACurrentMediaTime() should be the same clock; if not, the difference is corrected.
            let difference = CACurrentMediaTime() - currentTime
            clockCorrection = abs(difference) < 0.1 ? 0 : difference
        }
        updateShieldLiquid(dt: dt)
        updateSceneSounds()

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
            distance += (mode == .sprint ? speedValue : startSpeed) * step / metersPerPoint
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
            } else if let blackHolePassage, blackHolePassage.isTest, runTime >= blackHolePassage.arrival {
                completeBlackHoleTest()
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
        var backgroundWorld = makeBackgroundWorld(scrolled: scrolled, dt: dt)
        for item in backgroundItems {
            item.update(backgroundWorld)
            item.publish(into: &backgroundWorld)   // the mothership gives the sun the place of its exit
        }
        updateShipEdge()
        updateShipDrain()
        updateGoldenRecord(scrolled: scrolled, dt: dt)
        updateObstacles(scrolled: scrolled, dt: dt)
        updateMissiles(dt: dt)
        updateColors(dt: dt)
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
        fallIntoBlackHole(dt: dt)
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

        // The dark growths before the living planet: 2 shield points, as a large rock. Each one hits only one time.
        if planetPassage != nil, livingPlanet?.strikes(ship.position, radius: shipRadius * 0.8, sceneSize: size) == true {
            hitByMissile()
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
        // The black hole has its own light: the dark layer, the beam and the glow go away.
        let ownLight = 1 - DebrisPassage.smooth(blackHoleTime ?? 0, 1, 7)
        eclipseDark.alpha *= ownLight
        guard state != .crashed else { return }
        if ownLight < 1 {
            for beam in eclipseBeams { beam.alpha = ownLight }
        }
        eclipseGlow.alpha = eclipseGlowAlpha * ownLight
        let c = cos(ship.zRotation), s = sin(ship.zRotation)
        let nose = CGPoint(x: ship.position.x + eclipseNoseOffset * c, y: ship.position.y + eclipseNoseOffset * s)
        for beam in eclipseBeams {
            beam.position = nose
            beam.zRotation = eclipseBeamFollow * ship.zRotation
        }
        eclipseGlow.position = CGPoint(x: ship.position.x + eclipseGlowOffset * c,
                                       y: ship.position.y + eclipseGlowOffset * s)
    }

    // MARK: - Colors, camera and HUD

    /// The values that the background elements read in this frame.
    func makeBackgroundWorld(scrolled: CGFloat = 0, dt: CGFloat = 0) -> BackgroundWorld {
        BackgroundWorld(size: size, style: backgroundStyle, mode: mode, isReady: state == .ready, dt: dt, scrolled: scrolled,
                        distance: distance, runTime: runTime, shipPosition: ship.position,
                        middleTextStrength: middleTextStrength(), skyColor: backgroundColor, mothershipExitX: nil,
                        scrollUpTo: backgroundScrollUpTo, debrisTime: debrisPassage.map { runTime - $0.start },
                        monolithTime: monolithPassage.map { runTime - $0.start },
                        planetTime: planetPassage.map { runTime - $0.start }, blackHoleTime: blackHoleTime)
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
        let cover = backgroundItems.map(\.shipCover).max() ?? 0
        guard cover != shipCover else { return }
        shipCover = cover
        shipBody.strokeColor = UIColor(hue: wallHue, saturation: 0.2, brightness: 0.08, alpha: cover)
        shipBody.lineWidth = 1.5
        shield.strokeColor = UIColor(white: 1 - 0.8 * cover, alpha: 0.55)
    }

    private func updateColors(dt: CGFloat) {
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
            current = (current + diff * (1 - pow(1 - 0.04, dt * 120)) + 1).truncatingRemainder(dividingBy: 1)
            shownHue = current
            hue = current
        case .calm: hue = 0.55
        case .nightSky: hue = 0.70
        }
        wallHue = hue
        // The moon follows the hue of the background; it is darker than the ship and the texts.
        for item in backgroundItems { item.updateColors(hue: hue, style: backgroundStyle) }
        let neon = UIColor(hue: hue, saturation: 0.85, brightness: 1, alpha: 1)
        // Open, muted space; the terrain is dark with a lighter edge line.
        var rockEdge = UIColor(hue: hue, saturation: 0.25, brightness: 0.28, alpha: 1)
        // Ring Nebula: the edge line of the walls and rocks gets its color too (not in ECLIPSE, see below).
        for item in backgroundItems {
            if let tint = item.tint(.edge, style: backgroundStyle) { rockEdge = GameScene.blend(rockEdge, tint.color, tint.strength) }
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
        // Ring Nebula: the sky has the color of the center of the nebula (after the red of Antares).
        for item in backgroundItems {
            if let tint = item.tint(.sky, style: backgroundStyle) {
                backgroundColor = GameScene.blend(backgroundColor, tint.color, tint.strength)
            }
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
            for item in backgroundItems {
                if let tint = item.tint(.ridge(brightness: layer.brightness), style: backgroundStyle) {
                    ridgeColor = GameScene.blend(ridgeColor, tint.color, tint.strength)
                }
            }
            layer.node.fillColor = ridgeColor
        }
        // Eclipse: solid white rocks, fill and edge, no glow.
        let eclipseRock = UIColor(white: eclipseRockWhite, alpha: 1)
        let rockFill = isEclipse ? eclipseRock : UIColor(hue: hue, saturation: 0.2, brightness: 0.07, alpha: 1)
        for obstacle in obstacles {
            obstacle.node.fillColor = rockFill
            obstacle.node.strokeColor = isEclipse ? eclipseRock : (painted.isActive ? rockFill : edge)
        }
        shipGlowColor = neon
        if trailConfig.style == .glow { trail.particleColor = neon }
        painted.updateColors(hue: hue, flash: edgeFlash) { target in
            backgroundItems.compactMap { $0.tint(target, style: backgroundStyle) }
        }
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
        let scoreText = "\(lightYearsText(shownLightYears)) LY"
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

    private static func makeSquareTexture(size: CGFloat = 8) -> SKTexture {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let image = renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        }
        return SKTexture(image: image)
    }

    private static func blend(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        BackgroundColors.blend(a, b, t)
    }
}
