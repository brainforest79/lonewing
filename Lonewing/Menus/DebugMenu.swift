import SwiftUI

#if DEBUG
/// The debug menu of the landing screen: background and exhaust styles, a seeded run, test switches, reset and unlock.
struct DebugMenu: View {
    /// The mode that is selected on the route.
    let selectedMode: GameMode
    let neon: Color
    /// Starts a seeded (Versus) run in a level with a seed.
    let onSeededRun: ((GameMode, UInt64) -> Void)?
    /// Called after unlock or reset: the landing screen reads the results again.
    let onResultsChanged: () -> Void

    @State private var eggTest = EasterEggs.isTesting
    @State private var showResetConfirmation = false

    // Debug menu: try the exhaust styles. The scene picks the change up on the next frame.
    @AppStorage("trail.style") private var trailStyle = TrailStyle.wedge
    @AppStorage("trail.core") private var trailCore = true
    @AppStorage("trail.debris") private var trailDebris = true

    @AppStorage("background.style") private var backgroundStyle = BackgroundStyle.classic
    @AppStorage("background.squares") private var showsSquares = true
    @AppStorage("background.sharpEdges") private var hasSharpEdges = true
    @AppStorage("walls.test") private var hasWallTest = false
    @AppStorage("background.painted") private var isPainted = false
    @AppStorage("debris.test") private var hasDebrisTest = false
    @AppStorage("monolith.test") private var hasMonolithTest = false
    @AppStorage("planet.test") private var hasPlanetTest = false
    @AppStorage("blackHole.test") private var hasBlackHoleTest = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                ForEach(BackgroundStyle.allCases, id: \.self) { style in
                    DebugToggleButton(title: style.title, isOn: backgroundStyle == style) { backgroundStyle = style }
                }
            }
            trailMenu
            seedRow
            WrappingRow(spacing: 6) {
                DebugToggleButton(title: "EGG TEST", isOn: eggTest) {
                    eggTest.toggle()
                    EasterEggs.isTesting = eggTest
                }
                DebugToggleButton(title: "SQUARES", isOn: showsSquares) { showsSquares.toggle() }
                DebugToggleButton(title: "SHARP EDGES", isOn: hasSharpEdges) { hasSharpEdges.toggle() }
                DebugToggleButton(title: "WALL TEST", isOn: hasWallTest) { hasWallTest.toggle() }
                DebugToggleButton(title: "PAINTED", isOn: isPainted) { isPainted.toggle() }
                DebugToggleButton(title: "DEBRIS TEST", isOn: hasDebrisTest) { hasDebrisTest.toggle() }
                DebugToggleButton(title: "MONOLITH TEST", isOn: hasMonolithTest) { hasMonolithTest.toggle() }
                DebugToggleButton(title: "PLANET TEST", isOn: hasPlanetTest) { hasPlanetTest.toggle() }
                DebugToggleButton(title: "BLACK HOLE TEST", isOn: hasBlackHoleTest) { hasBlackHoleTest.toggle() }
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
        SavedResults.unlockAll()
        onResultsChanged()   // the route and the play button read the lock again
    }

    private func resetScores() {
        SavedResults.reset()   // not "unlocksMigrated"; the scene also deletes the ghost itself
        MedalStore.shared.reset()   // all medals go, in memory too
        UserDefaults.standard.removeObject(forKey: Ship.wonKey)   // the ships won in Versus are locked again
        Logbook.shared.reset()      // the logbook is zero again, in memory too
        NotificationCenter.default.post(name: .debugResetScore, object: nil)
        onResultsChanged()   // the route shows the best results again
    }

    private var trailMenu: some View {
        HStack(spacing: 6) {
            ForEach(TrailStyle.allCases, id: \.self) { style in
                DebugToggleButton(title: style.title, isOn: trailStyle == style) { trailStyle = style }
            }
            Toggle("CORE", isOn: $trailCore)
            Toggle("SPARKS", isOn: $trailDebris)
        }
        .toggleStyle(.button)
        .font(.system(size: 10, weight: .bold, design: .monospaced))
        .tint(neon)
        .padding(.bottom, 4)
    }
}

/// A small debug button: white with black text when on, otherwise dark with white text.
private struct DebugToggleButton: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(isOn ? Color.black : .white)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(isOn ? Color.white : Color.white.opacity(0.15))
        }
    }
}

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
