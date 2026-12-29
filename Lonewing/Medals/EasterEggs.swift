import Foundation

/// The values of the Easter eggs. They live here only, so they are easy to find and to tune.
@MainActor
enum EasterEggs {
    // The golden record: a slow gold disc in the background, in 1 run of `recordOneIn`.
    static let recordOneIn = 40
    static let recordEarliest: Double = 20            // seconds into the run
    static let recordLatest: Double = 60
    static let recordDiameter: CGFloat = 30
    static let recordAlpha: CGFloat = 0.7
    static let recordZ: CGFloat = -0.7                // behind the ridges, walls and rocks
    static let recordLowestHeight: CGFloat = 0.4      // part of the screen height
    static let recordHighestHeight: CGFloat = 0.6
    static let recordScrollFactor: CGFloat = 0.08     // of the scroll (the drifting squares have 0.12 to 0.62)
    static let recordTurnSeconds: CGFloat = 8         // one full turn

    // THE ANSWER: a crash at this many light-years (the number the result screen shows).
    static let answerLightYears = 42

    // SPAGHETTIFIED: this many passes through the black hole in a row.
    static let blackHolePasses = 5

    // THE DATES: swipe left on "THE JOURNEY" on the journey screen.
    static let datesTitle = "THE DATES"

    /// The text of the day and its scene play in full even when Reduce Motion is on. Set to false to respect it.
    static let forceTributeAnimations = true

    /// The ship on the selection screen gets bored after this many quiet seconds.
    static let idleSeconds: Double = 30

    /// The quiet time before the ship gets bored (shorter when the test is on).
    static var idleLimit: Double {
        #if DEBUG
        if isTesting { return testIdleSeconds }
        #endif
        return idleSeconds
    }

    /// The ship on the route is gold after the fifth black hole in a row. Kept in memory only, so it is
    /// normal again when the app starts.
    static var hasGoldShip = false

    /// The LY number that a result screen shows is the answer.
    static func isTheAnswer(lightYears ly: Double) -> Bool {
        #if DEBUG
        if isTesting && ly < testAnswerBelowLightYears { return true }
        #endif
        return Int(ly + 1e-6) == answerLightYears
    }

    #if DEBUG
    /// Test switch (debug menu: EGG TEST). Read once, saved when it changes.
    static var isTesting = UserDefaults.standard.bool(forKey: "eggs.test") {
        didSet { UserDefaults.standard.set(isTesting, forKey: "eggs.test") }
    }
    static let testIdleSeconds: Double = 5
    static let testRecordSeconds: Double = 5
    static let testAnswerBelowLightYears: Double = 100   // any crash below this counts as 42 LY

    /// The test goes through the five texts in order, one for each complete trip from ADRIFT to SPRINT.
    /// Kept in memory only.
    private static var testDayIndex = 0

    /// The text for the next complete trip while testing.
    static func nextTestDay() -> StarDay {
        let all: [StarDay] = [.laika, .gagarin, .apollo11, .wowSignal, .laserDog]
        let day = all[testDayIndex % all.count]
        testDayIndex += 1
        return day
    }

    /// Every character of every text must be in the font.
    static func checkFont() {
        for day in StarDay.allCases {
            for line in [day.text, day.code, day.secondLine].compactMap({ $0 }) {
                for character in line {
                    assert(StarFont.rows(for: character) != nil, "No font for \"\(character)\" in \(day)")
                }
            }
        }
    }
    #endif
}

/// The five dates of the stars (and the text that follows the trip along the route on that day).
enum StarDay: CaseIterable {
    case gagarin, apollo11, wowSignal, laserDog, laika

    var month: Int {
        switch self {
        case .gagarin: 4
        case .apollo11: 7
        case .wowSignal, .laserDog: 8
        case .laika: 11
        }
    }

    var day: Int {
        switch self {
        case .gagarin: 12
        case .apollo11: 20
        case .wowSignal: 15
        case .laserDog: 28
        case .laika: 3
        }
    }

    var text: String {
        switch self {
        case .gagarin: "A TRIBUTE TO YURI GAGARIN"
        case .apollo11: "A TRIBUTE TO APOLLO 11"
        case .wowSignal: "A TRIBUTE TO THE WOW! SIGNAL"
        case .laserDog: "A TRIBUTE TO LASER DOG"
        case .laika: "A TRIBUTE TO LAIKA"
        }
    }

    /// How long the picture plays on the selection screen with the text; nil = no scene for this day.
    var sceneSeconds: Double? {
        switch self {
        case .laika: 9.0
        case .gagarin: 10.0
        case .apollo11: 11.0
        case .wowSignal: 11.0
        case .laserDog: 12.5
        }
    }

    /// Drawn after the text, in gold.
    var code: String? { self == .wowSignal ? "6EQUJ5" : nil }

    /// A second line that scrolls up under the first one.
    var secondLine: String? { self == .laserDog ? "YOU ARE NOT ALONE" : nil }

    /// What VoiceOver says (one time).
    var spoken: String {
        switch self {
        case .gagarin: "A tribute to Yuri Gagarin"
        case .apollo11: "A tribute to Apollo 11"
        case .wowSignal: "A tribute to the Wow! signal. 6 E Q U J 5"
        case .laserDog: "A tribute to Laser Dog. You are not alone"
        case .laika: "A tribute to Laika"
        }
    }

    /// The secret medal for finding this text.
    var medal: Medal {
        switch self {
        case .laika: .firstInOrbit
        case .gagarin: .poyekhali
        case .apollo11: .oneSmallStep
        case .wowSignal: .seventyTwoSeconds
        case .laserDog: .notAlone
        }
    }

    /// The day of the phone's local date (Gregorian calendar), or nil.
    static var today: StarDay? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.month, .day], from: Date())
        return allCases.first { $0.month == parts.month && $0.day == parts.day }
    }
}

/// A 5 x 7 font for the letters made of stars: seven rows from top to bottom, five columns, 1 = a star.
enum StarFont {
    static let columns = 5
    static let rowCount = 7

    private static let table: [Character: [String]] = [
        "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
        "B": ["11110", "10001", "10001", "11110", "10001", "10001", "11110"],
        "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
        "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
        "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01110"],
        "H": ["10001", "10001", "10001", "11111", "10001", "10001", "10001"],
        "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
        "J": ["00111", "00010", "00010", "00010", "00010", "10010", "01100"],
        "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
        "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        "M": ["10001", "11011", "10101", "10101", "10001", "10001", "10001"],
        "N": ["10001", "11001", "10101", "10011", "10001", "10001", "10001"],
        "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
        "P": ["11110", "10001", "10001", "11110", "10000", "10000", "10000"],
        "Q": ["01110", "10001", "10001", "10001", "10101", "10010", "01101"],
        "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
        "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
        "T": ["11111", "00100", "00100", "00100", "00100", "00100", "00100"],
        "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
        "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
        "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "!": ["00100", "00100", "00100", "00100", "00100", "00000", "00100"],
        " ": Array(repeating: "00000", count: 7)
    ]

    /// The seven rows of a character; nil when it is not in the font.
    static func rows(for character: Character) -> [String]? { table[character] }
}
