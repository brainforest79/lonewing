import Foundation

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
