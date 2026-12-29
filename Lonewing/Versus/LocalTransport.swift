import Foundation
import Network

/// The Wi-Fi transport: Bonjour to find each other, TCP to talk. Everything runs on the main queue.
/// A frame is 4 bytes of length (big endian, counts the kind byte and the payload), 1 byte of kind (0 = control,
/// 1 = game data) and the payload. The first frame on every connection is a control frame with the id of the player.
/// Data from the network never crashes the game: a length of 0 or more than 16 KB closes the connection.
///
/// Each phone in a race has two listeners: the race listener (only the phone that is the host now, and it can
/// change when the host leaves; "_lonewing._tcp") and the peer listener
/// ("_lonewing-peer._tcp", service name "p-" + id) for the other players. The phone with the larger id makes the
/// connection between two phones, so there is never a double connection.
@MainActor
final class LocalTransport: VersusTransport {
    static let serviceType = "_lonewing._tcp"
    static let peerServiceType = "_lonewing-peer._tcp"
    static let maxMessageSize = 16 * 1024
    private static let maxConnections = 16
    private static let maxContactLength = 64
    private static let identifyTime = 5.0
    private static let retryTime = 2.0
    private static let kindControl: UInt8 = 0
    private static let kindGame: UInt8 = 1
    /// kDNSServiceErr_PolicyDenied: the player did not allow the local network.
    private static let policyDenied: Int32 = -65570
    #if DEBUG
    static let debugPort: UInt16 = 47900
    #endif

    var onEvent: (@MainActor (VersusTransportEvent) -> Void)?

    /// One connection. `latestInFlight` is true from the moment a `.latest` message is given to the network
    /// until the network has taken it; a newer one waits in `pendingLatest` (only one).
    private final class Conn: @unchecked Sendable {   // only used on the main queue
        enum Origin { case raceIncoming, peerIncoming, outgoing }
        let connection: NWConnection
        let origin: Origin
        /// For a connection this phone made to a known phone: the id that the other side must answer with.
        let expectedID: VersusPeerID?
        /// Known after the control frame of the other side.
        var id: VersusPeerID?
        var buffer = Data()
        var isReady = false
        var isDead = false
        var sawFirstFrame = false
        var latestInFlight = false
        var pendingLatest: Data?
        init(_ connection: NWConnection, origin: Origin, expectedID: VersusPeerID? = nil) {
            self.connection = connection
            self.origin = origin
            self.expectedID = expectedID
        }
    }

    private let myID: VersusPeerID
    /// Every live connection, also the ones that have no id yet.
    private var all: [ObjectIdentifier: Conn] = [:]
    /// The connections whose id is known.
    private var registry: [VersusPeerID: Conn] = [:]
    /// The connections this phone is making now.
    private var dialing: [VersusPeerID: Conn] = [:]
    /// The phones this phone must stay connected to (the last `connect(to:)`).
    private var wanted: [VersusPeerID: String] = [:]
    private var retryTask: Task<Void, Never>?
    private var listener: NWListener?
    private var peerListener: NWListener?
    private var browser: NWBrowser?
    private var advert: VersusAdvert?
    /// The Bonjour name of the race. Without one the system uses the name of the device, which is personal data.
    private let serviceName = "Lonewing-" + UUID().uuidString.prefix(8)
    /// The Bonjour name of the peer listener: no personal data, only the id of the player.
    private var peerServiceName: String { "p-" + myID.uuidString }
    private var raceEndpoints: [String: NWEndpoint] = [:]
    private var isClosed = false
    #if DEBUG
    /// The port of the peer listener (it is part of `localContact` in DEBUG).
    private var peerPort: UInt16 = UInt16.random(in: 49200...65000)
    /// This phone joined through 127.0.0.1, or has a guest from 127.0.0.1: the others are on this Mac too.
    private var usesLoopback = false
    #endif

    init(myID: VersusPeerID) {
        self.myID = myID
    }

    var peers: [VersusPeerID] { Array(registry.keys) }

    var localContact: String {
        #if DEBUG
        // Bonjour does not always work between simulators: the port goes with the name.
        return "\(peerServiceName)|\(peerPort)"
        #else
        return peerServiceName
        #endif
    }

    // MARK: - Parameters

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 3
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = false
        parameters.prohibitedInterfaceTypes = [.cellular]
        parameters.allowLocalEndpointReuse = true
        return parameters
    }

    private func emit(_ event: VersusTransportEvent) {
        guard !isClosed else { return }
        onEvent?(event)
    }

    private static func isPolicyDenied(_ error: NWError) -> Bool {
        if case .dns(let code) = error, code == policyDenied { return true }
        return false
    }

    private func report(_ error: NWError) {
        emit(.failed(Self.isPolicyDenied(error) ? .localNetworkDenied : .other(error.localizedDescription)))
    }

    // MARK: - Browsing (guest)

    func startBrowsing() {
        guard !isClosed, browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil),
                                using: Self.parameters())
        self.browser = browser
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                switch state {
                case .ready: self.emit(.browsingReady)
                case .waiting(let error), .failed(let error): self.report(error)
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                self.updateRaces(from: results)
            }
        }
        browser.start(queue: .main)
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
        raceEndpoints = [:]
    }

    /// Makes the list of races from the TXT records. A record with a value that is wrong is left out.
    private func updateRaces(from results: Set<NWBrowser.Result>) {
        var races: [VersusRace] = []
        var endpoints: [String: NWEndpoint] = [:]
        for result in results {
            guard case .service(let name, let type, let domain, _) = result.endpoint,
                  case .bonjour(let record) = result.metadata else { continue }
            let values = record.dictionary
            // The shown name comes from the TXT record: Bonjour can rename the service.
            guard let hostName = Self.cleanText(values["name"], limit: 16),
                  let level = Self.cleanText(values["level"], limit: 24),
                  let players = values["players"].flatMap({ Int($0) }), (0...16).contains(players),
                  let state = values["state"].flatMap({ VersusRaceState(rawValue: $0) }),
                  let version = values["v"].flatMap({ Int($0) }), (0...1000).contains(version) else { continue }
            let id = "\(name).\(type)\(domain)"
            races.append(VersusRace(id: id, hostName: hostName, level: level, players: players,
                                    state: state, version: version))
            endpoints[id] = result.endpoint
        }
        races.sort { ($0.hostName, $0.id) < ($1.hostName, $1.id) }
        raceEndpoints = endpoints
        emit(.racesChanged(races))
    }

    /// Text from the network: no control characters, at most `limit` characters, not empty.
    private static func cleanText(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let cleaned = String(text.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 }.prefix(limit))
        return cleaned.isEmpty ? nil : cleaned
    }

    // MARK: - Hosting

    func startHosting(_ advert: VersusAdvert) {
        guard !isClosed else { return }
        stopBrowsing()
        self.advert = advert
        startPeerListener()
        #if DEBUG
        makeListener(fixedPort: true)
        #else
        makeListener()
        #endif
    }

    func stopHosting() {
        listener?.cancel()
        listener = nil
        advert = nil
    }

    func updateAdvert(_ advert: VersusAdvert) {
        guard advert != self.advert else { return }
        self.advert = advert
        guard let listener else { return }
        listener.service = makeService(advert, name: serviceName)
    }

    private func makeService(_ advert: VersusAdvert, name: String?) -> NWListener.Service {
        var record = NWTXTRecord()
        record["name"] = advert.hostName
        record["level"] = advert.level
        record["players"] = String(advert.players)
        record["state"] = advert.state.rawValue
        record["v"] = String(advert.version)
        return NWListener.Service(name: name, type: Self.serviceType, domain: nil, txtRecord: record)
    }

    #if DEBUG
    /// DEBUG: the fixed port 47900 (for JOIN 127.0.0.1); if it is in use, any free port.
    private func makeListener(fixedPort: Bool) {
        do {
            let new: NWListener
            if fixedPort, let port = NWEndpoint.Port(rawValue: Self.debugPort) {
                new = try NWListener(using: Self.parameters(), on: port)
            } else {
                new = try NWListener(using: Self.parameters())
            }
            attach(new, usedFixedPort: fixedPort)
        } catch {
            if fixedPort { makeListener(fixedPort: false) } else { emit(.failed(.other(error.localizedDescription))) }
        }
    }
    #else
    private func makeListener() {
        do {
            attach(try NWListener(using: Self.parameters()), usedFixedPort: false)
        } catch {
            emit(.failed(.other(error.localizedDescription)))
        }
    }
    #endif

    private func attach(_ new: NWListener, usedFixedPort: Bool) {
        listener?.cancel()
        listener = new
        if let advert { new.service = makeService(advert, name: serviceName) }
        new.stateUpdateHandler = { [weak self, weak new] state in
            MainActor.assumeIsolated {
                guard let self, let new, self.listener === new else { return }
                switch state {
                case .ready:
                    self.emit(.hostingReady)
                case .waiting(let error):
                    if Self.isPolicyDenied(error) { self.report(error) }
                case .failed(let error):
                    #if DEBUG
                    if usedFixedPort, !Self.isPolicyDenied(error) {   // the port is in use: any free port
                        self.makeListener(fixedPort: false)
                        return
                    }
                    #endif
                    self.report(error)
                default: break
                }
            }
        }
        new.newConnectionHandler = { [weak self, weak new] connection in
            MainActor.assumeIsolated {
                guard let self, let new, self.listener === new else { connection.cancel(); return }
                // Not more connections than the game can ever use.
                guard self.all.count < Self.maxConnections else { connection.cancel(); return }
                #if DEBUG
                if case .hostPort(let host, _) = connection.endpoint, Self.isLoopback("\(host)") { self.usesLoopback = true }
                #endif
                self.track(Conn(connection, origin: .raceIncoming))
            }
        }
        new.start(queue: .main)
    }

    #if DEBUG
    private static func isLoopback(_ host: String) -> Bool {
        let name = host.split(separator: "%").first.map(String.init) ?? host
        return name == "::1" || name.hasPrefix("127.") || name.contains("127.0.0.1")
    }
    #endif

    // MARK: - Joining (guest)

    func join(raceID: String) {
        guard !isClosed, let endpoint = raceEndpoints[raceID] else {
            emit(.failed(.other("RACE NOT FOUND")))
            return
        }
        stopBrowsing()
        startPeerListener()
        track(Conn(NWConnection(to: endpoint, using: Self.parameters()), origin: .outgoing))
    }

    #if DEBUG
    func joinDirect(address: String) {
        guard !isClosed, let port = NWEndpoint.Port(rawValue: Self.debugPort) else { return }
        stopBrowsing()
        usesLoopback = true
        startPeerListener()
        track(Conn(NWConnection(host: NWEndpoint.Host(address), port: port, using: Self.parameters()), origin: .outgoing))
    }
    #endif

    // MARK: - The peer listener (every player)

    /// The second listener, for the other players. No TXT record: nothing but the name of the service.
    private func startPeerListener() {
        guard !isClosed, peerListener == nil else { return }
        makePeerListener(attempt: 0)
    }

    private func makePeerListener(attempt: Int) {
        do {
            let new: NWListener
            #if DEBUG
            // Any free port; it is part of the contact, so it is chosen here. If it is in use, another one.
            if attempt > 0 { peerPort = UInt16.random(in: 49200...65000) }
            guard let port = NWEndpoint.Port(rawValue: peerPort) else { return }
            new = try NWListener(using: Self.parameters(), on: port)
            #else
            new = try NWListener(using: Self.parameters())
            #endif
            new.service = NWListener.Service(name: peerServiceName, type: Self.peerServiceType)
            peerListener?.cancel()
            peerListener = new
            new.stateUpdateHandler = { [weak self, weak new] state in
                MainActor.assumeIsolated {
                    guard let self, let new, self.peerListener === new else { return }
                    switch state {
                    case .waiting(let error):
                        if Self.isPolicyDenied(error) { self.report(error) }
                    case .failed(let error):
                        #if DEBUG
                        if attempt < 10, !Self.isPolicyDenied(error) {
                            self.makePeerListener(attempt: attempt + 1)
                            return
                        }
                        #endif
                        self.report(error)
                    default: break
                    }
                }
            }
            new.newConnectionHandler = { [weak self, weak new] connection in
                MainActor.assumeIsolated {
                    guard let self, let new, self.peerListener === new,
                          self.all.count < Self.maxConnections else { connection.cancel(); return }
                    self.track(Conn(connection, origin: .peerIncoming))
                }
            }
            new.start(queue: .main)
        } catch {
            emit(.failed(.other(error.localizedDescription)))
        }
    }

    // MARK: - The mesh

    func connect(to contacts: [VersusContact]) {
        guard !isClosed else { return }
        var list: [VersusPeerID: String] = [:]
        for contact in contacts where contact.id != myID {
            list[contact.id] = contact.contact
        }
        wanted = list
        redial()
        if retryTask == nil, !wanted.isEmpty {
            retryTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.retryTime))
                    guard let self, !Task.isCancelled else { return }
                    self.redial()
                }
            }
        }
    }

    /// The phone with the larger id makes the connection; the other one waits.
    private func redial() {
        for (id, contact) in wanted where myID.uuidString > id.uuidString {
            dial(id, contact: contact)
        }
    }

    private func dial(_ id: VersusPeerID, contact: String) {
        guard !isClosed, registry[id] == nil, dialing[id] == nil, all.count < Self.maxConnections,
              let target = Self.parseContact(contact) else { return }
        var endpoint = NWEndpoint.service(name: target.name, type: Self.peerServiceType, domain: "local", interface: nil)
        #if DEBUG
        if usesLoopback, let raw = target.port, let port = NWEndpoint.Port(rawValue: raw) {
            endpoint = .hostPort(host: "127.0.0.1", port: port)
        }
        #endif
        let conn = Conn(NWConnection(to: endpoint, using: Self.parameters()), origin: .outgoing, expectedID: id)
        dialing[id] = conn
        track(conn)
    }

    /// A contact from the network: at most 64 characters, no control characters. In DEBUG it can end with "|port".
    private static func parseContact(_ contact: String) -> (name: String, port: UInt16?)? {
        guard !contact.isEmpty, contact.count <= maxContactLength,
              contact.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value != 127 }) else { return nil }
        let parts = contact.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
        guard let name = parts.first, !name.isEmpty else { return nil }
        let port = parts.count > 1 ? UInt16(parts[1]) : nil
        return (String(name), port)
    }

    // MARK: - Connections

    /// Starts a connection and keeps it. It has 5 seconds to say who it is.
    private func track(_ conn: Conn) {
        all[ObjectIdentifier(conn)] = conn
        if let id = conn.expectedID { dialing[id] = conn }
        conn.connection.stateUpdateHandler = { [weak self, weak conn] state in
            MainActor.assumeIsolated {
                guard let self, let conn, !conn.isDead else { return }
                switch state {
                case .ready:
                    guard !conn.isReady else { return }
                    conn.isReady = true
                    // A race listener waits for the first frame: an old game must get its answer first.
                    if conn.origin != .raceIncoming { self.sendControl(on: conn) }
                    self.receive(from: conn)
                case .waiting(let error):
                    if Self.isPolicyDenied(error) { self.report(error) }
                case .failed, .cancelled:
                    self.drop(conn)
                default: break
                }
            }
        }
        conn.connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.identifyTime) { [weak self, weak conn] in
            MainActor.assumeIsolated {
                guard let self, let conn, !conn.isDead, conn.id == nil else { return }
                self.drop(conn)   // no id in time
            }
        }
    }

    /// Takes the connection out of every table and cancels it. Returns whether it was the one of its peer.
    @discardableResult
    private func retire(_ conn: Conn) -> Bool {
        guard !conn.isDead else { return false }
        conn.isDead = true
        all[ObjectIdentifier(conn)] = nil
        if let id = conn.expectedID, dialing[id] === conn { dialing[id] = nil }
        if let id = conn.id, registry[id] === conn {
            registry[id] = nil
            return true
        }
        return false
    }

    /// The connection is gone (the other side left, or the network failed, or the data was wrong).
    private func drop(_ conn: Conn) {
        let id = conn.id
        let wasPeer = retire(conn)
        conn.connection.forceCancel()
        if wasPeer, let id { emit(.peerDisconnected(id)) }
    }

    func disconnect(_ id: VersusPeerID) {
        guard let conn = registry[id] else { return }
        retire(conn)
        finish(conn)
    }

    /// Closes after the data that is already given to the connection has gone out.
    private func finish(_ conn: Conn) {
        guard conn.isReady else { conn.connection.forceCancel(); return }
        let connection = conn.connection
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
        // If the network does not take it, it is cut after a second.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { connection.forceCancel() }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        onEvent = nil
        retryTask?.cancel(); retryTask = nil
        browser?.cancel(); browser = nil
        listener?.cancel(); listener = nil
        peerListener?.cancel(); peerListener = nil
        raceEndpoints = [:]
        wanted = [:]
        let live = Array(all.values)
        for conn in live { retire(conn) }
        registry = [:]
        dialing = [:]
        for conn in live { finish(conn) }
    }

    /// The other side has told its id. A second connection with the same id replaces the old one, without an event.
    private func identify(_ conn: Conn, as id: VersusPeerID) {
        conn.id = id
        if conn.origin == .raceIncoming { sendControl(on: conn) }
        if let old = registry[id], old !== conn {
            registry[id] = conn
            if old.expectedID == id, dialing[id] === old { dialing[id] = nil }
            old.isDead = true
            all[ObjectIdentifier(old)] = nil
            old.connection.forceCancel()
            return
        }
        registry[id] = conn
        if dialing[id] === conn { dialing[id] = nil }
        emit(.peerConnected(id))
    }

    // MARK: - Receiving

    private func receive(from conn: Conn) {
        conn.connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self, weak conn] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, let conn, !conn.isDead else { return }
                if let data, !data.isEmpty {
                    conn.buffer.append(data)
                    guard self.drain(conn) else { return }
                }
                if error != nil || isComplete {
                    self.drop(conn)
                } else {
                    self.receive(from: conn)
                }
            }
        }
    }

    /// Handles every complete frame in the buffer. Returns false if the connection was closed.
    private func drain(_ conn: Conn) -> Bool {
        while conn.buffer.count >= 4 {
            let length = conn.buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0, length <= Self.maxMessageSize else {
                drop(conn)   // a length that cannot be right
                return false
            }
            guard conn.buffer.count >= 4 + length else { break }
            let body = Data(conn.buffer.dropFirst(4).prefix(length))
            conn.buffer = Data(conn.buffer.dropFirst(4 + length))
            guard handle(frame: body, on: conn), !conn.isDead else { return false }
        }
        return true
    }

    private func handle(frame body: Data, on conn: Conn) -> Bool {
        defer { conn.sawFirstFrame = true }
        // An old version of the game starts with "{" (JSON) and does not know frames: it gets its answer and goes.
        if conn.origin == .raceIncoming, !conn.sawFirstFrame, body.first == UInt8(ascii: "{") {
            refuseOldGame(conn)
            return false
        }
        guard let kind = body.first else { drop(conn); return false }
        let payload = Data(body.dropFirst())
        guard let id = conn.id else {
            // The first frame must be the id, from the phone that was meant (if this phone knew it).
            guard kind == Self.kindControl, let text = String(data: payload, encoding: .utf8),
                  text.count == 36, let id = UUID(uuidString: text), id != myID,
                  conn.expectedID == nil || conn.expectedID == id else {
                drop(conn)
                return false
            }
            identify(conn, as: id)
            return !conn.isDead
        }
        if kind == Self.kindGame, !payload.isEmpty {
            emit(.received(payload, from: id))
        }
        return true
    }

    /// {"refused":{"_0":"version"}} in the old format (4 bytes of length and JSON), so the old game shows UPDATE THE GAME.
    private func refuseOldGame(_ conn: Conn) {
        retire(conn)
        let answer = Data(#"{"refused":{"_0":"version"}}"#.utf8)
        var framed = Self.header(length: answer.count)
        framed.append(answer)
        let connection = conn.connection
        connection.send(content: framed, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { connection.forceCancel() }
    }

    // MARK: - Sending

    private static func header(length: Int) -> Data {
        let value = UInt32(length)
        return Data([UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)])
    }

    private static func frame(kind: UInt8, _ payload: Data) -> Data {
        var framed = header(length: payload.count + 1)
        framed.append(kind)
        framed.append(payload)
        return framed
    }

    /// The first message on a connection: the id of this player.
    private func sendControl(on conn: Conn) {
        guard conn.isReady, !conn.isDead else { return }
        conn.connection.send(content: Self.frame(kind: Self.kindControl, Data(myID.uuidString.utf8)),
                             completion: .contentProcessed { [weak self, weak conn] error in
            MainActor.assumeIsolated {
                if error != nil, let self, let conn { self.drop(conn) }
            }
        })
    }

    func send(_ data: Data, to id: VersusPeerID, mode: VersusSendMode) {
        guard let conn = registry[id], !data.isEmpty, data.count + 1 <= Self.maxMessageSize else { return }
        let framed = Self.frame(kind: Self.kindGame, data)
        switch mode {
        case .reliable:
            conn.connection.send(content: framed, completion: .contentProcessed { [weak self, weak conn] error in
                MainActor.assumeIsolated {
                    if error != nil, let self, let conn { self.drop(conn) }
                }
            })
        case .latest:
            sendLatest(framed, to: conn)
        }
    }

    func send(_ data: Data, toAll mode: VersusSendMode) {
        for id in peers { send(data, to: id, mode: mode) }
    }

    /// One `.latest` message at a time goes to the network; a newer one replaces the one that waits.
    private func sendLatest(_ framed: Data, to conn: Conn) {
        guard !conn.latestInFlight else {
            conn.pendingLatest = framed
            return
        }
        conn.latestInFlight = true
        conn.connection.send(content: framed, completion: .contentProcessed { [weak self, weak conn] error in
            MainActor.assumeIsolated {
                guard let self, let conn, !conn.isDead else { return }
                conn.latestInFlight = false
                if error != nil { self.drop(conn); return }
                if let next = conn.pendingLatest {
                    conn.pendingLatest = nil
                    self.sendLatest(next, to: conn)
                }
            }
        })
    }
}

/// The only place that says which transport the game uses.
enum VersusTransports {
    @MainActor static func makeDefault(myID: VersusPeerID) -> any VersusTransport { LocalTransport(myID: myID) }
}
