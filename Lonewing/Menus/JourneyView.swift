import SwiftUI

/// One stop on the journey. Stops without a picture or facts yet only show their name and distance.
private struct JourneyStop {
    let name: String
    let lightYears: Double
    /// Name of a PNG in Assets/Images. A missing file is fine: the stop then shows only its text.
    var image: String? = nil
    var summary: String? = nil
    /// Label / value pairs shown under the summary.
    var facts: [(String, String)] = []
    /// Only for THE DATES (the hidden list): the date as the list shows it.
    var date: String? = nil
}

/// The distance of a place, taken from `journeyPlaces` by its name, so the journey screen and a run
/// always agree. A name that is not in the list is a mistake in the code (debug builds stop here).
private func placeLightYears(_ name: String) -> Double {
    guard let place = journeyPlaces.first(where: { $0.name == name }) else {
        assertionFailure("\"\(name)\" is not in journeyPlaces")
        return 0
    }
    return place.lightYears
}

/// The journey screen: the stars and objects on the way from home to the center of the Milky Way.
/// The list is on the left; the selected stop shows its picture and information on the right.
struct JourneyView: View {
    let onClose: () -> Void
    /// THE DATES were opened (called every time, so an old player gets the medal too).
    let onDatesFound: () -> Void

    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)
    @State private var selected = 0
    /// The selected date in THE DATES: today's date if it is one of the five, else the first.
    @State private var selectedDate = JourneyView.todaysDateIndex()

    private static func todaysDateIndex() -> Int {
        switch StarDay.today {
        case .laika: 0
        case .gagarin: 1
        case .apollo11: 2
        case .wowSignal: 3
        case .laserDog: 4
        case nil: 0
        }
    }

    /// The hidden list THE DATES. `lightYears` is not used here.
    private let dates: [JourneyStop] = [
        JourneyStop(
            name: "LAIKA", lightYears: 0, image: "laika",
            summary: "A stray dog from the streets of Moscow became the first animal to orbit the Earth. There was no way to bring "
                + "her home. Only in 2002 did the world learn that she died from the heat a few hours after launch.",
            facts: [("DATE", "3 NOVEMBER 1957"), ("CRAFT", "SPUTNIK 2"), ("AGE", "ABOUT 3 YEARS"),
                    ("WEIGHT", "ABOUT 5 KG"), ("NAME", "FROM THE RUSSIAN WORD FOR BARK"),
                    ("NOTE", "THE CRAFT BURNED UP IN APRIL 1958")],
            date: "3 NOVEMBER, 1957"),
        JourneyStop(
            name: "YURI GAGARIN", lightYears: 0, image: "yuriGagarin",
            summary: "The first human in space. He flew once around the Earth and was back on the ground 108 minutes after launch. "
                + "He left the capsule 7 km above the ground and landed with his own parachute. The Soviet Union kept that part secret "
                + "for ten years.",
            facts: [("DATE", "12 APRIL 1961"), ("CRAFT", "VOSTOK 1"), ("FLIGHT", "108 MINUTES"), ("ORBITS", "ONE"),
                    ("HIGHEST", "327 KM"), ("SPEED", "27,400 KM/H"), ("AT LAUNCH", "\"POYEKHALI!\" (LET'S GO!)")],
            date: "12 APRIL, 1961"),
        JourneyStop(
            name: "APOLLO 11", lightYears: 0, image: "apollo11",
            summary: "The first humans on the Moon. Neil Armstrong and Buzz Aldrin landed in the Sea of Tranquility, while Michael "
                + "Collins circled the Moon alone. About 650 million people watched the first step on television.",
            facts: [("DATE", "20 JULY 1969"), ("LANDER", "EAGLE"), ("STAY", "21 HOURS 36 MINUTES"),
                    ("MOONWALK", "2 HOURS 31 MINUTES"), ("BACK HOME", "24 JULY 1969"),
                    ("FIRST STEP", "\"ONE SMALL STEP FOR A MAN, ONE GIANT LEAP FOR MANKIND\"")],
            date: "20 JULY, 1969"),
        JourneyStop(
            name: "THE WOW! SIGNAL", lightYears: 0, image: "theWOW",
            summary: "A radio telescope in Ohio picked up a strong signal from space for 72 seconds. A few days later, the "
                + "astronomer Jerry Ehman saw it on the printout, circled it and wrote \"Wow!\" next to it. It was never heard again, and "
                + "nobody knows for sure what it was.",
            facts: [("DATE", "15 AUGUST 1977"), ("TELESCOPE", "BIG EAR, OHIO"), ("LENGTH", "72 SECONDS"),
                    ("FREQUENCY", "ABOUT 1420 MHZ"), ("DIRECTION", "SAGITTARIUS"), ("CODE", "6EQUJ5"),
                    ("NOTE", "THE CODE SHOWS HOW STRONG THE SIGNAL WAS, NOT A MESSAGE")],
            date: "15 AUGUST, 1977"),
        JourneyStop(
            name: "ALONE", lightYears: 0, image: "aloneByLaserDog",
            summary: "Laser Dog, a team of two people in Leeds, released the game ALONE. It started as a project of one night and "
                + "grew into a fast flight through caves and falling rocks. A Lone Odyssey is a tribute to that game.",
            facts: [("DATE", "28 AUGUST 2014"), ("TEAM", "ROB ALLISON AND SIMON RENSHAW"), ("PLACE", "LEEDS, UK"),
                    ("BUILT IN", "ABOUT 5 MONTHS"), ("NOTE", "THE FIRST VERSION IS HIDDEN IN THE GAME AS AN EASTER EGG")],
            date: "28 AUGUST, 2014")
    ]

    /// Nearest first, with the rough distance from home in light-years. More information comes later.
    private let stops: [JourneyStop] = [
        JourneyStop(
            name: "PROXIMA CENTAURI", lightYears: placeLightYears("PROXIMA CENTAURI"), image: "proximaCentauri",
            summary: "The closest star to the Sun. A small, dim red dwarf that is far too faint to see "
                + "without a telescope. It circles the pair Alpha Centauri A and B, and it throws out "
                + "sudden flares that can make it many times brighter for a few minutes.",
            facts: [("DISTANCE", "4.24 LY"), ("TYPE", "RED DWARF (M5.5)"), ("MASS", "0.12 SUNS"),
                    ("WIDTH", "0.15 SUNS"), ("SURFACE", "ABOUT 3,000 K"), ("LIGHT", "0.2% OF THE SUN"),
                    ("AGE", "ABOUT 4.9 BILLION YEARS"), ("PLANETS", "PROXIMA B, D (AND C?)")]),
        JourneyStop(
            name: "SIRIUS", lightYears: 8.6, image: "sirius",
            summary: "The brightest star in the night sky. It is really two stars: a hot blue-white "
                + "star and a faint, very dense white dwarf that circles it every 50 years.",
            facts: [("DISTANCE", "8.6 LY"), ("TYPE", "BLUE-WHITE STAR (A1)"), ("MASS", "2.1 SUNS"),
                    ("WIDTH", "1.7 SUNS"), ("SURFACE", "ABOUT 9,900 K"), ("LIGHT", "25 SUNS"),
                    ("AGE", "ABOUT 250 MILLION YEARS"), ("COMPANION", "SIRIUS B, A WHITE DWARF")]),
        JourneyStop(
            name: "VEGA", lightYears: placeLightYears("VEGA"), image: "vega",
            summary: "One of the brightest stars in the northern sky, and a long-time reference for "
                + "measuring star brightness. It spins so fast that it bulges at its equator, and a "
                + "disk of dust circles it.",
            facts: [("DISTANCE", "25 LY"), ("TYPE", "BLUE-WHITE STAR (A0)"), ("MASS", "2.1 SUNS"),
                    ("WIDTH", "2.4 SUNS"), ("SURFACE", "ABOUT 9,600 K"), ("LIGHT", "40 SUNS"),
                    ("AGE", "ABOUT 450 MILLION YEARS"), ("SPIN", "ONE TURN IN 16 HOURS")]),
        JourneyStop(
            name: "ARCTURUS", lightYears: 37, image: "arcturus",
            summary: "The brightest star in the northern sky. An aging orange giant that has used up "
                + "the hydrogen in its core and swelled to many times its old size.",
            facts: [("DISTANCE", "37 LY"), ("TYPE", "ORANGE GIANT (K1.5)"), ("MASS", "1.1 SUNS"),
                    ("WIDTH", "25 SUNS"), ("SURFACE", "ABOUT 4,300 K"), ("LIGHT", "170 SUNS"),
                    ("AGE", "ABOUT 7 BILLION YEARS"), ("MOTION", "FAST, OUT OF THE GALAXY'S DISK")]),
        JourneyStop(
            name: "CAPELLA", lightYears: 43, image: "capella",
            summary: "Looks like one bright star, but is two pairs of stars. The brighter pair are "
                + "two yellow giants that circle each other every 104 days. A distant pair of faint "
                + "red dwarfs orbits them.",
            facts: [("DISTANCE", "43 LY"), ("TYPE", "TWO YELLOW GIANTS (G)"), ("MASS", "2.6 + 2.5 SUNS"),
                    ("WIDTH", "12 + 9 SUNS"), ("SURFACE", "ABOUT 5,700 K"), ("LIGHT", "80 + 70 SUNS"),
                    ("AGE", "ABOUT 600 MILLION YEARS"), ("STARS", "FOUR")]),
        JourneyStop(
            name: "ALDEBARAN", lightYears: placeLightYears("ALDEBARAN"), image: "aldebaran",
            summary: "The glowing red-orange eye of the bull in the constellation Taurus. An aging "
                + "giant that seems to sit among the Hyades star cluster but is really much closer to us.",
            facts: [("DISTANCE", "66 LY"), ("TYPE", "ORANGE GIANT (K5)"), ("MASS", "1.2 SUNS"),
                    ("WIDTH", "44 SUNS"), ("SURFACE", "ABOUT 3,900 K"), ("LIGHT", "440 SUNS"),
                    ("AGE", "ABOUT 6.4 BILLION YEARS"), ("PLANETS", "A GIANT PLANET WAS CLAIMED")]),
        JourneyStop(
            name: "REGULUS", lightYears: 79, image: "regulus",
            summary: "The heart of the lion in the constellation Leo, and a system of four stars. "
                + "The main star spins so fast that it is flattened, and a day on it lasts under "
                + "16 hours.",
            facts: [("DISTANCE", "79 LY"), ("TYPE", "BLUE-WHITE STAR (B8)"), ("MASS", "3.8 SUNS"),
                    ("WIDTH", "3.1 SUNS"), ("SURFACE", "ABOUT 12,500 K"), ("LIGHT", "290 SUNS"),
                    ("AGE", "ABOUT 1 BILLION YEARS"), ("STARS", "FOUR")]),
        JourneyStop(
            name: "SPICA", lightYears: placeLightYears("SPICA"), image: "spica",
            summary: "The brightest star in Virgo. Two hot, blue stars so close to each other that "
                + "they are pulled into egg shapes and circle each other every four days.",
            facts: [("DISTANCE", "250 LY"), ("TYPE", "TWO BLUE STARS (B)"), ("MASS", "11 + 7 SUNS"),
                    ("WIDTH", "7 + 4 SUNS"), ("SURFACE", "ABOUT 25,000 K"), ("LIGHT", "12,000 SUNS"),
                    ("AGE", "ABOUT 12 MILLION YEARS"), ("FUTURE", "WILL END AS A SUPERNOVA")]),
        JourneyStop(
            name: "PLEIADES", lightYears: placeLightYears("PLEIADES"), image: "pleiades",
            summary: "The Seven Sisters: a young, bright cluster of hundreds of stars, wrapped in a "
                + "faint blue haze of dust that reflects their light. Six or seven stars can be seen "
                + "with the naked eye.",
            facts: [("DISTANCE", "444 LY"), ("TYPE", "OPEN STAR CLUSTER"), ("STARS", "OVER 1,000"),
                    ("WIDTH", "ABOUT 43 LY"), ("AGE", "ABOUT 100 MILLION YEARS"),
                    ("COLOR", "HOT, BLUE STARS"), ("NAME", "M45 IN TAURUS"),
                    ("FUTURE", "DRIFTS APART IN ABOUT 250 MILLION YEARS")]),
        JourneyStop(
            name: "ANTARES", lightYears: placeLightYears("ANTARES"), image: "antares",
            summary: "The red heart of the scorpion. A red supergiant so big that, in the place of "
                + "the Sun, it would swallow Mars. It is close to the end of its life and will "
                + "explode as a supernova.",
            facts: [("DISTANCE", "550 LY"), ("TYPE", "RED SUPERGIANT (M1)"), ("MASS", "12 SUNS"),
                    ("WIDTH", "700 SUNS"), ("SURFACE", "ABOUT 3,500 K"), ("LIGHT", "ABOUT 75,000 SUNS"),
                    ("AGE", "ABOUT 12 MILLION YEARS"), ("COMPANION", "ANTARES B, A BLUE STAR")]),
        JourneyStop(
            name: "ORION NEBULA", lightYears: placeLightYears("ORION NEBULA"), image: "orionNebula",
            summary: "A huge cloud of glowing gas where new stars are being born, bright enough to see "
                + "as a fuzzy star below Orion's belt. At its heart are the hot young stars of the "
                + "Trapezium.",
            facts: [("DISTANCE", "1,267 LY"), ("TYPE", "STAR-FORMING NEBULA"), ("WIDTH", "ABOUT 24 LY"),
                    ("MASS", "2,000 SUNS OF GAS"), ("AGE", "ABOUT 3 MILLION YEARS"),
                    ("NAME", "M42"), ("NEW STARS", "OVER 700 IN FORMATION")]),
        JourneyStop(
            name: "RING NEBULA", lightYears: placeLightYears("RING NEBULA"), image: "ringNebula",
            summary: "A star like the Sun near the end of its life. It threw off its outer layers, "
                + "and they now glow as a ring around it. At the center is the small, hot core that is left.",
            facts: [("DISTANCE", "ABOUT 2,570 LY"), ("TYPE", "PLANETARY NEBULA"), ("WIDTH", "ABOUT 1 LY"),
                    ("CORE", "ABOUT 125,000 K"), ("FOUND", "1779, CHARLES MESSIER"),
                    ("NAME", "M57 IN LYRA")]),
        JourneyStop(
            name: "LAGOON NEBULA", lightYears: placeLightYears("LAGOON NEBULA"), image: "lagoonNebula",
            summary: "A huge cloud of gas where new stars are born. The light of its young, massive "
                + "stars makes the gas glow. In a dark sky, you can just see it without a telescope.",
            facts: [("DISTANCE", "ABOUT 5,200 LY"), ("TYPE", "STAR-FORMING NEBULA"), ("CLUSTER", "NGC 6530"),
                    ("FOUND", "1654, G. B. HODIERNA"), ("NAME", "M8 IN SAGITTARIUS")]),
        JourneyStop(
            name: "EAGLE NEBULA", lightYears: 7_000, image: "eagleNebula",
            summary: "A young star cluster inside a glowing cloud of gas. It holds the Pillars of "
                + "Creation, towering columns of gas and dust where new stars are forming.",
            facts: [("DISTANCE", "ABOUT 7,000 LY"), ("TYPE", "STAR-FORMING NEBULA"), ("WIDTH", "ABOUT 70 LY"),
                    ("PILLARS", "4 TO 5 LY TALL"), ("AGE", "ABOUT 5 MILLION YEARS"),
                    ("NAME", "M16 IN SERPENS"), ("NOTE", "THE PILLARS MAY ALREADY BE GONE")]),
        JourneyStop(
            name: "CARINA NEBULA", lightYears: placeLightYears("CARINA NEBULA"), image: "carinaNebula",
            summary: "One of the largest and brightest nebulae in the sky, much bigger than the Orion "
                + "Nebula. It holds some of the most massive stars known, among them Eta Carinae, "
                + "which is close to exploding.",
            facts: [("DISTANCE", "ABOUT 7,500 LY"), ("TYPE", "STAR-FORMING NEBULA"), ("WIDTH", "ABOUT 300 LY"),
                    ("AGE", "ABOUT 3 MILLION YEARS"), ("NAME", "NGC 3372"),
                    ("STAR", "ETA CARINAE, 100 SUNS HEAVY")]),
        JourneyStop(
            name: "CASSIOPEIA A", lightYears: placeLightYears("CASSIOPEIA A"), image: "cassiopeiaA",
            summary: "What is left of a massive star that exploded. The pieces still fly outward and "
                + "hit the gas around them. It is the youngest known remnant of its kind in our galaxy.",
            facts: [("DISTANCE", "ABOUT 11,000 LY"), ("TYPE", "SUPERNOVA REMNANT"), ("WIDTH", "ABOUT 10 LY"),
                    ("AGE", "ABOUT 340 YEARS, SEEN FROM EARTH"), ("NAME", "CAS A IN CASSIOPEIA")]),
        JourneyStop(
            name: "OMEGA CENTAURI", lightYears: placeLightYears("OMEGA CENTAURI"), image: "omegaCentauri",
            summary: "The biggest and brightest globular cluster of the Milky Way. Millions of very old "
                + "stars packed into a ball. It may be the leftover core of a small galaxy that "
                + "was swallowed long ago.",
            facts: [("DISTANCE", "ABOUT 17,000 LY"), ("TYPE", "GLOBULAR CLUSTER"), ("STARS", "ABOUT 10 MILLION"),
                    ("WIDTH", "ABOUT 150 LY"), ("AGE", "ABOUT 12 BILLION YEARS"),
                    ("NAME", "NGC 5139"), ("NOTE", "MAY HIDE A BLACK HOLE")]),
        JourneyStop(
            name: "MILKY WAY CENTER", lightYears: placeLightYears("MILKY WAY CENTER"), image: "milkyWayCenter",
            summary: "The end of the journey. The heart of our galaxy is crowded with stars, gas and "
                + "dust. At its very center sits Sagittarius A*, a black hole millions of times "
                + "heavier than the Sun, orbited by stars that race around it.",
            facts: [("DISTANCE", "ABOUT 26,000 LY"), ("TYPE", "GALACTIC CENTER"),
                    ("BLACK HOLE", "SAGITTARIUS A*"), ("MASS", "4 MILLION SUNS"),
                    ("WIDTH", "BLACK HOLE: ABOUT 24 MILLION KM"), ("STARS", "BILLIONS IN THE BULGE"),
                    ("NOTE", "HIDDEN BEHIND DUST IN VISIBLE LIGHT")])
    ]

    private func picture(_ name: String) -> UIImage? {
        Bundle.main.path(forResource: name, ofType: "png").flatMap { UIImage(contentsOfFile: $0) }
    }

    /// The list is collapsed by default: only a narrow rail with the close and list buttons is left.
    /// The list is closed by default; the button at the top right opens it.
    @State private var listOpen = false
    /// Progress per level, read when the screen opens (never while playing).
    @State private var progress = JourneyView.loadProgress()
    private let listWidth: CGFloat = 240
    /// The width of the list panel at the right (list + its padding).
    static let panelWidth: CGFloat = 300

    /// Top safe area, so the text can line up with the buttons (they respect it, the picture does not).
    @State private var topInset: CGFloat = 0
    @State private var leadingInset: CGFloat = 0
    /// The picture that is shown full screen after a double tap (nil = none).
    @State private var fullImage: UIImage?

    /// The star or date that the screen shows now.
    private var currentStop: JourneyStop { showDates ? dates[selectedDate] : stops[selected] }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()   // fully opaque: nothing shows through from behind
            GeometryReader { geo in
                Color.clear.onAppear {
                    topInset = geo.safeAreaInsets.top
                    leadingInset = geo.safeAreaInsets.leading
                }
            }

            // The picture and the text use the whole screen; the buttons lie on top of them.
            detail(of: currentStop)
                .ignoresSafeArea()
                // Double tap: the picture full screen (stars and dates).
                .onTapGesture(count: 2) {
                    if let name = currentStop.image, let image = picture(name) {
                        withAnimation(.easeOut(duration: 0.2)) { fullImage = image }
                    }
                }
                // Swipe down for the next star (or date), up for the previous one.
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    step(value.translation.height > 0 ? 1 : -1)
                })

            if listOpen {
                // Same look as the text on the left: dark at the screen edge, fading into the picture.
                HStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 8) {
                        // The header is level with the buttons; the list button is to its right.
                        journeyHeader
                        if showDates {
                            datesList.transition(.opacity)
                        } else {
                            list.transition(.opacity)
                        }
                    }
                        .padding(.top, topInset + 12)
                        .padding(.leading, 40)
                        .padding(.trailing, 20)
                        .frame(width: listWidth + 60)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(
                            LinearGradient(stops: [.init(color: .clear, location: 0),
                                                   .init(color: .black.opacity(0.6), location: 0.3),
                                                   .init(color: .black, location: 1)],
                                           startPoint: .leading, endPoint: .trailing)
                                .ignoresSafeArea()
                        )
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                .ignoresSafeArea(edges: .trailing)
            }

            // Close at the top left, the list button at the top right.
            HStack(alignment: .top) {
                menuButton("xmark", label: "Close", action: { Haptics.tap(); flushDatesFound(); onClose() })
                Spacer()
                menuButton(listOpen ? "chevron.right" : "list.bullet",
                           label: listOpen ? "Hide list" : "Show list") {
                    withAnimation(.easeInOut(duration: 0.25)) { listOpen.toggle() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)

            // The picture full screen, whole (not cut off). A tap closes it.
            if let fullImage {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image(uiImage: fullImage)
                        .resizable()
                        .scaledToFit()
                        .ignoresSafeArea()
                }
                .contentShape(Rectangle())
                .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { self.fullImage = nil } }
                .transition(.opacity)
                .accessibilityLabel("Picture. Tap to close.")
                .accessibilityAddTraits(.isButton)
            }
        }
        // Take every touch on this screen, so none reaches the game scene behind it.
        .contentShape(Rectangle())
        .onTapGesture {}
        .onDisappear { flushDatesFound() }
    }

    private func step(_ direction: Int) {
        if showDates {
            let next = selectedDate + direction
            guard dates.indices.contains(next) else { return }
            withAnimation(.easeInOut(duration: 0.25)) { selectedDate = next }
            return
        }
        let next = selected + direction
        guard stops.indices.contains(next) else { return }
        withAnimation(.easeInOut(duration: 0.25)) { selected = next }
    }

    /// A dimmed square button over the picture.
    private func menuButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 44, height: 44)
                .overlay(Rectangle().stroke(.white.opacity(0.35), lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    // MARK: - List with levels

    /// One row of the list: a star / galaxy (index in `stops`).
    private enum Row {
        case star(Int)
    }

    /// Every level is the whole journey, so the list is one line of stops.
    private var rows: [Row] { stops.indices.map { .star($0) } }

    /// The farthest the player has come in one run, in any level (light-years from home).
    private static func loadProgress() -> Double {
        GameMode.levels.map { level in
            let meters = SavedResults.best(level)
            return meters > 0 ? lightYears(Double(meters), level) : 0
        }.max() ?? 0
    }

    /// Whether the way from star `a` to the later star `b` has been flown.
    private func isFlown(from a: Int, to b: Int) -> Bool {
        progress + 1e-6 >= stops[b].lightYears
    }

    /// The line to draw through row `k` between the stars before and after it, or `nil` for none.
    /// - Returns: for a star, `(above, below)` styles; for a header, the same style twice.
    private func connectors(at k: Int, in rows: [Row]) -> (above: Bool?, below: Bool?) {
        func star(_ row: Row) -> Int? { if case .star(let i) = row { return i } else { return nil } }
        let before = rows[..<k].reversed().lazy.compactMap(star).first
        let after = rows[(k + 1)...].lazy.compactMap(star).first
        switch rows[k] {
        case .star(let index):
            return (before.map { isFlown(from: $0, to: index) }, after.map { isFlown(from: index, to: $0) })
        }
    }

    /// The thin line in the column of the dots: solid where the way has been flown, dashed where not.
    private func lineColumn(above: Bool?, below: Bool?, dotGap: CGFloat) -> some View {
        Canvas { context, size in
            let x = size.width / 2
            func draw(_ flown: Bool, from y0: CGFloat, to y1: CGFloat) {
                var path = Path()
                path.move(to: CGPoint(x: x, y: y0))
                path.addLine(to: CGPoint(x: x, y: y1))
                context.stroke(path, with: .color(.white.opacity(flown ? 0.75 : 0.3)),
                               style: StrokeStyle(lineWidth: 1, dash: flown ? [] : [3, 3]))
            }
            if let above { draw(above, from: 0, to: size.height / 2 - dotGap) }
            if let below { draw(below, from: size.height / 2 + dotGap, to: size.height) }
        }
        .frame(width: 9)
    }

    // MARK: - Easter egg: the dates

    /// "THE JOURNEY". Swipe left on it and the letters scramble into "THE DATES" and the list turns into
    /// the dates; swipe right to go back.
    @State private var showDates = false
    @State private var headerText = "THE JOURNEY"
    @State private var headerTask: Task<Void, Never>?

    private var journeyHeader: some View {
        Text(headerText)
            .font(.system(size: 14, weight: .bold, design: .monospaced))
            .tracking(4)
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44, alignment: .leading)
            .offset(x: -24)   // a bit more margin to the list button on the right
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                if value.translation.width < -30 { setDates(true) }
                if value.translation.width > 30 { setDates(false) }
            })
    }

    private func setDates(_ on: Bool) {
        guard on != showDates else { return }
        if !on { flushDatesFound() }   // back before the text was done: the medal is not lost
        withAnimation(.easeInOut(duration: 0.4)) { showDates = on }
        scramble(to: on ? EasterEggs.datesTitle : "THE JOURNEY")
        if on {
            datesFoundPending = true
            datesFoundTask?.cancel()
            datesFoundTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.7))   // the header text is complete
                if Task.isCancelled { return }
                flushDatesFound()
            }
        }
    }

    @State private var datesFoundPending = false
    @State private var datesFoundTask: Task<Void, Never>?

    /// Reports THE DATES at once, if that is still to do.
    private func flushDatesFound() {
        datesFoundTask?.cancel()
        guard datesFoundPending else { return }
        datesFoundPending = false
        onDatesFound()
    }

    /// Turns the header text into `target`: the letters flip through random ones and settle one by one.
    private func scramble(to target: String) {
        headerTask?.cancel()
        let from = Array(headerText)
        let to = Array(target)
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let frames = 18
        headerTask = Task { @MainActor in
            for frame in 1...frames {
                // Each position settles at its own frame, from left to right.
                let length = from.count + (to.count - from.count) * frame / frames
                var text = ""
                for i in 0..<length {
                    let settled = frame * max(to.count, 1) / frames > i
                    if settled, i < to.count { text.append(to[i]) }
                    else if i < to.count, to[i] == " " { text.append(" ") }
                    else { text.append(letters.randomElement() ?? "X") }
                }
                headerText = text
                try? await Task.sleep(for: .milliseconds(35))
                if Task.isCancelled { return }
            }
            headerText = target
        }
    }

    private var datesList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(dates.enumerated()), id: \.offset) { index, stop in
                Button { withAnimation(.easeInOut(duration: 0.25)) { selectedDate = index } } label: {
                    Text(stop.date ?? "")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(index == selectedDate ? neon : .white)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(stop.date ?? ""), \(stop.name)")
                .accessibilityAddTraits(index == selectedDate ? .isSelected : [])
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var list: some View {
        let rows = rows
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { k, row in
                    let lines = connectors(at: k, in: rows)
                    switch row {
                    case .star(let index):
                        let stop = stops[index]
                        let isLast = index == stops.count - 1
                        Button { withAnimation(.easeInOut(duration: 0.25)) { selected = index } } label: {
                            HStack(spacing: 10) {
                                lineColumn(above: lines.above, below: lines.below, dotGap: 5.5)
                                    .overlay(
                                        Circle()
                                            .stroke(isLast ? neon : .white.opacity(0.8), lineWidth: 1.5)
                                            .background(Circle().fill(index == selected ? neon : .clear))
                                            .frame(width: 9, height: 9)
                                    )
                                Text(stop.name)
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .tracking(2)
                                    .foregroundStyle(index == selected || isLast ? neon : .white)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                Spacer(minLength: 6)
                                Text("\(stop.lightYears.formatted(.number.precision(.fractionLength(0...1)))) LY")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// The text about the star, on the left; the picture fills the screen, and the text sits on a
    /// dark gradient that fades into the picture towards the right.
    private func detail(of stop: JourneyStop) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if let name = stop.image, let image = picture(name) {
                    // The full width of the screen, centered both ways, so the star sits in the
                    // middle of the screen. It does not scroll; what is taller than the screen is cut off.
                    // Fills the whole screen edge to edge, keeping its proportions; the centered
                    // star stays in the middle and the extra height is cut off.
                    Color.clear
                        .frame(width: geo.size.width, height: geo.size.height)
                        .overlay(Image(uiImage: image).resizable().scaledToFill())
                        .overlay(
                            LinearGradient(stops: [.init(color: .black, location: 0),
                                                   .init(color: .black.opacity(0.6), location: 0.2),
                                                   .init(color: .clear, location: 0.5)],
                                           startPoint: .leading, endPoint: .trailing)
                        )
                        .clipped()
                }
                // The text is a narrow column on the left, below the X button; it scrolls if it is long.
                ScrollView {
                    info(of: stop)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, leadingInset + 20)   // same left edge as the X button
                        .padding(.top, topInset + 12 + 44 + 18)   // below the X button
                        .padding(.bottom, 24)
                }
                .frame(width: geo.size.width * 0.36 + leadingInset + 20)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .id(stop.name)
    }

    private func info(of stop: JourneyStop) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(stop.name)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .tracking(3)
                .foregroundStyle(neon)
            if let summary = stop.summary {
                Text(summary)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("MORE INFORMATION COMING SOON")
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.5))
            }
            ForEach(Array(stop.facts.enumerated()), id: \.offset) { _, fact in
                HStack(alignment: .firstTextBaseline) {
                    Text(fact.0)
                        .font(.system(size: 10, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 84, alignment: .leading)
                    Text(fact.1)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)   // a long value goes to more lines
                }
            }
        }
    }
}
