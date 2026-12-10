import Foundation
import NIOCore
import NIOPosix
import NIOSSL
import Network
import os

public struct ProxyConfiguration: Sendable, Equatable {
    public var host: String
    public var port: Int
    public var username: String
    public var password: String
    public var requireLoopbackAuth: Bool
    public var advertiseBonjour: Bool
    public var breakpointTimeout: TimeInterval
    public var upstreamExtraCADer: [Data]
    public var upstreamProxy: UpstreamProxy?
    public var vpnSummary: String?

    public init(
        host: String = "127.0.0.1",
        port: Int = 8899,
        username: String = "flowkit",
        password: String = "",
        requireLoopbackAuth: Bool = false,
        advertiseBonjour: Bool = false,
        breakpointTimeout: TimeInterval = 120,
        upstreamExtraCADer: [Data] = [],
        upstreamProxy: UpstreamProxy? = nil,
        vpnSummary: String? = nil
    ) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
        self.requireLoopbackAuth = requireLoopbackAuth
        self.advertiseBonjour = advertiseBonjour
        self.breakpointTimeout = breakpointTimeout
        self.upstreamExtraCADer = upstreamExtraCADer
        self.upstreamProxy = upstreamProxy
        self.vpnSummary = vpnSummary
    }
}

public struct PhoneConnectionSnapshot: Sendable, Equatable {
    public var pairedAddresses: [String]
    public var activeProxyPhones: [String]
    public var liveViewerCount: Int

    public init(pairedAddresses: [String] = [], activeProxyPhones: [String] = [], liveViewerCount: Int = 0) {
        self.pairedAddresses = pairedAddresses
        self.activeProxyPhones = activeProxyPhones
        self.liveViewerCount = liveViewerCount
    }
}

public final class ProxyServer: @unchecked Sendable {
    public let port: Int
    public let hub: SessionHub
    public let breakpoints: BreakpointCenter
    public let configuration: ProxyConfiguration

    private let group: MultiThreadedEventLoopGroup
    private let channel: Channel
    private let runtime: ProxyRuntime
    private let advertiser: BonjourAdvertiser?
    private let phoneSweep: RepeatedTask

    public static func start(
        configuration: ProxyConfiguration,
        authority: CertificateAuthority,
        rules: [RewriteRule] = [],
        bypassHosts: [String] = [],
        initialPairedAddresses: Set<String> = [],
        onPhoneStatusChange: (@Sendable (PhoneConnectionSnapshot) -> Void)? = nil
    ) async throws -> ProxyServer {
        let hub = SessionHub()
        let breakpoints = BreakpointCenter()
        let runtime = ProxyRuntime(
            hub: hub,
            breakpoints: breakpoints,
            authority: authority,
            configuration: configuration,
            initialPairedAddresses: initialPairedAddresses,
            onPhoneStatusChange: onPhoneStatusChange
        )
        runtime.update(rules: rules, bypassHosts: bypassHosts)
        hub.setSocketObserver { _ in
            runtime.notifyPhoneStatus()
        }
        let group = MultiThreadedEventLoopGroup(numberOfThreads: 2)
        let bootstrap = ServerBootstrap(group: group)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelOption(ChannelOptions.socketOption(.tcp_nodelay), value: 1)
            .childChannelInitializer { channel in
                channel.pipeline.addHandler(SessionHandler(runtime: runtime))
            }
        let bound = try await bootstrap.bind(host: configuration.host, port: configuration.port).get()
        let port = bound.localAddress?.port ?? configuration.port
        runtime.setListenPort(port)
        let advertiser = BonjourAdvertiser()
        if configuration.advertiseBonjour {
            advertiser.start(port: port)
        }
        let phoneSweep = group.next().scheduleRepeatedTask(initialDelay: .seconds(5), delay: .seconds(5)) { _ in
            runtime.sweepProxyPhones()
        }
        return ProxyServer(
            port: port,
            hub: hub,
            breakpoints: breakpoints,
            configuration: configuration,
            group: group,
            channel: bound,
            runtime: runtime,
            advertiser: configuration.advertiseBonjour ? advertiser : nil,
            phoneSweep: phoneSweep
        )
    }

    private init(
        port: Int,
        hub: SessionHub,
        breakpoints: BreakpointCenter,
        configuration: ProxyConfiguration,
        group: MultiThreadedEventLoopGroup,
        channel: Channel,
        runtime: ProxyRuntime,
        advertiser: BonjourAdvertiser?,
        phoneSweep: RepeatedTask
    ) {
        self.port = port
        self.hub = hub
        self.breakpoints = breakpoints
        self.configuration = configuration
        self.group = group
        self.channel = channel
        self.runtime = runtime
        self.advertiser = advertiser
        self.phoneSweep = phoneSweep
    }

    public func update(rules: [RewriteRule], bypassHosts: [String]) {
        runtime.update(rules: rules, bypassHosts: bypassHosts)
    }

    public func update(upstreamProxy: UpstreamProxy?, vpnSummary: String?) {
        runtime.update(upstreamProxy: upstreamProxy, vpnSummary: vpnSummary)
    }

    public func update(qxBundles: [QXRuleBundle], policyMapping: QXPolicyMapping = QXPolicyMapping()) {
        runtime.update(qxBundles: qxBundles, policyMapping: policyMapping)
    }

    public func stop() async {
        phoneSweep.cancel()
        advertiser?.stop()
        try? await channel.close()
        try? await group.shutdownGracefully()
    }

    public var phoneGuide: PhoneGuide {
        PhoneGuide(
            lanAddress: LANAddress.primaryIPv4(),
            port: port,
            username: configuration.username
        )
    }

    public var phoneStatus: PhoneConnectionSnapshot {
        runtime.phoneStatus()
    }
}

struct ProxyPhoneActivity: Sendable {
    /// Proxy connections from this phone open now.
    var open = 0
    /// When a connection from this phone last opened or closed, or a probe arrived.
    var lastSeen: Date

    func isActive(at now: Date, window: TimeInterval) -> Bool {
        open > 0 || now.timeIntervalSince(lastSeen) < window
    }
}

final class ProxyRuntime: @unchecked Sendable {
    let hub: SessionHub
    let breakpoints: BreakpointCenter
    let authority: CertificateAuthority
    let configuration: ProxyConfiguration
    private let rules = OSAllocatedUnfairLock(initialState: [RewriteRule]())
    private let bypass = OSAllocatedUnfairLock(initialState: [String]())
    private let qxBundlesState = OSAllocatedUnfairLock(initialState: ([QXRuleBundle](), QXPolicyMapping()))
    private let upstreamProxyState: OSAllocatedUnfairLock<UpstreamProxy?>
    private let vpnSummaryState: OSAllocatedUnfairLock<String?>
    private let listenPort = OSAllocatedUnfairLock(initialState: 0)
    /// Phone addresses that proved the pairing token; their proxy requests skip Basic auth.
    private let paired: OSAllocatedUnfairLock<Set<String>>
    /// Non-loopback phone addresses whose proxy traffic or probe actually reached Flowkit. A phone stays
    /// active while one of its proxy connections is open and for `proxyPhoneIdleWindow` after the last one,
    /// so turning off the phone's Wi‑Fi proxy clears it instead of showing "capturing" until a restart.
    private let proxyPhones = OSAllocatedUnfairLock(initialState: [String: ProxyPhoneActivity]())
    static let proxyPhoneIdleWindow: TimeInterval = 60
    private let onPhoneStatusChange: (@Sendable (PhoneConnectionSnapshot) -> Void)?

    init(
        hub: SessionHub,
        breakpoints: BreakpointCenter,
        authority: CertificateAuthority,
        configuration: ProxyConfiguration,
        initialPairedAddresses: Set<String> = [],
        onPhoneStatusChange: (@Sendable (PhoneConnectionSnapshot) -> Void)? = nil
    ) {
        self.hub = hub
        self.breakpoints = breakpoints
        self.authority = authority
        self.configuration = configuration
        self.upstreamProxyState = OSAllocatedUnfairLock(initialState: configuration.upstreamProxy)
        self.vpnSummaryState = OSAllocatedUnfairLock(initialState: configuration.vpnSummary)
        self.paired = OSAllocatedUnfairLock(initialState: initialPairedAddresses)
        self.onPhoneStatusChange = onPhoneStatusChange
    }

    func update(rules: [RewriteRule], bypassHosts: [String]) {
        self.rules.withLock { $0 = rules }
        bypass.withLock { $0 = bypassHosts }
    }

    func update(upstreamProxy: UpstreamProxy?, vpnSummary: String?) {
        upstreamProxyState.withLock { $0 = upstreamProxy }
        vpnSummaryState.withLock { $0 = vpnSummary }
    }

    func update(qxBundles: [QXRuleBundle], policyMapping: QXPolicyMapping) {
        qxBundlesState.withLock { $0 = (qxBundles, policyMapping) }
    }

    func qxBundle(id: UUID) -> (QXRuleBundle, QXPolicyMapping)? {
        qxBundlesState.withLock { state in
            guard let found = state.0.first(where: { $0.id == id }) else { return nil }
            return (found, state.1)
        }
    }

    func allQXBundles() -> ([QXRuleBundle], QXPolicyMapping) {
        qxBundlesState.withLock { $0 }
    }

    func currentUpstreamProxy() -> UpstreamProxy? {
        upstreamProxyState.withLock { $0 }
    }

    func currentVPNSummary() -> String? {
        vpnSummaryState.withLock { $0 }
    }

    func pair(_ address: String) {
        let inserted = paired.withLock { $0.insert(address).inserted }
        if inserted { notifyPhoneStatus() }
    }

    func isPaired(_ address: String) -> Bool {
        paired.withLock { $0.contains(address) }
    }

    /// A one-off sign of the phone that holds no connection open, such as the proxy probe.
    func noteProxyPhone(_ address: String, now: Date = Date()) {
        updateProxyPhone(address, now: now) { _ in }
    }

    func proxyConnectionOpened(_ address: String, now: Date = Date()) {
        updateProxyPhone(address, now: now) { $0.open += 1 }
    }

    func proxyConnectionClosed(_ address: String, now: Date = Date()) {
        proxyPhones.withLock { phones in
            guard var activity = phones[address] else { return }
            activity.open = max(0, activity.open - 1)
            activity.lastSeen = now
            phones[address] = activity
        }
    }

    /// Forgets phones idle past the window. Runs every few seconds while the proxy listens.
    func sweepProxyPhones(now: Date = Date()) {
        let removed = proxyPhones.withLock { phones -> Bool in
            let before = phones.count
            phones = phones.filter { $0.value.isActive(at: now, window: Self.proxyPhoneIdleWindow) }
            return phones.count != before
        }
        if removed { notifyPhoneStatus() }
    }

    private func updateProxyPhone(_ address: String, now: Date, _ change: (inout ProxyPhoneActivity) -> Void) {
        let becameActive = proxyPhones.withLock { phones -> Bool in
            var activity = phones[address] ?? ProxyPhoneActivity(lastSeen: now)
            let wasActive = phones[address] != nil && activity.isActive(at: now, window: Self.proxyPhoneIdleWindow)
            change(&activity)
            activity.lastSeen = now
            phones[address] = activity
            return !wasActive
        }
        if becameActive { notifyPhoneStatus() }
    }

    func phoneStatus(now: Date = Date()) -> PhoneConnectionSnapshot {
        PhoneConnectionSnapshot(
            // The Mac itself is never a paired phone, even when loopback had to prove the token.
            pairedAddresses: paired.withLock { $0.filter { !LANAddress.isLoopback($0) }.sorted() },
            activeProxyPhones: proxyPhones.withLock { phones in
                phones.filter { $0.value.isActive(at: now, window: Self.proxyPhoneIdleWindow) }.keys.sorted()
            },
            liveViewerCount: hub.socketCount
        )
    }

    func notifyPhoneStatus() {
        onPhoneStatusChange?(phoneStatus())
    }

    func setListenPort(_ port: Int) {
        listenPort.withLock { $0 = port }
    }

    func currentListenPort() -> Int {
        listenPort.withLock { $0 }
    }

    func currentRules() -> [RewriteRule] { rules.withLock { $0 } }
    func currentBypass() -> [String] { bypass.withLock { $0 } }

    func exchange(_ request: ForwardRequest) async -> SessionAction {
        if request.websocket {
            return await tunnelWebSocket(request)
        }
        var fullBody = request.body
        let (storedBody, storedTruncated) = clip(fullBody)
        let original = HTTPMessage(headers: request.headers, body: storedBody, bodyTruncated: storedTruncated)
        var working = HTTPMessage(headers: request.headers, body: fullBody, bodyTruncated: false)
        let rules = currentRules()
        let requestScheme = request.tls ? "https" : "http"
        let defaultPort = request.tls ? 443 : 80
        let fullURL = "\(requestScheme)://\(request.host)\(request.port == defaultPort ? "" : ":\(request.port)")\(request.path.isEmpty ? "/" : request.path)"
        let requestOutcome = RuleEngine.apply(
            rules: rules,
            target: .request,
            method: request.method,
            host: request.host,
            path: request.path,
            url: fullURL,
            requestHeaders: working.headers,
            requestBody: fullBody,
            message: working
        )
        working = requestOutcome.message
        if requestOutcome.changed {
            fullBody = working.body
        }
        var rewritten = requestOutcome.changed
        var matchedBundleIDs = requestOutcome.matchedBundleIDs
        var note: String? = requestOutcome.scriptNote
        let source = request.source
        var targetPath = requestOutcome.path

        var flow = newFlow(request, original: original, finalHeaders: working.headers, finalBody: clip(fullBody).0, truncated: clip(fullBody).1, rewritten: rewritten, source: source)
        if requestOutcome.shouldBreak {
            let token = UUID()
            let draft = HTTPMessage(headers: working.headers, body: clip(fullBody).0, bodyTruncated: clip(fullBody).1)
            flow.phase = .waitingBreakpoint
            flow.breakpoint = FlowBreakpoint(token: token, phase: .request, draft: draft)
            hub.upsert(flow)
            let decision = await breakpoints.pause(token: token, timeout: configuration.breakpointTimeout)
            switch decision {
            case .drop:
                return dropped(flow, phase: .request)
            case .timeout:
                note = "断点超时，已放行"
                flow.breakpoint = nil
            case .forward(let edited):
                working.headers = edited.headers
                if edited.body != draft.body {
                    fullBody = edited.body
                    working.body = edited.body
                }
                rewritten = rewritten || edited != draft
                flow.breakpoint = nil
            }
        }

        let route = RuleEngine.route(
            rules: rules,
            method: request.method,
            scheme: request.tls ? "https" : "http",
            host: request.host,
            port: request.port,
            path: targetPath
        )
        var upstreamHost = request.host
        var upstreamPort = request.port
        var upstreamTLS = request.tls
        switch route {
        case .local(let message, let mapNote, let matchedBundleID):
            if let matchedBundleID, !matchedBundleIDs.contains(matchedBundleID) {
                matchedBundleIDs.append(matchedBundleID)
            }
            return finishLocal(
                flow: flow,
                request: working,
                fullBody: fullBody,
                path: targetPath,
                fullURL: fullURL,
                rewritten: rewritten,
                note: note,
                message: message,
                mapNote: mapNote,
                matchedBundleIDs: matchedBundleIDs,
                rules: rules,
                method: request.method,
                host: request.host
            )
        case .upstream(let scheme, let host, let port, let path, let mapNote):
            if let mapNote {
                upstreamHost = host
                upstreamPort = port
                upstreamTLS = scheme == "https"
                targetPath = path
                flow.mappedNote = mapNote
            }
        }
        if targetPath != request.path {
            flow.path = targetPath
            rewritten = true
        }

        let outboundHeaders = prepareHeaders(working.headers, host: upstreamHost, port: upstreamPort, tls: upstreamTLS)
        let upstreamBytes = HTTPCodec.encodeRequest(method: request.method, path: targetPath, headers: outboundHeaders, body: fullBody)
        let (sentStored, sentTruncated) = clip(fullBody)
        flow.requestFinal = HTTPMessage(headers: outboundHeaders, body: sentStored, bodyTruncated: sentTruncated)
        flow.rewritten = rewritten
        flow.breakpointNote = note
        flow.source = source
        hub.upsert(flow)

        let upstream: UpstreamResult
        do {
            upstream = try await UpstreamClient.send(
                host: upstreamHost,
                port: upstreamPort,
                tls: upstreamTLS,
                request: upstreamBytes,
                expectBody: request.method.uppercased() != "HEAD",
                extraCADer: configuration.upstreamExtraCADer,
                upstreamProxy: currentUpstreamProxy(),
                localListenPort: currentListenPort()
            )
        } catch {
            flow.phase = .failed
            flow.error = error.localizedDescription
            flow.endedAt = Date()
            hub.upsert(flow)
            let body = Data("上游连接失败：\(error.localizedDescription)\n".utf8)
            return .respond(plain(status: 502, body: body))
        }

        let (responseStored, responseTruncated) = clip(upstream.body)
        let responseOriginal = HTTPMessage(status: upstream.status, headers: upstream.headers, body: responseStored, bodyTruncated: responseTruncated)
        var responseWorking = HTTPMessage(status: upstream.status, headers: upstream.headers, body: upstream.body, bodyTruncated: false)
        let responseOutcome = RuleEngine.apply(
            rules: rules,
            target: .response,
            method: request.method,
            host: request.host,
            path: request.path,
            url: fullURL,
            requestHeaders: working.headers,
            requestBody: fullBody,
            message: responseWorking
        )
        responseWorking = responseOutcome.message
        var responseBody = responseOutcome.changed ? responseWorking.body : upstream.body
        rewritten = rewritten || responseOutcome.changed
        for bid in responseOutcome.matchedBundleIDs where !matchedBundleIDs.contains(bid) {
            matchedBundleIDs.append(bid)
        }
        if let scriptNote = responseOutcome.scriptNote {
            flow.mappedNote = flow.mappedNote == nil ? scriptNote : "\(flow.mappedNote!) · \(scriptNote)"
        }
        flow.responseOriginal = responseOriginal
        flow.rewritten = rewritten
        flow.timing = upstream.timing

        if responseOutcome.shouldBreak {
            let token = UUID()
            let draft = HTTPMessage(status: responseWorking.status, headers: responseWorking.headers, body: clip(responseBody).0, bodyTruncated: clip(responseBody).1)
            flow.phase = .waitingBreakpoint
            flow.breakpoint = FlowBreakpoint(token: token, phase: .response, draft: draft)
            hub.upsert(flow)
            let decision = await breakpoints.pause(token: token, timeout: configuration.breakpointTimeout)
            switch decision {
            case .drop:
                return dropped(flow, phase: .response)
            case .timeout:
                flow.breakpointNote = "断点超时，已放行"
                flow.breakpoint = nil
            case .forward(let edited):
                responseWorking.headers = edited.headers
                responseWorking.status = edited.status ?? responseWorking.status
                if edited.body != draft.body {
                    responseBody = edited.body
                }
                rewritten = rewritten || edited != draft
                flow.breakpoint = nil
            }
        }

        let modified = rewritten || responseOutcome.changed || responseBody != upstream.body || responseWorking.status != upstream.status
        let clientBytes: Data
        let finalMessage: HTTPMessage
        if modified {
            var headers = responseWorking.headers
            if let type = headers.first(where: { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
                headers = RuleEngine.publicSetBody(headers, contentType: type.value, count: responseBody.count)
            } else {
                headers = RuleEngine.publicSetBody(headers, contentType: nil, count: responseBody.count)
            }
            let status = responseWorking.status ?? upstream.status
            clientBytes = HTTPCodec.encodeResponse(status: status, headers: headers, body: responseBody)
            let (finalStored, finalTruncated) = clip(responseBody)
            finalMessage = HTTPMessage(status: status, headers: headers, body: finalStored, bodyTruncated: finalTruncated)
        } else {
            clientBytes = upstream.raw
            finalMessage = responseOriginal
        }
        flow.responseFinal = finalMessage
        flow.rewritten = rewritten || modified
        flow.matchedBundleIDs = matchedBundleIDs.isEmpty ? nil : matchedBundleIDs
        flow.phase = .complete
        flow.endedAt = Date()
        flow.breakpoint = nil
        hub.upsert(flow)
        _ = original
        _ = source
        return .respond(clientBytes)
    }

    /// Map Local: answer without contacting upstream, still applying response rules.
    private func finishLocal(
        flow input: Flow,
        request: HTTPMessage,
        fullBody: Data,
        path: String,
        fullURL: String,
        rewritten: Bool,
        note: String?,
        message: HTTPMessage,
        mapNote: String,
        matchedBundleIDs: [UUID],
        rules: [RewriteRule],
        method: String,
        host: String
    ) -> SessionAction {
        var flow = input
        let (stored, truncated) = clip(fullBody)
        flow.requestFinal = HTTPMessage(headers: request.headers, body: stored, bodyTruncated: truncated)
        flow.path = path
        flow.breakpointNote = note
        flow.mappedNote = mapNote
        let outcome = RuleEngine.apply(
            rules: rules,
            target: .response,
            method: method,
            host: host,
            path: path,
            url: fullURL,
            requestHeaders: request.headers,
            requestBody: fullBody,
            message: message
        )
        var final = outcome.message
        final.headers = RuleEngine.publicSetBody(final.headers, contentType: final.value("Content-Type"), count: final.body.count)
        let status = final.status ?? 200
        let (bodyStored, bodyTruncated) = clip(final.body)
        flow.responseOriginal = HTTPMessage(status: message.status, headers: message.headers, body: clip(message.body).0, bodyTruncated: clip(message.body).1)
        flow.responseFinal = HTTPMessage(status: status, headers: final.headers, body: bodyStored, bodyTruncated: bodyTruncated)
        var mergedBundles = matchedBundleIDs
        for bid in outcome.matchedBundleIDs where !mergedBundles.contains(bid) {
            mergedBundles.append(bid)
        }
        flow.matchedBundleIDs = mergedBundles.isEmpty ? nil : mergedBundles
        flow.rewritten = true
        flow.phase = .complete
        flow.endedAt = Date()
        flow.timing = FlowTiming(connectMs: 0, waitMs: 0, receiveMs: flow.endedAt!.timeIntervalSince(flow.startedAt) * 1000)
        hub.upsert(flow)
        _ = rewritten
        return .respond(HTTPCodec.encodeResponse(status: status, headers: final.headers, body: final.body))
    }

    private func tunnelWebSocket(_ request: ForwardRequest) async -> SessionAction {
        do {
            let connection = try UpstreamClient.open(
                host: request.host,
                port: request.port,
                tls: request.tls,
                extraCADer: configuration.upstreamExtraCADer,
                upstreamProxy: currentUpstreamProxy(),
                localListenPort: currentListenPort()
            )
            try await UpstreamClient.connect(connection)
            try await UpstreamClient.transmit(connection, request.raw)
            var received = Data()
            while received.range(of: Data([13, 10, 13, 10])) == nil {
                guard let chunk = try await UpstreamClient.receive(connection) else { break }
                received.append(chunk)
                if received.count > HTTPCodec.relayLimit { throw HTTPError.tooLarge }
            }
            var flow = newFlow(request, original: HTTPMessage(headers: request.headers, body: clip(request.body).0, bodyTruncated: clip(request.body).1), finalHeaders: request.headers, finalBody: clip(request.body).0, truncated: clip(request.body).1, rewritten: false, source: request.source)
            flow.phase = .complete
            flow.endedAt = Date()
            flow.breakpointNote = "WebSocket，只记录升级"
            hub.upsert(flow)
            return .hijack(connection, received, flow.id)
        } catch {
            let body = Data("WebSocket 升级失败：\(error.localizedDescription)\n".utf8)
            return .respond(plain(status: 502, body: body))
        }
    }

    func bypassFlow(host: String, port: Int) -> Flow {
        let message = HTTPMessage()
        var flow = Flow(
            method: "CONNECT",
            scheme: "tcp",
            host: host,
            port: port,
            path: "\(host):\(port)",
            phase: .complete,
            requestOriginal: message,
            requestFinal: message,
            rewritten: false
        )
        flow.endedAt = Date()
        flow.breakpointNote = "旁路，未解密"
        return flow
    }

    private func newFlow(
        _ request: ForwardRequest,
        original: HTTPMessage,
        finalHeaders: [Header],
        finalBody: Data,
        truncated: Bool,
        rewritten: Bool,
        source: FlowSource
    ) -> Flow {
        Flow(
            method: request.method,
            scheme: request.tls ? "https" : "http",
            host: request.host,
            port: request.port,
            path: request.path,
            phase: .active,
            requestOriginal: original,
            requestFinal: HTTPMessage(headers: finalHeaders, body: finalBody, bodyTruncated: truncated),
            rewritten: rewritten,
            source: source
        )
    }

    private func dropped(_ flow: Flow, phase: BreakPhase) -> SessionAction {
        var copy = flow
        let body = Data("Flowkit 已在断点丢弃这条\(phase == .request ? "请求" : "响应")。\n".utf8)
        let message = HTTPMessage(
            status: 503,
            headers: [Header(name: "Content-Type", value: "text/plain; charset=utf-8")],
            body: body
        )
        copy.phase = .dropped
        copy.endedAt = Date()
        copy.breakpoint = nil
        copy.responseFinal = message
        copy.breakpointNote = "已在断点丢弃"
        hub.upsert(copy)
        return .respond(plain(status: 503, body: body))
    }

    private func plain(status: Int, body: Data) -> Data {
        HTTPCodec.encodeResponse(
            status: status,
            headers: [
                Header(name: "Content-Type", value: "text/plain; charset=utf-8"),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
    }

    private func prepareHeaders(_ headers: [Header], host: String, port: Int, tls: Bool) -> [Header] {
        var fields = HTTPCodec.stripHop(headers)
        fields.removeAll { $0.name.caseInsensitiveCompare("Host") == .orderedSame }
        let defaultPort = tls ? 443 : 80
        let value = port == defaultPort ? host : "\(host):\(port)"
        fields.insert(Header(name: "Host", value: value), at: 0)
        return fields
    }

    private func clip(_ body: Data) -> (Data, Bool) {
        if body.count <= HTTPCodec.storeLimit { return (body, false) }
        return (Data(body.prefix(HTTPCodec.storeLimit)), true)
    }
}

struct ForwardRequest: Sendable {
    var method: String
    var host: String
    var port: Int
    var tls: Bool
    var path: String
    var headers: [Header]
    var body: Data
    var raw: Data
    var websocket: Bool
    var source: FlowSource
}

enum SessionAction {
    case respond(Data)
    case hijack(NWConnection, Data, UUID?)
    case close
}

final class SessionHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private let runtime: ProxyRuntime
    private var buffer = Data()
    private var phase: Phase = .reading
    private var tlsInstalled = false
    private var mitmHost: String?
    private var mitmPort = 443
    private var sawInnerRequest = false
    private var closeAfterResponse = false
    private var tunnelConnection: NWConnection?
    private var tunnelFlowID: UUID?
    private var receiveTask: Task<Void, Never>?
    /// The phone this connection was counted for as proxy traffic; released when it closes.
    private var countedProxyPhone: String?

    init(runtime: ProxyRuntime) {
        self.runtime = runtime
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = unwrapInboundIn(data)
        guard let bytes = incoming.readBytes(length: incoming.readableBytes) else { return }
        switch phase {
        case .tunnel(let connection):
            connection.send(content: Data(bytes), completion: .idempotent)
        case .websocket:
            buffer.append(contentsOf: bytes)
            consumeWebSocket(context: context)
        case .reading:
            buffer.append(contentsOf: bytes)
            pump(context: context)
        case .paused:
            buffer.append(contentsOf: bytes)
        case .closed:
            break
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        if tlsInstalled, !sawInnerRequest, let host = mitmHost {
            let message = HTTPMessage()
            var flow = Flow(
                method: "CONNECT",
                scheme: "https",
                host: host,
                port: mitmPort,
                path: "\(host):\(mitmPort)",
                phase: .failed,
                error: "TLS 握手失败。客户端可能还没有信任 Flowkit CA。",
                requestOriginal: message,
                requestFinal: message
            )
            flow.endedAt = Date()
            runtime.hub.upsert(flow)
        }
        context.close(promise: nil)
        phase = .closed
    }

    func channelInactive(context: ChannelHandlerContext) {
        if let phone = countedProxyPhone {
            countedProxyPhone = nil
            runtime.proxyConnectionClosed(phone)
        }
        receiveTask?.cancel()
        tunnelConnection?.cancel()
        runtime.hub.removeSocket(context.channel)
        phase = .closed
    }

    private func pump(context: ChannelHandlerContext) {
        guard phase.isReading else { return }
        do {
            guard let taken = try HTTPCodec.takeRequest(buffer) else { return }
            let raw = Data(buffer.prefix(taken.consumed))
            consume(taken.consumed)
            let request = taken.request
            if request.method.uppercased() == "CONNECT" {
                handleConnect(request, context: context)
                return
            }
            closeAfterResponse = request.value("Connection")?.lowercased().contains("close") == true
            if serveControl(request, context: context) {
                if phase.isReading { pump(context: context) }
                return
            }
            if serveProxyProbe(request, context: context) {
                return
            }
            if !tlsInstalled {
                guard authorized(request, context: context) else {
                    write(proxyAuthRequired(), context: context)
                    context.close(promise: nil)
                    phase = .closed
                    return
                }
            }
            countProxyPhone(context)
            guard let forward = makeForward(request, raw: raw) else {
                write(plain(400, "Flowkit 只接受代理请求，或 /flowkit/ 开头的本地地址。\n"), context: context)
                context.close(promise: nil)
                phase = .closed
                return
            }
            sawInnerRequest = true
            phase = .paused
            let loop = context.eventLoop
            let channel = context.channel
            Task {
                let action = await self.runtime.exchange(forward)
                loop.execute { [weak self] in
                    self?.apply(action, context: context, channel: channel)
                }
            }
        } catch {
            write(plain(400, "\(error)\n"), context: context)
            context.close(promise: nil)
            phase = .closed
        }
    }

    private func handleConnect(_ request: RawRequest, context: ChannelHandlerContext) {
        guard authorized(request, context: context) else {
            write(proxyAuthRequired(), context: context)
            context.close(promise: nil)
            phase = .closed
            return
        }
        countProxyPhone(context)
        let (host, port) = HTTPCodec.splitHostPort(request.uri, defaultPort: 443)
        if RuleEngine.bypassed(runtime.currentBypass(), host: host) {
            phase = .paused
            let loop = context.eventLoop
            let channel = context.channel
            Task {
                let action = await self.openBypass(host: host, port: port)
                loop.execute { [weak self] in
                    self?.apply(action, context: context, channel: channel)
                }
            }
            return
        }
        phase = .paused
        var established = context.channel.allocator.buffer(capacity: 64)
        established.writeString("HTTP/1.1 200 Connection Established\r\n\r\n")
        context.writeAndFlush(wrapOutboundOut(established)).whenComplete { [weak self] _ in
            guard let self else { return }
            do {
                try self.installTLS(host: host, context: context)
                self.mitmHost = host
                self.mitmPort = port
                self.tlsInstalled = true
                self.replayBuffer(context: context)
                self.phase = .reading
                self.pump(context: context)
            } catch {
                self.failTLS(host: host, port: port, context: context)
            }
        }
    }

    private func openBypass(host: String, port: Int) async -> SessionAction {
        do {
            let connection = try UpstreamClient.open(
                host: host,
                port: port,
                tls: false,
                extraCADer: [],
                upstreamProxy: runtime.currentUpstreamProxy(),
                localListenPort: runtime.currentListenPort()
            )
            try await UpstreamClient.connect(connection)
            let flow = runtime.bypassFlow(host: host, port: port)
            runtime.hub.upsert(flow)
            let established = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
            return .hijack(connection, established, flow.id)
        } catch {
            let body = Data("旁路连接失败：\(error.localizedDescription)\n".utf8)
            return .respond(HTTPCodec.encodeResponse(status: 502, headers: [Header(name: "Content-Type", value: "text/plain; charset=utf-8")], body: body))
        }
    }

    private func apply(_ action: SessionAction, context: ChannelHandlerContext, channel: Channel) {
        switch action {
        case .respond(let data):
            write(data, context: context)
            if closeAfterResponse {
                context.close(promise: nil)
                phase = .closed
                return
            }
            guard !phase.isClosed else { return }
            phase = .reading
            pump(context: context)
        case .hijack(let connection, let toClient, let flowID):
            write(toClient, context: context)
            tunnelConnection = connection
            tunnelFlowID = flowID
            if !buffer.isEmpty {
                connection.send(content: buffer, completion: .idempotent)
                buffer.removeAll(keepingCapacity: false)
            }
            phase = .tunnel(connection)
            startReceive(connection, channel: channel)
        case .close:
            channel.close(promise: nil)
            phase = .closed
        }
    }

    private func startReceive(_ connection: NWConnection, channel: Channel) {
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    guard let data = try await UpstreamClient.receive(connection) else { break }
                    var outbound = channel.allocator.buffer(capacity: data.count)
                    outbound.writeBytes(data)
                    channel.writeAndFlush(outbound, promise: nil)
                } catch {
                    break
                }
            }
            connection.cancel()
            channel.close(promise: nil)
            _ = self
        }
    }

    private func makeForward(_ request: RawRequest, raw: Data) -> ForwardRequest? {
        let source = replaySource(request)
        if tlsInstalled, let host = mitmHost {
            let path = originPath(request.uri)
            return ForwardRequest(
                method: request.method,
                host: host,
                port: mitmPort,
                tls: true,
                path: path,
                headers: request.headers,
                body: request.body,
                raw: raw,
                websocket: request.wantsWebSocket,
                source: source
            )
        }
        guard let target = absoluteTarget(request.uri) else { return nil }
        return ForwardRequest(
            method: request.method,
            host: target.host,
            port: target.port,
            tls: target.tls,
            path: target.path,
            headers: request.headers,
            body: request.body,
            raw: raw,
            websocket: request.wantsWebSocket,
            source: source
        )
    }

    private func serveControl(_ request: RawRequest, context: ChannelHandlerContext) -> Bool {
        guard let path = controlPath(request.uri) else { return false }
        let route = path.split(separator: "?", maxSplits: 1).first.map(String.init) ?? path
        if route == "/flowkit/live" {
            guard tokenAccepted(request, path: path, context: context),
                  let key = request.value("Sec-WebSocket-Key") else {
                write(plain(401, "需要配对口令。\n"), context: context)
                context.close(promise: nil)
                phase = .closed
                return true
            }
            pairRemote(context)
            let accept = WebSocketFrames.acceptKey(key)
            let response = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: \(accept)\r\n\r\n"
            write(Data(response.utf8), context: context)
            runtime.hub.addSocket(context.channel)
            phase = .websocket
            return true
        }
        if route == "/flowkit/pair" {
            let accepted = tokenAccepted(request, path: path, context: context)
            if accepted { pairRemote(context) }
            if (request.value("Accept") ?? "").lowercased().contains("application/json") {
                write(pairJSON(accepted), context: context)
            } else {
                write(plain(accepted ? 200 : 401, pairPage(accepted: accepted, path: path), type: "text/html; charset=utf-8"), context: context)
            }
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route == "/flowkit/status" {
            let accepted = tokenAccepted(request, path: path, context: context)
            if accepted { pairRemote(context) }
            write(statusJSON(accepted: accepted, context: context), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route == "/flowkit/ca.cer" {
            write(binary(status: 200, type: "application/x-x509-ca-cert", body: runtime.authority.certificateDER), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route == "/flowkit/ca.pem" {
            write(plain(200, runtime.authority.certificatePEM, type: "application/x-pem-file"), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route == "/qx/bundles.json" {
            write(serveQXBundlesJSON(request: request), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route.hasPrefix("/qx/import/") {
            write(serveQXImportPage(route: route, request: request), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if route.hasPrefix("/qx/bundle/") {
            write(serveQXBundle(route: route), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        let page = installPage()
        write(plain(200, page, type: "text/html; charset=utf-8"), context: context)
        context.close(promise: nil)
        phase = .closed
        return true
    }

    private func resolvedPublicHostPort(from request: RawRequest) -> (host: String, port: Int) {
        let fallbackPort = runtime.currentListenPort()
        if let rawHost = request.value("Host")?.trimmingCharacters(in: .whitespacesAndNewlines), !rawHost.isEmpty {
            let (parsedHost, parsedPort) = HTTPCodec.splitHostPort(rawHost, defaultPort: fallbackPort)
            if !parsedHost.isEmpty {
                return (parsedHost, parsedPort > 0 ? parsedPort : fallbackPort)
            }
        }
        return (LANAddress.primaryIPv4() ?? "127.0.0.1", fallbackPort)
    }

    private func serveQXImportPage(route: String, request: RawRequest) -> Data {
        // /qx/import/<uuid>
        let parts = route.split(separator: "/").map(String.init)
        guard parts.count >= 3, parts[0] == "qx", parts[1] == "import",
              let uuid = UUID(uuidString: parts[2]),
              let (bundle, mapping) = runtime.qxBundle(id: uuid) else {
            return plain(
                404,
                "<!doctype html><html lang=\"zh-CN\"><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width\"><body style=\"font-family:-apple-system,sans-serif;padding:2rem;text-align:center\"><h2>未找到该规则包</h2><p>请确认 Mac 版 Flowkit 仍在运行，然后重新扫码或点击链接。</p></body></html>",
                type: "text/html; charset=utf-8"
            )
        }
        let (host, port) = resolvedPublicHostPort(from: request)
        let html = QXExporter.renderMobileImportHTML(
            bundle: bundle,
            policyMapping: mapping,
            hostAddress: host,
            port: port
        )
        return HTTPCodec.encodeResponse(
            status: 200,
            headers: [
                Header(name: "Content-Type", value: "text/html; charset=utf-8"),
                Header(name: "Cache-Control", value: "no-store"),
                Header(name: "Connection", value: "close"),
            ],
            body: Data(html.utf8)
        )
    }

    private func serveQXBundlesJSON(request: RawRequest) -> Data {
        let (bundles, mapping) = runtime.allQXBundles()
        let (host, port) = resolvedPublicHostPort(from: request)
        let items: [[String: Any]] = bundles.map { bundle in
            var item: [String: Any] = [
                "id": bundle.id.uuidString,
                "name": bundle.name,
                "category": bundle.category.rawValue,
                "categoryTitle": bundle.category.title,
                "summary": bundle.summary,
                "directCount": bundle.enabledDirectCount,
                "proxyCount": bundle.enabledProxyCount,
                "rejectCount": bundle.enabledRejectCount,
                "rewriteCount": bundle.rewrites.filter(\.enabled).count,
                "taskCount": bundle.tasks.filter(\.enabled).count,
                "mobileImportURL": QXExporter.buildMobileImportURL(bundleID: bundle.id, hostAddress: host, port: port),
            ]
            if let addURL = QXExporter.buildAddResourceURL(bundle: bundle, hostAddress: host, port: port, policyMapping: mapping, includeReject: true) {
                item["addResourceURL"] = addURL
            }
            if bundle.enabledRejectCount > 0 && (bundle.enabledDirectCount + bundle.enabledProxyCount) > 0,
               let routingOnlyURL = QXExporter.buildAddResourceURL(bundle: bundle, hostAddress: host, port: port, policyMapping: mapping, includeReject: false) {
                item["routingOnlyURL"] = routingOnlyURL
            }
            return item
        }
        let payload: [String: Any] = ["ok": true, "bundles": items]
        let body = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(#"{"ok":true,"bundles":[]}"#.utf8)
        return HTTPCodec.encodeResponse(
            status: 200,
            headers: [
                Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                Header(name: "Cache-Control", value: "no-store"),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
    }

    private func serveQXBundle(route: String) -> Data {
        // /qx/bundle/<uuid>/(filter.list|filter-direct.list|filter-proxy.list|filter-reject.list|rewrite.snippet|task.json|scripts/<filename>)
        let parts = route.split(separator: "/").map(String.init)
        guard parts.count >= 4, parts[0] == "qx", parts[1] == "bundle",
              let uuid = UUID(uuidString: parts[2]),
              let (bundle, mapping) = runtime.qxBundle(id: uuid) else {
            return plain(404, "未找到对应的 Quantumult X 规则包。\n")
        }
        let resource = parts[3]
        switch resource {
        case "filter.list":
            let text = QXExporter.renderFilterList(bundle, policyMapping: mapping)
            return plain(200, text.isEmpty ? "# 空分流规则\n" : text, type: "text/plain; charset=utf-8")
        case "filter-direct.list":
            let text = QXExporter.renderFilterList(bundle, policyFilter: .direct, policyMapping: mapping)
            return plain(200, text.isEmpty ? "# 空直连规则\n" : text, type: "text/plain; charset=utf-8")
        case "filter-proxy.list":
            let text = QXExporter.renderFilterList(bundle, policyFilter: .proxy, policyMapping: mapping)
            return plain(200, text.isEmpty ? "# 空代理规则\n" : text, type: "text/plain; charset=utf-8")
        case "filter-reject.list":
            let text = QXExporter.renderFilterList(bundle, policyFilter: .reject, policyMapping: mapping)
            return plain(200, text.isEmpty ? "# 空去广告拦截规则\n" : text, type: "text/plain; charset=utf-8")
        case "rewrite.snippet":
            let text = QXExporter.renderRewriteSnippet(bundle)
            return plain(200, text.isEmpty ? "# 空重写规则\n" : text, type: "text/plain; charset=utf-8")
        case "task.json":
            let text = QXExporter.renderTaskGalleryJSON(bundle)
            return plain(200, text.isEmpty ? "{}" : text, type: "application/json; charset=utf-8")
        case "scripts" where parts.count >= 5:
            let requested = parts[4]
            let normalized = QXValidator.normalize(bundle)
            if let script = normalized.scripts.first(where: { $0.filename == requested }) {
                return plain(200, script.content, type: "application/javascript; charset=utf-8")
            }
            return plain(404, "未找到脚本：\(requested)\n")
        default:
            return plain(404, "不支持的资源类型。\n")
        }
    }

    /// Counts this connection, once, as proxy traffic from a phone.
    private func countProxyPhone(_ context: ChannelHandlerContext) {
        guard countedProxyPhone == nil, !isLoopback(context.channel),
              let ip = normalizedRemoteIP(context.channel) else { return }
        countedProxyPhone = ip
        runtime.proxyConnectionOpened(ip)
    }

    private func pairRemote(_ context: ChannelHandlerContext) {
        guard !runtime.configuration.password.isEmpty,
              let address = normalizedRemoteIP(context.channel) else { return }
        // Loopback is already trusted unless loopback auth is on; recording it would list the Mac as a phone.
        if isLoopback(context.channel) && !runtime.configuration.requireLoopbackAuth { return }
        runtime.pair(address)
    }

    private func normalizedRemoteIP(_ channel: Channel) -> String? {
        guard let raw = channel.remoteAddress?.ipAddress else { return nil }
        if raw.hasPrefix("::ffff:") {
            return String(raw.dropFirst(7))
        }
        return raw
    }

    private static var macName: String {
        let name = ProcessInfo.processInfo.hostName
        return name.hasSuffix(".local") ? String(name.dropLast(6)) : name
    }

    private func pairJSON(_ accepted: Bool) -> Data {
        let object: [String: Any] = accepted
            ? ["ok": true, "name": Self.macName, "port": runtime.currentListenPort(), "username": runtime.configuration.username]
            : ["ok": false, "error": "配对口令不对，请在 Mac 上重新扫码。"]
        let body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return HTTPCodec.encodeResponse(
            status: accepted ? 200 : 401,
            headers: [
                Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
    }

    /// Authoritative direct-LAN status check for companion apps so iOS never falsely reports "disconnected"
    /// when Mac is already actively receiving proxy traffic from this phone.
    private func statusJSON(accepted: Bool, context: ChannelHandlerContext) -> Data {
        guard accepted else {
            let body = (try? JSONSerialization.data(withJSONObject: ["ok": false, "error": "需要配对口令"], options: [.sortedKeys])) ?? Data()
            return HTTPCodec.encodeResponse(
                status: 401,
                headers: [
                    Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                    Header(name: "Cache-Control", value: "no-store"),
                    Header(name: "Connection", value: "close"),
                ],
                body: body
            )
        }
        let snapshot = runtime.phoneStatus()
        let clientIP = normalizedRemoteIP(context.channel) ?? ""
        let proxyActive = isLoopback(context.channel)
            ? true
            : (!clientIP.isEmpty && snapshot.activeProxyPhones.contains(clientIP))
        var object: [String: Any] = [
            "ok": true,
            "mac": Self.macName,
            "port": runtime.currentListenPort(),
            "clientIP": clientIP,
            "paired": isLoopback(context.channel) || (!clientIP.isEmpty && snapshot.pairedAddresses.contains(clientIP)),
            "proxyActive": proxyActive,
            "activePhones": snapshot.activeProxyPhones,
        ]
        if let vpnSummary = runtime.currentVPNSummary(), !vpnSummary.isEmpty {
            object["vpnSummary"] = vpnSummary
        }
        let body = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return HTTPCodec.encodeResponse(
            status: 200,
            headers: [
                Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                Header(name: "Cache-Control", value: "no-store"),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
    }

    /// Landing page for a phone camera that scanned the pairing QR code.
    private func pairPage(accepted: Bool, path: String) -> String {
        let style = "font-family:-apple-system,Roboto,sans-serif;max-width:40rem;margin:2rem auto;line-height:1.6;padding:0 1rem"
        guard accepted else {
            return """
            <!doctype html><html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Flowkit 配对</title>
            <body style="\(style)"><h1>配对失败</h1><p>配对口令不对或已经换过。请在 Mac 的 Flowkit 里点「手机」，重新扫码。</p></body></html>
            """
        }
        let address = LANAddress.primaryIPv4() ?? "这台 Mac 的局域网 IP"
        let port = runtime.currentListenPort()
        let query = path.split(separator: "?", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
        let deepLink = "intent://pair?\(query)&host=\(address)&port=\(port)#Intent;scheme=flowkit;package=dev.flowkit.android;end"
        let iosDeepLink = "flowkit://pair?\(query)&host=\(address)&port=\(port)"
        let button = "display:inline-block;padding:.72rem 1.25rem;border-radius:999px;background:#007AFF;color:#fff;text-decoration:none;font-weight:600"
        let darkButton = "display:inline-block;padding:.72rem 1.25rem;border-radius:999px;background:#111;color:#fff;text-decoration:none;font-weight:600"
        return """
        <!doctype html>
        <html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Flowkit 配对</title>
        <body style="\(style)">
        <h1>已和 Mac 配对 ✓</h1>
        <p>这台手机经过 Flowkit 代理时不用再填用户名和密码。</p>
        <h2>iPhone / iPad</h2>
        <p><a style="\(button)" href="\(iosDeepLink)">在 Flowkit App 中一键连接</a></p>
        <ol>
        <li>点这里安装 <a href="/flowkit/ca.cer">Flowkit CA 证书</a> → 设置 → 通用 → VPN 与设备管理 安装。</li>
        <li>设置 → 通用 → 关于本机 → 证书信任设置，打开 Flowkit CA 完全信任。</li>
        <li>设置 → 无线局域网 → 当前网络 → 配置代理 → 手动，服务器填 <code>\(address)</code>，端口填 <code>\(port)</code>（认证保持关闭，并先关闭手机 VPN / 圈 X）。</li>
        </ol>
        <h2>Android</h2>
        <p><a style="\(darkButton)" href="\(deepLink)">在 Flowkit App 中打开</a></p>
        <p>App 会自动连接 Mac、开启抓包，并引导你安装 <a href="/flowkit/ca.cer">Flowkit CA 证书</a>。</p>
        </body></html>
        """
    }

    /// Lightweight proxy verification endpoint (`http://flowkit.probe/check`) confirming phone traffic traverses this proxy.
    /// If authenticated via `X-Flowkit-Token` (even on a different interface than initial pairing), automatically whitelists this real proxy client IP.
    private func serveProxyProbe(_ request: RawRequest, context: ChannelHandlerContext) -> Bool {
        let host = (request.value("Host") ?? "").split(separator: ":").first.map { String($0).lowercased() } ?? ""
        let uriHost = URL(string: request.uri)?.host?.lowercased() ?? ""
        guard host == "flowkit.probe" || uriHost == "flowkit.probe" else { return false }

        let probeAuthorized = authorized(request, context: context) || tokenAccepted(request, path: request.uri, context: context)
        guard probeAuthorized else {
            write(proxyAuthRequired(), context: context)
            context.close(promise: nil)
            phase = .closed
            return true
        }
        if !isLoopback(context.channel), let ip = normalizedRemoteIP(context.channel) {
            if !runtime.configuration.password.isEmpty {
                runtime.pair(ip)
            }
            runtime.noteProxyPhone(ip)
        }
        let clientIP = normalizedRemoteIP(context.channel) ?? ""
        var payload: [String: Any] = ["ok": true, "mac": Self.macName, "port": runtime.currentListenPort(), "clientIP": clientIP]
        if let vpnSummary = runtime.currentVPNSummary(), !vpnSummary.isEmpty {
            payload["vpnSummary"] = vpnSummary
        }
        let body = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        write(
            HTTPCodec.encodeResponse(
                status: 200,
                headers: [
                    Header(name: "Content-Type", value: "application/json; charset=utf-8"),
                    Header(name: "Cache-Control", value: "no-store"),
                    Header(name: "Connection", value: "close"),
                ],
                body: body
            ),
            context: context
        )
        context.close(promise: nil)
        phase = .closed
        return true
    }

    private func installPage() -> String {
        let address = LANAddress.primaryIPv4() ?? "这台 Mac 的局域网 IP"
        return """
        <!doctype html>
        <html lang="zh"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Flowkit 证书</title>
        <body style="font-family:-apple-system,sans-serif;max-width:40rem;margin:2rem auto;line-height:1.55;padding:0 1rem">
        <h1>安装 Flowkit 证书</h1>
        <p>这是你自己的调试证书。装上以后，还要手动打开完全信任，Flowkit 才能看到 HTTPS 正文。</p>
        <ol>
        <li>点这里安装 <a href="/flowkit/ca.cer">Flowkit CA</a>。</li>
        <li>打开设置 → 通用 → VPN 与设备管理，安装描述文件。</li>
        <li>打开设置 → 通用 → 关于本机 → 证书信任设置，打开 Flowkit CA 的完全信任。</li>
        <li>设置 → 无线局域网 → 当前网络 → 配置代理 → 手动。服务器填 \(address)，端口填 \(runtime.currentListenPort())。打开认证，用户名和密码以 Mac 上的 Flowkit 为准。</li>
        <li>先关掉 VPN 和 iCloud 专用代理，再用 Safari 打开网页。</li>
        </ol>
        </body></html>
        """
    }

    private func installTLS(host: String, context: ChannelHandlerContext) throws {
        let leaf = try runtime.authority.leafPEM(for: host)
        let certificate = try NIOSSLCertificate(bytes: Array(leaf.certificate.utf8), format: .pem)
        let key = try NIOSSLPrivateKey(bytes: Array(leaf.privateKey.utf8), format: .pem)
        var tls = TLSConfiguration.makeServerConfiguration(
            certificateChain: [.certificate(certificate)],
            privateKey: .privateKey(key)
        )
        tls.applicationProtocols = ["http/1.1"]
        let sslContext = try NIOSSLContext(configuration: tls)
        let handler = NIOSSLServerHandler(context: sslContext)
        try context.pipeline.syncOperations.addHandler(handler, position: .first)
    }

    private func consume(_ count: Int) {
        guard count > 0, !buffer.isEmpty else { return }
        buffer.removeFirst(min(count, buffer.count))
        if buffer.startIndex != 0 {
            buffer = Data(buffer)
        }
    }

    private func replayBuffer(context: ChannelHandlerContext) {
        guard !buffer.isEmpty else { return }
        var outbound = context.channel.allocator.buffer(capacity: buffer.count)
        outbound.writeBytes(buffer)
        buffer.removeAll(keepingCapacity: false)
        context.channel.pipeline.fireChannelRead(outbound)
        context.channel.pipeline.fireChannelReadComplete()
    }

    private func failTLS(host: String, port: Int, context: ChannelHandlerContext) {
        let message = HTTPMessage()
        var flow = Flow(
            method: "CONNECT",
            scheme: "https",
            host: host,
            port: port,
            path: "\(host):\(port)",
            phase: .failed,
            error: "无法为这个主机签发证书。",
            requestOriginal: message,
            requestFinal: message
        )
        flow.endedAt = Date()
        runtime.hub.upsert(flow)
        context.close(promise: nil)
        phase = .closed
    }

    private func consumeWebSocket(context: ChannelHandlerContext) {
        while buffer.count >= 2 {
            let first = buffer[buffer.startIndex]
            let second = buffer[buffer.startIndex + 1]
            let opcode = first & 0x0F
            let masked = (second & 0x80) != 0
            var length = Int(second & 0x7F)
            var offset = 2
            if length == 126 {
                guard buffer.count >= 4 else { return }
                length = (Int(buffer[buffer.startIndex + 2]) << 8) | Int(buffer[buffer.startIndex + 3])
                offset = 4
            } else if length == 127 {
                guard buffer.count >= 10 else { return }
                length = 0
                for index in 0..<8 {
                    length = (length << 8) | Int(buffer[buffer.startIndex + 2 + index])
                }
                offset = 10
            }
            let maskLength = masked ? 4 : 0
            guard buffer.count >= offset + maskLength + length else { return }
            var payload = Data(buffer.dropFirst(offset + maskLength).prefix(length))
            if masked {
                let mask = Data(buffer.dropFirst(offset).prefix(4))
                for index in payload.indices {
                    payload[index] ^= mask[mask.startIndex + (payload.distance(from: payload.startIndex, to: index) % 4)]
                }
            }
            consume(offset + maskLength + length)
            if opcode == 0x8 {
                context.close(promise: nil)
                phase = .closed
                return
            }
            if opcode == 0x9, payload.count < 126 {
                var frame = Data([0x8A, UInt8(payload.count)])
                frame.append(payload)
                write(frame, context: context)
            }
        }
    }

    private func authorized(_ request: RawRequest, context: ChannelHandlerContext) -> Bool {
        if isLoopback(context.channel) && !runtime.configuration.requireLoopbackAuth { return true }
        if let address = normalizedRemoteIP(context.channel), runtime.isPaired(address) { return true }
        guard !runtime.configuration.password.isEmpty else { return false }
        return HTTPCodec.basicMatches(
            header: request.value("Proxy-Authorization"),
            username: runtime.configuration.username,
            password: runtime.configuration.password
        )
    }

    private func tokenAccepted(_ request: RawRequest, path: String, context: ChannelHandlerContext) -> Bool {
        if isLoopback(context.channel) && !runtime.configuration.requireLoopbackAuth { return true }
        let password = runtime.configuration.password
        guard !password.isEmpty else { return false }
        if request.value("X-Flowkit-Token") == password { return true }
        guard let components = URLComponents(string: "http://localhost\(path)"),
              let token = components.queryItems?.first(where: { $0.name == "token" })?.value else {
            return false
        }
        return token == password
    }

    private func isLoopback(_ channel: Channel) -> Bool {
        guard let address = channel.remoteAddress else { return false }
        switch address {
        case .v4(let value):
            let hostOrder = UInt32(bigEndian: value.address.sin_addr.s_addr)
            return hostOrder >> 24 == 127
        case .v6(let value):
            return withUnsafeBytes(of: value.address.sin6_addr) { raw in
                raw.count == 16 && raw[15] == 1 && raw.prefix(15).allSatisfy { $0 == 0 }
            }
        case .unixDomainSocket:
            return true
        }
    }

    private func controlPath(_ uri: String) -> String? {
        if uri.hasPrefix("/flowkit/") || uri.hasPrefix("/qx/") { return uri }
        guard let url = URL(string: uri), (url.path.hasPrefix("/flowkit/") || url.path.hasPrefix("/qx/")) else { return nil }
        return url.path + (url.query.map { "?\($0)" } ?? "")
    }

    private func originPath(_ uri: String) -> String {
        if uri.hasPrefix("http://") || uri.hasPrefix("https://"), let url = URL(string: uri) {
            let path = url.path.isEmpty ? "/" : url.path
            return path + (url.query.map { "?\($0)" } ?? "")
        }
        return uri.isEmpty ? "/" : uri
    }

    private func absoluteTarget(_ uri: String) -> (host: String, port: Int, tls: Bool, path: String)? {
        guard uri.hasPrefix("http://") || uri.hasPrefix("https://"), let url = URL(string: uri), let host = url.host else {
            return nil
        }
        let tls = url.scheme == "https"
        let port = url.port ?? (tls ? 443 : 80)
        let path = (url.path.isEmpty ? "/" : url.path) + (url.query.map { "?\($0)" } ?? "")
        return (host, port, tls, path)
    }

    private func replaySource(_ request: RawRequest) -> FlowSource {
        guard let value = request.value("X-Flowkit-Replay-Of"), let id = UUID(uuidString: value) else { return .proxy }
        return .replay(id)
    }

    private func proxyAuthRequired() -> Data {
        HTTPCodec.encodeResponse(
            status: 407,
            headers: [
                Header(name: "Proxy-Authenticate", value: "Basic realm=\"Flowkit\""),
                Header(name: "Content-Type", value: "text/plain; charset=utf-8"),
                Header(name: "Connection", value: "close"),
            ],
            body: Data("需要代理认证。\n".utf8)
        )
    }

    private func plain(_ status: Int, _ text: String, type: String = "text/plain; charset=utf-8") -> Data {
        HTTPCodec.encodeResponse(
            status: status,
            headers: [
                Header(name: "Content-Type", value: type),
                Header(name: "Connection", value: "close"),
            ],
            body: Data(text.utf8)
        )
    }

    private func binary(status: Int, type: String, body: Data) -> Data {
        HTTPCodec.encodeResponse(
            status: status,
            headers: [
                Header(name: "Content-Type", value: type),
                Header(name: "Connection", value: "close"),
            ],
            body: body
        )
    }

    private func write(_ data: Data, context: ChannelHandlerContext) {
        var outbound = context.channel.allocator.buffer(capacity: data.count)
        outbound.writeBytes(data)
        context.writeAndFlush(wrapOutboundOut(outbound), promise: nil)
    }
}

private enum Phase {
    case reading
    case paused
    case tunnel(NWConnection)
    case websocket
    case closed

    var isReading: Bool {
        if case .reading = self { return true }
        return false
    }

    var isClosed: Bool {
        if case .closed = self { return true }
        return false
    }
}

extension RuleEngine {
    static func publicSetBody(_ headers: [Header], contentType: String?, count: Int) -> [Header] {
        var next = headers.filter {
            let name = $0.name.lowercased()
            return name != "content-length" && name != "content-encoding" && name != "transfer-encoding"
        }
        next.append(Header(name: "Content-Length", value: String(count)))
        if let contentType, !contentType.isEmpty {
            next.removeAll { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }
            next.append(Header(name: "Content-Type", value: contentType))
        }
        return next
    }
}
