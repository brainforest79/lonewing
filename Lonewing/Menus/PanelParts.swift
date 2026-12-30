import SwiftUI

/// The parts that the four screens (about, settings, select ship, high scores) share. They were drawn by the game
/// scene; these keep its look: a black screen, the close button of the journey screen, and text with wide letter spacing.

/// A full-screen black panel with the close button, built like `MedalsView`: the black fills the screen and takes
/// every touch (none reaches the game scene behind it), and the close button is in the safe area. The content is
/// drawn in its own layer over the whole screen: it gets the size of the whole screen (the scene's size) and the
/// safe-area insets, and takes no touches. Parts that must be tapped are not drawn there but in `controls`, which is
/// a `PanelTouchLayer`.
struct PanelScreen<Content: View, Controls: View>: View {
    let onClose: () -> Void
    @ViewBuilder let content: (_ size: CGSize, _ insets: EdgeInsets) -> Content
    @ViewBuilder let controls: (_ size: CGSize, _ insets: EdgeInsets) -> Controls

    /// The size and the safe-area insets of the whole screen. The size is measured by the drawing layer, the insets by a
    /// layer in the safe area (a layer that ignores the safe area does not report them).
    @State private var screen = PanelMetrics()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            GeometryReader { geo in
                content(geo.size, screen.insets)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .onChange(of: geo.size, initial: true) { _, new in screen.size = new }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Measures the safe area: where this layer is, on the whole screen, and how big.
            GeometryReader { geo in
                let frame = geo.frame(in: .global)
                Color.clear
                    .onChange(of: frame, initial: true) { _, new in
                        screen.insets = EdgeInsets(top: new.minY, leading: new.minX,
                                                   bottom: max(0, screen.size.height - new.maxY),
                                                   trailing: max(0, screen.size.width - new.maxX))
                    }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            PanelTouchLayer(screen: screen, content: controls)
            PanelCloseButton(action: onClose)
        }
        .contentShape(Rectangle())
        .onTapGesture {}
    }
}

extension PanelScreen where Controls == EmptyView {
    /// A screen with nothing to tap except the close button.
    init(onClose: @escaping () -> Void,
         @ViewBuilder content: @escaping (_ size: CGSize, _ insets: EdgeInsets) -> Content) {
        self.init(onClose: onClose, content: content, controls: { _, _ in EmptyView() })
    }
}

/// The size and safe-area insets of the whole screen.
struct PanelMetrics: Equatable {
    var size = CGSize.zero
    var insets = EdgeInsets()
}

/// The layer for the parts that are tapped. It sits in the safe area (a layer that ignores the safe area has hit areas
/// that are not where they are drawn), and its content is moved back by the insets, so that it is laid out in the
/// coordinates of the whole screen, like the content that is drawn.
struct PanelTouchLayer<Content: View>: View {
    let screen: PanelMetrics
    @ViewBuilder let content: (_ size: CGSize, _ insets: EdgeInsets) -> Content

    var body: some View {
        GeometryReader { _ in
            if screen.size.width > 1 {
                content(screen.size, screen.insets)
                    .frame(width: screen.size.width, height: screen.size.height, alignment: .topLeading)
                    .offset(x: -screen.insets.leading, y: -screen.insets.top)
            }
        }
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

/// A button at the top right, level with the close button and the same distance from the side (20 points from the
/// side and 12 from the top, inside the safe area). It is drawn over a `PanelScreen`.
struct PanelTrailingButton<Label: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder let content: () -> Label

    var body: some View {
        HStack(alignment: .top) {
            Spacer()
            Button(action: { Haptics.tap(); action() }, label: content)
                .accessibilityLabel(label)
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
