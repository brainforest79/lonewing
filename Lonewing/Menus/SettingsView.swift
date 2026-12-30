import SwiftUI

/// The settings screen (opened from the gear button on the landing screen). It was drawn by the game scene.
/// A change is saved at once. The ship button at the top right opens the select ship screen.
struct SettingsView: View {
    let onClose: () -> Void
    let onShips: () -> Void
    /// The particle setting changed: the scene applies the trail setting.
    let onParticlesChanged: () -> Void

    /// The state of each option; read when the screen opens.
    @State private var values: [Setting: Bool] = Dictionary(uniqueKeysWithValues: Setting.allCases.map { ($0, $0.isOn) })
    /// The ship in use; read when the screen opens (and again when it comes back from select ship).
    private let ship = Ship.selected

    var body: some View {
        ZStack {
            screen
            // The ship button: level with the close button, the same distance from the right side.
            PanelTrailingButton(label: "Select ship", action: onShips) {
                ShipButtonLabel(ship: ship)
            }
        }
    }

    private var screen: some View {
        PanelScreen(onClose: onClose) { size, _ in
            ZStack(alignment: .topLeading) {
                Text("SETTINGS")
                    .spaced(size: min(size.height * 0.14, 56), weight: .light)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .position(x: size.width / 2, y: size.height * 0.35)

                ForEach(Array(Setting.allCases.enumerated()), id: \.element) { index, setting in
                    let center = cellCenter(index: index, in: size)
                    // The box: 30 points with a 2 point line, and a 18 point square inside when the option is on.
                    ZStack {
                        Rectangle().stroke(.white, lineWidth: 2).frame(width: 30, height: 30)
                        if values[setting] ?? setting.isOn {
                            Rectangle().fill(.white).frame(width: 18, height: 18)
                        }
                    }
                    .position(center)
                    // The name starts 28 points under the middle of the box.
                    Color.clear.frame(width: 140, height: 0)
                        .overlay(alignment: .top) {
                            Text(setting.title)
                                .font(.system(size: 11, weight: .regular))
                                .tracking(11 * 0.35)
                                .lineSpacing(11 * 0.9)
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white)
                                .fixedSize()
                        }
                        .position(x: center.x, y: center.y + 28)
                }
                .accessibilityHidden(true)   // the buttons in `controls` are read instead
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        } controls: { size, _ in
            ZStack(alignment: .topLeading) {
                ForEach(Array(Setting.allCases.enumerated()), id: \.element) { index, setting in
                    let center = cellCenter(index: index, in: size)
                    Button { toggle(setting) } label: {
                        Color.clear.frame(width: 120, height: 100).contentShape(Rectangle())
                    }
                    .position(x: center.x, y: center.y + 20)   // the touch area: 30 above the middle of the box to 70 under it
                    .accessibilityLabel(setting.title.replacingOccurrences(of: "\n", with: " "))
                    .accessibilityValue((values[setting] ?? setting.isOn) ? "On" : "Off")
                    .accessibilityAddTraits(.isToggle)
                }
            }
        }
    }

    /// The middle of the box of one option: the five are centered, `cellWidth` apart, 0.2 of the height under the middle.
    private func cellCenter(index: Int, in size: CGSize) -> CGPoint {
        let cellWidth = min(size.width * 0.17, 150)
        let count = CGFloat(Setting.allCases.count)
        return CGPoint(x: size.width / 2 + (CGFloat(index) - (count - 1) / 2) * cellWidth,
                       y: size.height / 2 + size.height * 0.2)
    }

    private func toggle(_ setting: Setting) {
        setting.isOn.toggle()
        values[setting] = setting.isOn
        switch setting {
        case .music: MusicPlayer.shared.settingsChanged()
        case .soundEffects: MusicPlayer.shared.soundEffectsChanged()
        case .particles: onParticlesChanged()
        default: break
        }
    }
}

/// The square button with the ship that is in use: the same dimmed square as the close button, the ship scaled to fit.
struct ShipButtonLabel: View {
    let ship: Ship

    var body: some View {
        // The outline in the scene's coordinates (y up), scaled to fit 28 points, centered in the 44 point square.
        let outline = ship.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let fit = 28 / max(bounds.width, bounds.height, 1)
        var transform = CGAffineTransform(translationX: 22, y: 22)
            .scaledBy(x: fit, y: -fit)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        let path = outline.copy(using: &transform).map { Path($0) } ?? Path()
        return path.fill(.white.opacity(0.55))
            .frame(width: 44, height: 44)
            .overlay(Rectangle().stroke(.white.opacity(0.35), lineWidth: 1.5))
            .contentShape(Rectangle())
    }
}
