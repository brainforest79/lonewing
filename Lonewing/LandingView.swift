import SwiftUI

/// The first screen of the game: title, a play button, settings (top left) and about (top right).
struct LandingView: View {
    let onPlay: () -> Void
    /// Starts a race against the best recorded run.
    let onRaceGhost: () -> Void
    /// Starts the dark game mode with a pulsing light.
    let onBlackout: () -> Void
    /// Opens the game's settings screen (drawn by the scene).
    let onSettings: () -> Void

    @State private var showAbout = false
    @State private var pulse = false
    /// Distance of the saved ghost in meters (0 = no ghost).
    @AppStorage("ghostDistance") private var ghostDistance = 0
    #if DEBUG
    @State private var showDebug = false
    #endif

    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)

    var body: some View {
        ZStack {
            // Dim the tunnel running behind so the text stays readable.
            Color.black.opacity(0.55).ignoresSafeArea()

            VStack(spacing: 28) {
                VStack(spacing: 6) {
                    Text("LONEWING")
                        .font(.system(size: 52, weight: .black, design: .monospaced))
                        .foregroundStyle(neon)
                        .shadow(color: neon, radius: 12)
                        .shadow(color: neon.opacity(0.6), radius: 28)
                    Text("FLY THE NEON TUNNEL")
                        .font(.system(size: 13, weight: .regular, design: .monospaced))
                        .tracking(4)
                        .foregroundStyle(.white.opacity(0.7))
                }

                VStack(spacing: 16) {
                    neonButton("PLAY", size: 22, tracking: 6, horizontal: 56, vertical: 14, action: onPlay)
                    // The two small buttons share one row, so everything fits in landscape.
                    HStack(alignment: .top, spacing: 14) {
                        if ghostDistance > 0 {
                            neonButton("RACE GHOST  \(ghostDistance) m", size: 14, tracking: 3,
                                       horizontal: 32, vertical: 9, action: onRaceGhost)
                        }
                        VStack(spacing: 6) {
                            neonButton("BLACKOUT", size: 14, tracking: 3,
                                       horizontal: 32, vertical: 9, action: onBlackout)
                            // Warning: the light in this mode flashes on the beat.
                            Text("PULSING LIGHT")
                                .font(.system(size: 9, weight: .regular, design: .monospaced))
                                .tracking(3)
                                .foregroundStyle(.white.opacity(0.6))
                        }
                    }
                }
            }

            // Corner icons
            VStack {
                HStack {
                    cornerButton(label: "Settings", action: onSettings) { SettingsIcon() }
                    Spacer()
                    cornerButton(label: "About", action: { showAbout = true }) {
                        Image(systemName: "info.circle").font(.system(size: 22))
                    }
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
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
        .sheet(isPresented: $showAbout) { AboutSheet() }
    }

    private func neonButton(_ title: String, size: CGFloat, tracking: CGFloat, horizontal: CGFloat,
                            vertical: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size, weight: .bold, design: .monospaced))
                .tracking(tracking)
                .foregroundStyle(neon)
                .padding(.horizontal, horizontal)
                .padding(.vertical, vertical)
                .overlay(Capsule().stroke(neon, lineWidth: 2))
                .shadow(color: neon.opacity(pulse ? 0.9 : 0.3), radius: pulse ? 14 : 4)
        }
        .buttonStyle(.plain)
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
                UserDefaults.standard.set(0, forKey: "bestDistance")
                UserDefaults.standard.set(0, forKey: "lastCrashDistance")
                UserDefaults.standard.set(0, forKey: "blackoutBestDistance")
                UserDefaults.standard.set(0, forKey: "blackoutLastCrashDistance")
                UserDefaults.standard.set(0, forKey: "ghostDistance")   // the scene also deletes the ghost itself
                NotificationCenter.default.post(name: .debugResetScore, object: nil)
            } label: {
                Text("RESET SCORE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.6))
            }
        }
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
        .frame(width: 30, height: 30)
    }
}

private struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("Lonewing")
                    .font(.title.bold())
                Text("Drag up and down to steer your ship through an endless neon tunnel. The longer you survive, the faster it gets.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium])
    }
}

#Preview {
    LandingView(onPlay: {}, onRaceGhost: {}, onBlackout: {}, onSettings: {})
}
