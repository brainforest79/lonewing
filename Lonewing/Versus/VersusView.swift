import SwiftUI
import UIKit

/// The colors of the 8 slots. Easy to tell apart on the dark background; slot 0 (the host) is the neon cyan.
let versusColors: [Color] = [
    Color(red: 0.20, green: 0.90, blue: 1.00),   // cyan
    Color(red: 1.00, green: 0.55, blue: 0.10),   // orange
    Color(red: 1.00, green: 0.30, blue: 0.80),   // magenta
    Color(red: 0.60, green: 1.00, blue: 0.20),   // lime
    Color(red: 1.00, green: 0.90, blue: 0.20),   // yellow
    Color(red: 1.00, green: 0.32, blue: 0.32),   // red
    Color(red: 0.62, green: 0.48, blue: 1.00),   // violet
    Color(red: 1.00, green: 1.00, blue: 1.00),   // white
]

/// The color of a slot. A number that is not 0...7 still gives a color.
func versusColor(slot: Int) -> Color { versusColors[((slot % versusColors.count) + versusColors.count) % versusColors.count] }

/// The outline of a ship (nose to the right) fitted into the frame it is given.
private struct VersusShipShape: Shape {
    let ship: Ship
    func path(in rect: CGRect) -> Path {
        let outline = ship.path(scale: 1)
        let bounds = outline.boundingBoxOfPath
        let fit = min(rect.width / max(bounds.width, 1), rect.height / max(bounds.height, 1))
        var transform = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: fit, y: fit)
            .translatedBy(x: -bounds.midX, y: -bounds.midY)
        return Path(outline.copy(using: &transform) ?? outline)
    }
}

/// Makes the own tile a button (with its own accessibility label); other tiles stay as they are.
private struct OwnTileButton: ViewModifier {
    let isMine: Bool
    let label: String
    let action: () -> Void

    func body(content: Content) -> some View {
        if isMine {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
        } else {
            content
        }
    }
}

/// Versus, over the scene: page 1 (name, HOST and the races near you) and page 2 (the waiting room).
struct VersusView: View {
    let session: VersusSession
    let onClose: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var nameFocused: Bool
    /// The window with all ships is open (waiting room only).
    @State private var showShips = false

    private let neon = Color(red: 0.2, green: 0.9, blue: 1.0)

    var body: some View {
        Group {
            if session.state == .racing {
                // The race itself is in the scene: nothing here, and the touches go through to the scene.
                Color.clear.allowsHitTesting(false)
            } else if session.state == .results {
                resultsPage
                    .contentShape(Rectangle())
                    .onTapGesture {}
            } else {
                ZStack {
                    Color.black.ignoresSafeArea()   // fully opaque: nothing shows through from behind

                    if session.state == .waitingRoom || session.state == .preparing {
                        waitingRoom
                    } else {
                        listPage
                    }

                    // The ship window: only in the waiting room, so it can never stay open after a state change.
                    if showShips && session.state == .waitingRoom {
                        shipWindow
                    }
                }
                .onChange(of: session.state) { _, state in
                    if state != .waitingRoom { showShips = false }
                }
                // Take every touch on this screen, so none reaches the screens behind it.
                .contentShape(Rectangle())
                .onTapGesture { nameFocused = false }
            }
        }
        .onAppear { session.open() }
        .onDisappear { session.close() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { session.appDidEnterBackground() }
            if phase == .active { session.appBecameActive() }
        }
    }

    // MARK: - Pieces

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .bold, design: .monospaced))
            .tracking(4)
            .foregroundStyle(.white)
    }

    private func smallButton(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.85))
                .padding(.vertical, 8)
                .padding(.trailing, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func neonButton(_ text: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 16, weight: .bold, design: .monospaced))
                .tracking(5)
                .foregroundStyle(neon.opacity(enabled ? 1 : 0.35))
                .padding(.horizontal, 28)
                .padding(.vertical, 9)
                .overlay(Capsule().stroke(neon.opacity(enabled ? 1 : 0.35), lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .regular, design: .monospaced))
            .tracking(3)
            .foregroundStyle(.white.opacity(0.6))
    }

    // MARK: - Page 1

    private var listPage: some View {
        VStack(spacing: 0) {
            ZStack {
                title("VERSUS")
                HStack { smallButton("CLOSE") { session.close(); onClose() }; Spacer() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 14) {
                    caption("YOUR NAME")
                    TextField("", text: Binding(get: { session.playerName }, set: { session.setName($0) }))
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(neon)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($nameFocused)
                        .onSubmit { nameFocused = false }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.35), lineWidth: 1))
                        .accessibilityLabel("Your name")
                    neonButton("HOST") { nameFocused = false; session.host() }
                        .padding(.top, 6)
                }
                .frame(maxWidth: 260, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    caption("RACES NEAR YOU")
                    racesList
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)

            Spacer(minLength: 0)

            #if DEBUG
            HStack {
                smallButton("JOIN 127.0.0.1") { session.joinDirect(address: "127.0.0.1") }
                Spacer()
            }
            .padding(.horizontal, 20)
            #endif
        }
    }

    private var racesList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let notice = session.notice {
                Text(notice)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.1))
            }
            if session.localNetworkDenied {
                Text("ALLOW LOCAL NETWORK FOR LONEWING IN SETTINGS")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white)
                smallButton("OPEN SETTINGS") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else if session.races.isEmpty {
                Text("SEARCHING... ALL PLAYERS MUST USE THE SAME WI-FI")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(session.races) { race in raceRow(race) }
                    }
                }
            }
        }
    }

    private func raceRow(_ race: VersusRace) -> some View {
        let joinable = session.canJoin(race) && !session.isJoining
        let levelTitle = GameMode(rawValue: race.level)?.title ?? "?"
        return Button { session.join(race) } label: {
            HStack {
                Text(race.hostName)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if race.version != versusProtocolVersion {
                    Text("OTHER VERSION")
                } else {
                    Text(levelTitle)
                        .foregroundStyle(.white.opacity(joinable ? 0.7 : 0.35))
                    Text("\(race.players) / \(versusMaxPlayers)")
                        .frame(minWidth: 52, alignment: .trailing)
                }
            }
            .font(.system(size: 13, weight: .bold, design: .monospaced))
            .foregroundStyle(joinable ? neon : Color.white.opacity(0.35))   // full or racing: gray
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(joinable ? neon.opacity(0.7) : .white.opacity(0.2), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!joinable)
    }

    // MARK: - Page 2

    private var waitingRoom: some View {
        VStack(spacing: 0) {
            ZStack {
                title("WAITING ROOM")
                HStack { smallButton("LEAVE") { session.leave() }; Spacer() }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            HStack(alignment: .top, spacing: 24) {
                // 8 places: 4 and 4.
                VStack(spacing: 6) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        ForEach(0..<versusMaxPlayers, id: \.self) { slot in place(slot) }
                    }
                    Text("TAP YOUR TILE TO CHANGE SHIP")
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    #if DEBUG
                    Text("LINKS \(session.linkCount) / \(session.linkTarget)")
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.4))
                    #endif
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 10) {
                    levelPicker
                    Spacer(minLength: 0)
                    startArea
                }
                .frame(width: 190)
            }
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 10)
        }
    }

    private func place(_ slot: Int) -> some View {
        let player = session.players.first { $0.slot == slot }
        let color = versusColor(slot: slot)
        // Only the own tile, only in the waiting room (not while the course is made).
        let isMine = player?.id == session.myID && session.state == .waitingRoom
        return VStack(spacing: 6) {
            if let player {
                VersusShipShape(ship: Ship(rawValue: player.ship) ?? .manta)
                    .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    .frame(width: 30, height: 24)
                    .shadow(color: color.opacity(0.7), radius: 5)
                Text(player.name)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                // Below the name: HOST, or CONNECTING until this player is connected to all the others.
                let isHostTile = player.id == session.hostID
                let connecting = !isHostTile && !session.connectedIDs.contains(player.id)
                Text(isHostTile ? "HOST" : (connecting ? "CONNECTING" : " "))
                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                    .tracking(connecting ? 1 : 2)
                    .foregroundStyle(connecting ? Color(red: 1, green: 0.55, blue: 0.1) : .white.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            } else {
                Text("—")
                    .font(.system(size: 16, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.2))
                    .frame(height: 24)
                Text("OPEN")
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.25))
                Text(" ").font(.system(size: 9))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 78)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 6).fill(isMine ? color.opacity(0.12) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(player == nil ? .white.opacity(0.12) : (isMine ? color : color.opacity(0.6)),
                    lineWidth: isMine ? 2 : 1))
        .overlay(alignment: .topTrailing) {
            if isMine {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(color)
                    .padding(5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(player.map { "\($0.name)\($0.id == session.hostID ? ", host" : "")" } ?? "Open place")
        .contentShape(Rectangle())
        .modifier(OwnTileButton(isMine: isMine, label: player.map { "\($0.name), \((Ship(rawValue: $0.ship) ?? .manta).title), change ship" } ?? "") {
            showShips = true
        })
    }

    // MARK: - Ship window

    private var shipWindow: some View {
        let mine = session.players.first { $0.id == session.myID }
        let color = versusColor(slot: mine?.slot ?? session.mySlot)
        let current = Ship(rawValue: mine?.ship ?? "") ?? Ship.selected
        return ZStack {
            Color.black.opacity(0.8)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { showShips = false }   // a tap outside the panel closes it

            VStack(spacing: 8) {
                ZStack {
                    title("SELECT SHIP")
                    HStack { smallButton("CLOSE") { showShips = false }; Spacer() }
                }
                ScrollView(.vertical, showsIndicators: false) {
                    // At most 5 columns; any number of ships.
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: min(5, Ship.allCases.count)),
                              spacing: 8) {
                        ForEach(Ship.allCases, id: \.self) { ship in shipCell(ship, color: color, selected: ship == current) }
                    }
                    .padding(2)
                }
            }
            .padding(14)
            .frame(maxWidth: 520, maxHeight: 280)
            .background(Color.black)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.35), lineWidth: 1))
            .padding(.horizontal, 28)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .onTapGesture {}   // a tap on the panel itself does nothing
        }
    }

    private func shipCell(_ ship: Ship, color: Color, selected: Bool) -> some View {
        // Read each time the window is drawn, so a new medal opens the ship at once.
        let locked = !ship.isUnlocked
        return Button {
            guard !locked else { return }
            session.selectShip(ship)
            showShips = false
        } label: {
            VStack(spacing: 5) {
                VersusShipShape(ship: ship)
                    .stroke(locked ? Color.white.opacity(0.22) : color,
                            style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                    .frame(width: 36, height: 26)
                    .shadow(color: locked ? .clear : color.opacity(0.7), radius: 4)
                Text(ship.title)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(locked ? 0.5 : 0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 6)
                .stroke(selected ? Color.white : .white.opacity(0.15), lineWidth: selected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? "\(ship.title), locked" : ship.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var levelPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            caption("LEVEL")
            if session.isHost {
                ForEach(GameMode.levels, id: \.self) { mode in
                    let open = mode.isUnlocked
                    let selected = mode == session.level
                    Button { session.selectLevel(mode) } label: {
                        HStack {
                            Text(mode.title)
                            Spacer()
                            if !open { Text("LOCKED").font(.system(size: 8, design: .monospaced)) }
                        }
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(selected ? Color.black : (open ? .white : .white.opacity(0.3)))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(selected ? neon : Color.white.opacity(0.1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!open)
                }
            } else {
                Text(session.level.title)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .tracking(3)
                    .foregroundStyle(neon)
                Text(session.level.line)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
    }

    private var startArea: some View {
        VStack(spacing: 6) {
            if let notice = session.roomNotice {
                Text(notice)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.1))
                    .multilineTextAlignment(.center)
            }
            if session.state == .preparing {
                Text("GETTING READY...")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.8))
            } else if session.isHost {
                neonButton("START", enabled: session.players.count >= 2) { session.startRace() }
                if session.players.count < 2 {
                    Text("WAITING FOR PLAYERS")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else {
                Text("WAITING FOR THE HOST")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Results

extension VersusView {
    /// The results page over the scene: the table of the race, live. Players that still fly come first.
    fileprivate var resultsPage: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            VStack(spacing: 0) {
                ZStack {
                    title(resultsTitle)
                    HStack { smallButton("LEAVE") { session.close(); onClose() }; Spacer() }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                if let notice = session.raceNotice {
                    Text(notice)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.1))
                        .padding(.top, 6)
                }
                if let winner = winnerText {
                    winner
                        .padding(.top, 6)
                }
                if let ship = session.wonShip {
                    prizeLine(ship)
                        .padding(.top, 4)
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 5) {
                        ForEach(session.rows) { row in resultRow(row) }
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 10)
                    .padding(.bottom, 8)
                }

                resultsFooter
                    .padding(.bottom, 8)
            }
        }
    }

    private var resultsTitle: String {
        session.raceOver ? "RESULTS" : "RACE IN PROGRESS"
    }

    /// The winner (or the winners that share the first place), big and in their colors.
    private var winnerText: AnyView? {
        guard session.raceOver else { return nil }
        let winners = session.rows.filter { $0.place == 1 && $0.status != .flying }
        guard !winners.isEmpty else { return nil }
        return AnyView(
            HStack(spacing: 8) {
                Text(winners.count > 1 ? "WINNERS" : "WINNER")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .tracking(3)
                    .foregroundStyle(.white.opacity(0.7))
                ForEach(winners) { row in
                    Text(playerName(row.slot))
                        .font(.system(size: 20, weight: .black, design: .monospaced))
                        .foregroundStyle(versusColor(slot: row.slot))
                        .shadow(color: versusColor(slot: row.slot).opacity(0.7), radius: 6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
        )
    }

    /// One line (it does not scroll): the outline of the ship that was won, in gold, and its name.
    private func prizeLine(_ ship: Ship) -> some View {
        let gold = Color(red: 0.96, green: 0.75, blue: 0.14)
        return HStack(spacing: 8) {
            VersusShipShape(ship: ship)
                .stroke(gold, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                .frame(width: 28, height: 18)
            Text("NEW SHIP: \(ship.title)")
                .font(.system(size: 14, weight: .black, design: .monospaced))
                .tracking(2)
                .foregroundStyle(gold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
        .onAppear { UINotificationFeedbackGenerator().notificationOccurred(.success) }   // once, when the line shows
    }

    private func playerName(_ slot: Int) -> String {
        session.racePlayers.first { $0.slot == slot }?.name ?? "PILOT"
    }

    private func resultRow(_ row: VersusResultRow) -> some View {
        let color = versusColor(slot: row.slot)
        let player = session.racePlayers.first { $0.slot == row.slot }
        return HStack(spacing: 10) {
            Text(row.status == .flying ? "" : "\(row.place)")
                .frame(width: 26, alignment: .trailing)
                .foregroundStyle(.white)
            VersusShipShape(ship: Ship(rawValue: player?.ship ?? "") ?? .manta)
                .stroke(color, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
                .frame(width: 24, height: 18)
            Text(player?.name ?? "PILOT")
                .foregroundStyle(color)
                .lineLimit(1)
            Spacer(minLength: 8)
            if row.status == .flying {
                Text("FLYING").foregroundStyle(neon)
            } else {
                let ly = lightYearsText(lightYears(Double(row.meters), session.raceLevel))
                Text("\(ly) LY" + (row.status == .finished ? " ✓" : (row.status == .gone ? " ?" : "")))
                    .foregroundStyle(.white)
                Text("HITS \(row.hits)")
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 70, alignment: .trailing)
            }
        }
        .font(.system(size: 13, weight: .bold, design: .monospaced))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .overlay(RoundedRectangle(cornerRadius: 5)
            .stroke(color.opacity(row.place == 1 && session.raceOver ? 0.9 : 0.35), lineWidth: 1))
    }

    @ViewBuilder
    private var resultsFooter: some View {
        if session.raceOver {
            if session.isHost {
                neonButton("RACE AGAIN") { session.raceAgain() }
            } else if session.hostID == nil {
                EmptyView()   // there is no host any more: only LEAVE
            } else {
                Text("WAITING FOR THE HOST")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
    }
}
