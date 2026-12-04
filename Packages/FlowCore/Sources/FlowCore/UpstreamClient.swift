import Foundation
import Network
import Security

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
        extraCADer: [Data]
    ) async throws -> UpstreamResult {
        let connection = try open(host: host, port: port, tls: tls, extraCADer: extraCADer)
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

    static func open(host: String, port: Int, tls: Bool, extraCADer: [Data]) throws -> NWConnection {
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
                }
                SecTrustSetNetworkFetchAllowed(secTrust, false)
                var error: CFError?
                complete(SecTrustEvaluateWithError(secTrust, &error))
            }, .global())
            parameters = NWParameters(tls: options)
        } else {
            parameters = .tcp
        }
        return NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: parameters)
    }

    private static func waitReady(_ connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let gate = ResumeGate()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.stateUpdateHandler = nil
                    gate.resume(continuation, result: .success(()))
                case .failed(let error):
                    connection.stateUpdateHandler = nil
                    gate.resume(continuation, result: .failure(error))
                case .cancelled:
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
