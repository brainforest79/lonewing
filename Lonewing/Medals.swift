import UIKit

// MARK: - Limits (change these values to tune the medals)

/// The limits of the medals that are not a place or a level.
enum MedalRules {
    /// BLACKOUT: light-years to reach in BLACKOUT (the special modes have their own LY scale).
    static let blackoutLightYears: Double = 444
    /// ONE LIFE: light-years to reach in ONE LIFE.
    static let oneLifeLightYears: Double = 1267
    /// UNTOUCHED: light-years to reach in a level without hitting a rock.
    static let untouchedLightYears: Double = 1267
    /// SPRINT: the finish time must be below this (hundredths of a second).
    static let sprintHundredths = 4500
    /// CLOSE CALL: rocks passed at a very short distance (`nearMissDistance`) in one run.
    static let closeCallRocks = 10
    /// NERVES OF STEEL: rocks passed at a very short distance (`nearMissDistance`) in one ONE LIFE run.
    static let nervesOfSteelRocks = 10
    /// OLD FRIEND: light-years to reach in one run, in any mode.
    static let oldFriendLightYears: Double = GameMode.journeyLightYears
    /// EVASION: missiles that leave the screen without hitting the ship, in one run.
    static let evasionMissiles = 5
    /// LAST LIGHT: light-years flown with an empty shield, in total for one level run.
    static let lastLightLightYears: Double = 500
    /// THREAD THE NEEDLE: the rock and the wall must both be closer than this (points) in the same frame.
    static let needleClearance: CGFloat = 20
    /// ONE MORE TIME: runs in total.
    static let oneMoreTimeRuns = 100
    /// SO CLOSE: the run ends less than this many light-years before the best ...
    static let soCloseMissingLightYears: Double = 50
    /// ... and that best (before this run) is at least this many light-years.
    static let soCloseBestLightYears: Double = 1000
    /// LIGHT-YEARS FROM HOME: light-years flown in total.
    static let lightYearsFromHomeTotal: Double = 100_000
}

/// A whole number with thousands separators ("100,000"), the same on every phone.
func groupedNumber(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "en_US")
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

// MARK: - The medals

enum MedalGroup: CaseIterable {
    case places, levels, modes, flight, logbook, secrets

    var title: String {
        switch self {
        case .places: "PLACES"
        case .levels: "LEVELS"
        case .modes: "MODES"
        case .flight: "FLIGHT"
        case .logbook: "LOGBOOK"
        case .secrets: "SECRETS"
        }
    }
}

/// The 39 medals. The raw values are saved ("medals.earned"), so never change them.
enum Medal: String, CaseIterable {
    // Places: passing the place in one of the five levels.
    case proximaCentauri, pleiades, orionNebula, ringNebula, lagoonNebula, cassiopeiaA, omegaCentauri
    // Levels: completing the level (26000 LY). oldFriend: 26000 LY in any mode (it has no level).
    case adrift, astray, forsaken, eclipse, comet, oldFriend
    // Modes
    case blackout, oneLife, sprint, nervesOfSteel
    // Flight
    case untouched, closeCall, secondWind, pastSelf, directHit, evasion, lastLight, threadTheNeedle
    // Logbook: from the totals of all runs
    case oneMoreTime, soClose, lightYearsFromHome, wanderer
    // Secrets (Easter eggs): hidden on the medal screen until they are earned
    case eventHorizon, turnAround, spaghettified, theAnswer
    // Secrets: the five tributes of the star days (see StarDay)
    case firstInOrbit, poyekhali, oneSmallStep, seventyTwoSeconds, notAlone
    case saveTheDate

    /// The name of the place in `journeyPlaces` (places only).
    var placeName: String? {
        switch self {
        case .proximaCentauri: "PROXIMA CENTAURI"
        case .pleiades: "PLEIADES"
        case .orionNebula: "ORION NEBULA"
        case .ringNebula: "RING NEBULA"
        case .lagoonNebula: "LAGOON NEBULA"
        case .cassiopeiaA: "CASSIOPEIA A"
        case .omegaCentauri: "OMEGA CENTAURI"
        default: nil
        }
    }

    /// The distance of a place, taken from `journeyPlaces` by name, so the medals and a run always agree.
    var placeLightYears: Double? {
        guard let name = placeName else { return nil }
        guard let place = journeyPlaces.first(where: { $0.name == name }) else {
            assertionFailure("\"\(name)\" is not in journeyPlaces")
            return nil
        }
        return place.lightYears
    }

    /// The level that this medal is for (levels only).
    var level: GameMode? {
        switch self {
        case .adrift: .adrift
        case .astray: .astray
        case .forsaken: .forsaken
        case .eclipse: .eclipse
        case .comet: .comet
        default: nil
        }
    }

    var group: MedalGroup {
        switch self {
        case .proximaCentauri, .pleiades, .orionNebula, .ringNebula, .lagoonNebula, .cassiopeiaA, .omegaCentauri:
            .places
        case .adrift, .astray, .forsaken, .eclipse, .comet, .oldFriend: .levels
        case .blackout, .oneLife, .sprint, .nervesOfSteel: .modes
        case .untouched, .closeCall, .secondWind, .pastSelf, .directHit, .evasion, .lastLight, .threadTheNeedle:
            .flight
        case .oneMoreTime, .soClose, .lightYearsFromHome, .wanderer: .logbook
        case .eventHorizon, .turnAround, .spaghettified, .theAnswer,
             .firstInOrbit, .poyekhali, .oneSmallStep, .seventyTwoSeconds, .notAlone, .saveTheDate: .secrets
        }
    }

    var title: String {
        if let placeName { return placeName }
        if let level { return level.title }
        switch self {
        case .oldFriend: return "OLD FRIEND"
        case .blackout: return "BLACKOUT"
        case .oneLife: return "ONE LIFE"
        case .sprint: return "SPRINT"
        case .nervesOfSteel: return "NERVES OF STEEL"
        case .untouched: return "UNTOUCHED"
        case .closeCall: return "CLOSE CALL"
        case .secondWind: return "SECOND WIND"
        case .pastSelf: return "PAST SELF"
        case .directHit: return "DIRECT HIT"
        case .evasion: return "EVASION"
        case .lastLight: return "LAST LIGHT"
        case .threadTheNeedle: return "THREAD THE NEEDLE"
        case .oneMoreTime: return "ONE MORE TIME"
        case .soClose: return "SO CLOSE"
        case .lightYearsFromHome: return "LIGHT-YEARS FROM HOME"
        case .wanderer: return "WANDERER"
        case .eventHorizon: return "EVENT HORIZON"
        case .turnAround: return "TURN AROUND"
        case .spaghettified: return "SPAGHETTIFIED"
        case .theAnswer: return "THE ANSWER"
        case .firstInOrbit: return "FIRST IN ORBIT"
        case .poyekhali: return "POYEKHALI!"
        case .saveTheDate: return "SAVE THE DATE"
        case .oneSmallStep: return "ONE SMALL STEP"
        case .seventyTwoSeconds: return "72 SECONDS"
        case .notAlone: return "NOT ALONE"
        default: return rawValue.uppercased()
        }
    }

    /// The goal, as shown on the medal screen.
    var rule: String {
        if let ly = placeLightYears { return "\(lightYearsText(ly)) LY" }
        if level != nil { return "\(Int(GameMode.journeyLightYears)) LY" }
        switch self {
        case .oldFriend: return "\(Int(MedalRules.oldFriendLightYears)) LY in any mode"
        case .blackout: return "Reach \(lightYearsText(MedalRules.blackoutLightYears)) LY"
        case .oneLife: return "Reach \(lightYearsText(MedalRules.oneLifeLightYears)) LY"
        case .sprint: return "Finish in less than \(GameMode.formatTime(MedalRules.sprintHundredths)) s"
        case .nervesOfSteel:
            return "Pass \(MedalRules.nervesOfSteelRocks) rocks at a very short distance in one ONE LIFE run."
        case .untouched:
            return "Reach \(lightYearsText(MedalRules.untouchedLightYears)) LY in a level. Hit no rock."
        case .closeCall: return "Pass \(MedalRules.closeCallRocks) rocks at a very short distance in one run."
        case .secondWind: return "Lose the full shield. Then get it all back in the same run."
        case .pastSelf: return "Race your ghost and fly farther than it did."
        case .directHit: return "Get hit by a missile."
        case .evasion: return "Let \(MedalRules.evasionMissiles) missiles miss you in one run."
        case .lastLight:
            return "Fly \(lightYearsText(MedalRules.lastLightLightYears)) LY in one level run with an empty shield."
        case .threadTheNeedle: return "Fly between a rock and a wall with almost no space."
        case .oneMoreTime: return "Make \(MedalRules.oneMoreTimeRuns) runs."
        case .soClose:
            return "Crash less than \(lightYearsText(MedalRules.soCloseMissingLightYears)) LY before your best of "
                + "\(lightYearsText(MedalRules.soCloseBestLightYears)) LY or more."
        case .lightYearsFromHome:
            return "Fly \(groupedNumber(Int(MedalRules.lightYearsFromHomeTotal))) LY in total."
        case .wanderer:
            return "Fly in all \(GameMode.levels.count) levels and all \(GameMode.specials.count) modes."
        case .eventHorizon: return "Fly through the black hole."
        case .turnAround: return "Turn the ship around with two fingers."
        case .spaghettified: return "Fly through the black hole five times in a row."
        case .theAnswer: return "Crash at 42 LY."
        case .firstInOrbit: return "Find the tribute to Laika on 3 November."
        case .poyekhali: return "Find the tribute to Yuri Gagarin on 12 April."
        case .oneSmallStep: return "Find the tribute to Apollo 11 on 20 July."
        case .seventyTwoSeconds: return "Find the tribute to the Wow! signal on 15 August."
        case .notAlone: return "Find the tribute to Laser Dog on 28 August."
        case .saveTheDate: return "Find THE DATES behind THE JOURNEY."
        default: return ""
        }
    }

    /// A hint for a secret medal that is not earned yet (shown in place of the rule). Nil for all other medals.
    var hint: String? {
        switch self {
        case .eventHorizon: "Some say that the route has no end."
        case .turnAround: "There is no way to turn around. Is that true?"
        case .spaghettified: "One time is not enough for a black hole."
        case .theAnswer: "Life, the universe and everything."
        case .firstInOrbit: "On 3 November, the stars remember a small dog."
        case .poyekhali: "On 12 April, the stars remember the first of us."
        case .oneSmallStep: "On 20 July, the stars remember a landing."
        case .seventyTwoSeconds: "On 15 August, somebody said Wow!"
        case .notAlone: "On 28 August, somebody left you a message."
        case .saveTheDate: "The journey has another side."
        default: nil
        }
    }

    /// The rule is a distance (shown in gold on the medal screen).
    var ruleIsDistance: Bool { group == .places || group == .levels }

    /// The name of the PNG in the bundle.
    var picture: String { "medal" + rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The place medal for a name in `journeyPlaces`, if there is one.
    static func place(named name: String) -> Medal? { placeMedals[name] }
    private static let placeMedals: [String: Medal] = Dictionary(
        uniqueKeysWithValues: Medal.allCases.compactMap { medal in medal.placeName.map { ($0, medal) } })

    /// The medal of a level.
    static func level(_ mode: GameMode) -> Medal? { Medal.allCases.first { $0.level == mode } }
}

/// The pictures, loaded from the bundle one time (like `JourneyView.picture`).
enum MedalArt {
    static let images: [Medal: UIImage] = {
        var result: [Medal: UIImage] = [:]
        for medal in Medal.allCases {
            if let path = Bundle.main.path(forResource: medal.picture, ofType: "png"),
               let image = UIImage(contentsOfFile: path) {
                result[medal] = image
            } else {
                assertionFailure("Missing picture \(medal.picture).png")
            }
        }
        return result
    }()

    /// The picture of a secret medal that is not earned yet. It is not a medal, so it is not in `Medal`.
    static let secret: UIImage? = {
        if let path = Bundle.main.path(forResource: "medalSecret", ofType: "png"),
           let image = UIImage(contentsOfFile: path) {
            return image
        }
        assertionFailure("Missing picture medalSecret.png")
        return nil
    }()

    /// The gold of the game.
    static let gold = UIColor(red: 0.96, green: 0.75, blue: 0.14, alpha: 1)
    /// The rim of a level medal is drawn in code: radius and line width as parts of the picture size.
    static let rimRadius: CGFloat = 50.0 / 120.0
    static let rimWidth: CGFloat = 7.0 / 120.0
}

// MARK: - Saving

/// The medals that are earned. Kept in memory, and written to UserDefaults ("medals.earned", the raw values)
/// only when a new medal is earned. The scene and the medal screen use this one store.
@MainActor
final class MedalStore {
    static let shared = MedalStore()
    static let key = "medals.earned"

    /// Medals that were earned in a run and that the player has not seen on the medal screen yet ("medals.unseen").
    static let unseenKey = "medals.unseen"

    private(set) var earned: Set<Medal>
    private(set) var unseen: Set<Medal>

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: MedalStore.key) ?? []
        earned = Set(saved.compactMap { Medal(rawValue: $0) })
        let unseenSaved = UserDefaults.standard.stringArray(forKey: MedalStore.unseenKey) ?? []
        unseen = Set(unseenSaved.compactMap { Medal(rawValue: $0) }).intersection(earned)
    }

    func has(_ medal: Medal) -> Bool { earned.contains(medal) }

    /// Returns true when the medal is new (and then saves). A new medal also counts as unseen until the medal
    /// screen has shown it.
    @discardableResult
    func award(_ medal: Medal) -> Bool {
        guard earned.insert(medal).inserted else { return false }
        unseen.insert(medal)
        save()
        saveUnseen()
        return true
    }

    /// The medal screen has been opened: nothing is new any more.
    func markAllSeen() {
        guard !unseen.isEmpty else { return }
        unseen.removeAll()
        saveUnseen()
    }

    /// At the start of the app: the medals that the saved results already deserve (no message).
    /// The flight medals cannot come from saved results.
    func awardFromSavedResults() {
        let defaults = UserDefaults.standard
        var deserved: Set<Medal> = []

        // Places and levels: the best of any of the five levels.
        var bestLightYears = 0.0
        for level in GameMode.levels {
            guard let key = level.bestKey else { continue }
            let meters = defaults.integer(forKey: key)
            bestLightYears = max(bestLightYears, lightYears(Double(meters), level))
            if meters >= Int(GameScene.levelLength), let medal = Medal.level(level) { deserved.insert(medal) }
        }
        for medal in Medal.allCases {
            if let ly = medal.placeLightYears, bestLightYears + 1e-6 >= ly { deserved.insert(medal) }
        }

        // Modes
        func reached(_ mode: GameMode, _ limit: Double) -> Bool {
            guard let key = mode.bestKey else { return false }
            let meters = defaults.integer(forKey: key)
            return meters > 0 && lightYears(Double(meters), mode) + 1e-6 >= limit
        }
        if reached(.blackout, MedalRules.blackoutLightYears) { deserved.insert(.blackout) }
        if reached(.oneLife, MedalRules.oneLifeLightYears) { deserved.insert(.oneLife) }
        // OLD FRIEND: a level finished, or BLACKOUT / ONE LIFE flown to the full distance.
        if deserved.contains(where: { $0.level != nil }) || reached(.blackout, MedalRules.oldFriendLightYears)
            || reached(.oneLife, MedalRules.oldFriendLightYears) {
            deserved.insert(.oldFriend)
        }
        let sprintTime = defaults.integer(forKey: "sprintBestTime")   // 0 = no time
        if sprintTime > 0 && sprintTime < MedalRules.sprintHundredths { deserved.insert(.sprint) }

        // The logbook (filled from the saved results at the first start, see `Logbook`)
        let log = Logbook.shared
        if log.totalLightYears + 1e-6 >= MedalRules.lightYearsFromHomeTotal { deserved.insert(.lightYearsFromHome) }
        if log.hasAllModes { deserved.insert(.wanderer) }

        let before = earned
        earned.formUnion(deserved)
        if earned != before { save() }
    }

    /// RESET SCORE in the debug menu: all medals go, in memory too.
    func reset() {
        earned.removeAll()
        unseen.removeAll()
        UserDefaults.standard.removeObject(forKey: MedalStore.key)
        UserDefaults.standard.removeObject(forKey: MedalStore.unseenKey)
    }

    private func saveUnseen() {
        let raw = Medal.allCases.filter { unseen.contains($0) }.map(\.rawValue)
        UserDefaults.standard.set(raw, forKey: MedalStore.unseenKey)
    }

    private func save() {
        let raw = Medal.allCases.filter { earned.contains($0) }.map(\.rawValue)
        UserDefaults.standard.set(raw, forKey: MedalStore.key)
    }
}

// MARK: - Logbook

/// The totals of all runs: how many runs, how many light-years, and which modes were flown. Kept in memory
/// and written to UserDefaults only when a run ends (see `GameScene.logRun`).
@MainActor
final class Logbook {
    static let shared = Logbook()
    static let runsKey = "log.runs"
    static let lightYearsKey = "log.lightYears"
    static let modesKey = "log.modes"

    private(set) var runs: Int
    private(set) var totalLightYears: Double
    private(set) var modes: Set<GameMode>

    var hasAllModes: Bool { modes.count == GameMode.allCases.count }

    private init() {
        let defaults = UserDefaults.standard
        runs = defaults.integer(forKey: Logbook.runsKey)
        totalLightYears = defaults.double(forKey: Logbook.lightYearsKey)
        modes = Set((defaults.stringArray(forKey: Logbook.modesKey) ?? []).compactMap { GameMode(rawValue: $0) })
    }

    /// One time, at the start of the app (before `MedalStore.awardFromSavedResults`): if the logbook was never
    /// saved, it is filled from the saved results. The runs were not counted before, so they start at 0.
    func fillFromSavedResultsIfNeeded() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Logbook.runsKey) == nil,
              defaults.object(forKey: Logbook.lightYearsKey) == nil,
              defaults.object(forKey: Logbook.modesKey) == nil else { return }
        var total = 0.0
        var flown: Set<GameMode> = []
        for mode in GameMode.allCases {
            if let key = mode.bestKey {
                let best = defaults.integer(forKey: key)
                total += lightYears(Double(best), mode)   // each mode with its own scale
                if best > 0 { flown.insert(mode) }
            }
            if let key = mode.lastCrashKey, defaults.integer(forKey: key) > 0 { flown.insert(mode) }
        }
        let splits = defaults.array(forKey: "sprintBestSplits") as? [Int] ?? []
        if defaults.integer(forKey: "sprintBestTime") > 0 || splits.contains(where: { $0 > 0 }) {
            flown.insert(.sprint)
        }
        runs = 0
        totalLightYears = total
        modes = flown
        save()
    }

    /// A run ended (distance larger than 0, not a seeded run).
    func recordRun(mode: GameMode, lightYears ly: Double) {
        runs += 1
        totalLightYears += ly
        modes.insert(mode)
        save()
    }

    /// RESET SCORE in the debug menu: everything back to zero, in memory too.
    func reset() {
        runs = 0
        totalLightYears = 0
        modes = []
        save()
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(runs, forKey: Logbook.runsKey)
        defaults.set(totalLightYears, forKey: Logbook.lightYearsKey)
        defaults.set(GameMode.allCases.filter { modes.contains($0) }.map(\.rawValue), forKey: Logbook.modesKey)
    }
}
