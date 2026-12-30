import SwiftUI

/// The lobby: pick a mode on the route and tap to play, with
/// back (top left) and settings and about (top right).
struct LandingView: View {
    /// Starts the game in the mode picked on the route or by swiping.
    let onPlay: (GameMode) -> Void
    /// Opens the select ship screen (drawn by the scene) from the settings screen.
    let onShips: () -> Void
    /// The particle setting changed, or settings closed: the scene applies its trail setting.
    let onApplyTrail: () -> Void
    /// Opens the high scores screen (drawn by the scene).
    let onScores: () -> Void
    /// Goes back to the first screen (title, PLAY and VERSUS).
    let onBack: () -> Void
    /// DEBUG menu: starts a seeded (Versus) run in a level with a seed.
    var onSeededRun: ((GameMode, UInt64) -> Void)? = nil
    /// Open the settings screen at once (back from the select ship screen).
    var showSettingsAtStart = false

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
    @State private var showAbout = false
    @State private var showSettings = false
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
    @State private var showDebug = false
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
                        cornerButton(label: "Settings", action: { showSettings = true }) { SettingsIcon() }
                        cornerButton(label: "About", action: { showAbout = true }) { AboutIcon() }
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

                if showAbout {
                    AboutView(onClose: { showAbout = false })
                        .transition(.opacity)
                }

                if showSettings {
                    SettingsView(onClose: { onApplyTrail(); showSettings = false },
                                 onShips: { showSettings = false; onShips() },
                                 onParticlesChanged: onApplyTrail)
                        .transition(.opacity)
                }

                if let medal = messageMedal {
                    newMedalMessage(medal, overJourney: showJourney)
                }

                #if DEBUG
                if !isPanelOpen {   // the debug menu stays out of the journey, medal and the other screens
                    VStack {
                        Spacer()
                        HStack(alignment: .bottom) {
                            HStack(alignment: .bottom) {
                                cornerButton(label: "Debug menu", action: { showDebug.toggle() }) {
                                    Image(systemName: "ladybug.fill").font(.system(size: 22))
                                }
                                if showDebug {
                                    DebugMenu(selectedMode: selectedMode, neon: neon, onSeededRun: onSeededRun,
                                              onResultsChanged: { results = LandingView.loadResults() })
                                }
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
            guard !isPanelOpen, !isTwoFingerBusy,
                  abs(value.translation.width) > abs(value.translation.height) else { return }
            step(value.translation.width > 0 ? 1 : -1)
        })
        // Two fingers turn the ship. Simultaneous, so the swipe and the buttons keep working.
        .simultaneousGesture(
            RotateGesture(minimumAngleDelta: .degrees(5))
                .updating($twoFingerAngle) { value, state, _ in
                    guard !isPanelOpen else { return }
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
            if showSettingsAtStart { showSettings = true }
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
    /// One of the full screens (journey, medals, about ...) is open on top of the landing screen.
    private var isPanelOpen: Bool { showJourney || showMedals || showAbout || showSettings }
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
        var results: [GameMode: String] = [:]
        for mode in GameMode.allCases {
            if mode == .sprint {
                let time = SavedResults.sprintBestTime
                if time > 0 { results[mode] = "BEST \(GameMode.formatTime(time)) S" }
            } else if SavedResults.hasDistanceResult(mode) {
                let meters = SavedResults.best(mode)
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
                      idleClock: idleClock, idleAllowed: !isPanelOpen,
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
            Haptics.tap()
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
}

/// The time of the last change of the two-finger gesture. A class, so that writing to it does not draw a view.
private final class TwoFingerClock {
    private var last: TimeInterval = -10
    private let quietTime: TimeInterval = 0.4

    func touch() { last = ProcessInfo.processInfo.systemUptime }
    /// The gesture changed or ended less than `quietTime` ago.
    var isRecent: Bool { ProcessInfo.processInfo.systemUptime - last < quietTime }
}

/// The time of the last touch on the selection screen. A class, so a touch does not draw any view. The ship
/// sets `onTouch` to wake up.
final class IdleClock {
    private(set) var last: TimeInterval = ProcessInfo.processInfo.systemUptime
    var onTouch: (() -> Void)?

    func touch() {
        last = ProcessInfo.processInfo.systemUptime
        onTouch?()
    }

    /// The quiet time starts again (a screen closed, the app came back).
    func reset() { last = ProcessInfo.processInfo.systemUptime }
}

#Preview {
    LandingView(onPlay: { _ in }, onShips: {}, onApplyTrail: {}, onScores: {}, onBack: {})
}

/// The smallest supported screen (landscape): everything must fit and stay clear of the corner icons.
#Preview("568 x 320", traits: .fixedLayout(width: 568, height: 320)) {
    LandingView(onPlay: { _ in }, onShips: {}, onApplyTrail: {}, onScores: {}, onBack: {})
}
