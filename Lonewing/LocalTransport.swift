import Foundation
import Network

/// The Wi-Fi transport: Bonjour to find each other, TCP to talk. Everything runs on the main queue.
/// A message is 4 bytes of length (big endian) and then JSON. Data from the network never crashes the game:
/// a length of 0 or more than 16 KB closes the connection.
@MainActor
final class LocalTransport: VersusTransport {
    static let serviceType = "_lonewing._tcp"
    static let maxMessageSize = 16 * 1024
    private static let maxConnections = 16
    /// kDNSServiceErr_PolicyDenied: the player did not allow the local network.
    private static let policyDenied: Int32 = -65570
    #if DEBUG
    static let debugPort: UInt16 = 47900
    #endif

    var onEvent: (@MainActor (VersusTransportEvent) -> Void)?

    /// One connection. `latestInFlight` is true from the moment a `.latest` message is given to the network
    /// until the network has taken it; a newer one waits in `pendingLatest` (only one).
    private final class Peer: @unchecked Sendable {   // only used on the main queue
        let id = VersusPeerID()
        let connection: NWConnection
        var buffer = Data()
        var isReady = false
        var latestInFlight = false
        var pendingLatest: Data?
        init(_ connection: NWConnection) { self.connection = connection }
    }

    private var table: [VersusPeerID: Peer] = [:]
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var advert: VersusAdvert?
    /// The Bonjour name. Without one the system uses the name of the device, which is personal data.
    private let serviceName = "Lonewing-" + UUID().uuidString.prefix(8)
    private var raceEndpoints: [String: NWEndpoint] = [:]
    private var isClosed = false

    var peers: [VersusPeerID] { table.values.filter(\.isReady).map(\.id) }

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
        #if DEBUG
        makeListener(fixedPort: true)
        #else
        makeListener()
        #endif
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
                guard self.table.count < Self.maxConnections else { connection.cancel(); return }
                self.adopt(connection)
            }
        }
        new.start(queue: .main)
    }

    // MARK: - Joining (guest)

    func join(raceID: String) {
        guard !isClosed, let endpoint = raceEndpoints[raceID] else {
            emit(.failed(.other("RACE NOT FOUND")))
            return
        }
        stopBrowsing()
        adopt(NWConnection(to: endpoint, using: Self.parameters()))
    }

    #if DEBUG
    func joinDirect(address: String) {
        guard !isClosed, let port = NWEndpoint.Port(rawValue: Self.debugPort) else { return }
        stopBrowsing()
        adopt(NWConnection(host: NWEndpoint.Host(address), port: port, using: Self.parameters()))
    }
    #endif

    // MARK: - Connections

    @discardableResult
    private func adopt(_ connection: NWConnection) -> Peer {
        let peer = Peer(connection)
        table[peer.id] = peer
        connection.stateUpdateHandler = { [weak self, weak peer] state in
            MainActor.assumeIsolated {
                guard let self, let peer, self.table[peer.id] === peer else { return }
                switch state {
                case .ready:
                    guard !peer.isReady else { return }
                    peer.isReady = true
                    self.emit(.peerConnected(peer.id))
                    self.receive(from: peer)
                case .waiting(let error):
                    if Self.isPolicyDenied(error) { self.report(error) }
                case .failed, .cancelled:
                    self.drop(peer)
                default: break
                }
            }
        }
        connection.start(queue: .main)
        return peer
    }

    /// The connection is gone (the other side left, or the network failed, or the data was wrong).
    private func drop(_ peer: Peer) {
        guard table.removeValue(forKey: peer.id) != nil else { return }
        peer.connection.forceCancel()
        if peer.isReady { emit(.peerDisconnected(peer.id)) }
    }

    func disconnect(_ id: VersusPeerID) {
        guard let peer = table.removeValue(forKey: id) else { return }
        finish(peer)
    }

    /// Closes after the data that is already given to the connection has gone out.
    private func finish(_ peer: Peer) {
        guard peer.isReady else { peer.connection.forceCancel(); return }
        let connection = peer.connection
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
        // If the network does not take it, it is cut after a second.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { connection.forceCancel() }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        onEvent = nil
        browser?.cancel(); browser = nil
        listener?.cancel(); listener = nil
        raceEndpoints = [:]
        let all = Array(table.values)
        table = [:]
        for peer in all { finish(peer) }
    }

    // MARK: - Receiving

    private func receive(from peer: Peer) {
        peer.connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self, weak peer] data, _, isComplete, error in
            MainActor.assumeIsolated {
                guard let self, let peer, self.table[peer.id] === peer else { return }
                if let data, !data.isEmpty {
                    peer.buffer.append(data)
                    guard self.drain(peer) else { return }
                }
                if error != nil || isComplete {
                    self.drop(peer)
                } else {
                    self.receive(from: peer)
                }
            }
        }
    }

    /// Hands every complete message in the buffer on. Returns false if the connection was closed.
    private func drain(_ peer: Peer) -> Bool {
        while peer.buffer.count >= 4 {
            let length = peer.buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0, length <= Self.maxMessageSize else {
                drop(peer)   // a length that cannot be right
                return false
            }
            guard peer.buffer.count >= 4 + length else { break }
            let body = Data(peer.buffer.dropFirst(4).prefix(length))
            peer.buffer = Data(peer.buffer.dropFirst(4 + length))
            emit(.received(body, from: peer.id))
            guard table[peer.id] === peer else { return false }   // the session may have closed it
        }
        return true
    }

    // MARK: - Sending

    func send(_ data: Data, to id: VersusPeerID, mode: VersusSendMode) {
        guard let peer = table[id], peer.isReady, !data.isEmpty, data.count <= Self.maxMessageSize else { return }
        var framed = Data(capacity: 4 + data.count)
        let length = UInt32(data.count)
        framed.append(contentsOf: [UInt8(length >> 24), UInt8((length >> 16) & 0xFF),
                                   UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)])
        framed.append(data)
        switch mode {
        case .reliable:
            peer.connection.send(content: framed, completion: .contentProcessed { [weak self, weak peer] error in
                MainActor.assumeIsolated {
                    if error != nil, let self, let peer { self.drop(peer) }
                }
            })
        case .latest:
            sendLatest(framed, to: peer)
        }
    }

    func send(_ data: Data, toAll mode: VersusSendMode) {
        for id in peers { send(data, to: id, mode: mode) }
    }

    /// One `.latest` message at a time goes to the network; a newer one replaces the one that waits.
    private func sendLatest(_ framed: Data, to peer: Peer) {
        guard !peer.latestInFlight else {
            peer.pendingLatest = framed
            return
        }
        peer.latestInFlight = true
        peer.connection.send(content: framed, completion: .contentProcessed { [weak self, weak peer] error in
            MainActor.assumeIsolated {
                guard let self, let peer, self.table[peer.id] === peer else { return }
                peer.latestInFlight = false
                if error != nil { self.drop(peer); return }
                if let next = peer.pendingLatest {
                    peer.pendingLatest = nil
                    self.sendLatest(next, to: peer)
                }
            }
        })
    }
}

/// The only place that says which transport the game uses.
enum VersusTransports {
    @MainActor static func makeDefault() -> any VersusTransport { LocalTransport() }
}
