import Foundation

/// The options shown on the settings screen. Each one is stored in UserDefaults.
enum Setting: String, CaseIterable {
    case music, soundEffects, particles, flashes, invertedControls

    /// Two lines, like on the settings screen.
    var title: String {
        switch self {
        case .music: return "BG\nMUSIC"
        case .soundEffects: return "SOUND\nEFFECTS"
        case .particles: return "PARTICLE\nEFFECTS"
        case .flashes: return "SCREEN\nFLASHES"
        case .invertedControls: return "INVERTED\nCONTROLS"
        }
    }

    private var defaultValue: Bool { self != .invertedControls }

    var isOn: Bool {
        get { UserDefaults.standard.object(forKey: "setting.\(rawValue)") as? Bool ?? defaultValue }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "setting.\(rawValue)") }
    }
}
