import Foundation
import CoreGraphics

// MARK: - Shared rules

/// Values that the scene and the course maker both need. They live here only, so the two cannot drift apart.
enum CourseRules {
    static let segmentSpacing: Double = 32      // distance between tunnel points
    static let midSpeedTime: Double = 11.3      // seconds into the run when midSpeed is reached
    static let maxSpeedTime: Double = 66        // seconds into the run when maxSpeed is reached
    static let beatInterval: Double = 60.0 / 170.0
    static let beatsPerLoop = 500               // GameMusic.m4a: beats 0...499 are used in each loop
    static let metersPerPoint: Double = 20      // matches `distance += speed * dt / 20`
    static let shipRadius: Double = 8
    static let rockSpawnOffset: Double = 360    // rocks appear this far right of the screen edge
    static let terrainLookahead: Double = 480   // terrain is generated this far right of the screen edge
    static let lateProgress: Double = 0.75      // from this progress on, rocks come closer together
    static let toothHeight: Double = 0.03       // tallest wall tooth, as a part of the screen height
    static let shieldScale: Double = 1.25
    static let rockDriftChance: Double = 0.3    // chance that a rock drifts (doubles at full speed)
    static let rockDriftSpeed: Double = 1.6     // a drifting rock moves this many times faster than the terrain
}

/// Everything that makes one level different from another. The scene reads the values of the
/// current mode (see `forMode`). Eclipse, Blackout, One life and Sprint use the ADRIFT values.
/// midSpeedTime, maxSpeedTime, rock sizes, collision distances, the shield (2 points) and the damage
/// are the same for all levels. Rocks must not get larger: the terrain is only generated
/// `terrainLookahead` points past the screen edge.
struct LevelTuning {
    let startSpeed: CGFloat       // points per second at the start of a run (0 s)
    let midSpeed: CGFloat         // points per second at midSpeedTime
    let maxSpeed: CGFloat         // top speed, reached at maxSpeedTime and kept after
    let fourBeatEarly: CGFloat    // chance of a 4 beat gap before midSpeedTime (else 2)
    let twoBeatMid: CGFloat       // chance of a 2 beat gap until lateProgress (else 4)
    let twoBeatLate: CGFloat      // chance of a 2 beat gap after lateProgress (else 4)
    let pairMid: CGFloat          // chance of a pair (second rock on the next beat), midSpeedTime to lateProgress
    let pairLate: CGFloat         // the same after lateProgress
    let largeRock: CGFloat        // chance that a rock is large
    let minOpen: CGFloat          // smallest open space between ground and ceiling (part of the height)
    let maxSlope: CGFloat         // steepest slope of the terrain (times segmentSpacing)
    // Sections of 10: how many are ground only, ceiling only, both. The rest (to 10) is open space.
    let groundSections: Int
    let ceilingSections: Int
    let bothSections: Int
    let shieldRegen: CGFloat?     // seconds per regained shield point; nil = never
    let passEase: Double          // 1 = normal; lower makes the high pass shorter (see HighPass)
    let passGap: ClosedRange<Double>   // seconds of normal tunnel after a high pass

    static let adrift = LevelTuning(
        startSpeed: 900, midSpeed: 1100, maxSpeed: 1500,
        fourBeatEarly: 0.7, twoBeatMid: 0.7, twoBeatLate: 0.9, pairMid: 0, pairLate: 0,
        largeRock: 0.12, minOpen: 0.45, maxSlope: 0.9,
        groundSections: 4, ceilingSections: 3, bothSections: 2, shieldRegen: 5, passEase: 1.0, passGap: 12...20)
    static let astray = LevelTuning(
        startSpeed: 1000, midSpeed: 1250, maxSpeed: 1600,
        fourBeatEarly: 0.4, twoBeatMid: 0.85, twoBeatLate: 1.0, pairMid: 0, pairLate: 0,
        largeRock: 0.15, minOpen: 0.42, maxSlope: 0.9,
        groundSections: 3, ceilingSections: 3, bothSections: 3, shieldRegen: 8, passEase: 0.95, passGap: 10...17)
    static let forsaken = LevelTuning(
        startSpeed: 1100, midSpeed: 1400, maxSpeed: 1700,
        fourBeatEarly: 0.2, twoBeatMid: 1.0, twoBeatLate: 1.0, pairMid: 0.2, pairLate: 0.3,
        largeRock: 0.15, minOpen: 0.38, maxSlope: 0.9,
        groundSections: 3, ceilingSections: 3, bothSections: 4, shieldRegen: nil, passEase: 0.90, passGap: 8...14)
    static let comet = LevelTuning(
        startSpeed: 1300, midSpeed: 1600, maxSpeed: 2000,
        fourBeatEarly: 1.0, twoBeatMid: 0.3, twoBeatLate: 0.4, pairMid: 0, pairLate: 0,
        largeRock: 0, minOpen: 0.45, maxSlope: 0.6,
        groundSections: 4, ceilingSections: 3, bothSections: 1, shieldRegen: 5, passEase: 1.0, passGap: 12...20)

    /// The values of a mode. Only astray, forsaken and comet differ from ADRIFT.
    static func forMode(_ mode: GameMode) -> LevelTuning {
        switch mode {
        case .astray: .astray
        case .forsaken: .forsaken
        case .comet: .comet
        case .adrift, .eclipse, .blackout, .oneLife, .sprint: .adrift
        }
    }
}

/// The speed of the tunnel, depending only on the seconds since the run started, and the distance it scrolls.
/// The scene and the course maker both use this, so they always agree.
struct SpeedProfile {
    let start: Double
    let mid: Double
    let max: Double

    /// Speed in points per second: linear 0 s → midSpeedTime (start → mid), then linear → maxSpeedTime
    /// (mid → max), and max after that.
    func speed(at runTime: Double) -> Double {
        let midTime = CourseRules.midSpeedTime, maxTime = CourseRules.maxSpeedTime
        if runTime <= 0 { return start }
        if runTime < midTime { return start + (mid - start) * runTime / midTime }
        if runTime < maxTime { return mid + (max - mid) * (runTime - midTime) / (maxTime - midTime) }
        return max
    }

    /// Distance in points that the tunnel scrolls from the start of the run until `time` seconds in
    /// (the area under `speed(at:)`, using the same breakpoints).
    func distance(upTo time: Double) -> Double {
        // Before the start (lead-in of a ghost race) the speed is the start speed.
        guard time > 0 else { return start * time }
        let midTime = CourseRules.midSpeedTime, maxTime = CourseRules.maxSpeedTime
        let rise1 = mid - start
        let rise2 = max - mid
        let t1 = Swift.min(time, midTime)
        var total = start * t1 + rise1 * t1 * t1 / (2 * midTime)
        if time > midTime {
            let t2 = Swift.min(time, maxTime) - midTime
            total += mid * t2 + rise2 * t2 * t2 / (2 * (maxTime - midTime))
        }
        if time > maxTime { total += max * (time - maxTime) }
        return total
    }

    /// The inverse of `distance(upTo:)`, in closed form: the run time at which the tunnel has scrolled `scroll`
    /// points. Before the start (scroll below 0) the time is negative.
    func time(atDistance scroll: Double) -> Double {
        if scroll <= 0 { return scroll / start }
        let midTime = CourseRules.midSpeedTime, maxTime = CourseRules.maxSpeedTime
        // Each part solves a * t^2 + b * t = s; the form 2s / (b + sqrt(b^2 + 4as)) is stable when a is 0.
        let firstEnd = distance(upTo: midTime)
        if scroll <= firstEnd {
            let rise = mid - start
            return 2 * scroll / (start + (start * start + 2 * rise * scroll / midTime).squareRoot())
        }
        let secondEnd = distance(upTo: maxTime)
        if scroll <= secondEnd {
            let rest = scroll - firstEnd
            let rise = max - mid
            let length = maxTime - midTime
            return midTime + 2 * rest / (mid + (mid * mid + 2 * rise * rest / length).squareRoot())
        }
        return maxTime + (scroll - secondEnd) / max
    }

    /// 0 at the start speed, 1 at the top speed.
    func progress(at runTime: Double) -> Double {
        Swift.min(1, Swift.max(0, (speed(at: runTime) - start) / Swift.max(max - start, 1)))
    }
}

// MARK: - High pass

/// The "high pass": the floor climbs high into the screen, then drops while the roof comes far down, so the ship must
/// fly over a high floor and then dive below a low roof. One place for the shape, used by the scene and the course maker.
enum HighPass {
    static let firstWait: ClosedRange<Double> = 9...14   // seconds of normal tunnel before the first pass of a run

    /// All smooth edge heights of one pass (without the teeth), from the current heights `floor` and `ceil`.
    /// The lengths are times, so a pass is not harder to read at a high speed. `random` gives 0..<1.
    static func points(height h: Double, width: Double, speed: Double, ease: Double,
                       floor f0: Double, ceil c0: Double, random: () -> Double) -> [(floor: Double, ceil: Double)] {
        func r(_ a: Double, _ b: Double) -> Double { a + (b - a) * random() }
        let hidden = -0.08 * h
        // Half of the heights are high, the other half are very high.
        func pick() -> Double { random() < 0.5 ? r(0.50, 0.62) : r(0.62, 0.74) }
        let crestPart = pick(), roofPart = pick()
        let crest = h * crestPart          // height of the floor
        let roof = h * roofPart            // how far the roof hangs down
        // Longer when the player sees less than 0.55 s ahead (75 percent of the width is in front of the ship).
        // Also longer when the floor and the roof together are very high, because the ship must dive farther.
        let stretch = ease * r(1, 1.2) * max(1, 0.55 * speed / (0.75 * width))
            * (1 + 1.5 * max(0, crestPart + roofPart - 1.24))
        func count(_ seconds: Double) -> Int {
            max(2, Int((seconds * stretch * speed / CourseRules.segmentSpacing).rounded()))
        }
        let rise = count(0.70), top = count(0.30), fall = count(0.42)
        let wait = count(0.16), down = count(0.45), low = count(0.30), out = count(0.40)
        var result: [(floor: Double, ceil: Double)] = []
        for i in 1...rise {                // the floor climbs, the roof goes away in the first half
            let p = Double(i) / Double(rise)
            result.append((f0 + (crest - f0) * p, max(hidden, c0 + (hidden - c0) * min(1, 2 * p))))
        }
        for _ in 0..<top { result.append((crest - h * r(0, 0.05), hidden)) }
        var step = 0
        func falling() -> Double {         // the floor drops, and stays hidden after that
            step += 1
            let p = min(1, Double(step) / Double(fall))
            return max(hidden, crest + (hidden - crest) * p - (p < 1 ? h * r(0, 0.05) : 0))
        }
        for _ in 0..<wait { result.append((falling(), hidden)) }
        for i in 1...down {                // the roof comes down
            let y = hidden + (roof - hidden) * Double(i) / Double(down) - (i < down ? h * r(0, 0.05) : 0)
            result.append((falling(), max(hidden, y)))
        }
        for _ in 0..<low { result.append((falling(), roof - h * r(0, 0.05))) }
        for i in 1...out { result.append((falling(), roof + (hidden - roof) * Double(i) / Double(out))) }
        return result
    }
}

// MARK: - Random numbers

/// SplitMix64. The method is fixed here, so every phone gets the same numbers from the same seed
/// (the standard library's `random(in:)` and `shuffled()` do not promise that).
struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A number in 0..<1 from the top 53 bits.
    mutating func nextDouble() -> Double {
        Double(next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    mutating func double(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + (range.upperBound - range.lowerBound) * nextDouble()
    }

    mutating func int(in range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(nextDouble() * Double(range.count))
    }

    mutating func bool() -> Bool { nextDouble() < 0.5 }
}

// MARK: - The course

/// A complete course for a Versus race, made from one number (the seed). It is a pure value: no nodes, no screen,
/// no clock, no music. The same seed, level and tuning give the same course on every phone.
struct VersusCourse: Sendable {
    /// A missile: the run time of its warning, and the height of its lane.
    struct Missile: Sendable {
        var time: Double
        var y: Double
    }

    // The fixed play area of a seeded run (never the real screen size).
    static let areaWidth: Double = 800
    static let areaHeight: Double = 400
    static let shipX: Double = 200
    /// A Versus race ends here, not at the end of the level.
    static let versusRaceLightYears: Double = 5200

    /// courseX of the first terrain point.
    static let terrainStartX: Double = -256
    /// A rock appears this far in front of the ship (the right edge plus `rockSpawnOffset`).
    static var spawnDistance: Double { areaWidth + CourseRules.rockSpawnOffset - shipX }
    /// Terrain is generated this far in front of the ship.
    static var terrainReach: Double { areaWidth + CourseRules.terrainLookahead - shipX }
    /// Terrain continues this far past the end of the race.
    static let terrainOverrun: Double = 1312
    /// Rocks are made until their arrival is this far past the end of the race.
    static let rockOverrun: Double = 600
    /// No missile warning in the last seconds of the race.
    static let missileQuietTime: Double = 3

    let seed: UInt64
    let level: GameMode
    let raceMeters: Int
    /// Run time at the end of the race.
    let raceTime: Double
    /// The real scroll distance (points) at the end of the race.
    let raceScroll: Double
    /// Terrain and rocks, in the format of a ghost race.
    let run: GhostRun
    let missiles: [Missile]
    /// The smooth edge heights without the sharp teeth (not part of the fingerprint; used by checks).
    let floorBase: [Double]
    let ceilBase: [Double]
    let fingerprint: UInt64

    /// The fingerprint as 8 hexadecimal characters (the two halves of the 64-bit hash folded together).
    var fingerprintText: String {
        String(format: "%08X", UInt32(truncatingIfNeeded: fingerprint ^ (fingerprint >> 32)))
    }

    /// The length of a Versus race in meters: the inverse of the light-year scale of the level, rounded
    /// to the nearest full meter.
    static func raceMeters(for level: GameMode) -> Int {
        Int(level.meters(forLightYears: versusRaceLightYears).rounded())
    }

    // Different fixed changes of the seed, so the four streams are independent.
    private static let terrainStream: UInt64 = 0x243F_6A88_85A3_08D3
    private static let rockStream: UInt64 = 0x1319_8A2E_0370_7344
    private static let outlineStream: UInt64 = 0xA409_3822_299F_31D0
    private static let missileStream: UInt64 = 0x082E_FA98_EC4E_6C89

    static func make(seed: UInt64, level: GameMode, tuning: LevelTuning, raceMeters: Int) -> VersusCourse {
        let profile = SpeedProfile(start: Double(tuning.startSpeed), mid: Double(tuning.midSpeed),
                                   max: Double(tuning.maxSpeed))
        let raceTime = Double(raceMeters) * CourseRules.metersPerPoint / profile.start
        let raceScroll = profile.distance(upTo: raceTime)

        // Terrain
        var terrainRandom = SplitMix64(seed: seed ^ terrainStream)
        var walker = TerrainWalker(tuning: tuning, random: &terrainRandom)
        var floorH: [Double] = [], ceilH: [Double] = [], floorBase: [Double] = [], ceilBase: [Double] = []
        var isPass: [Bool] = []
        var x = terrainStartX
        while true {
            // The progress of a point is the progress at the moment the ship is `terrainReach` before it.
            let pointTime = profile.time(atDistance: x - terrainReach)
            let progress = profile.progress(at: pointTime)
            let point = walker.next(progress: progress, speed: profile.speed(at: pointTime), random: &terrainRandom)
            floorH.append(point.floorH); ceilH.append(point.ceilH); isPass.append(point.isPass)
            floorBase.append(point.floorBase); ceilBase.append(point.ceilBase)
            if x >= raceScroll + terrainOverrun { break }
            x += CourseRules.segmentSpacing
        }

        // Rocks
        let terrain = TerrainSampler(floorH: floorH, ceilH: ceilH, isPass: isPass)
        var rockRandom = SplitMix64(seed: seed ^ rockStream)
        var outlineRandom = SplitMix64(seed: seed ^ outlineStream)
        var rocks: [GhostRun.Rock] = []
        var firstRockTime: Double?
        var beat = 8
        while true {
            let beatTime = Double(beat) * CourseRules.beatInterval
            let arrival = profile.distance(upTo: beatTime)
            if arrival > raceScroll + rockOverrun { break }

            // Does the rock drift? Chance with the progress when the ship is at arrival - 960.
            let decisionProgress = profile.progress(at: profile.time(atDistance: arrival - spawnDistance))
            let drifting = rockRandom.nextDouble() < CourseRules.rockDriftChance * (1 + decisionProgress)
            // A drifting rock is faster, so it appears later (closer) and still arrives on its beat.
            let appearScroll = arrival - (drifting ? spawnDistance / CourseRules.rockDriftSpeed : spawnDistance)
            let appearTime = profile.time(atDistance: appearScroll)
            let progress = profile.progress(at: appearTime)
            let courseX = appearScroll + spawnDistance

            let plan = planRock(courseX: courseX, progress: progress, forceSmall: beat % 2 != 0, drifting: drifting,
                                tuning: tuning, terrain: terrain, random: &rockRandom, outlines: &outlineRandom)
            if let rock = plan {
                rocks.append(rock)
                if firstRockTime == nil { firstRockTime = beatTime }
                beat += beatGap(placedBeat: beat, runTime: appearTime, progress: progress, tuning: tuning,
                                random: &rockRandom)
            } else {
                // No room or no clear drift path: the next even beat, and the drift is decided again.
                beat += beat % 2 != 0 ? 1 : 2
            }
        }

        // Missiles
        var missileRandom = SplitMix64(seed: seed ^ missileStream)
        var missiles: [Missile] = []
        var warning = missileRandom.double(in: 14...20)
        while warning <= raceTime - missileQuietTime {
            let interval = missileRandom.double(in: 8...13) * (1 - 0.4 * profile.progress(at: warning))
            // The lane must be open across the whole play area (the same check as the scene's warning).
            let scroll = profile.distance(upTo: warning)
            var floorTop = 0.0
            var ceilBottom = areaHeight
            var screenX = 0.0
            while screenX <= areaWidth + 200 {
                let t = terrain.at(scroll - shipX + screenX)
                floorTop = max(floorTop, t.floorY)
                ceilBottom = min(ceilBottom, t.ceilY)
                screenX += 50
            }
            let low = floorTop + 30, high = ceilBottom - 30
            // No missile in or near a high pass (the same as having no open lane).
            let passNear = terrain.hasPass(from: scroll - 200, to: profile.distance(upTo: warning + 2.6) + 600)
            if low < high, !passNear {
                missiles.append(Missile(time: warning, y: missileRandom.double(in: low...high)))
                warning += interval
            } else {
                warning += 1   // no open lane now: try again one second later
            }
        }

        let run = GhostRun(sceneWidth: CGFloat(areaWidth), sceneHeight: CGFloat(areaHeight), ship: "",
                           distance: raceMeters, terrainStartX: CGFloat(terrainStartX),
                           floorH: floorH.map { CGFloat($0) }, ceilH: ceilH.map { CGFloat($0) },
                           rocks: rocks, firstRockTime: firstRockTime, flightY: [])
        return VersusCourse(seed: seed, level: level, raceMeters: raceMeters, raceTime: raceTime,
                            raceScroll: raceScroll, run: run, missiles: missiles,
                            floorBase: floorBase, ceilBase: ceilBase,
                            fingerprint: fingerprint(of: run, missiles: missiles))
    }

    // MARK: Rocks

    /// The rules of the scene's `planObstacle` and `isDriftPathClear`, for a rock that appears with its course
    /// position at `courseX`. Nil when there is no room or no clear drift path.
    private static func planRock(courseX: Double, progress: Double, forceSmall: Bool, drifting: Bool,
                                 tuning: LevelTuning, terrain: TerrainSampler,
                                 random: inout SplitMix64, outlines: inout SplitMix64) -> GhostRun.Rock? {
        // Large rocks are rare, big and wrapped in a shield; small rocks are small.
        let isLarge = !forceSmall && random.nextDouble() < Double(tuning.largeRock)
        let rockRadius = isLarge ? random.double(in: 50...(58 + 14 * progress))
                                 : random.double(in: 16...(22 + 8 * progress))
        // The shield counts as part of a large rock for room and collisions.
        let radius = isLarge ? rockRadius * CourseRules.shieldScale : rockRadius
        // (A rock never appears on the visible screen: it is `spawnDistance` in front of the ship.)
        // No rocks in a high pass.
        let spacing = CourseRules.segmentSpacing
        if terrain.hasPass(from: courseX - radius - spacing, to: courseX + radius + spacing) { return nil }

        // The highest ground and lowest ceiling under the rock, where it appears.
        var floorTop = 0.0
        var ceilBottom = areaHeight
        for dx in [-radius, -radius / 2, 0, radius / 2, radius] {
            let t = terrain.at(courseX + dx)
            floorTop = max(floorTop, t.floorY)
            ceilBottom = min(ceilBottom, t.ceilY)
        }
        // Leave at least 90 points free around the rock, so one side is always passable.
        guard ceilBottom - floorTop >= radius * 2 + 90 else { return nil }

        let count = outlines.int(in: 7...9)
        var outline: [CGPoint] = []
        for i in 0..<count {
            let angle = 2 * Double.pi * Double(i) / Double(count) + outlines.double(in: -0.2...0.2)
            let r = rockRadius * outlines.double(in: 0.7...1.1)
            outline.append(CGPoint(x: cos(angle) * r, y: sin(angle) * r))
        }
        let y = random.double(in: (floorTop + radius + 10)...(ceilBottom - radius - 10))
        let spin = random.double(in: -0.6...0.6)

        var drift: Double?
        if drifting {
            for _ in 0..<8 {
                let slope = random.double(in: 0.2...0.45) * (random.bool() ? 1 : -1)
                if isDriftPathClear(courseX: courseX, y: y, radius: radius, slope: slope, terrain: terrain) {
                    drift = slope
                    break
                }
            }
            if drift == nil { return nil }
        }
        return GhostRun.Rock(courseX: CGFloat(courseX), y: CGFloat(y), radius: CGFloat(rockRadius),
                             isLarge: isLarge, spin: CGFloat(spin), outline: outline,
                             drift: drift.map { CGFloat($0) })
    }

    /// Checks the whole flight of a drifting rock against the terrain. The terrain scrolls at speed 1 and the
    /// rock at `rockDriftSpeed`, so seen from the terrain the rock moves left by (rockDriftSpeed - 1) of the
    /// scrolled distance and up or down by slope * rockDriftSpeed of it.
    private static func isDriftPathClear(courseX: Double, y: Double, radius: Double, slope: Double,
                                         terrain: TerrainSampler) -> Bool {
        let speed = CourseRules.rockDriftSpeed
        let margin = 8.0
        let end = (shipX + spawnDistance + radius + 20) / speed   // screen x where the rock appears, and on
        var s = 0.0
        while s <= end {
            let px = courseX - (speed - 1) * s
            let py = y + slope * speed * s
            if terrain.hasPass(from: px - radius, to: px + radius) { return false }
            for dx in [-radius, 0, radius] {
                let t = terrain.at(px + dx)
                if py - radius < t.floorY + margin || py + radius > t.ceilY - margin { return false }
            }
            s += 16
        }
        return true
    }

    /// How many beats until the rock after the one that was placed on `placedBeat` (the scene's `rockBeatGap`).
    /// All rocks are on even beats, except the second rock of a pair (FORSAKEN) on the odd beat after one.
    private static func beatGap(placedBeat: Int, runTime: Double, progress: Double, tuning t: LevelTuning,
                                random: inout SplitMix64) -> Int {
        // After the second rock of a pair: one beat, so the sequence is back on an even beat.
        if placedBeat % 2 != 0 { return 1 }
        let midTime = CourseRules.midSpeedTime, late = CourseRules.lateProgress
        // A pair is possible from midSpeedTime on. Chance 0 (the other levels) rolls nothing.
        let pairChance = runTime < midTime ? 0 : (progress < late ? Double(t.pairMid) : Double(t.pairLate))
        if pairChance > 0, random.nextDouble() < pairChance { return 1 }
        let roll = random.nextDouble()
        if runTime < midTime { return roll < Double(t.fourBeatEarly) ? 4 : 2 }
        if progress < late { return roll < Double(t.twoBeatMid) ? 2 : 4 }
        return roll < Double(t.twoBeatLate) ? 2 : 4
    }

    // MARK: Fingerprint

    /// FNV-1a (64 bit) over the bit patterns of all terrain heights, rocks and missiles. Outlines are not included.
    private static func fingerprint(of run: GhostRun, missiles: [Missile]) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func add(_ value: UInt64) {
            for byte in 0..<8 {
                hash ^= (value >> UInt64(8 * byte)) & 0xFF
                hash = hash &* 0x0000_0100_0000_01B3
            }
        }
        func add(_ value: Double) { add(value.bitPattern) }
        for h in run.floorH { add(Double(h)) }
        for h in run.ceilH { add(Double(h)) }
        for rock in run.rocks {
            add(Double(rock.courseX)); add(Double(rock.y)); add(Double(rock.radius))
            add(UInt64(rock.isLarge ? 1 : 0))
            add(Double(rock.spin)); add(Double(rock.drift ?? 0))
        }
        for missile in missiles { add(missile.time); add(missile.y) }
        return hash
    }
}

// MARK: - Terrain

/// The terrain of the course in course coordinates, to look up the ground and ceiling at any x.
private struct TerrainSampler {
    let floorH: [Double]
    let ceilH: [Double]
    let isPass: [Bool]

    /// Whether any point of a high pass lies between the course x values `from` and `to`.
    func hasPass(from: Double, to: Double) -> Bool {
        let spacing = CourseRules.segmentSpacing
        let first = max(0, Int(((from - VersusCourse.terrainStartX) / spacing).rounded(.up)))
        let last = min(isPass.count - 1, Int(((to - VersusCourse.terrainStartX) / spacing).rounded(.down)))
        guard first <= last else { return false }
        return isPass[first...last].contains(true)
    }

    /// The y of the ground surface and of the ceiling surface at a course x (held at both ends).
    func at(_ x: Double) -> (floorY: Double, ceilY: Double) {
        let height = VersusCourse.areaHeight
        let spacing = CourseRules.segmentSpacing
        let position = min(max((x - VersusCourse.terrainStartX) / spacing, 0), Double(floorH.count - 1))
        let i = min(Int(position), floorH.count - 2)
        let t = position - Double(i)
        let floor = floorH[i] + (floorH[i + 1] - floorH[i]) * t
        let ceil = ceilH[i] + (ceilH[i + 1] - ceilH[i]) * t
        return (floor, height - ceil)
    }
}

/// The terrain generator of the scene (`resetTunnel`, `startSection`, `stepEdge`, `nextSegment`) with its own random
/// numbers: the calm start, then sections with bands, slopes, minimum open space and sharp teeth.
private struct TerrainWalker {
    struct Point {
        var floorH: Double
        var ceilH: Double
        /// The edge heights without the sharp teeth, so the teeth do not pile up along the terrain.
        var floorBase: Double
        var ceilBase: Double
        /// True for the points of a high pass.
        var isPass = false
    }

    let tuning: LevelTuning
    private let height = VersusCourse.areaHeight
    private var last: Point
    private var floorSlope = 0.0, floorRun = 0
    private var ceilSlope = 0.0, ceilRun = 0
    private var sectionLeft = 14   // start with a calm stretch of low ground and open sky
    private var floorBand: ClosedRange<Double>
    private var ceilBand: ClosedRange<Double>
    private var toothPhase = false
    private var passPoints: [(floor: Double, ceil: Double)] = []   // the points of the current pass not used yet
    private var passWait: Double                                    // seconds of normal tunnel before the next pass

    init(tuning: LevelTuning, random: inout SplitMix64) {
        self.tuning = tuning
        passWait = random.double(in: HighPass.firstWait)
        let h = VersusCourse.areaHeight
        floorBand = (h * 0.05)...(h * 0.12)
        ceilBand = (-h * 0.08)...(-h * 0.08)
        last = Point(floorH: h * 0.08, ceilH: -h * 0.08, floorBase: h * 0.08, ceilBase: -h * 0.08)
    }

    mutating func next(progress: Double, speed: Double, random: inout SplitMix64) -> Point {
        let h = height
        // The open space between ground and ceiling never gets smaller than this.
        let minOpen = max(CourseRules.shipRadius * 9, h * Double(tuning.minOpen))

        if passPoints.isEmpty { passWait -= CourseRules.segmentSpacing / speed }
        if passPoints.isEmpty, sectionLeft <= 0, passWait <= 0 {
            passPoints = HighPass.points(height: h, width: VersusCourse.areaWidth, speed: speed,
                                         ease: tuning.passEase, floor: last.floorBase, ceil: last.ceilBase,
                                         random: { random.nextDouble() })
        } else if passPoints.isEmpty, sectionLeft <= 0 {
            startSection(progress: progress, random: &random)
        }

        let f: Double
        var c: Double
        let inPass = !passPoints.isEmpty
        if inPass {
            let p = passPoints.removeFirst()
            f = p.floor; c = p.ceil
        } else {
            sectionLeft -= 1
            f = stepEdge(last.floorBase, slope: &floorSlope, run: &floorRun,
                         lower: floorBand.lowerBound, upper: floorBand.upperBound, random: &random)
            c = stepEdge(last.ceilBase, slope: &ceilSlope, run: &ceilRun,
                         lower: ceilBand.lowerBound, upper: ceilBand.upperBound, random: &random)
            c = min(c, max(0, h - minOpen - f))
        }
        // Sharp teeth: every second point of a visible wall is pushed out a little (floor and ceiling
        // on opposite points). The walk above continues from the smooth value.
        toothPhase.toggle()
        let tooth = h * CourseRules.toothHeight
        let floorTooth = (toothPhase && f > 1) ? tooth * random.double(in: 0.4...1) : 0
        let ceilTooth = (!toothPhase && c > 1) ? tooth * random.double(in: 0.4...1) : 0
        let point = Point(floorH: f + floorTooth, ceilH: c + ceilTooth, floorBase: f, ceilBase: c, isPass: inPass)
        last = point
        if inPass, passPoints.isEmpty {
            // The pass is over: a new section starts, and the next pass comes after the gap.
            sectionLeft = 0; floorRun = 0; ceilRun = 0
            passWait = random.double(in: tuning.passGap)
        }
        return point
    }

    /// Moves one edge of the terrain along a straight slope, picking a new slope every few points.
    private func stepEdge(_ value: Double, slope: inout Double, run: inout Int, lower: Double, upper: Double,
                          random: inout SplitMix64) -> Double {
        // Outside the wanted band (a new section started): climb or drop quickly into it.
        let maxSlope = Double(tuning.maxSlope)
        let steep = CourseRules.segmentSpacing * maxSlope
        if value < lower { return min(lower, value + steep) }
        if value > upper { return max(upper, value - steep) }
        if run <= 0 {
            slope = random.double(in: -maxSlope...maxSlope) * CourseRules.segmentSpacing
            run = random.int(in: 2...6)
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

    /// Picks what the next stretch of terrain looks like: ground only, ceiling only,
    /// both, or neither (open space), each with its own height.
    private mutating func startSection(progress: Double, random: inout SplitMix64) {
        let h = height
        sectionLeft = random.int(in: 10...36)
        let hidden = -h * 0.08   // below/above the screen edge, so nothing is visible
        func band(maxFraction: Double, random: inout SplitMix64) -> ClosedRange<Double> {
            let top = h * random.double(in: 0.1...maxFraction)
            return (top * 0.55)...top
        }
        // Higher terrain becomes possible as you speed up.
        let floorBandNew = band(maxFraction: 0.3 + 0.12 * progress, random: &random)
        let ceilBandNew = band(maxFraction: 0.24 + 0.1 * progress, random: &random)
        let none = hidden...hidden

        // One number from 0 to 9: the first `groundSections` numbers are ground only, then ceiling only,
        // then both, and the rest is open space.
        let t = tuning
        let roll = random.int(in: 0...9)
        if roll < t.groundSections {
            floorBand = floorBandNew; ceilBand = none
        } else if roll < t.groundSections + t.ceilingSections {
            floorBand = none; ceilBand = ceilBandNew
        } else if roll < t.groundSections + t.ceilingSections + t.bothSections {
            floorBand = floorBandNew; ceilBand = ceilBandNew
        } else {
            floorBand = none; ceilBand = none
        }
    }
}
