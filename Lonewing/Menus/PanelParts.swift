import SwiftUI

/// The parts that the four screens (about, settings, select ship, high scores) share. They were drawn by the game
/// scene; these keep its look: a black screen, the close button of the journey screen, and text with wide letter spacing.

/// A full-screen black panel with the close button, built like `MedalsView`: the black fills the screen and takes
/// every touch (none reaches the game scene behind it), and the close button is in the safe area. The content is
/// drawn in its own layer over the whole screen: it gets the size of the whole screen (the scene's size) and the
/// safe-area insets, and takes no touches. Parts that must be tapped are not drawn there (see `PanelTouchLayer`).
struct PanelScreen<Content: View>: View {
    let onClose: () -> Void
    @ViewBuilder let content: (_ size: CGSize, _ insets: EdgeInsets) -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                content(geo.size, geo.safeAreaInsets)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            PanelCloseButton(action: onClose)
        }
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}

/// The close button: the same square with an X as on the journey and medal screens, at the same place (top left, 20
/// points from the side and 12 from the top, inside the safe area).
struct PanelCloseButton: View {
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Button(action: { Haptics.tap(); action() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 44, height: 44)
                    .overlay(Rectangle().stroke(.white.opacity(0.35), lineWidth: 1.5))
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

extension Text {
    /// The look of the scene's `spaced(...)` labels: the system font, and a letter spacing of 0.35 of the size.
    func spaced(size: CGFloat, weight: Font.Weight) -> some View {
        self.font(.system(size: size, weight: weight))
            .tracking(size * 0.35)
    }
}
