import SwiftUI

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
struct ModeRoute: View {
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
