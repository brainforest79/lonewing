import UIKit

/// Small haptic feedback for menu buttons.
enum Haptics {
    /// A light tap, used when a menu button is pressed.
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }
}
