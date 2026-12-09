import Foundation
import Network
import Security

public struct UpstreamProxy: Codable, Sendable, Equatable {
    public enum Scheme: String, Codable, Sendable, CaseIterable, Identifiable {
        case http
        case socks5

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .http: return "HTTP"
            case .socks5: return "SOCKS5"
            }
        }
    }

    public var scheme: Scheme
    public var host: String
    public var port: Int
    public var username: String
    public var password: String
    public var bypassLocal: Bool

    public init(
        scheme: Scheme = .http,
        host: String,
        port: Int,
        username: String = "",
        password: String = "",
        bypassLocal: Bool = true
    ) {
        self.scheme = scheme
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.bypassLocal = bypassLocal
    }

    public var displayAddress: String {
        "\(scheme.title) \(host):\(port)"
    }
}

struct UpstreamResult {
    var status: Int
    var headers: [Header]
    var body: Data
    var bodyTruncated: Bool
    var raw: Data
    var timing: FlowTiming? = nil
}

enum UpstreamClient {
    static func send(
        host: String,
        port: Int,
        tls: Bool,
        request: Data,
        expectBody: Bool,
        extraCADer: [Data],
        upstreamProxy: UpstreamProxy? = nil,
        localListenPort: Int = 0
    ) async throws -> UpstreamResult {
        let connection = try open(
            host: host,
            port: port,
            tls: tls,
            extraCADer: extraCADer,
            upstreamProxy: upstreamProxy,
            localListenPort: localListenPort
        )
        let began = Date()
        try await connect(connection)
        let connected = Date()
        try await sendBytes(connection, request)
        let sent = Date()
        var firstByte: Date?
        var buffer = Data()
        func timing() -> FlowTiming {
            let now = Date()
            let first = firstByte ?? now
            return FlowTiming(
                connectMs: connected.timeIntervalSince(began) * 1000,
                waitMs: max(0, first.timeIntervalSince(sent) * 1000),
                receiveMs: max(0, now.timeIntervalSince(first) * 1000)
            )
        }
        while true {
            if let parsed = try HTTPCodec.tryParseResponse(buffer, expectBody: expectBody) {
                if parsed.status >= 100 && parsed.status < 200 {
                    buffer.removeFirst(parsed.consumed)
                    continue
                }
                connection.cancel()
                return UpstreamResult(
                    status: parsed.status,
                    headers: parsed.headers,
                    body: parsed.body,
                    bodyTruncated: parsed.bodyTruncated,
                    raw: parsed.raw,
                    timing: timing()
                )
            }
            guard let chunk = try await read(connection) else {
                let parsed = try HTTPCodec.finishResponse(buffer, expectBody: expectBody)
                connection.cancel()
                return UpstreamResult(
                    status: parsed.status,
                    headers: parsed.headers,
                    body: parsed.body,
                    bodyTruncated: parsed.bodyTruncated,
                    raw: parsed.raw,
                    timing: timing()
                )
            }
            if firstByte == nil, !chunk.isEmpty { firstByte = Date() }
            buffer.append(chunk)
            if buffer.count > HTTPCodec.relayLimit {
                connection.cancel()
                throw HTTPError.tooLarge
            }
        }
    }

    static func connect(_ connection: NWConnection) async throws {
        try await waitReady(connection)
    }

    static func transmit(_ connection: NWConnection, _ data: Data) async throws {
        try await UpstreamClient.sendBytes(connection, data)
    }

    static func receive(_ connection: NWConnection) async throws -> Data? {
        try await UpstreamClient.read(connection)
    }

    static func open(
        host: String,
        port: Int,
        tls: Bool,
        extraCADer: [Data],
        upstreamProxy: UpstreamProxy? = nil,
        localListenPort: Int = 0
    ) throws -> NWConnection {
        let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) ?? .https
        let parameters: NWParameters
        if tls {
            let options = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(options.securityProtocolOptions, host)
            sec_protocol_options_add_tls_application_protocol(options.securityProtocolOptions, "http/1.1")
            let certificates = extraCADer.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
            sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, trust, complete in
                let secTrust = sec_trust_copy_ref(trust).takeRetainedValue()
                if !certificates.isEmpty {
                    SecTrustSetAnchorCertificates(secTrust, certificates as CFArray)
                    SecTrustSetAnchorCertificatesOnly(secTrust, false)
                    SecTrustSetNetworkFetchAllowed(secTrust, false)
                }
                var error: CFError?
                complete(SecTrustEvaluateWithError(secTrust, &error))
            }, .global())
            parameters = NWParameters(tls: options)
        } else {
            parameters = .tcp
        }
        if let proxy = upstreamProxy,
           shouldUseUpstream(proxy, targetHost: host, targetPort: port, localListenPort: localListenPort),
           let proxyPort = NWEndpoint.Port(rawValue: UInt16(proxy.port)) {
            let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(proxy.host), port: proxyPort)
            var config: Network.ProxyConfiguration
            switch proxy.scheme {
            case .http:
                config = Network.ProxyConfiguration(httpCONNECTProxy: endpoint)
            case .socks5:
                config = Network.ProxyConfiguration(socksv5Proxy: endpoint)
            }
            if !proxy.username.isEmpty || !proxy.password.isEmpty {
                config.applyCredential(username: proxy.username, password: proxy.password)
            }
            let privacy = NWParameters.PrivacyContext(description: "FlowkitUpstream")
            privacy.proxyConfigurations = [config]
            parameters.setPrivacyContext(privacy)
        }
        return NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: parameters)
    }

    static func shouldUseUpstream(
        _ proxy: UpstreamProxy,
        targetHost: String,
        targetPort: Int,
        localListenPort: Int
    ) -> Bool {
        let proxyHost = proxy.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !proxyHost.isEmpty, (1...65535).contains(proxy.port) else { return false }
        // Prevent infinite self-proxy loop if upstream points at this Flowkit listener.
        if localListenPort > 0, proxy.port == localListenPort, isLoopbackHost(proxyHost) {
            return false
        }
        if localListenPort > 0, targetPort == localListenPort, isLoopbackHost(targetHost) {
            return false
        }
        if proxy.bypassLocal && isLocalAddress(targetHost) {
            return false
        }
        return true
    }

    static func isLoopbackHost(_ host: String) -> Bool {
        let lower = host.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).lowercased()
        return lower == "127.0.0.1" || lower == "localhost" || lower == "::1" || lower == "0.0.0.0"
    }

    static func isLocalAddress(_ host: String) -> Bool {
        let lower = host.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).lowercased()
        if isLoopbackHost(lower) { return true }
        if lower.hasSuffix(".local") || lower.hasSuffix(".lan") || lower == "flowkit.probe" { return true }
        if lower.hasPrefix("10.") || lower.hasPrefix("192.168.") || lower.hasPrefix("169.254.") { return true }
        if lower.hasPrefix("172.") {
            let parts = lower.split(separator: ".")
            if parts.count == 4, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    private static func waitReady(_ connection: NWConnection, timeoutSeconds: Double = 15) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = ResumeGate()
            let timer = DispatchSource.makeTimerSource(queue: .global())
            timer.schedule(deadline: .now() + timeoutSeconds)
            timer.setEventHandler {
                connection.stateUpdateHandler = nil
                connection.cancel()
                gate.resume(continuation, result: .failure(URLError(.timedOut)))
            }
            timer.resume()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    timer.cancel()
                    connection.stateUpdateHandler = nil
                    gate.resume(continuation, result: .success(()))
                case .waiting(let error):
                    timer.cancel()
                    connection.stateUpdateHandler = nil
                    connection.cancel()
                    gate.resume(continuation, result: .failure(error))
                case .failed(let error):
                    timer.cancel()
                    connection.stateUpdateHandler = nil
                    gate.resume(continuation, result: .failure(error))
                case .cancelled:
                    timer.cancel()
                    connection.stateUpdateHandler = nil
                    gate.resume(continuation, result: .failure(URLError(.cancelled)))
                default:
                    break
                }
            }
            connection.start(queue: .global())
        }
    }

    private static func sendBytes(_ connection: NWConnection, _ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    private static func read(_ connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                    return
                }
                if isComplete {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: Data())
            }
        }
    }
}

private final class ResumeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resume(_ continuation: CheckedContinuation<Void, Error>, result: Result<Void, Error>) {
        lock.lock()
        let should = !resumed
        resumed = true
        lock.unlock()
        guard should else { return }
        continuation.resume(with: result)
    }
}
