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

/// How the ship's engine exhaust looks. Picked in the debug menu on the landing screen.
enum TrailStyle: String, CaseIterable {
    case glow           // the original soft, glowing particles
    case flatParticles  // the same emitter, but rolling flat squares that change size and fade out
    case wedge          // a solid, hard-edged flame
    case beatWedge      // the wedge, with its length kicking on every beat
    case mixed          // scattered flat shapes (dash, circle, plus, ...) in different colors

    var title: String {
        switch self {
        case .glow: return "GLOW"
        case .flatParticles: return "FLAT"
        case .wedge: return "WEDGE"
        case .beatWedge: return "BEAT"
        case .mixed: return "MIXED"
        }
    }

    /// Drawn as a solid flame (otherwise as particles).
    var usesFlame: Bool { self == .wedge || self == .beatWedge }
}

/// What is drawn behind the tunnel. Picked in the debug menu on the landing screen.
enum BackgroundStyle: String, CaseIterable {
    case classic    // ridges, drifting squares, light beams and speed lines; hue shifts with speed
    case calm       // only the faded ridges, in one steady color
    case nightSky   // deep indigo sky with slow twinkling stars and a soft moon glow

    var title: String {
        switch self {
        case .classic: return "BUSY"
        case .calm: return "CALM"
        case .nightSky: return "NIGHT"
        }
    }

    static var current: BackgroundStyle {
        BackgroundStyle(rawValue: UserDefaults.standard.string(forKey: "background.style") ?? "") ?? .classic
    }

    /// Whether the drifting squares of the classic background are drawn. Debug menu: SQUARES.
    /// Always true in a release build, where there is no debug menu to turn them on again.
    static var showsSquares: Bool {
        #if DEBUG
        return UserDefaults.standard.object(forKey: "background.squares") as? Bool ?? true
        #else
        return true
        #endif
    }
}

/// The exhaust style plus the two extras that go with the wedge styles. Stored in UserDefaults
/// (the debug menu writes the same keys through @AppStorage).
struct TrailConfig: Equatable {
    var style: TrailStyle
    var core: Bool      // a smaller orange wedge inside the yellow one
    var debris: Bool    // small flat squares shed from the tip of the flame

    static var current: TrailConfig {
        let defaults = UserDefaults.standard
        return TrailConfig(
            style: TrailStyle(rawValue: defaults.string(forKey: "trail.style") ?? "") ?? .wedge,
            core: defaults.object(forKey: "trail.core") as? Bool ?? true,
            debris: defaults.object(forKey: "trail.debris") as? Bool ?? true)
    }
}
