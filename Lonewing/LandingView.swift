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
    /// Opens the game modes screen (drawn by the scene).
    let onModes: () -> Void
    /// Opens the high scores screen (drawn by the scene).
    let onScores: () -> Void
    /// Opens the about screen (drawn by the scene).
    let onAbout: () -> Void

    @State private var pulse = false
    /// The picked mode; remembered so the lobby shows it again after a run.
    @AppStorage("landing.mode") private var selectedMode = GameMode.adrift
    /// The best result of each mode as text ("BEST 153 LY"); a mode without a result has no entry.
    /// Read from UserDefaults when the screen appears (and after a reset), never while playing.
    @State private var results = LandingView.loadResults()
    /// How the last pick happened: 0 = a normal move, +1 / -1 = through the black hole past the last / first mode.
    @State private var wrapDirection = 0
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
                // Dim the tunnel running behind so the text stays readable.
                Color.black.opacity(0.55).ignoresSafeArea()

                VStack(spacing: compact ? 12 : 28) {
                    // The route: tap a stop, or swipe anywhere on the screen.
                    modeRoute(routeWidth: min(500, geo.size.width - 180))   // room left for the black holes

                    // The title and PLAY live on the first screen (SplashView).
                    Button { onPlay(selectedMode) } label: {
                        Text("TAP HERE TO PLAY")
                            .font(.system(size: compact ? 16 : 20, weight: .bold, design: .monospaced))
                            .tracking(4)
                            .foregroundStyle(.yellow)
                            .shadow(color: .yellow.opacity(pulse ? 0.9 : 0.3), radius: pulse ? 12 : 3)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, compact ? 10 : 30)   // extra distance from the route
                }

                // Corner icons
                VStack {
                    HStack {
                        cornerButton(label: "Settings", action: onSettings) { SettingsIcon() }
                        cornerButton(label: "Game modes", action: onModes) { ModesIcon() }
                        cornerButton(label: "High scores", action: onScores) { ScoresIcon() }
                        Spacer()
                        cornerButton(label: "About", action: onAbout) { AboutIcon() }
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)

                #if DEBUG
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
                #endif
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 30).onEnded { value in
            // Only clearly horizontal swipes count. Swipe right for the next mode (the ship flies right).
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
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
            Text([selectedMode.line, results[selectedMode]].compactMap { $0 }.joined(separator: "  ·  "))
                .id("\(selectedMode.rawValue).line")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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

    private func resetScores() {
        for mode in GameMode.allCases {
            if let key = mode.bestKey { UserDefaults.standard.set(0, forKey: key) }
            if let key = mode.lastCrashKey { UserDefaults.standard.set(0, forKey: key) }
        }
        UserDefaults.standard.set(0, forKey: "sprintBestTime")
        UserDefaults.standard.removeObject(forKey: "sprintBestSplits")
        UserDefaults.standard.set(0, forKey: "ghostDistance")   // the scene also deletes the ghost itself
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
    private let shipHeight: CGFloat = 14    // the ship is this far above the selected stop
    private let astrayRise: CGFloat = 5     // ASTRAY sits this far above the line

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
        _shipY = State(initialValue: 30 - 14 - (selected == .astray ? 5 : 0))   // lineY - shipHeight - rise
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
        lineY - shipHeight - (mode == .astray ? astrayRise : 0)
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
        case .astray: 0                       // sits above the line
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
            context.fill(circle(10, y: -astrayRise), with: color)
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

/// The game modes button icon: a square with a play triangle.
private struct ModesIcon: View {
    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.foreground
            context.stroke(Path(CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)),
                           with: shading, lineWidth: 2)
            var triangle = Path()
            triangle.move(to: CGPoint(x: size.width * 0.38, y: size.height * 0.27))
            triangle.addLine(to: CGPoint(x: size.width * 0.72, y: size.height * 0.5))
            triangle.addLine(to: CGPoint(x: size.width * 0.38, y: size.height * 0.73))
            triangle.closeSubpath()
            context.fill(triangle, with: shading)
        }
        .frame(width: 44, height: 44)   // same size as the settings icon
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
    LandingView(onPlay: { _ in }, onSettings: {}, onModes: {}, onScores: {}, onAbout: {})
}

/// The smallest supported screen (landscape): everything must fit and stay clear of the corner icons.
#Preview("568 x 320", traits: .fixedLayout(width: 568, height: 320)) {
    LandingView(onPlay: { _ in }, onSettings: {}, onModes: {}, onScores: {}, onAbout: {})
}
