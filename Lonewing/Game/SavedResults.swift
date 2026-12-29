import Foundation

/// The saved results of the player (UserDefaults): the best result and the last crash of each mode, the
/// Sprint time and splits, and the levels that are unlocked. This is the only place with these keys. There is
/// no cache here: every call reads or writes UserDefaults (GameScene keeps its own copies in memory).
/// Never change the text or the value type of a key: the results of the players must stay.
enum SavedResults {

    // MARK: - Best result and last crash (meters)

    /// UserDefaults key of the high score (meters). Sprint has none: its result is a time.
    private static func bestKey(_ mode: GameMode) -> String? {
        switch mode {
        case .adrift: "bestDistance"
        case .sprint: nil
        default: "\(mode.rawValue)BestDistance"
        }
    }

    /// UserDefaults key of the distance of the last crash. Sprint has none.
    private static func lastCrashKey(_ mode: GameMode) -> String? {
        switch mode {
        case .adrift: "lastCrashDistance"
        case .sprint: nil
        default: "\(mode.rawValue)LastCrashDistance"
        }
    }

    /// Whether the mode has a best distance and a last crash distance (all except Sprint, which has a time).
    static func hasDistanceResult(_ mode: GameMode) -> Bool { bestKey(mode) != nil }

    /// The saved high score of a mode in meters (0 = none; always 0 for Sprint).
    static func best(_ mode: GameMode) -> Int {
        guard let key = bestKey(mode) else { return 0 }
        return UserDefaults.standard.integer(forKey: key)
    }

    /// Saves the high score of a mode. Does nothing for Sprint.
    static func setBest(_ value: Int, for mode: GameMode) {
        guard let key = bestKey(mode) else { return }
        UserDefaults.standard.set(value, forKey: key)
    }

    /// The saved distance of the last crash in a mode in meters (0 = none; always 0 for Sprint).
    static func lastCrash(_ mode: GameMode) -> Int {
        guard let key = lastCrashKey(mode) else { return 0 }
        return UserDefaults.standard.integer(forKey: key)
    }

    /// Saves the distance of the last crash in a mode. Does nothing for Sprint.
    static func setLastCrash(_ value: Int, for mode: GameMode) {
        guard let key = lastCrashKey(mode) else { return }
        UserDefaults.standard.set(value, forKey: key)
    }

    // MARK: - Sprint

    /// Sprint: the best time in hundredths of a second (0 = no time yet).
    static var sprintBestTime: Int {
        get { UserDefaults.standard.integer(forKey: "sprintBestTime") }
        set { UserDefaults.standard.set(newValue, forKey: "sprintBestTime") }
    }

    /// Sprint: the best time (hundredths of a second) for each split, 0 = none yet.
    static var sprintBestSplits: [Int] {
        get { UserDefaults.standard.array(forKey: "sprintBestSplits") as? [Int] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "sprintBestSplits") }
    }

    // MARK: - Unlocked levels

    /// UserDefaults key that remembers a level as unlocked for good ("unlocked.astray", ...).
    private static func unlockedKey(_ mode: GameMode) -> String { "unlocked.\(mode.rawValue)" }

    /// Whether the mode was saved as unlocked for good (see `migrateUnlocks`). The best results are not looked at here.
    static func isSavedAsUnlocked(_ mode: GameMode) -> Bool {
        UserDefaults.standard.bool(forKey: unlockedKey(mode))
    }

    /// Debug menu: opens every level for good (`reset` closes them again). Results and medals are left alone.
    static func unlockAll() {
        for mode in GameMode.allCases { UserDefaults.standard.set(true, forKey: unlockedKey(mode)) }
    }

    /// One time only (call at the start of the app, before the landing screen reads the levels): the scale
    /// from meters to light-years got a slow start, so the same saved meters now give fewer LY. A level that
    /// was open with the OLD linear scale (LY = 26000 * meters / 36000, best of any level) is saved as unlocked, so it stays open.
    static func migrateUnlocks() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "unlocksMigrated") else { return }
        // The best of any level counts (the unlock can happen from any level).
        let bestMeters = GameMode.levels.compactMap(bestKey).map { Double(defaults.integer(forKey: $0)) }.max() ?? 0
        let oldLightYears = GameMode.journeyLightYears * bestMeters / Double(GameScene.levelLength)
        for (index, level) in GameMode.levels.enumerated() where index > 0 {
            if oldLightYears + 1e-6 >= GameMode.unlockLightYears[index - 1] { defaults.set(true, forKey: unlockedKey(level)) }
        }
        defaults.set(true, forKey: "unlocksMigrated")
    }

    // MARK: - Reset

    /// RESET SCORE in the debug menu: the best results, the last crashes, the Sprint time and splits and the
    /// unlocked levels. "unlocksMigrated" stays, so the migration does not run again.
    static func reset() {
        for mode in GameMode.allCases {
            setBest(0, for: mode)
            setLastCrash(0, for: mode)
            UserDefaults.standard.removeObject(forKey: unlockedKey(mode))   // not "unlocksMigrated"
        }
        sprintBestTime = 0
        UserDefaults.standard.removeObject(forKey: "sprintBestSplits")
    }
}
