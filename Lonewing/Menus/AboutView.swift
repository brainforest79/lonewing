import SwiftUI

/// The about screen (opened from the "i" button on the landing screen). It was drawn by the game scene.
struct AboutView: View {
    let onClose: () -> Void

    /// The text on the about screen. Fill it in here.
    private let aboutText = """
        THE TUNNEL FOLDS SPACE.
        THE FARTHER YOU GO, THE MORE IT FOLDS.
        THERE IS NO WAY TO TURN AROUND.
        """

    /// Secret: after TURN AROUND the third line tells that there is one way. Read when the screen opens.
    @State private var text = ""

    var body: some View {
        PanelScreen(onClose: onClose) { size, _ in
            ZStack(alignment: .top) {
                Text("ABOUT")
                    .spaced(size: min(size.height * 0.1, 40), weight: .light)
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .position(x: size.width / 2, y: size.height * 0.2)

                Text(text)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .frame(width: size.width * 0.7)
                    .padding(.top, size.height * 0.32)

                // A tribute near the bottom of the screen, small and quiet.
                Text("A TRIBUTE TO “ALONE” BY LASER DOG")
                    .spaced(size: 10, weight: .regular)
                    .foregroundStyle(.white)
                    .opacity(0.6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.1)
                    .frame(width: size.width * 0.9)
                    .position(x: size.width / 2, y: size.height * 0.84)

            }
            .frame(width: size.width, height: size.height)
        }
        .onAppear {
            var shown = aboutText
            if MedalStore.shared.has(.turnAround) {
                shown = shown.replacingOccurrences(of: "THERE IS NO WAY TO TURN AROUND.",
                                                   with: "THERE IS ONE WAY TO TURN AROUND.")
            }
            text = shown
        }
    }
}
