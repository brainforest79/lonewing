import Foundation
import CoreGraphics

// MARK: - Terrain generator

/// The terrain generator of the game, for the scene and for the Versus course maker (`VersusCourse`): the calm start,
/// then sections with bands, slopes, minimum open space and sharp teeth, and the high passes. It is a pure value with
/// its own random numbers (`SplitMix64`), and it knows the play area only through `height` and `width`.
/// The order of the random numbers is part of the Versus course (phones compare it): do not change it.
/// The scene adds the rules that only it has with the arguments of `next` (see there).
struct TerrainWalker {
    struct Point {
        var floorH: Double
        var ceilH: Double
        /// The edge heights without the sharp teeth, so the teeth do not pile up along the terrain.
        var floorBase: Double
        var ceilBase: Double
        /// True for the points of a high pass.
        var isPass = false
    }

    /// The scene sets this again before each point, because the mode (and so the tuning) can change.
    var tuning: LevelTuning
    private let height: Double
    private let width: Double
    /// WALL TEST of the debug menu: short times. Never in Versus.
    private let isWallTest: Bool
    private var last: Point
    private var floorSlope = 0.0, floorRun = 0
    private var ceilSlope = 0.0, ceilRun = 0
    private var sectionLeft = 14   // start with a calm stretch of low ground and open sky
    private var floorBand: ClosedRange<Double>
    private var ceilBand: ClosedRange<Double>
    private var toothPhase = false
    private var passPoints: [(floor: Double, ceil: Double)] = []   // the points of the current pass not used yet
    private var passWait: Double                                    // seconds of normal tunnel before the next pass

    /// `height` and `width` are the play area. The first random number is the wait before the first high pass
    /// (no random number in the WALL TEST, which waits 1 s).
    init(tuning: LevelTuning, height: Double, width: Double, isWallTest: Bool = false, random: inout SplitMix64) {
        self.tuning = tuning
        self.height = height
        self.width = width
        self.isWallTest = isWallTest
        passWait = isWallTest ? 1 : random.double(in: HighPass.firstWait)
        let h = height
        floorBand = (h * 0.05)...(h * 0.12)
        ceilBand = (-h * 0.08)...(-h * 0.08)
        last = Point(floorH: h * 0.08, ceilH: -h * 0.08, floorBase: h * 0.08, ceilBase: -h * 0.08)
    }

    /// The next point of the terrain.
    /// - `countsWait`: the time to the next high pass runs only while this is true (the scene: only while playing).
    /// - `allowsHighPass`: when false, a normal section starts instead of a high pass (the scene: not in BLACKOUT or
    ///   SPRINT, and not while a missile is there).
    mutating func next(progress: Double, speed: Double, countsWait: Bool = true, allowsHighPass: Bool = true,
                       random: inout SplitMix64) -> Point {
        let h = height
        // The open space between ground and ceiling never gets smaller than this.
        let minOpen = max(CourseRules.shipRadius * 9, h * Double(tuning.minOpen))

        if passPoints.isEmpty, countsWait { passWait -= CourseRules.segmentSpacing / speed }
        if passPoints.isEmpty, sectionLeft <= 0, passWait <= 0, allowsHighPass {
            // A high pass starts from the smooth heights of the last point.
            passPoints = HighPass.points(height: h, width: width, speed: speed,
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
            passWait = isWallTest ? random.double(in: 2...3) : random.double(in: tuning.passGap)
        }
        return point
    }

    /// The scene, after the last recorded point of a ghost race: the walker continues from the heights of that point,
    /// with a new section and a new waiting time for the first high pass.
    mutating func continueAfter(floorH: Double, ceilH: Double, random: inout SplitMix64) {
        last = Point(floorH: floorH, ceilH: ceilH, floorBase: floorH, ceilBase: ceilH)
        sectionLeft = 0
        floorRun = 0
        ceilRun = 0
        passPoints.removeAll()
        passWait = isWallTest ? 1 : random.double(in: HighPass.firstWait)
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

// MARK: - Rock beats

/// The number of beats to the next rock, for the scene and for the Versus course maker.
enum RockBeats {
    /// How many beats until the rock after the one that was placed on `placedBeat`.
    /// All rocks are on even beats, except the second rock of a pair (FORSAKEN) on the odd beat after one.
    /// `random` gives a number in 0..<1; the caller owns the random numbers. The order is part of the Versus course:
    /// first the roll for a pair (only when its chance is above 0), then the roll for the gap.
    static func gap(placedBeat: Int, runTime: Double, progress: Double, tuning t: LevelTuning,
                    random: () -> Double) -> Int {
        // After the second rock of a pair: one beat, so the sequence is back on an even beat.
        if placedBeat % 2 != 0 { return 1 }
        let midTime = CourseRules.midSpeedTime, late = CourseRules.lateProgress
        // A pair is possible from midSpeedTime on. Chance 0 (the other levels) rolls nothing.
        let pairChance = runTime < midTime ? 0 : (progress < late ? Double(t.pairMid) : Double(t.pairLate))
        if pairChance > 0, random() < pairChance { return 1 }
        let roll = random()
        if runTime < midTime { return roll < Double(t.fourBeatEarly) ? 4 : 2 }
        if progress < late { return roll < Double(t.twoBeatMid) ? 2 : 4 }
        return roll < Double(t.twoBeatLate) ? 2 : 4
    }
}
