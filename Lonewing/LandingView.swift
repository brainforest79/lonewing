import SwiftUI

/// The very first screen the player sees: the title, the tagline and a play button
/// that opens the lobby (LandingView).
struct SplashView: View {
    let onPlay: () -> Void

    @State private var pulse = false
    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 350
            ZStack {
                // Dim the tunnel running behind so the text stays readable.
                Color.black.opacity(0.55).ignoresSafeArea()

                VStack(spacing: compact ? 12 : 28) {
                    VStack(spacing: 6) {
                        Text("LONEWING")
                            .font(.system(size: compact ? 40 : 52, weight: .black, design: .monospaced))
                            .foregroundStyle(neon)
                            .shadow(color: neon, radius: 12)
                            .shadow(color: neon.opacity(0.6), radius: 28)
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
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// The lobby: pick a mode on the route and tap to play, with
/// settings (top left) and about (top right).
struct LandingView: View {
    /// Starts the game in the mode picked on the route or by swiping.
    let onPlay: (GameMode) -> Void
    /// Opens the game's settings screen (drawn by the scene).
    let onSettings: () -> Void
    /// Opens the high scores screen (drawn by the scene).
    let onScores: () -> Void
    /// Opens the about screen (drawn by the scene).
    let onAbout: () -> Void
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
    #if DEBUG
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

                VStack(spacing: compact ? 12 : 28) {
                    // The route: tap a stop, or swipe anywhere on the screen.
                    modeRoute(routeWidth: min(500, geo.size.width - 180))   // room left for the black holes

                    // The title and PLAY live on the first screen (SplashView).
                    // A locked level cannot be played until the previous level has reached its distance.
                    let locked = !selectedMode.isUnlocked
                    Button { onPlay(selectedMode) } label: {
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
                    .padding(.top, compact ? 10 : 30)   // extra distance from the route
                }

                // Corner icons
                VStack {
                    HStack {
                        cornerButton(label: "Settings", action: onSettings) { SettingsIcon() }
                        cornerButton(label: "Journey", action: { showJourney = true }) { JourneyIcon() }
                        cornerButton(label: "High scores", action: onScores) { ScoresIcon() }
                        cornerButton(label: "Medals", action: { showMedals = true }) { MedalsIcon() }
                        Spacer()
                        cornerButton(label: "About", action: onAbout) { AboutIcon() }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                if showJourney {
                    JourneyView(onClose: { showJourney = false })
                        .transition(.opacity)
                }

                if showMedals {
                    MedalsView(onClose: { showMedals = false })
                        .transition(.opacity)
                }

                #if DEBUG
                if !showJourney && !showMedals {   // the debug menu stays out of the journey and medal screens
                    VStack {
                        Spacer()
                        HStack(alignment: .bottom) {
                            cornerButton(label: "Debug menu", action: { showDebug.toggle() }) {
                                Image(systemName: "ladybug.fill").font(.system(size: 22))
                            }
                            if showDebug { debugMenu }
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
            guard !showJourney, !showMedals, abs(value.translation.width) > abs(value.translation.height) else { return }
            step(value.translation.width > 0 ? 1 : -1)
        })
        .onAppear {
            results = LandingView.loadResults()
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
    }

    // MARK: - Route

    /// Picks a mode (the ship flies there and the text below changes).
    private func select(_ mode: GameMode, wrap: Int = 0) {
        guard mode != selectedMode else { return }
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
                      onSelect: { select($0) })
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

    private func cornerButton<Icon: View>(label: String, action: @escaping () -> Void,
                                          @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            icon()
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    #if DEBUG
    // Debug menu: try the exhaust styles. The scene picks the change up on the next frame.
    @AppStorage("trail.style") private var trailStyle = TrailStyle.wedge
    @AppStorage("trail.core") private var trailCore = true
    @AppStorage("trail.debris") private var trailDebris = true

    @AppStorage("background.style") private var backgroundStyle = BackgroundStyle.classic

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

/// The outline of the selected ship (nose to the right), fitted into the frame it is given.
private struct ShipOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let outline = Ship.selected.path(scale: 1)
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
    let onSelect: (GameMode) -> Void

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

    init(selected: GameMode, width: CGFloat, neon: Color, wrap: Int, onSelect: @escaping (GameMode) -> Void) {
        self.selected = selected
        self.width = width
        self.neon = neon
        self.wrap = wrap
        self.onSelect = onSelect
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

            ZStack {
                // Acceleration lines behind the ship (they grow while it dashes).
                VStack(alignment: .trailing, spacing: 3) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule()
                            .fill(neon.opacity(0.8))
                            .frame(width: 22 * streak * (i == 1 ? 1 : 0.6), height: 1)
                    }
                }
                .frame(width: 22, alignment: .trailing)
                .offset(x: -(shipSize / 2 + 13))
                .opacity(Double(streak))

                ShipOutline()
                    .stroke(neon, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                    .frame(width: shipSize, height: shipSize)
            }
            .rotationEffect(.degrees(facing + spin))
            .scaleEffect(shipScale)
            .position(x: shipX, y: shipY)
            .accessibilityHidden(true)

            ForEach(GameMode.allCases, id: \.self) { mode in
                let range = tapRange(of: mode)
                Button { onSelect(mode) } label: {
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
        .onChange(of: selected) { old, new in fly(from: old, to: new) }
        .onDisappear { flight?.cancel() }
    }

    // MARK: - Flight

    /// Flies the ship to a new stop: turns around if it has to go back, dashes with acceleration lines
    /// and, past either end of the route, goes into one black hole and comes out of the other.
    private func fly(from old: GameMode, to new: GameMode) {
        flight?.cancel()
        let all = GameMode.allCases
        let goesRight = wrap != 0 ? wrap > 0 : (all.firstIndex(of: new) ?? 0) > (all.firstIndex(of: old) ?? 0)
        let wraps = wrap != 0
        let holeY = lineY - shipHeight
        let target = (x: x(new), y: y(forShipAt: new))
        shipScale = 1
        spin = 0
        streak = 0
        if !wraps { holeShown = 0 }

        flight = Task { @MainActor in
            if facing != (goesRight ? 0 : 180) { await turn(to: goesRight ? 0 : 180) }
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
                kickHole(left: goesRight)
                withAnimation(.easeOut(duration: 0.3)) { shipScale = 1; spin = 0 }
                try? await Task.sleep(for: .seconds(0.15))
                if Task.isCancelled { return }
            }
            await dash(toX: target.x, y: target.y, duration: wraps ? 0.5 : 0.3)
            if Task.isCancelled { return }
            if wraps { withAnimation(.easeIn(duration: 0.3)) { holeShown = 0 } }
        }
    }

    /// An accelerating dash with the acceleration lines out behind the ship.
    private func dash(toX: CGFloat, y: CGFloat, duration: Double) async {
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

    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)
    @State private var selected = 0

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
            name: "ANTARES", lightYears: 550, image: "antares",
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

    /// Top safe area, so the text can line up with the buttons (they respect it, the picture does not).
    @State private var topInset: CGFloat = 0
    @State private var leadingInset: CGFloat = 0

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
            detail(of: stops[selected])
                .ignoresSafeArea()
                // Swipe left for the next star, right for the previous one.
                .gesture(DragGesture(minimumDistance: 30).onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    step(value.translation.width < 0 ? 1 : -1)
                })

            if listOpen {
                // Same look as the text on the left: dark at the screen edge, fading into the picture.
                HStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 8) {
                        // The header is level with the buttons; the list button is to its right.
                        Text("THE JOURNEY")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .tracking(4)
                            .foregroundStyle(.white)
                            .frame(height: 44, alignment: .center)
                        list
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
                menuButton("xmark", label: "Close", action: onClose)
                Spacer()
                menuButton(listOpen ? "chevron.right" : "list.bullet",
                           label: listOpen ? "Hide list" : "Show list") {
                    withAnimation(.easeInOut(duration: 0.25)) { listOpen.toggle() }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
        // Take every touch on this screen, so none reaches the game scene behind it.
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private func step(_ direction: Int) {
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
    LandingView(onPlay: { _ in }, onSettings: {}, onScores: {}, onAbout: {})
}

/// The smallest supported screen (landscape): everything must fit and stay clear of the corner icons.
#Preview("568 x 320", traits: .fixedLayout(width: 568, height: 320)) {
    LandingView(onPlay: { _ in }, onSettings: {}, onScores: {}, onAbout: {})
}
