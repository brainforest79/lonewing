import SwiftUI

/// The medal screen: all medals in sections (places, levels, modes, flight, logbook, secrets). A medal that is not
/// earned is dimmed and colorless, but its title and rule show, so the player knows the goal. The exception is a
/// secret medal: until it is earned it shows a neutral picture, "???" and a hint. The level medals show how far
/// the player has come in a level as a gold arc around the picture.
struct MedalsView: View {
    let onClose: () -> Void

    private let gold = Color(red: 0.96, green: 0.75, blue: 0.14)
    private let pictureSize: CGFloat = 72

    /// Read when the screen opens, never while it is drawn.
    @State private var earned: Set<Medal> = []
    /// Medals earned since the player last opened this screen: they show a NEW tag during this visit.
    @State private var unseen: Set<Medal> = []
    /// The best distance (meters) of each level.
    @State private var bests: [GameMode: Int] = [:]
    /// The logbook totals, for the progress of the medals that are not earned yet.
    @State private var logRuns = 0
    @State private var logLightYears = 0.0
    @State private var logModes = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()   // fully opaque: nothing shows through from behind

            VStack(spacing: 0) {
                header
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        ForEach(MedalGroup.allCases, id: \.self) { group in
                            section(group)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
        }
        // Take every touch on this screen, so none reaches the game scene behind it.
        .contentShape(Rectangle())
        .onTapGesture {}
        .onAppear {
            earned = MedalStore.shared.earned
            unseen = MedalStore.shared.unseen
            MedalStore.shared.markAllSeen()   // the tags stay for this visit only
            var loaded: [GameMode: Int] = [:]
            for level in GameMode.levels {
                if let key = level.bestKey { loaded[level] = UserDefaults.standard.integer(forKey: key) }
            }
            bests = loaded
            let log = Logbook.shared
            logRuns = log.runs
            logLightYears = log.totalLightYears
            logModes = log.modes.count
        }
    }

    // MARK: Header

    /// The close button has the look and place of the one on the journey screen; the title is level with it.
    private var header: some View {
        HStack(alignment: .top) {
            closeButton
            Spacer()
            VStack(spacing: 3) {
                Text("MEDALS")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundStyle(.white)
                Text("\(earned.count) / \(Medal.allCases.count)")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(height: 44)
            Spacer()
            Color.clear.frame(width: 44, height: 44)   // balances the close button, so the title is centered
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 44, height: 44)
                .overlay(Rectangle().stroke(.white.opacity(0.35), lineWidth: 1.5))
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Close")
    }

    // MARK: Sections

    private func section(_ group: MedalGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(group.title)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.85))
                Rectangle().fill(.white.opacity(0.2)).frame(height: 1)
            }
            // As many columns as fit, each at least 130 points wide.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12, alignment: .top)],
                      alignment: .center, spacing: 16) {
                ForEach(Medal.allCases.filter { $0.group == group }, id: \.self) { medal in
                    cell(medal)
                }
            }
        }
    }

    private func cell(_ medal: Medal) -> some View {
        let isEarned = earned.contains(medal)
        // A secret that is not earned shows "???" and its hint, not the real title and rule.
        let isHidden = medal.group == .secrets && !isEarned
        let title = isHidden ? "???" : medal.title
        let rule = isHidden ? (medal.hint ?? "") : medal.rule
        let isNew = unseen.contains(medal) && isEarned
        return VStack(spacing: 5) {
            picture(medal, isEarned: isEarned)
                .overlay(alignment: .topTrailing) {
                    if isNew {
                        Text("NEW")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(gold)
                            .offset(x: 10, y: -2)
                    }
                }
                .accessibilityHidden(isHidden)   // VoiceOver reads only "???" and the hint
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)   // LIGHT-YEARS FROM HOME gets smaller, on one line
                .opacity(isEarned ? 1 : 0.6)
            Text(rule)
                .font(.system(size: 9, weight: .regular, design: .monospaced))
                .foregroundStyle(medal.ruleIsDistance && !isHidden ? gold : .white.opacity(0.75))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(isEarned ? 1 : 0.6)
            if !isEarned, let progress = progressText(medal) {
                Text(progress)
                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                    .foregroundStyle(gold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isNew ? "Earned, new" : (isEarned ? "Earned" : "Not earned"))
    }

    /// The progress in gold below the rule, rounded down: "37 / 100", "41,250 / 100,000 LY", "3 / 8".
    private func progressText(_ medal: Medal) -> String? {
        switch medal {
        case .oneMoreTime:
            return "\(logRuns) / \(MedalRules.oneMoreTimeRuns)"
        case .lightYearsFromHome:
            return "\(groupedNumber(Int(logLightYears.rounded(.down)))) / "
                + "\(groupedNumber(Int(MedalRules.lightYearsFromHomeTotal))) LY"
        case .wanderer:
            return "\(logModes) / \(GameMode.allCases.count)"
        default:
            return nil
        }
    }

    /// The picture. A level medal also gets its rim, drawn in code (the pictures have none).
    private func picture(_ medal: Medal, isEarned: Bool) -> some View {
        // A level medal is colorless only when nothing of the level was flown yet; the others when not earned.
        let best = medal.level.map { bests[$0, default: 0] } ?? 0
        let isHidden = medal.group == .secrets && !isEarned
        let dimmed = isHidden ? false : (medal.level != nil ? best == 0 : !isEarned)
        return ZStack {
            if let image = isHidden ? MedalArt.secret : MedalArt.images[medal] {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: pictureSize, height: pictureSize)
                    .saturation(dimmed ? 0 : 1)
                    .opacity(dimmed ? 0.35 : 1)
            }
            if let level = medal.level {
                rim(level: level, best: best, isEarned: isEarned)
            }
        }
        .frame(width: pictureSize, height: pictureSize)
    }

    /// A dark gray circle with a gold arc from the top, clockwise, as long as the part of the level that was
    /// flown. A completed level gives a full gold circle. The rim always has its color.
    private func rim(level: GameMode, best: Int, isEarned: Bool) -> some View {
        let completed = isEarned || best >= Int(GameScene.levelLength)
        let flown = lightYears(Double(best), level) / GameMode.journeyLightYears
        let fraction = completed ? 1 : min(1, max(0, flown))
        let diameter = pictureSize * MedalArt.rimRadius * 2
        let width = pictureSize * MedalArt.rimWidth
        return ZStack {
            Circle().stroke(Color(white: 0.3), lineWidth: width)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(gold, style: StrokeStyle(lineWidth: width, lineCap: .butt))
                .rotationEffect(.degrees(-90))   // trim starts at 3 o'clock: turn it to the top
        }
        .frame(width: diameter, height: diameter)
    }
}

#Preview("568 x 320", traits: .fixedLayout(width: 568, height: 320)) {
    MedalsView(onClose: {})
}
