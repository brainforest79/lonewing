import Foundation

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

    /// Whether the player may play this mode: it was saved as unlocked (see `SavedResults.migrateUnlocks`), or the saved best
    /// result in ANY level reaches the limit on the current scale.
    var isUnlocked: Bool {
        guard let requirement = unlockRequirement else { return true }
        if SavedResults.isSavedAsUnlocked(self) { return true }
        return GameMode.levels.contains { level in
            let meters = SavedResults.best(level)
            return lightYears(Double(meters), level) + 1e-6 >= requirement.lightYears
        }
    }

    /// Text for a locked level, e.g. "REACH 5200 LY TO UNLOCK".
    var unlockText: String? {
        unlockRequirement.map { "REACH \(Int($0.lightYears)) LY TO UNLOCK" }
    }

    /// The five levels, then the three special modes.
    static let levels: [GameMode] = [.adrift, .astray, .forsaken, .eclipse, .comet]
    static let specials: [GameMode] = [.blackout, .oneLife, .sprint]

    /// Hundredths of a second as "47.82".
    static func formatTime(_ hundredths: Int) -> String {
        String(format: "%d.%02d", hundredths / 100, hundredths % 100)
    }
}
