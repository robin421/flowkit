import Foundation
import Network
import NIOCore
import NIOHTTP1
import NIOPosix
import NIOSSL
import XCTest
@testable import FlowCore

final class ProxyTests: XCTestCase {
    func testRewriteReplacesResponseBody() async throws {
        let origin = try await TestOrigin(body: "{\"ok\":true}")
        defer { origin.stop() }
        let proxy = try await makeProxy(rules: [
            RewriteRule(hostPattern: "127.0.0.1", responseBody: "{\"rewritten\":true}", responseContentType: "application/json"),
        ])
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/item HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n")
        XCTAssertTrue(response.contains("{\"rewritten\":true}"))
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertEqual(String(data: flow.responseOriginal?.body ?? Data(), encoding: .utf8), "{\"ok\":true}")
        XCTAssertEqual(String(data: flow.responseFinal?.body ?? Data(), encoding: .utf8), "{\"rewritten\":true}")
        XCTAssertTrue(flow.rewritten)
    }

    func testDropSkipsUpstream() async throws {
        let origin = try await TestOrigin(body: "gone")
        defer { origin.stop() }
        let proxy = try await makeProxy(
            rules: [RewriteRule(hostPattern: "127.0.0.1", breakOnRequest: true)],
            timeout: 2
        )
        defer { Task { await proxy.stop() } }
        let pending = Task { try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n") }
        let flow = try await waitFlow(proxy) { $0.phase == .waitingBreakpoint }
        let token = try XCTUnwrap(flow.breakpoint?.token)
        proxy.breakpoints.resolve(token: token, decision: .drop)
        let response = try await pending.value
        XCTAssertTrue(response.contains("503"))
        XCTAssertEqual(origin.hits, 0)
    }

    func testContinueEditsRequest() async throws {
        let origin = try await TestOrigin(body: "ok")
        defer { origin.stop() }
        let proxy = try await makeProxy(
            rules: [RewriteRule(hostPattern: "127.0.0.1", breakOnRequest: true)],
            timeout: 2
        )
        defer { Task { await proxy.stop() } }
        let pending = Task { try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n") }
        let flow = try await waitFlow(proxy) { $0.phase == .waitingBreakpoint }
        let token = try XCTUnwrap(flow.breakpoint?.token)
        var draft = try XCTUnwrap(flow.breakpoint?.draft)
        draft.headers.append(Header(name: "X-Test", value: "yes"))
        proxy.breakpoints.resolve(token: token, decision: .forward(draft))
        let response = try await pending.value
        XCTAssertTrue(response.contains("ok"))
        XCTAssertTrue(origin.lastRequest.contains("X-Test: yes") || origin.lastRequest.contains("x-test: yes"))
    }

    func testBreakpointTimeoutForwards() async throws {
        let origin = try await TestOrigin(body: "later")
        defer { origin.stop() }
        let proxy = try await makeProxy(
            rules: [RewriteRule(hostPattern: "127.0.0.1", breakOnRequest: true)],
            timeout: 0.3
        )
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n")
        XCTAssertTrue(response.contains("later"))
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertEqual(flow.breakpointNote, "断点超时，已放行")
        XCTAssertEqual(origin.hits, 1)
    }

    func testLoopbackAuthRejectsMissingPassword() async throws {
        let proxy = try await makeProxy(requireLoopbackAuth: true, password: "secret")
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://example.com/ HTTP/1.1\r\nHost: example.com\r\n\r\n")
        XCTAssertTrue(response.contains("407"))
    }

    func testPairingTokenAuthorizesAddress() async throws {
        let origin = try await TestOrigin(body: "paired")
        defer { origin.stop() }
        let proxy = try await makeProxy(requireLoopbackAuth: true, password: "secret")
        defer { Task { await proxy.stop() } }
        let get = "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n"
        let before = try await send(proxyPort: proxy.port, request: get)
        XCTAssertTrue(before.contains("407"))

        let wrong = try await send(proxyPort: proxy.port, request: "GET /flowkit/pair?token=nope HTTP/1.1\r\nHost: x\r\nAccept: application/json\r\n\r\n")
        XCTAssertTrue(wrong.hasPrefix("HTTP/1.1 401"))
        let stillLocked = try await send(proxyPort: proxy.port, request: get)
        XCTAssertTrue(stillLocked.contains("407"))

        let right = try await send(proxyPort: proxy.port, request: "GET /flowkit/pair?token=secret HTTP/1.1\r\nHost: x\r\nAccept: application/json\r\n\r\n")
        XCTAssertTrue(right.hasPrefix("HTTP/1.1 200"))
        XCTAssertTrue(right.contains("\"ok\":true"))
        let after = try await send(proxyPort: proxy.port, request: get)
        XCTAssertTrue(after.contains("paired"))

        let page = try await send(proxyPort: proxy.port, request: "GET /flowkit/pair?token=secret HTTP/1.1\r\nHost: x\r\n\r\n")
        XCTAssertTrue(page.contains("intent://pair?token=secret&host="))
        // Loopback had to prove the token here, but the Mac itself is never listed as a paired phone.
        XCTAssertEqual(proxy.phoneStatus.pairedAddresses, [])
    }

    func testProxyPhoneExpiresAfterLastConnectionCloses() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let notifications = NotificationCounter()
        let runtime = ProxyRuntime(
            hub: SessionHub(),
            breakpoints: BreakpointCenter(),
            authority: try CertificateAuthority(directory: directory),
            configuration: ProxyConfiguration(),
            onPhoneStatusChange: { _ in notifications.bump() }
        )
        let phone = "192.168.18.241"
        let start = Date()
        let window = ProxyRuntime.proxyPhoneIdleWindow

        runtime.proxyConnectionOpened(phone, now: start)
        runtime.proxyConnectionOpened(phone, now: start)
        XCTAssertEqual(runtime.phoneStatus(now: start).activeProxyPhones, [phone])
        XCTAssertEqual(notifications.count, 1, "a second connection from an active phone is not news")

        // An open connection keeps the phone active however long it lasts.
        runtime.proxyConnectionClosed(phone, now: start)
        runtime.sweepProxyPhones(now: start.addingTimeInterval(window * 3))
        XCTAssertEqual(runtime.phoneStatus(now: start.addingTimeInterval(window * 3)).activeProxyPhones, [phone])

        // The last one closes: still active inside the window, gone after it.
        let closed = start.addingTimeInterval(window * 3)
        runtime.proxyConnectionClosed(phone, now: closed)
        XCTAssertEqual(runtime.phoneStatus(now: closed.addingTimeInterval(window - 1)).activeProxyPhones, [phone])
        XCTAssertEqual(runtime.phoneStatus(now: closed.addingTimeInterval(window + 1)).activeProxyPhones, [])
        runtime.sweepProxyPhones(now: closed.addingTimeInterval(window + 1))
        XCTAssertEqual(notifications.count, 2, "the sweep tells the Mac the phone left")

        // Traffic again: the phone comes back and the Mac hears of it.
        runtime.noteProxyPhone(phone, now: closed.addingTimeInterval(window + 5))
        XCTAssertEqual(runtime.phoneStatus(now: closed.addingTimeInterval(window + 5)).activeProxyPhones, [phone])
        XCTAssertEqual(notifications.count, 3)
    }

    func testLoopbackPairingIsNotRecordedAsPhone() async throws {
        let proxy = try await makeProxy(password: "secret")
        defer { Task { await proxy.stop() } }
        let right = try await send(proxyPort: proxy.port, request: "GET /flowkit/pair?token=secret HTTP/1.1\r\nHost: x\r\nAccept: application/json\r\n\r\n")
        XCTAssertTrue(right.hasPrefix("HTTP/1.1 200"))
        XCTAssertEqual(proxy.phoneStatus.pairedAddresses, [])
        XCTAssertEqual(proxy.phoneStatus.liveViewerCount, 0)
    }

    func testReplayMarkerIsStripped() async throws {
        let origin = try await TestOrigin(body: "ok")
        defer { origin.stop() }
        let proxy = try await makeProxy()
        defer { Task { await proxy.stop() } }
        let id = UUID()
        _ = try await send(
            proxyPort: proxy.port,
            request: "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\nX-Flowkit-Replay-Of: \(id.uuidString)\r\n\r\n"
        )
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertEqual(flow.source, .replay(id))
        XCTAssertFalse(origin.lastRequest.lowercased().contains("x-flowkit-replay-of"))
    }

    func testMITMDecryptsLocalTLS() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let upstreamCA = try CertificateAuthority(directory: directory.appendingPathComponent("upstream"))
        let upstream = try await TLSOrigin(authority: upstreamCA, body: "{\"tls\":true}")
        defer { upstream.stop() }
        let proxyCA = try CertificateAuthority(directory: directory.appendingPathComponent("proxy"))
        let proxy = try await makeProxy(authority: proxyCA, extraCA: [upstreamCA.certificateDER])
        defer { Task { await proxy.stop() } }
        let body = try await mitmGet(proxyPort: proxy.port, upstreamPort: upstream.port, trustPEM: proxyCA.certificatePEM)
        XCTAssertTrue(body.contains("{\"tls\":true}"))
        let flow = try await waitFlow(proxy) { $0.scheme == "https" && $0.phase == .complete }
        XCTAssertEqual(String(data: flow.responseFinal?.body ?? Data(), encoding: .utf8), "{\"tls\":true}")
    }

    private func makeProxy(
        rules: [RewriteRule] = [],
        bypassHosts: [String] = [],
        timeout: TimeInterval = 120,
        requireLoopbackAuth: Bool = false,
        password: String = "",
        authority: CertificateAuthority? = nil,
        extraCA: [Data] = [],
        upstreamProxy: UpstreamProxy? = nil,
        vpnSummary: String? = nil
    ) async throws -> ProxyServer {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let authority = try authority ?? CertificateAuthority(directory: directory)
        return try await ProxyServer.start(
            configuration: ProxyConfiguration(
                host: "127.0.0.1",
                port: 0,
                password: password,
                requireLoopbackAuth: requireLoopbackAuth,
                breakpointTimeout: timeout,
                upstreamExtraCADer: extraCA,
                upstreamProxy: upstreamProxy,
                vpnSummary: vpnSummary
            ),
            authority: authority,
            rules: rules,
            bypassHosts: bypassHosts
        )
    }

    private func waitFlow(_ proxy: ProxyServer, where match: (Flow) -> Bool) async throws -> Flow {
        let start = Date()
        while Date().timeIntervalSince(start) < 3 {
            if let flow = proxy.hub.snapshot().first(where: match) { return flow }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTFail("没有等到会话")
        throw URLError(.timedOut)
    }

    private func send(proxyPort: Int, request: String) async throws -> String {
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(proxyPort))!, using: .tcp)
        try await ready(connection)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
        var data = Data()
        let start = Date()
        while Date().timeIntervalSince(start) < 3 {
            let chunk = try await receive(connection)
            if let chunk { data.append(chunk) } else { break }
            if data.range(of: Data([13, 10, 13, 10])) != nil, responseComplete(data) { break }
        }
        connection.cancel()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func responseComplete(_ data: Data) -> Bool {
        guard let marker = data.range(of: Data([13, 10, 13, 10])) else { return false }
        let head = String(data: data[..<marker.lowerBound], encoding: .utf8) ?? ""
        if let line = head.split(separator: "\r\n").first(where: { $0.lowercased().hasPrefix("content-length:") }) {
            let length = Int(line.split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "") ?? 0
            return data.count >= marker.upperBound + length
        }
        return true
    }

    private func ready(_ connection: NWConnection) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    connection.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error):
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            connection.start(queue: .global())
        }
    }

    private func receive(_ connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }

    private func mitmGet(proxyPort: Int, host: String = "localhost", upstreamPort: Int, trustPEM: String, proxyAuth: String? = nil) async throws -> String {
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
        defer { try? group.syncShutdownGracefully() }
        let trust = try NIOSSLCertificate(bytes: Array(trustPEM.utf8), format: .pem)
        let channel = try await ClientBootstrap(group: group).connect(host: "127.0.0.1", port: proxyPort).get()
        let collector = ByteCollector()
        try await channel.pipeline.addHandler(collector).get()
        var request = channel.allocator.buffer(capacity: 128)
        let authLine = proxyAuth.map { "Proxy-Authorization: Basic \($0)\r\n" } ?? ""
        request.writeString("CONNECT \(host):\(upstreamPort) HTTP/1.1\r\nHost: \(host):\(upstreamPort)\r\n\(authLine)\r\n")
        try await channel.writeAndFlush(request).get()
        let prefaceData = try await withTimeout(3) { try await collector.nextHeader() }
        let preface = String(data: prefaceData, encoding: .utf8) ?? ""
        XCTAssertTrue(preface.contains("200"))
        try await channel.pipeline.removeHandler(collector).get()
        var tls = TLSConfiguration.makeClientConfiguration()
        tls.trustRoots = .certificates([trust])
        tls.certificateVerification = .fullVerification
        tls.applicationProtocols = ["http/1.1"]
        let context = try NIOSSLContext(configuration: tls)
        let handler = try NIOSSLClientHandler(context: context, serverHostname: host)
        try await channel.eventLoop.submit {
            try channel.pipeline.syncOperations.addHandler(
                handler,
                position: ChannelPipeline.SynchronousOperations.Position.first
            )
        }.get()
        let responseCollector = ByteCollector()
        try await channel.pipeline.addHandler(responseCollector).get()
        var get = channel.allocator.buffer(capacity: 128)
        get.writeString("GET / HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\n\r\n")
        try await channel.writeAndFlush(get).get()
        let data = try await withTimeout(3) { try await responseCollector.untilClose() }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func withTimeout<T: Sendable>(_ seconds: Double, _ body: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await body() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw URLError(.timedOut)
            }
            let value = try await group.next()!
            group.cancelAll()
            return value
        }
    }
}

private final class ByteCollector: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    private let lock = NSLock()
    private var buffer = Data()
    private var headerWaiter: CheckedContinuation<Data, Error>?
    private var closeWaiter: CheckedContinuation<Data, Error>?
    private var closed = false

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = unwrapInboundIn(data)
        guard let bytes = incoming.readBytes(length: incoming.readableBytes) else { return }
        lock.lock()
        buffer.append(contentsOf: bytes)
        let ready = buffer.range(of: Data([13, 10, 13, 10])) != nil
        let waiter = ready ? headerWaiter : nil
        if ready { headerWaiter = nil }
        let snapshot = buffer
        lock.unlock()
        waiter?.resume(returning: snapshot)
    }

    func channelInactive(context: ChannelHandlerContext) {
        lock.lock()
        closed = true
        let close = closeWaiter
        let header = headerWaiter
        closeWaiter = nil
        headerWaiter = nil
        let snapshot = buffer
        lock.unlock()
        close?.resume(returning: snapshot)
        header?.resume(throwing: URLError(.networkConnectionLost))
    }

    func nextHeader() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if buffer.range(of: Data([13, 10, 13, 10])) != nil {
                let snapshot = buffer
                lock.unlock()
                continuation.resume(returning: snapshot)
            } else {
                headerWaiter = continuation
                lock.unlock()
            }
        }
    }

    func untilClose() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if closed {
                let snapshot = buffer
                lock.unlock()
                continuation.resume(returning: snapshot)
            } else {
                closeWaiter = continuation
                lock.unlock()
            }
        }
    }
}

private final class TestOrigin: @unchecked Sendable {
    private(set) var port = 0
    private let listener: NWListener
    private let lock = NSLock()
    private var hitCount = 0
    private var requestText = ""
    let body: String

    var hits: Int {
        lock.lock()
        defer { lock.unlock() }
        return hitCount
    }

    var lastRequest: String {
        lock.lock()
        defer { lock.unlock() }
        return requestText
    }

    init(body: String) async throws {
        self.body = body
        listener = try NWListener(using: .tcp, on: .any)
        let ready = CheckedContinuationBox()
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.resume() }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: .global())
        try await ready.wait()
        port = Int(listener.port?.rawValue ?? 0)
    }

    func stop() { listener.cancel() }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: .global())
        receive(connection, into: Data())
    }

    private func receive(_ connection: NWConnection, into accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, _, _ in
            guard let self else { return }
            var next = accumulated
            if let data { next.append(data) }
            guard next.range(of: Data([13, 10, 13, 10])) != nil else {
                self.receive(connection, into: next)
                return
            }
            self.lock.lock()
            self.hitCount += 1
            self.requestText = String(data: next, encoding: .utf8) ?? ""
            self.lock.unlock()
            let payload = Data(self.body.utf8)
            var response = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(payload.count)\r\nConnection: close\r\n\r\n".utf8)
            response.append(payload)
            connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}

private final class CheckedContinuationBox: @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, Error>?
    private var resumed = false
    private let lock = NSLock()

    func wait() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            if resumed {
                lock.unlock()
                continuation.resume()
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }

    func resume() {
        lock.lock()
        resumed = true
        let current = continuation
        continuation = nil
        lock.unlock()
        current?.resume()
    }
}

private final class TLSOrigin: @unchecked Sendable {
    let port: Int
    private let group = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private let channel: Channel

    init(authority: CertificateAuthority, host: String = "localhost", body: String) async throws {
        let leaf = try authority.leafPEM(for: host)
        let certificate = try NIOSSLCertificate(bytes: Array(leaf.certificate.utf8), format: .pem)
        let key = try NIOSSLPrivateKey(bytes: Array(leaf.privateKey.utf8), format: .pem)
        let tls = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(certificate)],
            privateKey: .privateKey(key)
        )
        let context = try NIOSSLContext(configuration: tls)
        channel = try await ServerBootstrap(group: group)
            .childChannelInitializer { channel in
                channel.eventLoop.makeCompletedFuture(withResultOf: {
                    try channel.pipeline.syncOperations.addHandlers([
                        NIOSSLServerHandler(context: context),
                        ByteToMessageHandler(HTTPRequestDecoder()),
                        HTTPResponseEncoder(),
                        FixedResponder(body: body),
                    ])
                })
            }
            .bind(host: "127.0.0.1", port: 0).get()
        port = channel.localAddress?.port ?? 0
    }

    func stop() {
        try? channel.close().wait()
        try? group.syncShutdownGracefully()
    }
}

private final class MockConnectProxy: @unchecked Sendable {
    private(set) var port = 0
    private let listener: NWListener
    private let routes: [String: Int]
    private let lock = NSLock()
    private var targets: [String] = []

    var connectTargets: [String] {
        lock.lock()
        defer { lock.unlock() }
        return targets
    }

    init(routes: [String: Int]) async throws {
        self.routes = routes
        listener = try NWListener(using: .tcp, on: .any)
        let ready = CheckedContinuationBox()
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.resume() }
        }
        listener.newConnectionHandler = { [weak self] client in
            self?.handle(client)
        }
        listener.start(queue: .global())
        try await ready.wait()
        port = Int(listener.port?.rawValue ?? 0)
    }

    func stop() { listener.cancel() }

    private func handle(_ client: NWConnection) {
        client.start(queue: .global())
        readHead(client, into: Data())
    }

    private func readHead(_ client: NWConnection, into accumulated: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, _ in
            guard let self else { return }
            var next = accumulated
            if let data { next.append(data) }
            guard let marker = next.range(of: Data([13, 10, 13, 10])) else {
                if !isComplete { self.readHead(client, into: next) }
                return
            }
            let headText = String(data: next[..<marker.lowerBound], encoding: .utf8) ?? ""
            let firstLine = headText.split(separator: "\r\n").first.map(String.init) ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2, parts[0].uppercased() == "CONNECT" else {
                client.send(content: Data("HTTP/1.1 405 Method Not Allowed\r\n\r\n".utf8), completion: .contentProcessed { _ in client.cancel() })
                return
            }
            let target = String(parts[1])
            self.lock.lock()
            self.targets.append(target)
            self.lock.unlock()
            guard let mappedPort = self.routes[target], let nwPort = NWEndpoint.Port(rawValue: UInt16(mappedPort)) else {
                client.send(content: Data("HTTP/1.1 502 Bad Gateway\r\n\r\n".utf8), completion: .contentProcessed { _ in client.cancel() })
                return
            }
            let leftover = Data(next[marker.upperBound...])
            let upstream = NWConnection(host: "127.0.0.1", port: nwPort, using: .tcp)
            upstream.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    upstream.stateUpdateHandler = nil
                    client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { _ in
                        if !leftover.isEmpty {
                            upstream.send(content: leftover, completion: .idempotent)
                        }
                        self.pipe(from: client, to: upstream)
                        self.pipe(from: upstream, to: client)
                    })
                case .failed, .cancelled:
                    upstream.stateUpdateHandler = nil
                    client.cancel()
                default:
                    break
                }
            }
            upstream.start(queue: .global())
        }
    }

    private func pipe(from source: NWConnection, to destination: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            if let data, !data.isEmpty {
                destination.send(content: data, completion: .contentProcessed { _ in
                    if isComplete || error != nil {
                        destination.cancel()
                    } else {
                        self?.pipe(from: source, to: destination)
                    }
                })
                return
            }
            if isComplete || error != nil {
                destination.cancel()
            } else {
                self?.pipe(from: source, to: destination)
            }
        }
    }
}

private final class FixedResponder: ChannelInboundHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart
    let body: String

    init(body: String) { self.body = body }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        guard case .end = unwrapInboundIn(data) else { return }
        let payload = ByteBuffer(string: body)
        var headers = HTTPHeaders()
        headers.add(name: "Content-Type", value: "application/json")
        headers.add(name: "Content-Length", value: "\(payload.readableBytes)")
        headers.add(name: "Connection", value: "close")
        let head = HTTPResponseHead(version: .http1_1, status: .ok, headers: headers)
        context.write(wrapOutboundOut(.head(head)), promise: nil)
        context.write(wrapOutboundOut(.body(.byteBuffer(payload))), promise: nil)
        context.writeAndFlush(wrapOutboundOut(.end(nil))).whenComplete { _ in
            context.close(promise: nil)
        }
    }
}

extension ProxyTests {
    func testMapLocalSkipsUpstream() async throws {
        let origin = try await TestOrigin(body: "real")
        defer { origin.stop() }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try Data("{\"mock\":1}".utf8).write(to: file)
        let proxy = try await makeProxy(rules: [
            RewriteRule(kind: .mapLocal, hostPattern: "127.0.0.1", pathPattern: "/api/*", localFilePath: file.path),
        ])
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/api/user?id=1 HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n")
        XCTAssertTrue(response.contains("{\"mock\":1}"))
        XCTAssertTrue(response.lowercased().contains("content-type: application/json"))
        XCTAssertEqual(origin.hits, 0)
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertEqual(flow.mappedNote?.hasPrefix("Map Local"), true)
    }

    func testMapRemoteRedirectsToOtherPort() async throws {
        let origin = try await TestOrigin(body: "staging")
        defer { origin.stop() }
        let proxy = try await makeProxy(rules: [
            RewriteRule(kind: .mapRemote, hostPattern: "prod.invalid", remoteScheme: "http", remoteHost: "127.0.0.1", remotePort: origin.port, remotePath: "/v2"),
        ])
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://prod.invalid/v1?x=1 HTTP/1.1\r\nHost: prod.invalid\r\n\r\n")
        XCTAssertTrue(response.contains("staging"))
        XCTAssertTrue(origin.lastRequest.hasPrefix("GET /v2?x=1 "))
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertEqual(flow.mappedNote, "Map Remote → http://127.0.0.1:\(origin.port)")
        XCTAssertNotNil(flow.timing)
    }

    func testQueryRewriteReachesUpstream() async throws {
        let origin = try await TestOrigin(body: "ok")
        defer { origin.stop() }
        let proxy = try await makeProxy(rules: [
            RewriteRule(hostPattern: "127.0.0.1", queryParamSet: [Header(name: "debug", value: "1")], queryParamRemove: ["token"]),
        ])
        defer { Task { await proxy.stop() } }
        _ = try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/q?token=abc&a=2 HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n")
        XCTAssertTrue(origin.lastRequest.hasPrefix("GET /q?a=2&debug=1 "), origin.lastRequest)
        let flow = try await waitFlow(proxy) { $0.phase == .complete }
        XCTAssertTrue(flow.rewritten)
    }

    func testResponseBodyReplacement() async throws {
        let origin = try await TestOrigin(body: "{\"vip\":false}")
        defer { origin.stop() }
        let proxy = try await makeProxy(rules: [
            RewriteRule(hostPattern: "127.0.0.1", responseBodyReplacements: [BodyReplacement(find: "\"vip\":false", replace: "\"vip\":true")]),
        ])
        defer { Task { await proxy.stop() } }
        let response = try await send(proxyPort: proxy.port, request: "GET http://127.0.0.1:\(origin.port)/ HTTP/1.1\r\nHost: 127.0.0.1:\(origin.port)\r\n\r\n")
        XCTAssertTrue(response.contains("{\"vip\":true}"))
        XCTAssertTrue(response.contains("Content-Length: 12"))
    }

    func testAuthenticatedConnectAllowsInnerHTTPSWithoutReauth() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let upstreamCA = try CertificateAuthority(directory: directory.appendingPathComponent("upstream"))
        let upstream = try await TLSOrigin(authority: upstreamCA, body: "{\"authed\":true}")
        defer { upstream.stop() }
        let proxyCA = try CertificateAuthority(directory: directory.appendingPathComponent("proxy"))
        let proxy = try await makeProxy(
            requireLoopbackAuth: true,
            password: "secret",
            authority: proxyCA,
            extraCA: [upstreamCA.certificateDER]
        )
        defer { Task { await proxy.stop() } }
        let basic = Data("flowkit:secret".utf8).base64EncodedString()
        let body = try await mitmGet(proxyPort: proxy.port, upstreamPort: upstream.port, trustPEM: proxyCA.certificatePEM, proxyAuth: basic)
        XCTAssertTrue(body.contains("{\"authed\":true}"), body)
        XCTAssertFalse(body.contains("407"), body)
    }

    func testUpstreamHTTPProxyChainsPlainAndTLSAndBypass() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let plainOrigin = try await TestOrigin(body: "via-upstream-http")
        defer { plainOrigin.stop() }
        let upstreamCA = try CertificateAuthority(directory: directory.appendingPathComponent("originCA"))
        let tlsOrigin = try await TLSOrigin(authority: upstreamCA, host: "upstream.test", body: "{\"viaUpstream\":true}")
        defer { tlsOrigin.stop() }

        // Mock external Mac VPN HTTP CONNECT proxy routing `upstream.test` to our local test origins
        let mockVPNProxy = try await MockConnectProxy(routes: [
            "upstream.test:80": plainOrigin.port,
            "upstream.test:443": tlsOrigin.port,
        ])
        defer { mockVPNProxy.stop() }

        let proxyCA = try CertificateAuthority(directory: directory.appendingPathComponent("flowkitCA"))
        let flowkit = try await makeProxy(
            authority: proxyCA,
            extraCA: [upstreamCA.certificateDER],
            upstreamProxy: UpstreamProxy(scheme: .http, host: "127.0.0.1", port: mockVPNProxy.port, bypassLocal: true)
        )
        defer { Task { await flowkit.stop() } }

        // 1. Plain HTTP routed through upstream proxy
        let plainResp = try await send(
            proxyPort: flowkit.port,
            request: "GET http://upstream.test/hello HTTP/1.1\r\nHost: upstream.test\r\n\r\n"
        )
        XCTAssertTrue(plainResp.contains("via-upstream-http"), "plainResp=\(plainResp)")

        // 2. MITM HTTPS routed through upstream proxy
        let tlsResp = try await mitmGet(proxyPort: flowkit.port, host: "upstream.test", upstreamPort: 443, trustPEM: proxyCA.certificatePEM)
        XCTAssertTrue(tlsResp.contains("{\"viaUpstream\":true}"), "tlsResp=\(tlsResp)")

        // 3. Bypass CONNECT routed through upstream proxy (client trusts originCA directly)
        flowkit.update(rules: [], bypassHosts: ["upstream.test"])
        let bypassResp = try await mitmGet(proxyPort: flowkit.port, host: "upstream.test", upstreamPort: 443, trustPEM: upstreamCA.certificatePEM)
        XCTAssertTrue(bypassResp.contains("{\"viaUpstream\":true}"), "bypassResp=\(bypassResp)")

        // Confirm all 3 connections physically traversed the upstream HTTP CONNECT proxy
        XCTAssertEqual(mockVPNProxy.connectTargets.count, 3)
        XCTAssertTrue(mockVPNProxy.connectTargets.contains("upstream.test:80"))
        XCTAssertEqual(mockVPNProxy.connectTargets.filter { $0 == "upstream.test:443" }.count, 2)
    }

    func testUpstreamProxySkipsSelfLoopAndReportsVPNSummary() async throws {
        let selfProxy = UpstreamProxy(scheme: .http, host: "127.0.0.1", port: 8899, bypassLocal: false)
        XCTAssertFalse(UpstreamClient.shouldUseUpstream(selfProxy, targetHost: "example.com", targetPort: 443, localListenPort: 8899))
        XCTAssertTrue(UpstreamClient.shouldUseUpstream(selfProxy, targetHost: "example.com", targetPort: 443, localListenPort: 8898))

        let localBypassProxy = UpstreamProxy(scheme: .socks5, host: "127.0.0.1", port: 7890, bypassLocal: true)
        XCTAssertFalse(UpstreamClient.shouldUseUpstream(localBypassProxy, targetHost: "192.168.18.1", targetPort: 80, localListenPort: 8899))
        XCTAssertFalse(UpstreamClient.shouldUseUpstream(localBypassProxy, targetHost: "localhost", targetPort: 3000, localListenPort: 8899))
        XCTAssertTrue(UpstreamClient.shouldUseUpstream(localBypassProxy, targetHost: "www.google.com", targetPort: 443, localListenPort: 8899))

        let proxy = try await makeProxy(vpnSummary: "共享电脑 TUN VPN (utun6)")
        defer { Task { await proxy.stop() } }
        let probeResp = try await send(proxyPort: proxy.port, request: "GET http://flowkit.probe/check HTTP/1.1\r\nHost: flowkit.probe\r\n\r\n")
        XCTAssertTrue(probeResp.contains("\"ok\":true"), probeResp)
        XCTAssertTrue(probeResp.contains("共享电脑 TUN VPN (utun6)"), probeResp)

        let statusResp = try await send(proxyPort: proxy.port, request: "GET /flowkit/status HTTP/1.1\r\nHost: 127.0.0.1:\(proxy.port)\r\n\r\n")
        XCTAssertTrue(statusResp.contains("\"ok\":true"), statusResp)
        XCTAssertTrue(statusResp.contains("\"proxyActive\":true"), statusResp)
        XCTAssertTrue(statusResp.contains("共享电脑 TUN VPN (utun6)"), statusResp)
    }
}

private final class NotificationCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func bump() {
        lock.lock()
        value += 1
        lock.unlock()
    }
}
