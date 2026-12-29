import SwiftUI

/// The very first screen the player sees: the title, the tagline and a play button
/// that opens the lobby (LandingView).
struct SplashView: View {
    let onPlay: () -> Void
    /// Opens Versus (a live race on the same Wi-Fi).
    let onVersus: () -> Void

    @State private var pulse = false
    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)

    // Secret: hold a finger on the title and the neon letters go out one by one.
    private static let titleText = "A LONE ODYSSEY"
    /// The words of the title as letters. The spaces between the words are empty room, not letters.
    private static let titleWords: [[Character]] = titleText.split(separator: " ").map { Array($0) }
    private static let letterCount = titleWords.reduce(0) { $0 + $1.count }
    /// What VoiceOver says.
    private static let titleSpoken = "A Lone Odyssey"
    /// Seconds between two letters going out / coming on again.
    private static let outStep = 0.08
    private static let backStep = 0.055
    /// 1 = lit, 0 = out, for each letter (not for the spaces).
    @State private var letterLevels = Array(repeating: 1.0, count: SplashView.letterCount)
    @GestureState private var isHoldingTitle = false
    @State private var outTask: Task<Void, Never>?
    @State private var backTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 350
            ZStack {
                // Dim the tunnel running behind so the text stays readable.
                Color.black.opacity(0.55).ignoresSafeArea()

                VStack(spacing: compact ? 12 : 28) {
                    VStack(spacing: 6) {
                        titleLetters(compact: compact, availableWidth: geo.size.width)
                        Text("FLY THE NEON TUNNEL")
                            .font(.system(size: 13, weight: .regular, design: .monospaced))
                            .tracking(4)
                            .foregroundStyle(.white.opacity(0.7))
                    }

                    Button(action: onPlay) {
                        Text("PLAY")
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .tracking(6)
                            .foregroundStyle(neon)
                            .padding(.horizontal, 56)
                            .padding(.vertical, compact ? 10 : 14)
                            .overlay(Capsule().stroke(neon, lineWidth: 2))
                            .shadow(color: neon.opacity(pulse ? 0.9 : 0.3), radius: pulse ? 14 : 4)
                    }
                    .buttonStyle(.plain)

                    // VERSUS: smaller and less bright than PLAY, which stays the main button.
                    Button(action: onVersus) {
                        Text("VERSUS")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .tracking(5)
                            .foregroundStyle(neon.opacity(0.65))
                            .padding(.horizontal, 36)
                            .padding(.vertical, compact ? 6 : 9)
                            .overlay(Capsule().stroke(neon.opacity(0.5), lineWidth: 1.5))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
        .onDisappear {
            outTask?.cancel()
            backTask?.cancel()
        }
    }

    // MARK: - Neon letters

    /// The title as letters in one line. Lit, it looks like one text with both shadows; a letter that is out has
    /// no glow and an alpha of 0.12. The size and the letter spacing get smaller together until the title has
    /// 24 points free on both sides. Only the title takes the touch.
    private func titleLetters(compact: Bool, availableWidth: CGFloat) -> some View {
        let words = SplashView.titleWords
        // Widths as parts of the font size (the monospaced advance is about 0.6; a little extra for safety).
        let advance: CGFloat = 0.62, letterGap: CGFloat = 0.06, wordGap: CGFloat = 0.9
        let letters = CGFloat(SplashView.letterCount)
        let widthPerPoint = letters * advance
            + (letters - CGFloat(words.count)) * letterGap
            + CGFloat(words.count - 1) * wordGap
        let baseSize: CGFloat = compact ? 40 : 52
        let fit = max(0, availableWidth - 48) / (widthPerPoint * baseSize)
        let size = baseSize * min(1, fit)
        var offsets: [Int] = []   // the number of the first letter of each word
        var running = 0
        for word in words { offsets.append(running); running += word.count }

        return HStack(spacing: wordGap * size) {
            ForEach(words.indices, id: \.self) { w in
                HStack(spacing: letterGap * size) {
                    ForEach(words[w].indices, id: \.self) { k in
                        let level = letterLevels[offsets[w] + k]
                        Text(String(words[w][k]))
                            .font(.system(size: size, weight: .black, design: .monospaced))
                            .foregroundStyle(neon)
                            .lineLimit(1)
                            .fixedSize()
                            .shadow(color: neon.opacity(level), radius: 12)
                            .shadow(color: neon.opacity(0.6 * level), radius: 28)
                            .opacity(0.12 + 0.88 * level)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($isHoldingTitle) { _, state, _ in state = true })
        .onChange(of: isHoldingTitle) { _, holding in
            if holding { fingerDown() } else { fingerUp() }   // also when the system cancels the touch
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SplashView.titleSpoken)
    }

    /// No flicker with Reduce Motion or with SCREEN FLASHES off: only a fade.
    private var flickers: Bool { !reduceMotion && Setting.flashes.isOn }

    /// After 0.6 s the letters go out from left to right (`outStep` apart), and stay out while the finger stays.
    private func fingerDown() {
        outTask?.cancel()
        backTask?.cancel()
        outTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.6))
            for i in letterLevels.indices {
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: flickers ? 0.08 : 0.3)) { letterLevels[i] = 0 }
                try? await Task.sleep(for: .seconds(SplashView.outStep))
            }
        }
    }

    /// After 0.4 s the letters that are out come on again from left to right, `backStep` apart.
    private func fingerUp() {
        outTask?.cancel()
        guard letterLevels.contains(where: { $0 < 1 }) else { return }
        backTask?.cancel()
        backTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.4))
            for i in letterLevels.indices {
                if Task.isCancelled { return }
                if letterLevels[i] < 1 {
                    if flickers {
                        // On, a short dip, on: one flicker in the time of this letter (the old shape, in the new time).
                        let f = SplashView.backStep / 0.08
                        withAnimation(.linear(duration: 0.02 * f)) { letterLevels[i] = 1 }
                        try? await Task.sleep(for: .seconds(0.03 * f))
                        withAnimation(.linear(duration: 0.02 * f)) { letterLevels[i] = 0.3 }
                        try? await Task.sleep(for: .seconds(0.03 * f))
                        withAnimation(.linear(duration: 0.02 * f)) { letterLevels[i] = 1 }
                        try? await Task.sleep(for: .seconds(0.02 * f))
                    } else {
                        withAnimation(.easeInOut(duration: 0.3)) { letterLevels[i] = 1 }
                        try? await Task.sleep(for: .seconds(SplashView.backStep))
                    }
                }
            }
        }
    }
}

/// The lobby: pick a mode on the route and tap to play, with
/// back (top left) and settings and about (top right).
struct LandingView: View {
    /// Starts the game in the mode picked on the route or by swiping.
    let onPlay: (GameMode) -> Void
    /// Opens the game's settings screen (drawn by the scene).
    let onSettings: () -> Void
    /// Opens the high scores screen (drawn by the scene).
    let onScores: () -> Void
    /// Opens the about screen (drawn by the scene).
    let onAbout: () -> Void
    /// Goes back to the first screen (title, PLAY and VERSUS).
    let onBack: () -> Void
    /// DEBUG menu: starts a seeded (Versus) run in a level with a seed.
    var onSeededRun: ((GameMode, UInt64) -> Void)? = nil

    @State private var pulse = false
    /// The picked mode; remembered so the lobby shows it again after a run.
    @AppStorage("landing.mode") private var selectedMode = GameMode.adrift
    /// The best result of each mode as text ("BEST 153 LY"); a mode without a result has no entry.
    /// Read from UserDefaults when the screen appears (and after a reset), never while playing.
    @State private var results = LandingView.loadResults()
    /// How the last pick happened: 0 = a normal move, +1 / -1 = through the black hole past the last / first mode.
    @State private var wrapDirection = 0
    @State private var showJourney = false
    @State private var showMedals = false
    /// The angle of the two-finger turn (degrees); nil when no such gesture is active. Also nil when the system
    /// cancels the gesture, so the ship can never stay at an angle.
    @GestureState private var twoFingerAngle: Double? = nil
    /// The time of the last change of the two-finger gesture. A reference type, so a change does not draw
    /// the whole screen again.
    @State private var twoFingerClock = TwoFingerClock()
    /// The time of the last touch anywhere on the screen (for the bored ship).
    @State private var idleClock = IdleClock()
    /// The "NEW MEDAL" message on this screen.
    @State private var messageMedal: Medal?
    @State private var messageOpacity: Double = 0
    @State private var messageTask: Task<Void, Never>?
    /// Passes through the black hole since the last normal move (SPAGHETTIFIED needs five in a row).
    @State private var blackHolePasses = 0
    /// The picture that plays with the text of a day. ModeRoute controls its time; this view draws it.
    @State private var scene: TributeScene?
    /// Opacity of the play button (0 while a scene shows).
    @State private var playOpacity: Double = 1
    /// Counts the requests to end the text and the scene (a tap on the screen or on a corner icon). ModeRoute listens.
    @State private var dismissRequest = 0
    #if DEBUG
    @State private var eggTest = EasterEggs.isTesting
    @State private var showDebug = false
    @State private var showResetConfirmation = false
    #endif

    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            // Screens lower than 350 points (568 x 320): smaller title, less spacing.
            let compact = geo.size.height < 350
            ZStack {
                // Darker and slightly blurred tunnel running behind, so the route and text stand out.
                Rectangle().fill(.ultraThinMaterial).environment(\.colorScheme, .dark).opacity(0.8).ignoresSafeArea()
                Color.black.opacity(0.6).ignoresSafeArea()

                // While a scene shows, a tap on any free place ends it. Behind the route and the icons.
                if scene != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .ignoresSafeArea()
                        .onTapGesture {
                            guard !isTwoFingerBusy else { return }
                            dismissRequest += 1
                        }
                        .accessibilityHidden(true)
                }

                VStack(spacing: compact ? 12 : 28) {
                    // The route: tap a stop, or swipe anywhere on the screen.
                    modeRoute(routeWidth: min(500, geo.size.width - 180))   // room left for the black holes

                    // The title and PLAY live on the first screen (SplashView).
                    // A locked level cannot be played until the previous level has reached its distance.
                    let locked = !selectedMode.isUnlocked
                    Button {
                        guard !isTwoFingerBusy else { return }
                        onPlay(selectedMode)
                    } label: {
                        Text(locked ? "LOCKED" : "TAP HERE TO PLAY")
                            .font(.system(size: compact ? 16 : 20, weight: .bold, design: .monospaced))
                            .tracking(4)
                            .foregroundStyle(locked ? Color.white.opacity(0.4) : .yellow)
                            .shadow(color: .yellow.opacity(locked ? 0 : (pulse ? 0.9 : 0.3)), radius: pulse ? 12 : 3)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                    // While a scene shows, the button keeps its room but is invisible, takes no touches
                    // and is hidden from VoiceOver.
                    .opacity(playOpacity)
                    .allowsHitTesting(scene == nil)
                    .accessibilityHidden(scene != nil)
                    // The scene: centered, its bottom edge 17 points below the button. No layout change.
                    .overlay(alignment: .bottom) {
                        if let scene {
                            TributeSceneView(scene: scene, compact: compact)
                                .offset(y: 17)
                        }
                    }
                    .padding(.top, compact ? 10 : 30)   // extra distance from the route
                }

                // Corner icons
                VStack {
                    HStack {
                        cornerButton(label: "Back", action: onBack) { BackIcon() }
                        cornerButton(label: "Journey", action: { showJourney = true }) { JourneyIcon() }
                        cornerButton(label: "High scores", action: onScores) { ScoresIcon() }
                        cornerButton(label: "Medals", highlight: !MedalStore.shared.unseen.isEmpty, action: { showMedals = true }) { MedalsIcon() }
                        Spacer()
                        cornerButton(label: "Settings", action: onSettings) { SettingsIcon() }
                        cornerButton(label: "About", action: onAbout) { AboutIcon() }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                if showJourney {
                    JourneyView(onClose: { showJourney = false }, onDatesFound: { award(.saveTheDate) })
                        .transition(.opacity)
                }

                if showMedals {
                    MedalsView(onClose: { showMedals = false })
                        .transition(.opacity)
                }

                if let medal = messageMedal {
                    newMedalMessage(medal, overJourney: showJourney)
                }

                #if DEBUG
                if !showJourney && !showMedals {   // the debug menu stays out of the journey and medal screens
                    VStack {
                        Spacer()
                        HStack(alignment: .bottom) {
                            HStack(alignment: .bottom) {
                                cornerButton(label: "Debug menu", action: { showDebug.toggle() }) {
                                    Image(systemName: "ladybug.fill").font(.system(size: 22))
                                }
                                if showDebug { debugMenu }
                            }
                            .background(alignment: .bottomLeading) {
                                // Open debug area: dark behind the menu, fading out to the right and upwards.
                                if showDebug {
                                    LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0.7), .clear],
                                                   startPoint: .leading, endPoint: .trailing)
                                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                                     .init(color: .black, location: 0.5)],
                                                             startPoint: .top, endPoint: .bottom))
                                        .padding(.top, -220)
                                        .padding(.trailing, -420)
                                        .padding(.leading, -120)
                                        .padding(.bottom, -60)
                                        .allowsHitTesting(false)
                                        .transition(.opacity)
                                }
                            }
                            Spacer()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
                #endif
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            // Only clearly horizontal swipes count. Swipe right for the next mode (the ship flies right).
            guard !showJourney, !showMedals, !isTwoFingerBusy,
                  abs(value.translation.width) > abs(value.translation.height) else { return }
            step(value.translation.width > 0 ? 1 : -1)
        })
        // Two fingers turn the ship. Simultaneous, so the swipe and the buttons keep working.
        .simultaneousGesture(
            RotateGesture(minimumAngleDelta: .degrees(5))
                .updating($twoFingerAngle) { value, state, _ in
                    guard !showJourney, !showMedals else { return }
                    state = value.rotation.degrees
                    twoFingerClock.touch()
                }
                .onEnded { _ in twoFingerClock.touch() }
        )
        // Notices every touch, without taking it from the buttons, the swipe or the two-finger turn.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in idleClock.touch() }
                .onEnded { _ in idleClock.touch() }
        )
        .onChange(of: twoFingerAngle) { _, _ in twoFingerClock.touch() }   // also when the system cancels it
        .onChange(of: scene) { old, new in updatePlayButton(from: old, to: new) }
        .onDisappear { messageTask?.cancel() }
        .onAppear {
            results = LandingView.loadResults()
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    /// The button fades out in 0.4 s when a scene starts, and fades in during the last half of the scene's fade.
    /// When the scene is gone (also at once), the button is fully there.
    private func updatePlayButton(from old: TributeScene?, to new: TributeScene?) {
        guard let new else {
            if playOpacity != 1 {
                var immediately = Transaction()
                immediately.disablesAnimations = true
                withTransaction(immediately) { playOpacity = 1 }
            }
            return
        }
        if new.fadeStart != nil {
            guard old?.fadeStart == nil else { return }
            let half = new.fadeDuration / 2
            withAnimation(.easeIn(duration: half).delay(half)) { playOpacity = 1 }
        } else {
            withAnimation(.easeOut(duration: 0.4)) { playOpacity = 0 }
        }
    }

    // MARK: - Two fingers and medals

    /// A two-finger gesture is active, or ended less than 0.4 s ago: swipes, taps and buttons are ignored,
    /// because the fingers move a long way and one of them can lie on a button.
    private var isTwoFingerBusy: Bool { twoFingerAngle != nil || twoFingerClock.isRecent }

    /// The ship came out of a black hole. The fifth pass in a row makes the ship on the route gold and gives
    /// SPAGHETTIFIED; every other pass can only give EVENT HORIZON.
    private func passedBlackHole() {
        blackHolePasses += 1
        if blackHolePasses == EasterEggs.blackHolePasses {
            EasterEggs.hasGoldShip = true
            award(.spaghettified)
        } else {
            award(.eventHorizon)
        }
    }

    /// Gives a secret medal. Only a new medal shows the message.
    private func award(_ medal: Medal) {
        guard MedalStore.shared.award(medal) else { return }
        messageTask?.cancel()
        messageMedal = medal   // a second new medal replaces the first and starts the time again
        messageTask = Task { @MainActor in
            withAnimation(.easeOut(duration: 0.25)) { messageOpacity = 1 }
            try? await Task.sleep(for: .seconds(0.25 + 2.5))
            if Task.isCancelled { return }
            withAnimation(.easeIn(duration: 0.5)) { messageOpacity = 0 }
            try? await Task.sleep(for: .seconds(0.5))
            if Task.isCancelled { return }
            messageMedal = nil
        }
    }

    /// Bottom center, 12 points above the safe area: the picture and two lines of text. No box, no touches.
    private func newMedalMessage(_ medal: Medal, overJourney: Bool) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 10) {
                if let image = MedalArt.images[medal] {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("NEW MEDAL")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .tracking(3)
                        .foregroundStyle(Color(MedalArt.gold))
                    Text(medal.title)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .padding(.bottom, 12)
            .opacity(messageOpacity)
            // On the journey screen there is no free room at the center (text left, list right). The
            // message sits under the list instead, where the dates leave the space empty.
            .frame(width: overJourney ? JourneyView.panelWidth : nil)
            .background(alignment: .bottom) {
                if overJourney {
                    // Soft dark gradient, so the text reads over a bright picture.
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 90)
                        .opacity(messageOpacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: overJourney ? .trailing : .center)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New medal, \(medal.title)")
    }

    // MARK: - Route

    /// Picks a mode (the ship flies there and the text below changes).
    private func select(_ mode: GameMode, wrap: Int = 0) {
        guard mode != selectedMode else { return }
        if wrap == 0 { blackHolePasses = 0 }   // a normal move ends the row
        wrapDirection = wrap
        withAnimation(.easeInOut(duration: 0.3)) { selectedMode = mode }
    }

    /// Moves to the next (+1) or previous (-1) mode. Past either end the ship goes through a black hole
    /// and comes out at the other end (wrap +1 = past the last mode, -1 = before the first).
    private func step(_ direction: Int) {
        let all = GameMode.allCases
        let index = all.firstIndex(of: selectedMode) ?? 0
        var wrap = 0
        if direction > 0 && index == all.count - 1 { wrap = 1 }
        if direction < 0 && index == 0 { wrap = -1 }
        select(all[(index + direction + all.count) % all.count], wrap: wrap)
    }

    /// The best result of every mode, as it is saved. Sprint has a time, the others a distance.
    private static func loadResults() -> [GameMode: String] {
        let defaults = UserDefaults.standard
        var results: [GameMode: String] = [:]
        for mode in GameMode.allCases {
            if mode == .sprint {
                let time = defaults.integer(forKey: "sprintBestTime")
                if time > 0 { results[mode] = "BEST \(GameMode.formatTime(time)) S" }
            } else if let key = mode.bestKey {
                let meters = defaults.integer(forKey: key)
                if mode.isLevel && meters >= Int(GameScene.levelLength) {
                    results[mode] = "COMPLETE"
                } else if !mode.isUnlocked {
                    results[mode] = mode.unlockText
                } else if meters > 0 {
                    results[mode] = "BEST \(lightYearsText(lightYears(Double(meters), mode))) LY"
                }
            }
        }
        return results
    }

    /// The route below PLAY: a line with a stop for each mode, the ship above the selected one,
    /// and under it the name of the mode with its short line and best result.
    private func modeRoute(routeWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            ModeRoute(selected: selectedMode, width: routeWidth, neon: neon, wrap: wrapDirection,
                      twoFingerAngle: twoFingerAngle,
                      idleClock: idleClock, idleAllowed: !showJourney && !showMedals,
                      onSelect: { mode in
                          guard !isTwoFingerBusy else { return }
                          select(mode)
                      },
                      onThroughBlackHole: { passedBlackHole() },
                      onTurnedAround: { award(.turnAround) },
                      onTributeFound: { day in award(day.medal) },
                      scene: $scene, dismissRequest: dismissRequest)
            Text(selectedMode.title)
                .id(selectedMode)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .transition(.opacity)
            Text(selectedMode.line)
                .id("\(selectedMode.rawValue).line")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .transition(.opacity)
            // The result line, further down: "BEST x LY", "COMPLETE" or "REACH x LY TO UNLOCK". It always takes its
            // height (empty when there is no result), so PLAY stays at the same height.
            Text(results[selectedMode] ?? " ")
                .id("\(selectedMode.rawValue).result")
                .font(.system(size: 12, weight: .regular, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 8)
                .transition(.opacity)
        }
        .frame(width: routeWidth + 2 * ModeRoute.edgePadding)
    }

    /// `highlight`: the icon turns gold and gets a small gold dot (the medals button, while a medal is new).
    private func cornerButton<Icon: View>(label: String, highlight: Bool = false, action: @escaping () -> Void,
                                          @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: {
            guard !isTwoFingerBusy else { return }
            if scene != nil { dismissRequest += 1 }   // an icon also ends the scene
            action()
        }) {
            icon()
                .foregroundStyle(highlight ? Color(red: 0.96, green: 0.75, blue: 0.14) : .white.opacity(0.85))
                .frame(width: 48, height: 48)
                .overlay(alignment: .topTrailing) {
                    if highlight {
                        Circle()
                            .fill(Color(red: 0.96, green: 0.75, blue: 0.14))
                            .frame(width: 9, height: 9)
                            .padding(6)
                    }
                }
                .contentShape(Rectangle())
        }
        .accessibilityLabel(highlight ? "\(label), new" : label)
    }

    #if DEBUG
    // Debug menu: try the exhaust styles. The scene picks the change up on the next frame.
    @AppStorage("trail.style") private var trailStyle = TrailStyle.wedge
    @AppStorage("trail.core") private var trailCore = true
    @AppStorage("trail.debris") private var trailDebris = true

    @AppStorage("background.style") private var backgroundStyle = BackgroundStyle.classic
    @AppStorage("background.squares") private var showsSquares = true
    @AppStorage("background.sharpEdges") private var hasSharpEdges = true
    @AppStorage("walls.test") private var hasWallTest = false

    private var debugMenu: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(BackgroundStyle.allCases, id: \.self) { style in
                    Button { backgroundStyle = style } label: {
                        Text(style.title)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(backgroundStyle == style ? Color.black : .white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(backgroundStyle == style ? Color.white : Color.white.opacity(0.15))
                    }
                }
            }
            trailMenu
            seedRow
            WrappingRow(spacing: 6) {
                Button {
                    eggTest.toggle()
                    EasterEggs.isTesting = eggTest
                } label: {
                    Text("EGG TEST")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(eggTest ? Color.black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(eggTest ? Color.white : Color.white.opacity(0.15))
                }
                Button { showsSquares.toggle() } label: {
                    Text("SQUARES")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(showsSquares ? Color.black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(showsSquares ? Color.white : Color.white.opacity(0.15))
                }
                Button { hasSharpEdges.toggle() } label: {
                    Text("SHARP EDGES")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(hasSharpEdges ? Color.black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(hasSharpEdges ? Color.white : Color.white.opacity(0.15))
                }
                Button { hasWallTest.toggle() } label: {
                    Text("WALL TEST")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(hasWallTest ? Color.black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(hasWallTest ? Color.white : Color.white.opacity(0.15))
                }
            }
            // Continues on a second row when the buttons do not fit next to each other.
            WrappingRow(spacing: 6) {
                ForEach(BackgroundElement.allCases, id: \.self) { element in
                    BackgroundElementButton(element: element)
                }
            }
            Button {
                showResetConfirmation = true
            } label: {
                Text("RESET SCORE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.6))
            }
            Button { unlockAll() } label: {
                Text("UNLOCK ALL")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.green.opacity(0.5))
            }
        }
        .confirmationDialog("Are you sure you want to reset highscores?",
                            isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { resetScores() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
    }

    /// A seeded run in the level that is selected on the route (a special mode plays ADRIFT).
    private var seedRow: some View {
        HStack(spacing: 6) {
            Text("SEED")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.7))
            ForEach(1...4, id: \.self) { seed in
                Button {
                    onSeededRun?(selectedMode.isLevel ? selectedMode : .adrift, UInt64(seed))
                } label: {
                    Text("\(seed)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.15))
                }
            }
        }
    }

    /// Opens every level for good (RESET SCORE closes them again). Results and medals are left alone.
    private func unlockAll() {
        for mode in GameMode.allCases { UserDefaults.standard.set(true, forKey: mode.unlockedKey) }
        results = LandingView.loadResults()   // the route and the play button read the lock again
    }

    private func resetScores() {
        for mode in GameMode.allCases {
            if let key = mode.bestKey { UserDefaults.standard.set(0, forKey: key) }
            if let key = mode.lastCrashKey { UserDefaults.standard.set(0, forKey: key) }
            UserDefaults.standard.removeObject(forKey: mode.unlockedKey)   // not "unlocksMigrated"
        }
        UserDefaults.standard.set(0, forKey: "sprintBestTime")
        UserDefaults.standard.removeObject(forKey: "sprintBestSplits")
        UserDefaults.standard.set(0, forKey: "ghostDistance")   // the scene also deletes the ghost itself
        MedalStore.shared.reset()   // all medals go, in memory too
        UserDefaults.standard.removeObject(forKey: Ship.wonKey)   // the ships won in Versus are locked again
        Logbook.shared.reset()      // the logbook is zero again, in memory too
        NotificationCenter.default.post(name: .debugResetScore, object: nil)
        results = LandingView.loadResults()   // the route shows the best results again
    }

    private var trailMenu: some View {
        HStack(spacing: 6) {
            ForEach(TrailStyle.allCases, id: \.self) { style in
                Button { trailStyle = style } label: {
                    Text(style.title)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(trailStyle == style ? Color.black : .white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(trailStyle == style ? Color.white : Color.white.opacity(0.15))
                }
            }
            Toggle("CORE", isOn: $trailCore)
            Toggle("SPARKS", isOn: $trailDebris)
        }
        .toggleStyle(.button)
        .font(.system(size: 10, weight: .bold, design: .monospaced))
        .tint(neon)
        .padding(.bottom, 4)
    }
    #endif
}

/// The time of the last change of the two-finger gesture. A class, so that writing to it does not draw a view.
private final class TwoFingerClock {
    private var last: TimeInterval = -10
    private let quietTime: TimeInterval = 0.4

    func touch() { last = ProcessInfo.processInfo.systemUptime }
    /// The gesture changed or ended less than `quietTime` ago.
    var isRecent: Bool { ProcessInfo.processInfo.systemUptime - last < quietTime }
}

#if DEBUG
/// Puts its views in a row from the left; a view that does not fit starts the next row.
private struct WrappingRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(subviews, width: bounds.width)
        for (subview, origin) in zip(subviews, result.origins) {
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + rowHeight), origins)
    }
}

/// Debug menu: the on/off button of one background element. White with black text = on (like SQUARES).
private struct BackgroundElementButton: View {
    let element: BackgroundElement
    @AppStorage private var isOn: Bool

    init(element: BackgroundElement) {
        self.element = element
        _isOn = AppStorage(wrappedValue: false, element.key)
    }

    var body: some View {
        Button { isOn.toggle() } label: {
            Text(element.title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(isOn ? Color.black : .white)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(isOn ? Color.white : Color.white.opacity(0.15))
        }
    }
}
#endif

/// The time of the last touch on the selection screen. A class, so a touch does not draw any view. The ship
/// sets `onTouch` to wake up.
private final class IdleClock {
    private(set) var last: TimeInterval = ProcessInfo.processInfo.systemUptime
    var onTouch: (() -> Void)?

    func touch() {
        last = ProcessInfo.processInfo.systemUptime
        onTouch?()
    }

    /// The quiet time starts again (a screen closed, the app came back).
    func reset() { last = ProcessInfo.processInfo.systemUptime }
}

/// One loop of the ship above its stop: a circle that starts and ends at the place of the ship, the nose along the
/// way. `direction` is +1 when the ship points right and -1 when it points left.
private struct LoopEffect: GeometryEffect {
    var progress: Double
    var direction: Double
    private let radius: Double = 9

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let theta = 2 * Double.pi * progress
        var t = CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
        t = t.rotated(by: CGFloat(-theta * direction))   // counterclockwise on the screen when pointing right
        t = t.translatedBy(x: -size.width / 2, y: -size.height / 2)
        t = t.concatenating(CGAffineTransform(translationX: CGFloat(radius * sin(theta) * direction),
                                              y: CGFloat(-radius + radius * cos(theta))))
        return ProjectionTransform(t)
    }
}

/// A four-point star.
private struct FourPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.35
        var path = Path()
        for i in 0..<8 {
            let angle = CGFloat(i) * .pi / 4 - .pi / 2
            let r = i % 2 == 0 ? outer : inner
            let point = CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

/// A star that fades out by itself in 1.2 s.
private struct SparkleView: View {
    let size: CGFloat
    let color: Color
    @State private var opacity = 1.0

    var body: some View {
        FourPointStar()
            .fill(color)
            .frame(width: size, height: size)
            .opacity(opacity)
            .onAppear { withAnimation(.easeOut(duration: 1.2)) { opacity = 0 } }
    }
}

/// The outline of the selected ship (nose to the right), fitted into the frame it is given.
private struct ShipOutline: Shape {
    /// Given by the caller (`Ship.selected`), so the shape is drawn again when the ship changes (RESET SCORE).
    let ship: Ship

    func path(in rect: CGRect) -> Path {
        let outline = ship.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let fit = min(rect.width / max(bounds.width, 1), rect.height / max(bounds.height, 1))
        var transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: fit, y: fit)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        return Path(outline.copy(using: &transform) ?? outline)
    }
}

/// The route on the landing screen: a thin line with a stop for each mode. The five levels lie on a
/// line that gets weaker and farther apart (each level is farther from home); the three special modes
/// come after a break. A small ship hovers above the selected stop and flies to a new one.
private struct ModeRoute: View {
    let selected: GameMode
    /// Length of the line in points.
    let width: CGFloat
    let neon: Color
    /// How the selection changed: 0 = a normal move, +1 / -1 = through the black hole past the last / first stop.
    let wrap: Int
    /// The angle of the two-finger turn (degrees); nil when no such gesture is active.
    let twoFingerAngle: Double?
    /// The time of the last touch on the screen.
    let idleClock: IdleClock
    /// False while the journey or the medal screen is open: the ship does not get bored then.
    let idleAllowed: Bool
    let onSelect: (GameMode) -> Void
    /// The ship came out of the other black hole.
    let onThroughBlackHole: () -> Void
    /// The two-finger turn left the ship pointing the other way (or turned it a full half turn or more).
    let onTurnedAround: () -> Void
    /// The text of a day has all the stars of its first line: the player found the tribute.
    let onTributeFound: (StarDay) -> Void
    /// The picture of the day. Only this view sets its times; LandingView draws it.
    @Binding var scene: TributeScene?
    /// LandingView counts up when a tap or an icon asks to end the text and the scene.
    let dismissRequest: Int

    /// Room left and right of the line, for the tap areas and the black holes at both ends.
    static let edgePadding: CGFloat = 44
    private let holeOffset: CGFloat = 64    // a black hole is this far beyond the first / last stop
    private let height: CGFloat = 52
    private let lineY: CGFloat = 30         // height of the line in the view
    private let tapHeight: CGFloat = 44
    private let shipSize: CGFloat = 14
    private let shipHeight: CGFloat = 19    // the ship is this far above the selected stop

    // The ship is animated by hand: it turns, dashes, goes through black holes.
    @State private var shipX: CGFloat
    @State private var shipY: CGFloat
    @State private var facing: Double = 0       // degrees: 0 = flying right, 180 = flying left
    @State private var streak: CGFloat = 0      // 0...1: length of the acceleration lines behind the ship
    @State private var shipScale: CGFloat = 1   // 0 while inside a black hole
    @State private var spin: Double = 0         // extra turning while being swallowed / spat out
    @State private var holeShown: CGFloat = 0   // 0 = black holes hidden, 1 = shown
    @State private var leftKick: CGFloat = 0
    @State private var rightKick: CGFloat = 0
    @State private var flight: Task<Void, Never>?
    // The two-finger turn
    @State private var turn: Double = 0            // degrees that the fingers add (0 at rest)
    @State private var farthestTurn: Double = 0    // the largest abs(turn) in this gesture
    @State private var isTurning = false
    @State private var isFlying = false            // from the start of `fly` until its flight is complete
    @State private var previousAngle: Double = 0   // the last angle of the fingers
    @State private var facingBeforeTurn: Double = 0
    /// The ship is gold after the fifth black hole in a row (until the app closes).
    @State private var isGold = EasterEggs.hasGoldShip
    private var shipColor: Color { isGold ? Color(MedalArt.gold) : neon }
    // The bored ship (own state: not `facing`, `spin` or `turn`)
    @State private var idleAngle: Double = 0          // degrees added while it looks around and sleeps
    @State private var idleLoop: Double = 0           // 0...1: the loop above its stop
    @State private var idleLoopDirection: Double = 1
    @State private var idleFade: Double = 1           // 0.45 while asleep
    @State private var zRise: CGFloat = 0
    @State private var zOpacity: Double = 0
    @State private var isBoredActive = false
    @State private var idleTask: Task<Void, Never>?
    // Stars on the five dates (see StarDay)
    private struct Sparkle: Identifiable {
        let id = UUID()
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let isGold: Bool
    }
    @State private var sparkles: [Sparkle] = []
    @State private var sparkleTask: Task<Void, Never>?
    @State private var starDay: StarDay?              // read when the screen appears and when the app comes back
    // The text of the day after a trip from ADRIFT to SPRINT
    @State private var tripReady = false              // the ship started at ADRIFT and went right without a black hole
    @State private var tribute: Tribute?
    @State private var tributeTask: Task<Void, Never>?
    /// The text of 28 August goes this far above the route view: the Canvas needs room there.
    private static let tributeHeadroom: CGFloat = 30
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    init(selected: GameMode, width: CGFloat, neon: Color, wrap: Int, twoFingerAngle: Double?,
         idleClock: IdleClock, idleAllowed: Bool, onSelect: @escaping (GameMode) -> Void, onThroughBlackHole: @escaping () -> Void,
         onTurnedAround: @escaping () -> Void, onTributeFound: @escaping (StarDay) -> Void,
         scene: Binding<TributeScene?>, dismissRequest: Int) {
        _scene = scene
        self.dismissRequest = dismissRequest
        self.selected = selected
        self.width = width
        self.neon = neon
        self.wrap = wrap
        self.twoFingerAngle = twoFingerAngle
        self.idleClock = idleClock
        self.idleAllowed = idleAllowed
        self.onSelect = onSelect
        self.onThroughBlackHole = onThroughBlackHole
        self.onTurnedAround = onTurnedAround
        self.onTributeFound = onTributeFound
        _shipX = State(initialValue: Self.edgePadding + Self.fraction(selected) * width)
        _shipY = State(initialValue: 30 - 19)   // lineY - shipHeight
    }

    /// Where a stop is on the line, as a part of its width.
    private static func fraction(_ mode: GameMode) -> CGFloat {
        switch mode {
        case .adrift: 0
        case .astray: 0.11
        case .forsaken: 0.23
        case .eclipse: 0.37
        case .comet: 0.53
        case .blackout: 0.72
        case .oneLife: 0.86
        case .sprint: 1
        }
    }

    private func x(_ mode: GameMode) -> CGFloat { Self.edgePadding + Self.fraction(mode) * width }

    private func y(forShipAt mode: GameMode) -> CGFloat {
        lineY - shipHeight
    }

    /// The black holes: one beyond each end of the route, at the height of the ship.
    private var leftHoleX: CGFloat { x(.adrift) - holeOffset }
    private var rightHoleX: CGFloat { x(.sprint) + holeOffset }

    /// The tap area of a stop: from halfway to the previous stop to halfway to the next one.
    private func tapRange(of mode: GameMode) -> ClosedRange<CGFloat> {
        let all = GameMode.allCases
        let index = all.firstIndex(of: mode) ?? 0
        let here = x(mode)
        let before = index > 0 ? x(all[index - 1]) : nil
        let after = index + 1 < all.count ? x(all[index + 1]) : nil
        let left = before.map { ($0 + here) / 2 } ?? here - (after.map { ($0 - here) / 2 } ?? 22)
        let right = after.map { (here + $0) / 2 } ?? here + (before.map { (here - $0) / 2 } ?? 22)
        return max(0, left)...min(width + 2 * Self.edgePadding, right)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in draw(context) }
                .accessibilityHidden(true)

            // Only there while the ship travels through them.
            blackHole(at: leftHoleX, kick: leftKick)
            blackHole(at: rightHoleX, kick: rightKick)

            // Stars along the way (on the five dates): no touches, hidden from VoiceOver. Nothing is drawn without stars.
            ForEach(sparkles) { star in
                SparkleView(size: star.size, color: star.isGold ? Color(MedalArt.gold) : .white)
                    .position(x: star.x, y: star.y)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            ZStack {
                // Acceleration lines behind the ship (they grow while it dashes).
                VStack(alignment: .trailing, spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule()
                            .fill(shipColor.opacity(0.8))
                            .frame(width: 22 * streak * (i == 1 ? 1 : 0.6), height: 1)
                    }
                }
                .frame(width: 22, alignment: .trailing)
                .offset(x: -(shipSize / 2 + 13))
                .opacity(Double(streak))

                ShipOutline(ship: Ship.selected)
                    .stroke(shipColor, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                    .frame(width: shipSize, height: shipSize)
            }
            .rotationEffect(.degrees(facing + spin + turn + idleAngle))
            .scaleEffect(shipScale)
            .modifier(LoopEffect(progress: idleLoop, direction: idleLoopDirection))
            .opacity(idleFade)
            .position(x: shipX, y: shipY)
            .accessibilityHidden(true)

            // The "z" of the sleeping ship.
            Text("z")
                .font(.system(size: 9, weight: .regular, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
                .opacity(zOpacity)
                .position(x: shipX + 7, y: shipY - 10 + zRise)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            ForEach(GameMode.allCases, id: \.self) { mode in
                let range = tapRange(of: mode)
                Button {
                    if scene != nil && mode == selected { dismissTribute() }   // a stop also ends the scene
                    onSelect(mode)
                } label: {
                    Color.clear
                        .frame(width: range.upperBound - range.lowerBound, height: tapHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: (range.lowerBound + range.upperBound) / 2, y: lineY)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(mode == selected ? .isSelected : [])
            }
        }
        .frame(width: width + 2 * Self.edgePadding, height: height)
        // The text of the day: above everything, no touches, no change to the layout.
        .overlay(alignment: .topLeading) { tributeLayer }
        .onChange(of: selected) { old, new in fly(from: old, to: new) }
        .onChange(of: dismissRequest) { _, _ in dismissTribute() }
        .onChange(of: twoFingerAngle) { old, new in followFingers(from: old, to: new) }
        .onChange(of: idleAllowed) { _, allowed in
            if allowed {
                idleClock.reset()   // a screen closed: the quiet time starts again
                armIdleTimer()
            } else {
                cancelIdle()
                dismissTribute()   // the journey or the medals open
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                starDay = StarDay.today
                idleClock.reset()
                armIdleTimer()
            } else {
                cancelIdle()
                dismissTribute(immediately: true)
            }
        }
        .onAppear {
            starDay = StarDay.today
            #if DEBUG
            EasterEggs.checkFont()
            #endif
            idleClock.onTouch = { wake() }
            idleClock.reset()
            armIdleTimer()
        }
        .onDisappear {
            flight?.cancel()
            cancelIdle()
            sparkleTask?.cancel()
            dismissTribute(immediately: true)   // a run starts, or the screen goes away
            idleClock.onTouch = nil
        }
    }

    // MARK: - Bored ship

    /// Waits until nobody has touched the screen for the quiet time, then lets the ship get bored one time.
    private func armIdleTimer() {
        idleTask?.cancel()
        idleTask = nil
        guard idleAllowed, scenePhase == .active, !isFlying, !isTurning else { return }
        idleTask = Task { @MainActor in
            let limit = EasterEggs.idleLimit
            while !Task.isCancelled {
                let quiet = ProcessInfo.processInfo.systemUptime - idleClock.last
                if quiet >= limit { break }
                try? await Task.sleep(for: .seconds(limit - quiet))
            }
            guard !Task.isCancelled, !isFlying, !isTurning else { return }
            await getBored()
        }
    }

    /// 1. looks around  2. one small loop  3. sleeps (nose down, faded, a "z" every 2 s).
    /// "Up" is the other way when the ship points left. With Reduce Motion it only goes to sleep.
    private func getBored() async {
        isBoredActive = true
        let left = pointsLeft(facing)
        let up: Double = left ? 1 : -1   // SwiftUI angles go clockwise: the nose of a ship that points left rises clockwise
        if !reduceMotion {
            withAnimation(.easeInOut(duration: 0.6)) { idleAngle = 25 * up }
            try? await Task.sleep(for: .seconds(0.6))
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.8)) { idleAngle = -25 * up }
            try? await Task.sleep(for: .seconds(0.8))
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.6)) { idleAngle = 0 }
            try? await Task.sleep(for: .seconds(0.6))
            if Task.isCancelled { return }

            idleLoopDirection = left ? -1 : 1
            withAnimation(.easeInOut(duration: 1)) { idleLoop = 1 }
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            var immediately = Transaction()
            immediately.disablesAnimations = true
            withTransaction(immediately) { idleLoop = 0 }   // the same pose as 1: no jump
        }
        withAnimation(.easeInOut(duration: 0.8)) { idleAngle = -20 * up; idleFade = 0.45 }
        try? await Task.sleep(for: .seconds(0.8))
        while !Task.isCancelled {
            var immediately = Transaction()
            immediately.disablesAnimations = true
            withTransaction(immediately) { zRise = 0; zOpacity = 1 }
            try? await Task.sleep(for: .milliseconds(40))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 1.9)) { zRise = -18; zOpacity = 0 }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// A touch: back to the normal angle, place and color in 0.2 s, and the quiet time starts again.
    private func wake() {
        guard isBoredActive else { return }
        idleTask?.cancel()
        idleTask = nil
        isBoredActive = false
        withAnimation(.easeOut(duration: 0.2)) {
            idleAngle = 0; idleLoop = 0; idleFade = 1; zOpacity = 0
        }
        armIdleTimer()
    }

    /// A flight, a two-finger turn, a screen that opens, the app in the background: gone at once.
    private func cancelIdle() {
        idleTask?.cancel()
        idleTask = nil
        guard isBoredActive || idleAngle != 0 || idleLoop != 0 || idleFade != 1 else { return }
        var immediately = Transaction()
        immediately.disablesAnimations = true
        withTransaction(immediately) {
            idleAngle = 0; idleLoop = 0; idleFade = 1; zOpacity = 0; zRise = 0
            isBoredActive = false
        }
    }

    // MARK: - Stars on the five dates

    private var starsActive: Bool {
        #if DEBUG
        return starDay != nil || EasterEggs.isTesting
        #else
        return starDay != nil
        #endif
    }

    /// The timing of a dash (the same numbers as in `dash`), to know when the ship passes a place.
    private static let dashCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.55, y: 0),
                                                    endControlPoint: UnitPoint(x: 0.9, y: 0.6))

    /// About ten small stars along a dash. Each appears when the ship passes its place, fades in 1.2 s and is removed.
    private func spawnSparkles(fromX: CGFloat, toX: CGFloat, y: CGFloat, duration: Double) {
        sparkleTask?.cancel()
        guard starsActive else { return }
        let inverse = Self.dashCurve.inverse
        var plan: [(time: Double, star: Sparkle)] = []
        for k in 0..<10 {
            let f = min(1, max(0, (Double(k) + 0.5 + Double.random(in: -0.3...0.3)) / 10))
            let star = Sparkle(x: fromX + (toX - fromX) * CGFloat(f), y: y + CGFloat.random(in: -5...5),
                               size: CGFloat.random(in: 3...6), isGold: Bool.random())
            plan.append((inverse.value(at: f) * duration, star))
        }
        plan.sort { $0.time < $1.time }
        sparkleTask = Task { @MainActor in
            var added: [UUID] = []
            var elapsed = 0.0
            for item in plan {
                try? await Task.sleep(for: .seconds(max(0, item.time - elapsed)))
                elapsed = item.time
                if Task.isCancelled { break }
                sparkles.append(item.star)
                added.append(item.star.id)
            }
            let ids = added
            // Removed after they have faded (a new task, so a cancel does not cut the wait).
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.3))
                sparkles.removeAll { ids.contains($0.id) }
            }
        }
    }

    // MARK: - The text of the day

    /// Everything one text needs. The stars are made one time, when the text starts.
    private struct Tribute {
        struct Star {
            let x: CGFloat
            let y: CGFloat               // in the route view, at the start of the scroll
            let radius: CGFloat
            let opacity: Double
            let appear: Double           // seconds after the start
            let line: Int                // 0 = the text, 1 = the second line
            let isCode: Bool
        }
        let stars: [Star]
        let start: Date
        let complete: Double             // seconds until everything is there (the circle and the scroll included)
        let scrolls: Bool                // two lines with the slow scroll
        let reduceMotion: Bool
        let circle: (center: CGPoint, halfWidth: CGFloat, halfHeight: CGFloat)?
        var holding = false              // complete: nothing changes, so no timer
        var fadeStart: Date?
        var fadeDuration: Double = 1
    }

    private static let starWhite = Color(red: 0.95, green: 0.94, blue: 0.96)
    private static let circleRed = Color(red: 0.90, green: 0.28, blue: 0.30)
    private static let scrollDistance: CGFloat = 18
    private static let scrollStart = 3.8        // 0.8 s of stars + 3 s of rest
    private static let scrollSeconds = 4.5     // end titles: both lines go on up and leave at the top
    private static let scrollTravel: CGFloat = 72
    private static let buildSeconds = 0.8
    private static let circleSeconds = 0.6
    private static let reduceSeconds = 0.5

    /// The day of the text: the real day, or the next one of the five when testing.
    private func dayForTribute() -> StarDay? {
        #if DEBUG
        if EasterEggs.isTesting { return EasterEggs.nextTestDay() }
        #endif
        return starDay
    }

    private func makeTribute(_ day: StarDay, fromX: CGFloat, toX: CGFloat, dashDuration: Double) -> Tribute {
        let code = day.code
        let leftEnd = x(.adrift) - 5
        let rightEnd = x(.sprint) - (code == nil ? 18 : 24)
        var lines = [code == nil ? day.text : day.text + "  " + (code ?? "")]
        if let second = day.secondLine { lines.append(second) }
        let scrolls = day.secondLine != nil
        // The slow scroll of the end titles runs even with Reduce Motion on (the player asked for it).
        let reduced = reduceMotion && !EasterEggs.forceTributeAnimations && !scrolls
        // One step for the whole text: the distance between two stars.
        let widest = lines.map(\.count).max() ?? 1
        let columns = widest * 6 - 1
        let step = min(scrolls ? 2.0 : 2.5, (rightEnd - leftEnd) / CGFloat(columns))
        let centerX = (leftEnd + rightEnd) / 2
        let centerY = lineY - shipHeight
        let inverse = Self.dashCurve.inverse
        let codeFirst = day.text.count + 2     // the first character of the code in the first line

        var stars: [Tribute.Star] = []
        var circle: (center: CGPoint, halfWidth: CGFloat, halfHeight: CGFloat)?
        for (index, line) in lines.enumerated() {
            let characters = Array(line)
            let lineColumns = characters.count * 6 - 1
            let startX = centerX - CGFloat(lineColumns) * step / 2
            for (c, character) in characters.enumerated() {
                guard let rows = StarFont.rows(for: character) else { continue }
                let isCode = code != nil && index == 0 && c >= codeFirst
                for (r, row) in rows.enumerated() {
                    for (k, bit) in row.enumerated() where bit == "1" {
                        let column = c * 6 + k
                        let sx = startX + (CGFloat(column) + 0.5) * step
                        let sy = centerY + (CGFloat(r) - 3) * step + (index == 1 ? Self.scrollDistance : 0)
                        var appear = 0.0
                        if !reduced && !(scrolls && index == 1) {
                            appear = Self.buildSeconds * (Double(column) + 0.5) / Double(lineColumns)
                            if sx > fromX && toX > fromX {
                                // Not before the ship has gone past this place.
                                let passed = inverse.value(at: min(1, Double((sx - fromX) / (toX - fromX))))
                                appear = max(appear, passed * dashDuration)
                            }
                        }
                        stars.append(Tribute.Star(x: sx, y: sy,
                                                  radius: step * CGFloat.random(in: 0.36...0.5),
                                                  opacity: Double.random(in: 0.8...1),
                                                  appear: appear, line: index, isCode: isCode))
                    }
                }
            }
            if code != nil && index == 0 {
                let codeWidth = CGFloat(6 * 6 - 1) * step
                let codeLeft = startX + CGFloat(codeFirst * 6) * step
                circle = (CGPoint(x: codeLeft + codeWidth / 2, y: centerY), codeWidth / 2 + 6, 3.5 * step + 4.5)
            }
        }
        let complete: Double
        if reduced {
            complete = Self.reduceSeconds
        } else if scrolls {
            complete = Self.scrollStart + Self.scrollSeconds   // the lines are gone: nothing rests
        } else {
            complete = Self.buildSeconds + (circle == nil ? 0 : Self.circleSeconds)
        }
        return Tribute(stars: stars, start: Date(), complete: complete, scrolls: scrolls,
                       reduceMotion: reduced, circle: circle)
    }

    /// Shows the text: the stars come on, it rests for 4 seconds and fades out in 1 second.
    private func startTribute(_ day: StarDay, fromX: CGFloat, toX: CGFloat, dashDuration: Double) {
        tributeTask?.cancel()
        let built = makeTribute(day, fromX: fromX, toX: toX, dashDuration: dashDuration)
        tribute = built
        // The scene starts with the text (not with VoiceOver: then text and button work as before).
        let sceneSeconds = UIAccessibility.isVoiceOverRunning ? nil : day.sceneSeconds
        scene = sceneSeconds == nil ? nil
            : TributeScene(day: day, start: built.start, fadeStart: nil, fadeDuration: 1, hulls: TributeHulls.make(for: day))
        AccessibilityNotification.Announcement(day.spoken).post()
        tributeTask = Task { @MainActor in
            // The first line is complete: the medal (not if the player has flown away before).
            let firstLine = built.reduceMotion ? Self.reduceSeconds : Self.buildSeconds
            try? await Task.sleep(for: .seconds(firstLine))
            if Task.isCancelled { return }
            onTributeFound(day)
            try? await Task.sleep(for: .seconds(max(0, built.complete - firstLine)))
            if Task.isCancelled { return }
            if built.scrolls && !built.reduceMotion {
                tribute = nil   // the end titles have left: only the text is gone, the scene can go on
                if sceneSeconds == nil {
                    scene = nil
                    return
                }
            } else {
                tribute?.holding = true
            }
            if let sceneSeconds {
                // With a scene the text rests until the scene is over.
                let remaining = sceneSeconds - Date().timeIntervalSince(built.start)
                try? await Task.sleep(for: .seconds(max(0, remaining)))
            } else {
                try? await Task.sleep(for: .seconds(4))
            }
            if Task.isCancelled { return }
            tribute?.holding = false
            let fadeStart = Date()
            tribute?.fadeStart = fadeStart
            tribute?.fadeDuration = 1
            scene?.fadeStart = fadeStart   // the text and the scene fade out together
            scene?.fadeDuration = 1
            try? await Task.sleep(for: .seconds(1))
            if Task.isCancelled { return }
            tribute = nil
            scene = nil
        }
    }

    /// A new flight, a run, a screen that opens: the text fades out in 0.3 s (or goes at once).
    private func dismissTribute(immediately: Bool = false) {
        if immediately {
            tributeTask?.cancel()
            tribute = nil
            scene = nil
            return
        }
        guard let current = tribute else {
            // The text is gone (its scroll is over) and only the scene is there: it fades out in 0.3 s.
            guard let alone = scene, alone.fadeStart == nil else { return }   // already on its way out: it continues
            tributeTask?.cancel()
            scene?.fadeStart = Date()
            scene?.fadeDuration = 0.3
            tributeTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.3))
                if Task.isCancelled { return }
                scene = nil
            }
            return
        }
        guard current.fadeStart == nil else { return }   // already on its way out
        tributeTask?.cancel()
        let fadeStart = Date()
        tribute?.holding = false
        tribute?.fadeStart = fadeStart
        tribute?.fadeDuration = 0.3
        scene?.fadeStart = fadeStart
        scene?.fadeDuration = 0.3
        tributeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.3))
            if Task.isCancelled { return }
            tribute = nil
            scene = nil
        }
    }

    /// Nothing is drawn, and no timer runs, when there is no text. The timer is paused while the text rests.
    @ViewBuilder private var tributeLayer: some View {
        if let tribute {
            TimelineView(.animation(paused: tribute.holding)) { timeline in
                Canvas { context, _ in drawTribute(context, tribute, now: timeline.date) }
            }
            .frame(width: width + 2 * Self.edgePadding, height: height + Self.tributeHeadroom)
            .offset(y: -Self.tributeHeadroom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func drawTribute(_ canvas: GraphicsContext, _ tribute: Tribute, now: Date) {
        var context = canvas
        context.translateBy(x: 0, y: Self.tributeHeadroom)   // the Canvas starts 30 points above the route view
        // While it rests, the picture does not change: the time stops at the end.
        let t = tribute.holding ? tribute.complete + 0.001 : now.timeIntervalSince(tribute.start)
        var alpha = 1.0
        if tribute.reduceMotion { alpha = min(1, t / Self.reduceSeconds) }
        if let fadeStart = tribute.fadeStart {
            alpha *= max(0, 1 - now.timeIntervalSince(fadeStart) / tribute.fadeDuration)
        }
        guard alpha > 0 else { return }

        // The slow scroll of the two lines, at a constant speed.
        var scroll: CGFloat = 0
        if tribute.scrolls {
            if tribute.reduceMotion {
                scroll = -Self.scrollDistance
            } else {
                let p = min(1, max(0, (t - Self.scrollStart) / Self.scrollSeconds))
                scroll = -Self.scrollTravel * CGFloat(p)   // a constant speed, like the end titles of a film
            }
        }

        func draw(line: Int, in layer: inout GraphicsContext) {
            for star in tribute.stars where star.line == line && t >= star.appear {
                let rect = CGRect(x: star.x - star.radius, y: star.y + scroll - star.radius,
                                  width: star.radius * 2, height: star.radius * 2)
                let color = star.isCode ? Color(MedalArt.gold) : Self.starWhite
                // The end titles fade out as they leave at the top.
                let top = (tribute.scrolls && !tribute.reduceMotion)
                    ? Double(min(1, max(0, (star.y + scroll + 26) / 30))) : 1
                layer.fill(Path(ellipseIn: rect), with: .color(color.opacity(star.opacity * alpha * top)))
            }
        }
        draw(line: 0, in: &context)
        // The second line comes out from behind the route: cut off below the height of the stops.
        context.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: -Self.tributeHeadroom, width: width + 2 * Self.edgePadding,
                                       height: Self.tributeHeadroom + lineY - 8.5)))
            draw(line: 1, in: &layer)
        }

        // The red circle around the code, drawn by hand.
        if let circle = tribute.circle {
            let p = tribute.reduceMotion ? 1 : min(1, max(0, (t - Self.buildSeconds) / Self.circleSeconds))
            if p > 0 {
                let sweep = 400 * p
                let steps = max(2, Int(sweep / 5))
                var path = Path()
                for i in 0...steps {
                    let done = Double(i) / Double(steps)              // 0...1 of what is drawn now
                    let angle = (-110 + sweep * done) * .pi / 180     // clockwise: y points down
                    let grow = 0.95 + 0.10 * (sweep * done / 400)     // 0.95 at the start, 1.05 after 400 degrees
                    let point = CGPoint(x: circle.center.x + circle.halfWidth * grow * cos(angle),
                                        y: circle.center.y + circle.halfHeight * grow * sin(angle))
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(Self.circleRed.opacity(alpha)),
                               style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))
            }
        }
    }

    // MARK: - Flight

    /// Flies the ship to a new stop: turns around if it has to go back, dashes with acceleration lines
    /// and, past either end of the route, goes into one black hole and comes out of the other.
    private func fly(from old: GameMode, to new: GameMode) {
        flight?.cancel()
        isFlying = true
        cancelIdle()   // a flight ends the boredom at once
        dismissTribute()   // a new flight removes the text of the day
        if isTurning {
            // A flight starts while the fingers turn the ship: no medal, the ship eases to a horizontal direction.
            isTurning = false
            let nearest = ((facing + turn) / 180).rounded() * 180
            withAnimation(.easeOut(duration: 0.2)) { facing = nearest; turn = 0 }
        }
        let all = GameMode.allCases
        let goesRight = wrap != 0 ? wrap > 0 : (all.firstIndex(of: new) ?? 0) > (all.firstIndex(of: old) ?? 0)
        let wraps = wrap != 0
        let holeY = lineY - shipHeight
        let target = (x: x(new), y: y(forShipAt: new))
        // The trip from ADRIFT to SPRINT, only to the right and not through a black hole.
        if !goesRight || wraps {
            tripReady = false
        } else if old == .adrift {
            tripReady = true
        }
        let completesTrip = goesRight && !wraps && new == .sprint && tripReady
        if completesTrip { tripReady = false }
        shipScale = 1
        spin = 0
        streak = 0
        if !wraps { holeShown = 0 }

        flight = Task { @MainActor in
            // `facing` can be any multiple of 180: an odd number of half turns points left.
            if pointsLeft(facing) == goesRight {
                await turn(to: pointsLeft(facing) ? facing - 180 : facing + 180)
            }
            if Task.isCancelled { return }

            if wraps {
                // The holes open once the ship has left its stop.
                withAnimation(.easeOut(duration: 0.25)) { holeShown = 1 }
                await dash(toX: goesRight ? rightHoleX : leftHoleX, y: holeY, duration: 0.5)
                if Task.isCancelled { return }

                // Swallowed: the ship is pulled in, spinning, and shrinks to nothing.
                kickHole(left: !goesRight)
                withAnimation(.easeIn(duration: 0.3)) { shipScale = 0; spin = goesRight ? 540 : -540 }
                try? await Task.sleep(for: .seconds(0.35))
                if Task.isCancelled { return }

                // Spat out of the other hole: it appears small and spinning, then grows and flies off.
                var jump = Transaction()
                jump.disablesAnimations = true
                withTransaction(jump) {
                    shipX = goesRight ? leftHoleX : rightHoleX
                    spin = goesRight ? -540 : 540
                }
                onThroughBlackHole()
                if EasterEggs.hasGoldShip && !isGold {
                    // The fifth pass: the ship comes out of the hole in gold.
                    withTransaction(jump) { isGold = true }
                }
                kickHole(left: goesRight)
                withAnimation(.easeOut(duration: 0.3)) { shipScale = 1; spin = 0 }
                try? await Task.sleep(for: .seconds(0.15))
                if Task.isCancelled { return }
            }
            if completesTrip, let day = dayForTribute() {
                // Together with the last flight: no star shows before the ship has passed it.
                startTribute(day, fromX: shipX, toX: target.x, dashDuration: 0.3)
            }
            await dash(toX: target.x, y: target.y, duration: wraps ? 0.5 : 0.3)
            if Task.isCancelled { return }
            if wraps { withAnimation(.easeIn(duration: 0.3)) { holeShown = 0 } }
            isFlying = false   // only a flight that was not cancelled gets here
            armIdleTimer()
        }
    }

    // MARK: - Two-finger turn

    /// True when the angle is an odd number of half turns away from "pointing right".
    private func pointsLeft(_ angle: Double) -> Bool {
        abs(Int((angle / 180).rounded())) % 2 == 1
    }

    /// The ship follows the fingers directly (no animation); when they leave, it eases to a horizontal direction.
    private func followFingers(from old: Double?, to new: Double?) {
        switch (old, new) {
        case (nil, let value?):
            cancelIdle()   // the start of a two-finger turn ends the boredom at once
            // A flight in progress ignores this gesture until the fingers leave the screen.
            guard !isFlying else { return }
            isTurning = true
            farthestTurn = 0
            previousAngle = value
            facingBeforeTurn = facing
        case (_?, let value?):
            guard isTurning else { return }
            var difference = value - previousAngle
            while difference > 180 { difference -= 360 }     // the angle can jump
            while difference < -180 { difference += 360 }
            previousAngle = value
            var immediately = Transaction()
            immediately.disablesAnimations = true
            withTransaction(immediately) {
                turn += difference
                farthestTurn = max(farthestTurn, abs(turn))
            }
        case (_?, nil):
            defer { armIdleTimer() }
            guard isTurning else { return }
            isTurning = false
            // The nearest horizontal direction: back to where it pointed, or around to the other side.
            let target = ((facing + turn) / 180).rounded() * 180
            let wasLeft = pointsLeft(facingBeforeTurn)
            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { facing = target; turn = 0 }
            if pointsLeft(target) != wasLeft || farthestTurn >= 180 { onTurnedAround() }
        case (nil, nil):
            break
        }
    }

    /// An accelerating dash with the acceleration lines out behind the ship.
    private func dash(toX: CGFloat, y: CGFloat, duration: Double) async {
        spawnSparkles(fromX: shipX, toX: toX, y: y, duration: duration)
        withAnimation(.easeOut(duration: 0.1)) { streak = 1 }
        withAnimation(.timingCurve(0.55, 0, 0.9, 0.6, duration: duration)) { shipX = toX; shipY = y }
        try? await Task.sleep(for: .seconds(duration))
        withAnimation(.easeOut(duration: 0.2)) { streak = 0 }
    }

    private func turn(to degrees: Double) async {
        withAnimation(.easeInOut(duration: 0.22)) { facing = degrees }
        try? await Task.sleep(for: .seconds(0.22))
    }

    /// A black hole: a dark disc with a ring and a slowly turning swirl. `kick` makes it bulge for a moment.
    private func blackHole(at cx: CGFloat, kick: CGFloat) -> some View {
        TimelineView(.animation) { timeline in
            let angle = timeline.date.timeIntervalSinceReferenceDate * 240
            ZStack {
                Circle().stroke(neon.opacity(0.25), lineWidth: 1).frame(width: 26, height: 26)
                Circle().fill(.black).frame(width: 18, height: 18)
                Circle().trim(from: 0, to: 0.3)
                    .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    .frame(width: 22, height: 22)
                    .rotationEffect(.degrees(angle))
                Circle().stroke(.white.opacity(0.6), lineWidth: 1.2).frame(width: 18, height: 18)
            }
        }
        .scaleEffect(holeShown * (1 + 0.35 * kick))
        .opacity(Double(holeShown))
        .position(x: cx, y: lineY - shipHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Makes a black hole bulge briefly (the ship goes in / comes out).
    private func kickHole(left: Bool) {
        if left { leftKick = 1 } else { rightKick = 1 }
        withAnimation(.easeOut(duration: 0.3)) {
            if left { leftKick = 0 } else { rightKick = 0 }
        }
    }

    private func draw(_ context: GraphicsContext) {
        // The line is broken at every stop. From ADRIFT to COMET it fades; there is none from COMET to BLACKOUT.
        let fade = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [.white.opacity(0.9), .white.opacity(0.1)]),
            startPoint: CGPoint(x: x(.adrift), y: lineY), endPoint: CGPoint(x: x(.comet), y: lineY))
        let faded: [(GameMode, GameMode)] = [(.adrift, .astray), (.astray, .forsaken),
                                             (.forsaken, .eclipse), (.eclipse, .comet)]
        let steady: [(GameMode, GameMode)] = [(.blackout, .oneLife), (.oneLife, .sprint)]
        for (from, to) in faded { drawLine(context, from: from, to: to, shading: fade) }
        for (from, to) in steady { drawLine(context, from: from, to: to, shading: .color(.white.opacity(0.4))) }
        for mode in GameMode.allCases { drawStop(context, mode) }
    }

    /// Free space around a stop on the line, left and right.
    private func gap(_ mode: GameMode, left: Bool) -> CGFloat {
        switch mode {
        case .comet: left ? 19 : 7            // room for the tail
        default: 7
        }
    }

    private func drawLine(_ context: GraphicsContext, from: GameMode, to: GameMode, shading: GraphicsContext.Shading) {
        var line = Path()
        line.move(to: CGPoint(x: x(from) + gap(from, left: false), y: lineY))
        line.addLine(to: CGPoint(x: x(to) - gap(to, left: true), y: lineY))
        context.stroke(line, with: shading, lineWidth: 1)
    }

    private func drawStop(_ context: GraphicsContext, _ mode: GameMode) {
        let color = GraphicsContext.Shading.color(mode == selected ? neon : .white)
        let cx = x(mode)
        func circle(_ diameter: CGFloat, y: CGFloat = 0) -> Path {
            Path(ellipseIn: CGRect(x: cx - diameter / 2, y: lineY + y - diameter / 2, width: diameter, height: diameter))
        }
        switch mode {
        case .adrift:
            context.fill(circle(10), with: color)
        case .astray:
            context.fill(circle(10), with: color)
        case .forsaken:
            context.stroke(circle(8), with: color, lineWidth: 1.5)
        case .eclipse:
            context.fill(circle(10), with: .color(.black))
            context.stroke(circle(10), with: color, lineWidth: 1)
        case .comet:
            var tail = Path()
            tail.move(to: CGPoint(x: cx - 4, y: lineY - 3.5))
            tail.addLine(to: CGPoint(x: cx - 17, y: lineY))
            tail.addLine(to: CGPoint(x: cx - 4, y: lineY + 3.5))
            tail.closeSubpath()
            context.fill(tail, with: color)
            context.fill(circle(10), with: color)
        case .blackout, .oneLife, .sprint:
            context.stroke(Path(CGRect(x: cx - 4, y: lineY - 4, width: 8, height: 8)), with: color, lineWidth: 1.5)
        }
    }
}

/// The settings button icon: a square with three sliders.
private struct SettingsIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)

            let left = size.width * 0.16, right = size.width * 0.84
            let knobWidth = size.width * 0.13, knobHeight = size.height * 0.24
            // (height of the slider, position of the knob along it)
            let sliders: [(CGFloat, CGFloat)] = [(0.28, 0.62), (0.5, 0.38), (0.72, 0.8)]
            for (y, knob) in sliders {
                let lineY = size.height * y
                let knobX = left + (right - left) * knob
                // The line stops at the knob, so the hollow knob shows no line through it.
                var line = Path()
                line.move(to: CGPoint(x: left, y: lineY))
                line.addLine(to: CGPoint(x: knobX - knobWidth / 2, y: lineY))
                line.move(to: CGPoint(x: knobX + knobWidth / 2, y: lineY))
                line.addLine(to: CGPoint(x: right, y: lineY))
                context.stroke(line, with: shading, lineWidth: 1.5)
                let knobRect = CGRect(x: knobX - knobWidth / 2, y: lineY - knobHeight / 2,
                                      width: knobWidth, height: knobHeight)
                context.stroke(Path(knobRect), with: shading, lineWidth: 1.5)
            }
        }
        .frame(width: 44, height: 44)   // same size as the X button on the settings screen
    }
}

/// The journey button icon: a square with a path from a start dot to a bigger dot (the center).
private struct JourneyIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let start = CGPoint(x: size.width * 0.26, y: size.height * 0.72)
            let end = CGPoint(x: size.width * 0.72, y: size.height * 0.3)
            var path = Path()
            path.move(to: start)
            path.addCurve(to: end,
                          control1: CGPoint(x: size.width * 0.3, y: size.height * 0.3),
                          control2: CGPoint(x: size.width * 0.55, y: size.height * 0.75))
            context.stroke(path, with: shading, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            context.fill(Path(ellipseIn: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6)), with: shading)
            context.fill(Path(ellipseIn: CGRect(x: end.x - 5, y: end.y - 5, width: 10, height: 10)), with: shading)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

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
private struct JourneyView: View {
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
                menuButton("xmark", label: "Close", action: { flushDatesFound(); onClose() })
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
            let meters = level.bestKey.map { UserDefaults.standard.integer(forKey: $0) } ?? 0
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

/// The high scores button icon: a square with three bars (a podium).
private struct ScoresIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let barWidth = size.width * 0.17
            let base = size.height * 0.75
            // (center x, height) of the left, middle and right bar
            for (x, height) in [(0.3, 0.28), (0.5, 0.45), (0.7, 0.18)] as [(CGFloat, CGFloat)] {
                context.fill(Path(CGRect(x: size.width * x - barWidth / 2, y: base - size.height * height,
                                         width: barWidth, height: size.height * height)), with: shading)
            }
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The medals button icon: a square with a small hexagon and a filled dot.
private struct MedalsIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width * 0.28
            var hexagon = Path()
            for i in 0..<6 {
                let angle = CGFloat(i) * .pi / 3 - .pi / 2   // a point at the top
                let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                if i == 0 { hexagon.move(to: point) } else { hexagon.addLine(to: point) }
            }
            hexagon.closeSubpath()
            context.stroke(hexagon, with: shading, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: shading)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The back button icon: a square with the same left chevron as the lobby button on the crash screen
/// (11 points wide, 22 high, centered).
private struct BackIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var chevron = Path()
            chevron.move(to: CGPoint(x: center.x + 5, y: center.y - 11))
            chevron.addLine(to: CGPoint(x: center.x - 6, y: center.y))
            chevron.addLine(to: CGPoint(x: center.x + 5, y: center.y + 11))
            context.stroke(chevron, with: shading, lineWidth: 2)
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

/// The about button icon: an "i" in a square box.
private struct AboutIcon: View {
    var body: some View {
        ZStack {
            Rectangle().stroke(lineWidth: 2)
            Text("i")
                .font(.system(size: 24, weight: .bold, design: .monospaced))
        }
        .frame(width: 44, height: 44)   // same size as the other icons
    }
}

#Preview {
    LandingView(onPlay: { _ in }, onSettings: {}, onScores: {}, onAbout: {}, onBack: {})
}

/// The smallest supported screen (landscape): everything must fit and stay clear of the corner icons.
#Preview("568 x 320", traits: .fixedLayout(width: 568, height: 320)) {
    LandingView(onPlay: { _ in }, onSettings: {}, onScores: {}, onAbout: {}, onBack: {})
}
