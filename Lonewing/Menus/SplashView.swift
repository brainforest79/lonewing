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

                    Button(action: { Haptics.tap(); onPlay() }) {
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
                    Button(action: { Haptics.tap(); onVersus() }) {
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
