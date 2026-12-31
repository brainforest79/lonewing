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

    /// Debug menu: WALL TEST makes the high pass come often (first after 1 s, then every 2...3 s).
    /// Always false in a release build.
    static var hasWallTest: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "walls.test")
        #else
        return false
        #endif
    }

    /// Debug menu: PAINTED draws the walls, the rocks and the background with brush strokes (see `PaintedLook`).
    /// A test: always false in a release build.
    static var isPainted: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "background.painted")
        #else
        return false
        #endif
    }

    /// Whether the ridges and tunnel walls are drawn with sharp edges. Debug menu: SHARP EDGES.
    /// Always true in a release build, where there is no debug menu to turn it off again.
    static var hasSharpEdges: Bool {
        #if DEBUG
        return UserDefaults.standard.object(forKey: "background.sharpEdges") as? Bool ?? true
        #else
        return true
        #endif
    }
}

/// Extra things that can be drawn in the background, each with its own on/off switch in the debug menu
/// (one button per case). More (moon, eclipse, wreckage ...) can be added as new cases.
enum BackgroundElement: String, CaseIterable {
    case sun
    case moon           // a big dark disc low in the sky with a light part that goes through all phases as it drifts
    case solarEclipse   // not the level ECLIPSE: the moon slides in front of a white disc, as it drifts past
    case mothership     // each run starts inside a huge, dark old wreck and flies out of it after about 5 seconds
    case antares        // a very large red star that passes behind the tunnel at the place ANTARES
    case ringNebula     // the Ring Nebula, which passes at the place RING NEBULA; the sky gets its color
    case spaceDebris    // a giant broken hull passes on a diagonal; the walls and the rocks go away for it (DebrisPassage)
    case monolith       // a monolith on a wide plain; it glows and pulses when the ship is near (MonolithPassage)
    case livingPlanet   // a green forest, then a planet with a ring that knows that the ship is there (PlanetPassage)
    case blackHole      // the end of a level: a black hole bends the light and takes the ship (BlackHolePassage)

    var title: String {
        switch self {
        case .sun: return "SUN"
        case .moon: return "MOON"
        case .mothership: return "MOTHERSHIP"
        case .antares: return "ANTARES"
        case .ringNebula: return "RING NEBULA"
        case .solarEclipse: return "SOLAR ECLIPSE"
        case .spaceDebris: return "SPACE DEBRIS"
        case .monolith: return "MONOLITH"
        case .livingPlanet: return "LIVING PLANET"
        case .blackHole: return "BLACK HOLE"
        }
    }

    /// The UserDefaults key (the debug menu writes the same key through @AppStorage).
    var key: String { "background.element." + rawValue }

    /// Whether the element is drawn. Off by default in debug builds. In a release build it is always off for now,
    /// because it is not decided yet when each element shows. The exception is `antares`: it is decided (it shows
    /// when the player passes the place), so it is always on in a release build. The same for `ringNebula`
    /// and `blackHole` (the end of each level).
    var isShown: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: key)
        #else
        return self == .antares || self == .ringNebula || self == .blackHole
        #endif
    }

    /// Debug menu: DEBRIS TEST makes the space debris come after 8 seconds of a run (SPACE DEBRIS must be on too).
    /// Always false in a release build.
    static var hasDebrisTest: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "debris.test")
        #else
        return false
        #endif
    }

    /// Debug menu: MONOLITH TEST makes the monolith come after 8 seconds of a run (MONOLITH must be on too).
    /// Always false in a release build.
    static var hasMonolithTest: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "monolith.test")
        #else
        return false
        #endif
    }

    /// Debug menu: PLANET TEST makes the living planet come after 8 seconds of a run (LIVING PLANET must be on too).
    /// Always false in a release build.
    static var hasPlanetTest: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "planet.test")
        #else
        return false
        #endif
    }

    /// Debug menu: BLACK HOLE TEST makes the final scene come after 8 seconds of a run (BLACK HOLE must be on too).
    /// Always false in a release build.
    static var hasBlackHoleTest: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "blackHole.test")
        #else
        return false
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
