import SwiftUI

/// The first screen of the game: title, a play button, settings (top left) and about (top right).
struct LandingView: View {
    let onPlay: () -> Void
    /// Opens the game's settings screen (drawn by the scene).
    let onSettings: () -> Void

    @State private var showAbout = false
    @State private var pulse = false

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

                Button(action: onPlay) {
                    Text("PLAY")
                        .font(.system(size: 22, weight: .bold, design: .monospaced))
                        .tracking(6)
                        .foregroundStyle(neon)
                        .padding(.horizontal, 56)
                        .padding(.vertical, 14)
                        .overlay(Capsule().stroke(neon, lineWidth: 2))
                        .shadow(color: neon.opacity(pulse ? 0.9 : 0.3), radius: pulse ? 14 : 4)
                }
                .buttonStyle(.plain)
            }

            // Corner icons
            VStack {
                HStack {
                    cornerButton(systemName: "gearshape.fill", label: "Settings") { onSettings() }
                    Spacer()
                    cornerButton(systemName: "info.circle", label: "About") { showAbout = true }
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
        }
        .sheet(isPresented: $showAbout) { AboutSheet() }
    }

    private func cornerButton(systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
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
    LandingView(onPlay: {}, onSettings: {})
}
