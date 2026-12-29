import Foundation
import CoreGraphics

/// The ships the player can choose from. To add one, give it a vector outline in `outline`,
/// or drop a PNG (nose pointing right) into the project and return its name from `textureName`.
enum Ship: String, CaseIterable {
    case manta, dart, kite, flatKite, stinger, pincer, pike, raven, chevron, halo, ember, cyclops, kestrel, spade, condor, swallow, lantern, talon, oldFriend   // the order of the select ship menu

    var title: String {
        switch self {
        case .dart: return "DART"
        case .manta: return "MANTA"
        case .kite: return "KITE"
        case .flatKite: return "FLAT KITE"
        case .stinger: return "STINGER"
        case .talon: return "TALON"
        case .pincer: return "PINCER"
        case .pike: return "PIKE"
        case .raven: return "RAVEN"
        case .chevron: return "CHEVRON"
        case .halo: return "HALO"
        case .ember: return "EMBER"
        case .cyclops: return "CYCLOPS"
        case .kestrel: return "KESTREL"
        case .spade: return "SPADE"
        case .condor: return "CONDOR"
        case .swallow: return "SWALLOW"
        case .lantern: return "LANTERN"
        case .oldFriend: return "OLD FRIEND"
        }
    }

    /// UserDefaults key of the list of ships won in a Versus race (raw values).
    static let wonKey = "ships.won"

    /// A ship can be locked. OLD FRIEND comes from the medal (nothing is saved a second time), TALON from a saved
    /// list of ships won in a Versus race. The lock is for choosing a ship only: a ship that another player or a
    /// saved ghost run uses is always drawn.
    @MainActor
    var isUnlocked: Bool {
        switch self {
        case .oldFriend: return MedalStore.shared.has(.oldFriend)
        case .talon: return (UserDefaults.standard.stringArray(forKey: Ship.wonKey) ?? []).contains(rawValue)
        default: return true
        }
    }

    /// Adds a ship to the won list. True only if the ship was not in it yet.
    @discardableResult
    static func addWon(_ ship: Ship) -> Bool {
        var list = UserDefaults.standard.stringArray(forKey: wonKey) ?? []
        guard !list.contains(ship.rawValue) else { return false }
        list.append(ship.rawValue)
        UserDefaults.standard.set(list, forKey: wonKey)
        return true
    }

    /// How to get a locked ship. `nil` for a ship that is always available.
    var unlockText: String? {
        switch self {
        case .oldFriend: return "REACH 26000 LY TO UNLOCK"
        case .talon: return "WIN A VERSUS RACE TO UNLOCK"
        default: return nil
        }
    }

    /// Name of the image in the bundle. `nil` means the ship is drawn as a vector shape.
    var textureName: String? { nil }

    /// Outline of a vector ship, nose pointing right, in points at scale 1.
    private var outline: [CGPoint] {
        switch self {
        case .dart:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -9, y: 7.5), CGPoint(x: -5, y: 0), CGPoint(x: -9, y: -7.5)]
        case .manta:
            return [CGPoint(x: 10, y: 0), CGPoint(x: -4, y: 13), CGPoint(x: -9, y: 9), CGPoint(x: -4, y: 0),
                    CGPoint(x: -9, y: -9), CGPoint(x: -4, y: -13)]
        case .kite:
            return [CGPoint(x: 14, y: 0), CGPoint(x: -3, y: 8), CGPoint(x: -10, y: 0), CGPoint(x: -3, y: -8)]
        case .flatKite:
            // Same kite body, but the nose is cut off into a flat edge.
            return [CGPoint(x: 10, y: 3.5), CGPoint(x: -3, y: 8), CGPoint(x: -10, y: 0), CGPoint(x: -3, y: -8),
                    CGPoint(x: 10, y: -3.5)]
        case .stinger:
            return [CGPoint(x: 14, y: 0), CGPoint(x: 2, y: 4), CGPoint(x: -10, y: 9), CGPoint(x: -7, y: 0),
                    CGPoint(x: -10, y: -9), CGPoint(x: 2, y: -4)]
        case .talon:
            // Pointed kite nose, angled shoulders, and one flat tail. The valleys beside the tail are round.
            return [CGPoint(x: 13, y: 0), CGPoint(x: -4.6, y: 9.5), CGPoint(x: -8.8, y: 5.2), CGPoint(x: -6.2, y: 3.3),
                    CGPoint(x: -12.5, y: 2.2), CGPoint(x: -12.5, y: -2.2), CGPoint(x: -6.2, y: -3.3),
                    CGPoint(x: -8.8, y: -5.2), CGPoint(x: -4.6, y: -9.5)]
        case .pincer:
            // A narrow flat nose and two wide wings that point back, with an open V between them.
            return [CGPoint(x: 10, y: 2.6), CGPoint(x: 5, y: 3.8), CGPoint(x: -11, y: 12.5), CGPoint(x: -11, y: 6.5),
                    CGPoint(x: -3.5, y: 0), CGPoint(x: -11, y: -6.5), CGPoint(x: -11, y: -12.5),
                    CGPoint(x: 5, y: -3.8), CGPoint(x: 10, y: -2.6)]
        case .pike:
            // Long broad body with a blunt nose, short wings, and a round valley at the back.
            return [CGPoint(x: 14, y: 0), CGPoint(x: 12, y: 3.2), CGPoint(x: -3.3, y: 6), CGPoint(x: -5, y: 8.8),
                    CGPoint(x: -8.8, y: 6), CGPoint(x: -12, y: 3.1), CGPoint(x: -4, y: 0),
                    CGPoint(x: -12, y: -3.1), CGPoint(x: -8.8, y: -6), CGPoint(x: -5, y: -8.8),
                    CGPoint(x: -3.3, y: -6), CGPoint(x: 12, y: -3.2)]
        case .raven:
            // Wide delta wing on a broad center body, with a short flat nose and a wide engine block.
            return [CGPoint(x: 10, y: 2.6), CGPoint(x: 5.4, y: 4.6), CGPoint(x: -3.2, y: 13), CGPoint(x: -5, y: 13),
                    CGPoint(x: -8, y: 5), CGPoint(x: -10.5, y: 4.2), CGPoint(x: -10.5, y: -4.2),
                    CGPoint(x: -8, y: -5), CGPoint(x: -5, y: -13), CGPoint(x: -3.2, y: -13),
                    CGPoint(x: 5.4, y: -4.6), CGPoint(x: 10, y: -2.6)]
        case .chevron:
            // A chevron with a flat nose, cut wing tips, and an open V at the back.
            return [CGPoint(x: 11, y: 2.6), CGPoint(x: -5.2, y: 11.5), CGPoint(x: -9.3, y: 11.3), CGPoint(x: -11.5, y: 7.5),
                    CGPoint(x: -5.5, y: 0), CGPoint(x: -11.5, y: -7.5), CGPoint(x: -9.3, y: -11.3),
                    CGPoint(x: -5.2, y: -11.5), CGPoint(x: 11, y: -2.6)]
        case .halo:
            // A long nose, a wide back with two fins, and an engine block.
            return [CGPoint(x: 13, y: 0), CGPoint(x: 9.6, y: 2.9), CGPoint(x: 6, y: 3.5), CGPoint(x: 5.7, y: 2.6),
                    CGPoint(x: -0.4, y: 3.6), CGPoint(x: -2, y: 5.9), CGPoint(x: -5.4, y: 8.2), CGPoint(x: -11, y: 8.2),
                    CGPoint(x: -11, y: 6.8), CGPoint(x: -8.8, y: 6.8), CGPoint(x: -8.8, y: 2.9), CGPoint(x: -11, y: 2.8),
                    CGPoint(x: -12.5, y: 1.8), CGPoint(x: -12.5, y: -1.8), CGPoint(x: -11, y: -2.8), CGPoint(x: -8.8, y: -2.9),
                    CGPoint(x: -8.8, y: -6.8), CGPoint(x: -11, y: -6.8), CGPoint(x: -11, y: -8.2), CGPoint(x: -5.4, y: -8.2),
                    CGPoint(x: -2, y: -5.9), CGPoint(x: -0.4, y: -3.6), CGPoint(x: 5.7, y: -2.6), CGPoint(x: 6, y: -3.5),
                    CGPoint(x: 9.6, y: -2.9)]
        case .ember:
            // A pointed front, short wide wings, and a broad engine at the back.
            return [CGPoint(x: 13, y: 0.8), CGPoint(x: 10.5, y: 1.7), CGPoint(x: 6.2, y: 4.1), CGPoint(x: 4, y: 4.8),
                    CGPoint(x: 0.9, y: 7.2), CGPoint(x: 0.1, y: 9.7), CGPoint(x: -4.8, y: 10), CGPoint(x: -7.5, y: 6.2),
                    CGPoint(x: -10.7, y: 5.6), CGPoint(x: -10.7, y: 3.6), CGPoint(x: -12, y: 1.7), CGPoint(x: -12, y: -1.7),
                    CGPoint(x: -10.7, y: -3.6), CGPoint(x: -10.7, y: -5.6), CGPoint(x: -7.5, y: -6.2), CGPoint(x: -4.8, y: -10),
                    CGPoint(x: 0.1, y: -9.7), CGPoint(x: 0.9, y: -7.2), CGPoint(x: 4, y: -4.8), CGPoint(x: 6.2, y: -4.1),
                    CGPoint(x: 10.5, y: -1.7), CGPoint(x: 13, y: -0.8)]
        case .cyclops:
            // A wide chevron with small fins at the wing tips.
            return [CGPoint(x: 13, y: 0.9), CGPoint(x: 10.3, y: 2.2), CGPoint(x: 3.5, y: 5.9), CGPoint(x: -5.2, y: 9.9),
                    CGPoint(x: -6.6, y: 10.9), CGPoint(x: -10.8, y: 10.9), CGPoint(x: -10.8, y: 10.1), CGPoint(x: -8.4, y: 9.9),
                    CGPoint(x: -4, y: 0), CGPoint(x: -8.4, y: -9.9), CGPoint(x: -10.8, y: -10.1), CGPoint(x: -10.8, y: -10.9),
                    CGPoint(x: -6.6, y: -10.9), CGPoint(x: -5.2, y: -9.9), CGPoint(x: 3.5, y: -5.9), CGPoint(x: 10.3, y: -2.2),
                    CGPoint(x: 13, y: -0.9)]
        case .kestrel:
            // A long chevron with two small fins near the nose.
            return [CGPoint(x: 13, y: 1), CGPoint(x: 11.9, y: 1.5), CGPoint(x: 9.4, y: 3.8), CGPoint(x: 8.2, y: 3.8),
                    CGPoint(x: 8.2, y: 2.8), CGPoint(x: -8, y: 9.4), CGPoint(x: -10.8, y: 8.6), CGPoint(x: -11.6, y: 6),
                    CGPoint(x: -6.2, y: 0), CGPoint(x: -11.6, y: -6), CGPoint(x: -10.8, y: -8.6), CGPoint(x: -8, y: -9.4),
                    CGPoint(x: 8.2, y: -2.8), CGPoint(x: 8.2, y: -3.8), CGPoint(x: 9.4, y: -3.8), CGPoint(x: 11.9, y: -1.5),
                    CGPoint(x: 13, y: -1)]
        case .spade:
            // A pointed nose, two broad wings, and a narrow tail.
            return [CGPoint(x: 13, y: 0), CGPoint(x: -0.5, y: 8.9), CGPoint(x: -4.1, y: 9.1), CGPoint(x: -6, y: 7.4),
                    CGPoint(x: -5.8, y: 2.9), CGPoint(x: -9, y: 2.7), CGPoint(x: -10, y: 1.5), CGPoint(x: -12, y: 1.3),
                    CGPoint(x: -12, y: -1.3), CGPoint(x: -10, y: -1.5), CGPoint(x: -9, y: -2.7), CGPoint(x: -5.8, y: -2.9),
                    CGPoint(x: -6, y: -7.4), CGPoint(x: -4.1, y: -9.1), CGPoint(x: -0.5, y: -8.9)]
        case .condor:
            // Very wide wings, a pointed nose, and a round back.
            return [CGPoint(x: 9.5, y: 0), CGPoint(x: 6.6, y: 3.6), CGPoint(x: 4.7, y: 4), CGPoint(x: -2.4, y: 13.2),
                    CGPoint(x: -4.9, y: 13.2), CGPoint(x: -5.5, y: 3.4), CGPoint(x: -7.4, y: 3), CGPoint(x: -9.2, y: 1.4),
                    CGPoint(x: -9.2, y: -1.4), CGPoint(x: -7.4, y: -3), CGPoint(x: -5.5, y: -3.4), CGPoint(x: -4.9, y: -13.2),
                    CGPoint(x: -2.4, y: -13.2), CGPoint(x: 4.7, y: -4), CGPoint(x: 6.6, y: -3.6)]
        case .swallow:
            // A long nose, two fins at the back, and an engine between them.
            return [CGPoint(x: 13, y: 1.2), CGPoint(x: 9, y: 3.1), CGPoint(x: 6.3, y: 3.6), CGPoint(x: 1.8, y: 5.6),
                    CGPoint(x: -3, y: 7.8), CGPoint(x: -5.2, y: 8.9), CGPoint(x: -7, y: 8.7), CGPoint(x: -11, y: 6.2),
                    CGPoint(x: -10.6, y: 5.2), CGPoint(x: -6.8, y: 3.6), CGPoint(x: -8.2, y: 2.8), CGPoint(x: -11.8, y: 2.2),
                    CGPoint(x: -11.8, y: -2.2), CGPoint(x: -8.2, y: -2.8), CGPoint(x: -6.8, y: -3.6), CGPoint(x: -10.6, y: -5.2),
                    CGPoint(x: -11, y: -6.2), CGPoint(x: -7, y: -8.7), CGPoint(x: -5.2, y: -8.9), CGPoint(x: -3, y: -7.8),
                    CGPoint(x: 1.8, y: -5.6), CGPoint(x: 6.3, y: -3.6), CGPoint(x: 9, y: -3.1), CGPoint(x: 13, y: -1.2)]
        case .lantern:
            // A blunt nose, wide wings, and a narrow tail.
            return [CGPoint(x: 13, y: 1.2), CGPoint(x: 12.3, y: 2.4), CGPoint(x: 9.9, y: 2.9), CGPoint(x: 6.4, y: 3.6),
                    CGPoint(x: 4.6, y: 5), CGPoint(x: -1.6, y: 12.4), CGPoint(x: -5, y: 12.4), CGPoint(x: -6.2, y: 11),
                    CGPoint(x: -4.8, y: 4.4), CGPoint(x: -8, y: 3.4), CGPoint(x: -11.2, y: 2.4), CGPoint(x: -11.8, y: 1),
                    CGPoint(x: -11.8, y: -1), CGPoint(x: -11.2, y: -2.4), CGPoint(x: -8, y: -3.4), CGPoint(x: -4.8, y: -4.4),
                    CGPoint(x: -6.2, y: -11), CGPoint(x: -5, y: -12.4), CGPoint(x: -1.6, y: -12.4), CGPoint(x: 4.6, y: -5),
                    CGPoint(x: 6.4, y: -3.6), CGPoint(x: 9.9, y: -2.9), CGPoint(x: 12.3, y: -2.4), CGPoint(x: 13, y: -1.2)]
        case .oldFriend:
            // A cone with a flat nose, and a grey engine block that gets narrower to the back.
            return [CGPoint(x: 10.5, y: 4.2), CGPoint(x: -5.5, y: 10.5), CGPoint(x: -9, y: 10.5), CGPoint(x: -12.3, y: 7),
                    CGPoint(x: -12.3, y: -7), CGPoint(x: -9, y: -10.5), CGPoint(x: -5.5, y: -10.5), CGPoint(x: 10.5, y: -4.2)]
        }
    }

    /// Corners of `outline` (by index) that are drawn as a round valley, with the radius in points.
    private var roundCorners: [Int: CGFloat] {
        switch self {
        case .talon: return [3: 1.2, 6: 1.2]
        case .pike: return [6: 2.2]
        default: return [:]
        }
    }

    /// The outline that the shield follows. A simpler shape where the hull has narrow valleys.
    private var shieldOutline: [CGPoint] {
        switch self {
        case .talon:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -4.6, y: 9.5), CGPoint(x: -8.8, y: 5.2), CGPoint(x: -12.5, y: 2.2),
                    CGPoint(x: -12.5, y: -2.2), CGPoint(x: -8.8, y: -5.2), CGPoint(x: -4.6, y: -9.5)]
        case .pike:
            var points = outline
            points[6] = CGPoint(x: -7.5, y: 0)   // a shallower valley than the hull
            return points
        case .halo:
            return [CGPoint(x: 13, y: 0), CGPoint(x: 9.6, y: 2.9), CGPoint(x: 6, y: 3.5), CGPoint(x: -0.4, y: 3.6),
                    CGPoint(x: -5.4, y: 8.2), CGPoint(x: -11, y: 8.2), CGPoint(x: -12.5, y: 1.8), CGPoint(x: -12.5, y: -1.8),
                    CGPoint(x: -11, y: -8.2), CGPoint(x: -5.4, y: -8.2), CGPoint(x: -0.4, y: -3.6), CGPoint(x: 6, y: -3.5),
                    CGPoint(x: 9.6, y: -2.9)]
        case .ember:
            return [CGPoint(x: 13, y: 0.8), CGPoint(x: 10.5, y: 1.7), CGPoint(x: 4, y: 4.8), CGPoint(x: 0.1, y: 9.7),
                    CGPoint(x: -4.8, y: 10), CGPoint(x: -10.7, y: 5.6), CGPoint(x: -12, y: 1.7), CGPoint(x: -12, y: -1.7),
                    CGPoint(x: -10.7, y: -5.6), CGPoint(x: -4.8, y: -10), CGPoint(x: 0.1, y: -9.7), CGPoint(x: 4, y: -4.8),
                    CGPoint(x: 10.5, y: -1.7), CGPoint(x: 13, y: -0.8)]
        case .cyclops:
            return [CGPoint(x: 13, y: 0.9), CGPoint(x: 10.3, y: 2.2), CGPoint(x: 3.5, y: 5.9), CGPoint(x: -6.6, y: 10.9),
                    CGPoint(x: -10.8, y: 10.9), CGPoint(x: -4, y: 0), CGPoint(x: -10.8, y: -10.9), CGPoint(x: -6.6, y: -10.9),
                    CGPoint(x: 3.5, y: -5.9), CGPoint(x: 10.3, y: -2.2), CGPoint(x: 13, y: -0.9)]
        case .kestrel:
            return [CGPoint(x: 13, y: 1), CGPoint(x: 9.4, y: 3.8), CGPoint(x: -8, y: 9.4), CGPoint(x: -10.8, y: 8.6),
                    CGPoint(x: -11.6, y: 6), CGPoint(x: -6.2, y: 0), CGPoint(x: -11.6, y: -6), CGPoint(x: -10.8, y: -8.6),
                    CGPoint(x: -8, y: -9.4), CGPoint(x: 9.4, y: -3.8), CGPoint(x: 13, y: -1)]
        case .spade:
            return [CGPoint(x: 13, y: 0), CGPoint(x: -0.5, y: 8.9), CGPoint(x: -4.1, y: 9.1), CGPoint(x: -6, y: 7.4),
                    CGPoint(x: -7.6, y: 3), CGPoint(x: -12, y: 1.3), CGPoint(x: -12, y: -1.3), CGPoint(x: -7.6, y: -3),
                    CGPoint(x: -6, y: -7.4), CGPoint(x: -4.1, y: -9.1), CGPoint(x: -0.5, y: -8.9)]
        case .swallow:
            return [CGPoint(x: 13, y: 1.2), CGPoint(x: 9, y: 3.1), CGPoint(x: 1.8, y: 5.6), CGPoint(x: -5.2, y: 8.9),
                    CGPoint(x: -7, y: 8.7), CGPoint(x: -11, y: 6.2), CGPoint(x: -11.8, y: 2.2), CGPoint(x: -11.8, y: -2.2),
                    CGPoint(x: -11, y: -6.2), CGPoint(x: -7, y: -8.7), CGPoint(x: -5.2, y: -8.9), CGPoint(x: 1.8, y: -5.6),
                    CGPoint(x: 9, y: -3.1), CGPoint(x: 13, y: -1.2)]
        case .lantern:
            return [CGPoint(x: 13, y: 1.2), CGPoint(x: 12.3, y: 2.4), CGPoint(x: 4.6, y: 5), CGPoint(x: -1.6, y: 12.4),
                    CGPoint(x: -5, y: 12.4), CGPoint(x: -6.2, y: 11), CGPoint(x: -5.4, y: 5), CGPoint(x: -11.2, y: 2.4),
                    CGPoint(x: -11.8, y: 1), CGPoint(x: -11.8, y: -1), CGPoint(x: -11.2, y: -2.4), CGPoint(x: -5.4, y: -5),
                    CGPoint(x: -6.2, y: -11), CGPoint(x: -5, y: -12.4), CGPoint(x: -1.6, y: -12.4), CGPoint(x: 4.6, y: -5),
                    CGPoint(x: 12.3, y: -2.4), CGPoint(x: 13, y: -1.2)]
        default:
            return outline
        }
    }

    /// One panel of the band. The band goes all the way around the hull, like the paint on a barrel. The angles
    /// are in degrees around the hull: 0 is toward the player, 90 is the upper edge, 180 is the far side.
    struct BandPanel {
        let from: CGFloat, to: CGFloat
        let color: UInt32                // 0xRRGGBB
        var rearColor: UInt32? = nil     // a second shade in the rear part of the panel
        var rearStart: CGFloat = 1       // where that part starts (0 = front edge of the band, 1 = rear edge)
    }

    /// The band of CHEVRON. The narrow dark red panels at 0 and 180 degrees are the easiest to follow.
    static let bandPanels: [BandPanel] = [
        BandPanel(from: -4, to: 4, color: 0xA83A2E),
        BandPanel(from: 4, to: 28, color: 0xF7BFA8, rearColor: 0xEFA58D, rearStart: 0.69),
        BandPanel(from: 28, to: 75, color: 0xEA8468),
        BandPanel(from: 75, to: 120, color: 0xD9533E, rearColor: 0xE4705A, rearStart: 0.6),
        BandPanel(from: 120, to: 176, color: 0xF3B29A, rearColor: 0xE98F80, rearStart: 0.45),
        BandPanel(from: 176, to: 184, color: 0xA83A2E),
        BandPanel(from: 184, to: 228, color: 0xF7BFA8, rearColor: 0xEA8468, rearStart: 0.55),
        BandPanel(from: 228, to: 270, color: 0xD9533E),
        BandPanel(from: 270, to: 301, color: 0xEFA58D),
        BandPanel(from: 301, to: 332, color: 0xE98F80, rearColor: 0xD9533E, rearStart: 0.45),
        BandPanel(from: 332, to: 356, color: 0xE4705A, rearColor: 0xEC957D, rearStart: 0.66),
    ]

    /// A dark edge along the lower wing (shadow). It does not roll.
    static let bandEdge: (color: UInt32, points: [CGPoint]) = (0xA04C44, [CGPoint(x: 3.93, y: -5.1), CGPoint(x: 3.6, y: -6.66), CGPoint(x: -3.4, y: -10.51), CGPoint(x: -3.2, y: -9.05)])

    /// A ship with a band has no grey back section and no dark line.
    var hasBand: Bool { self == .chevron }

    /// The paint of a ship whose red parts roll (see ShipPaint.swift). `nil` for the other ships. A ship with paint
    /// has no grey back section, no dark line and no cockpit window.
    var paint: ShipPaint? {
        switch self {
        case .halo: return .halo
        case .ember: return .ember
        case .cyclops: return .cyclops
        case .kestrel: return .kestrel
        case .spade: return .spade
        case .condor: return .condor
        case .swallow: return .swallow
        case .lantern: return .lantern
        default: return nil
        }
    }

    /// The part of a panel that faces the player, or nil if it is on the far side. `phase` is the roll in radians.
    /// `start` and `end` are the share of the band's length (0 = front edge, 1 = rear edge).
    /// All points are inside the hull, so the band needs no clipping.
    static func bandPath(from: CGFloat, to: CGFloat, start: CGFloat, end: CGFloat, phase: CGFloat, scale: CGFloat) -> CGPath? {
        var low = from * .pi / 180 + phase, high = to * .pi / 180 + phase
        let turns = ((low + high) / 2 / (2 * .pi)).rounded() * 2 * .pi
        low = max(low - turns, -.pi / 2)
        high = min(high - turns, .pi / 2)
        guard high - low > 0.001 else { return nil }
        // The band has a bend in the middle of the ship, so a panel there needs a corner at 0.
        let angles: [CGFloat] = low < 0 && high > 0 ? [low, 0, high] : [low, high]
        func point(_ angle: CGFloat, _ share: CGFloat) -> CGPoint {
            let s = sin(angle)
            let frontX = 5 - 1.4 * abs(s), frontY = 6.66 * s
            let rearX = -2 - 1.4 * abs(s), rearY = 10.51 * s
            return CGPoint(x: (frontX + (rearX - frontX) * share) * scale, y: (frontY + (rearY - frontY) * share) * scale)
        }
        let path = CGMutablePath()
        path.addLines(between: angles.map { point($0, start) } + angles.reversed().map { point($0, end) })
        path.closeSubpath()
        return path
    }

    /// False for a ship without the round cockpit window.
    var hasWindow: Bool { self != .chevron && paint == nil }

    /// Where the round cockpit window sits along the hull (x, in points at scale 1).
    var windowX: CGFloat {
        switch self {
        case .talon: return 5
        case .pike: return 4.5
        case .oldFriend: return 2
        default: return 2.5
        }
    }

    /// Where the grey back section ends and the dark line is (part of the hull's length, from the back).
    var splitShare: CGFloat {
        switch self {
        case .pincer: return 0.42
        case .pike: return 0.46
        case .oldFriend: return 0.263
        default: return 0.3
        }
    }

    /// Vector outline of the ship, scaled. Corners in `roundCorners` are drawn as arcs.
    func path(scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let points = outline.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
        let rounded = roundCorners
        path.move(to: points[0])   // corner 0 is never round
        for i in 1..<points.count {
            if let radius = rounded[i] {
                path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % points.count], radius: radius * scale)
            } else {
                path.addLine(to: points[i])
            }
        }
        path.closeSubpath()
        return path
    }

    /// Half the hull's height at a given x (how far the outline reaches above the centre line).
    func halfHeight(at x: CGFloat) -> CGFloat {
        var top: CGFloat = 0
        for i in 0..<outline.count {
            let a = outline[i], b = outline[(i + 1) % outline.count]
            guard (a.x - x) * (b.x - x) <= 0, a.x != b.x else { continue }
            let t = (x - a.x) / (b.x - a.x)
            top = max(top, abs(a.y + (b.y - a.y) * t))
        }
        return top
    }

    /// A shield outline that hugs the ship's shape, pushed outwards by `margin` points.
    func shieldPath(margin: CGFloat) -> CGPath {
        let points = shieldOutline
        let count = points.count
        // Work out the winding direction so the offset always goes outwards.
        var area: CGFloat = 0
        for i in 0..<count {
            let a = points[i], b = points[(i + 1) % count]
            area += a.x * b.y - b.x * a.y
        }
        let outwardSign: CGFloat = area > 0 ? 1 : -1   // counter-clockwise: outward normal is (dy, -dx)

        func normal(from a: CGPoint, to b: CGPoint) -> CGVector {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = max(hypot(dx, dy), 0.0001)
            return CGVector(dx: outwardSign * dy / length, dy: -outwardSign * dx / length)
        }

        let path = CGMutablePath()
        for i in 0..<count {
            let previous = points[(i + count - 1) % count], current = points[i], next = points[(i + 1) % count]
            let n1 = normal(from: previous, to: current), n2 = normal(from: current, to: next)
            var bx = n1.dx + n2.dx, by = n1.dy + n2.dy
            let blen = max(hypot(bx, by), 0.0001)
            bx /= blen; by /= blen
            // Miter length, limited so sharp corners don't spike out too far.
            let miter = margin / max(bx * n1.dx + by * n1.dy, 0.4)
            let p = CGPoint(x: current.x + bx * miter, y: current.y + by * miter)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    /// Width of the ship in the game, in points (image ships keep their aspect ratio).
    var spriteWidth: CGFloat { 22 }

    /// The ship in use. A locked ship is never returned (for example after RESET SCORE): it is MANTA then.
    @MainActor
    static var selected: Ship {
        get {
            let raw = UserDefaults.standard.string(forKey: "selectedShip") ?? ""
            guard let ship = Ship(rawValue: raw), ship.isUnlocked else { return .manta }
            return ship
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "selectedShip") }
    }
}
