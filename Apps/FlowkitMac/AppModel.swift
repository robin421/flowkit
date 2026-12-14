import AppKit
import FlowCore
import Foundation
import Security
import SwiftUI
import UniformTypeIdentifiers

enum UpstreamMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case http
    case socks5
    case direct

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动共享电脑 VPN（推荐）"
        case .http: return "手动 HTTP 上游代理"
        case .socks5: return "手动 SOCKS5 上游代理"
        case .direct: return "仅直连（不走上游代理）"
        }
    }

    var shortTitle: String {
        switch self {
        case .auto: return "自动"
        case .http: return "HTTP"
        case .socks5: return "SOCKS5"
        case .direct: return "直连"
        }
    }
}

enum VPNTestState: Equatable {
    case idle
    case testing
    case reachable(egressIP: String?, latencyMs: Int)
    case failed(String)
}

struct SettingsFile: Codable {
    var port: Int = 8899
    var allowLAN: Bool = false
    var username: String = "flowkit"
    var password: String = ""
    var bypass: String = ""
    var rules: [RewriteRule] = []
    var autoStart: Bool = false
    var autoSystemProxy: Bool = false
    var maxFlows: Int = 5000
    var onboarded: Bool = false
    var pairedPhones: [String] = []
    var upstreamMode: UpstreamMode = .auto
    var upstreamHost: String = "127.0.0.1"
    var upstreamPort: Int = 7890
    var upstreamUsername: String = ""
    var upstreamPassword: String = ""
    var upstreamBypassLocal: Bool = true
    /// The sidebar page shown at the last quit (`SidebarItem.storageKey`).
    var lastPage: String = "all"
    var qxPolicyMapping: QXPolicyMapping = QXPolicyMapping()

    /// Files written before the single-sidebar layout stored `uiMode` ("assistant" / "developer").
    private enum LegacyKeys: String, CodingKey { case uiMode }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? 8899
        allowLAN = try c.decodeIfPresent(Bool.self, forKey: .allowLAN) ?? false
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? "flowkit"
        password = try c.decodeIfPresent(String.self, forKey: .password) ?? ""
        bypass = try c.decodeIfPresent(String.self, forKey: .bypass) ?? ""
        rules = try c.decodeIfPresent([RewriteRule].self, forKey: .rules) ?? []
        autoStart = try c.decodeIfPresent(Bool.self, forKey: .autoStart) ?? false
        autoSystemProxy = try c.decodeIfPresent(Bool.self, forKey: .autoSystemProxy) ?? false
        maxFlows = try c.decodeIfPresent(Int.self, forKey: .maxFlows) ?? 5000
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        pairedPhones = try c.decodeIfPresent([String].self, forKey: .pairedPhones) ?? []
        upstreamMode = try c.decodeIfPresent(UpstreamMode.self, forKey: .upstreamMode) ?? .auto
        upstreamHost = try c.decodeIfPresent(String.self, forKey: .upstreamHost) ?? "127.0.0.1"
        upstreamPort = try c.decodeIfPresent(Int.self, forKey: .upstreamPort) ?? 7890
        upstreamUsername = try c.decodeIfPresent(String.self, forKey: .upstreamUsername) ?? ""
        upstreamPassword = try c.decodeIfPresent(String.self, forKey: .upstreamPassword) ?? ""
        upstreamBypassLocal = try c.decodeIfPresent(Bool.self, forKey: .upstreamBypassLocal) ?? true
        if let page = try c.decodeIfPresent(String.self, forKey: .lastPage) {
            lastPage = page
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            lastPage = (try? legacy.decodeIfPresent(String.self, forKey: .uiMode)) == "assistant" ? "assistant" : "all"
        }
        qxPolicyMapping = try c.decodeIfPresent(QXPolicyMapping.self, forKey: .qxPolicyMapping) ?? QXPolicyMapping()
    }
}

/// One sidebar for the whole window: traffic filters and the feature pages live side by side, so the
/// window frame never changes and the current place is always highlighted.
enum SidebarItem: Hashable {
    // Traffic list filters
    case all
    case pinned
    case modified
    case errors
    case domain(String)
    case host(String)
    // Feature pages
    case phone
    case assistant
    case rules
    case setup

    /// Pages that show the capture list (and use the list filters).
    var isTraffic: Bool {
        switch self {
        case .phone, .assistant, .rules, .setup: return false
        default: return true
        }
    }

    /// Saved across launches; domain / host filters fall back to the full list.
    var storageKey: String {
        switch self {
        case .pinned: return "pinned"
        case .modified: return "modified"
        case .errors: return "errors"
        case .phone: return "phone"
        case .assistant: return "assistant"
        case .rules: return "rules"
        case .setup: return "setup"
        default: return "all"
        }
    }

    init(storageKey: String) {
        switch storageKey {
        case "pinned": self = .pinned
        case "modified": self = .modified
        case "errors": self = .errors
        case "phone": self = .phone
        case "assistant": self = Distribution.isAppStore ? .all : .assistant
        case "rules": self = .rules
        case "setup": self = .setup
        default: self = .all
        }
    }

    var pageTitle: String {
        switch self {
        case .all: return "全部请求"
        case .pinned: return "收藏"
        case .modified: return "已改写 / Mock"
        case .errors: return "错误"
        case .domain(let name), .host(let name): return name
        case .phone: return "连接手机"
        case .assistant: return "AI 规则助手"
        case .rules: return "改包规则"
        case .setup: return "证书与设置"
        }
    }
}

/// What the phone scans to pair with this Mac.
struct PhonePairing: Equatable {
    var address: String
    var port: Int
    var username: String
    var password: String
    var url: String
    /// `-FlowkitDemo`: sample values, no proxy is listening.
    var isDemo: Bool

    var hostPort: String { "\(address):\(port)" }
}

/// The one reading of the phone connection that every Mac surface shows. A phone paired in an
/// earlier session is only remembered: it is never shown as connected until it is back online.
enum PhoneLink: Equatable {
    /// LAN access is off.
    case off
    /// LAN access is on but the proxy is not listening, so no phone can reach this Mac.
    case notListening
    /// Listening; no phone has ever paired.
    case waitingForScan
    /// Listening; these phones paired before, none is online now.
    case remembered([String])
    /// The phone app holds the live connection; no proxy traffic yet.
    case appOnline(Int)
    /// Proxy traffic from these phones reached this Mac.
    case capturing([String])

    /// A phone is really talking to this Mac right now.
    var isLive: Bool {
        switch self {
        case .appOnline, .capturing: return true
        default: return false
        }
    }
}

struct DomainNode: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var count: Int
    var hosts: [DomainNode]?
}

enum SearchScope: String, CaseIterable, Identifiable {
    case url = "URL"
    case everything = "URL、头和正文"
    var id: String { rawValue }
}

enum FlowMark: String, CaseIterable, Identifiable, Codable {
    case red, orange, green, blue, purple
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .red: return .red
        case .orange: return .orange
        case .green: return .green
        case .blue: return .blue
        case .purple: return .purple
        }
    }
    var title: String {
        switch self {
        case .red: return "红"
        case .orange: return "橙"
        case .green: return "绿"
        case .blue: return "蓝"
        case .purple: return "紫"
        }
    }
}

struct EditableRow: Identifiable, Hashable {
    var id = UUID()
    var enabled = true
    var name: String
    var value: String

    static func rows(_ headers: [Header]) -> [EditableRow] {
        headers.map { EditableRow(name: $0.name, value: $0.value) }
    }

    static func headers(_ rows: [EditableRow]) -> [Header] {
        rows.filter { $0.enabled && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { Header(name: $0.name.trimmingCharacters(in: .whitespaces), value: $0.value) }
    }
}

@MainActor
final class AppModel: ObservableObject {
    // Capture list
    @Published var flows: [Flow] = [] { didSet { scheduleRecompute(immediate: false) } }
    @Published private(set) var visible: [Flow] = []
    @Published private(set) var domainTree: [DomainNode] = []
    @Published var selection: Set<UUID> = []
    @Published var sidebar: SidebarItem? = .all {
        didSet {
            guard sidebar != oldValue else { return }
            if sidebar?.isTraffic ?? true { scheduleRecompute(immediate: true) }
            savePageSoon()
        }
    }
    @Published var kindFilter: FlowKind? { didSet { scheduleRecompute(immediate: true) } }
    @Published var search = "" { didSet { scheduleRecompute(immediate: true) } }
    @Published var searchScope: SearchScope = .url { didSet { scheduleRecompute(immediate: true) } }
    @Published var methodFilter = "" { didSet { scheduleRecompute(immediate: true) } }
    @Published var statusFilter = "" { didSet { scheduleRecompute(immediate: true) } }
    @Published var hideConnect = true { didSet { scheduleRecompute(immediate: true) } }
    @Published var onlyRewritten = false { didSet { scheduleRecompute(immediate: true) } }
    @Published var sortOrder: [KeyPathComparator<Flow>] = [KeyPathComparator(\Flow.startedAt, order: .reverse)] {
        didSet { scheduleRecompute(immediate: true) }
    }
    @Published var pinned: Set<UUID> = [] { didSet { scheduleRecompute(immediate: true) } }
    @Published var marks: [UUID: FlowMark] = [:]
    @Published var sessionName: String?

    // Proxy
    @Published var running = false
    @Published var portText = "8899"
    @Published var allowLAN = false
    @Published var username = "flowkit"
    @Published var password = ""
    @Published var systemProxy = false
    @Published var bypassText = ""
    @Published var statusMessage = "未启动"
    /// A clear/delete that would also drop favorites or color marks, waiting for confirmation.
    @Published var pendingDeletion: PendingDeletion?
    @Published var errorText: String?
    @Published var caTrustText = "启动一次后会生成证书。"
    @Published var caTrusted: Bool?
    @Published var caExists = false
    @Published var installingTrust = false
    @Published var caTrustError: String?
    @Published var phoneStatus = PhoneConnectionSnapshot()
    private var savedPairedPhones: [String] = []

    // Mac VPN / Upstream Proxy
    @Published var upstreamMode: UpstreamMode = .auto
    @Published var upstreamHost = "127.0.0.1"
    @Published var upstreamPortText = "7890"
    @Published var upstreamUsername = ""
    @Published var upstreamPassword = ""
    @Published var upstreamBypassLocal = true
    @Published var detectedTUNInterfaces: [String] = []
    @Published var detectedSystemUpstream: UpstreamProxy?
    @Published var vpnTestState: VPNTestState = .idle

    // Preferences
    @Published var autoStart = false
    @Published var autoSystemProxy = false
    @Published var maxFlows = 5000
    @Published var onboarded = false

    // Sheets
    @Published var showOnboarding = false
    @Published var onboardingStep = 0
    @Published var dismissedBannerKey: String?

    // Phone pairing page
    /// True while `ensurePhonePairing()` is turning on LAN access / starting the proxy.
    @Published var preparingPhonePairing = false
    /// Why the last automatic pairing attempt failed, shown in place of the QR code.
    @Published var phonePairingError: String?

    // AI assistant: Recordings, QX Bundles & MCP Bridge
    @Published var activeRecording: RecordingSession?
    @Published var recordings: [RecordingSession] = []
    @Published var qxBundles: [QXRuleBundle] = []
    @Published var selectedBundleID: UUID?
    @Published var qxPolicyMapping: QXPolicyMapping = QXPolicyMapping()
    @Published var trialHitCounts: [UUID: Int] = [:]
    @Published var recentAssistantDomains: [DomainSummary] = []
    @Published var lastExportResult: QXExportResult?
    @Published var mcpBridgeRunning = false
    @Published var mcpBridgePort = 0
    @Published var showMCPSetup = false
    /// App Store build: guided manual system-proxy setup (the sandbox cannot change it for the user).
    @Published var showManualProxy = false
    var mcpBridge: MCPBridgeServer?

    // Rules
    @Published var rules: [RewriteRule] = []
    @Published var selectedRuleID: UUID?
    @Published var rulesCategory: RulesCategory? = .kind(.rewrite)

    // Breakpoint editor
    @Published var editorToken: UUID?
    @Published var editorFlowID: UUID?
    @Published var editorPhase: BreakPhase = .request
    @Published var editorHeaders: [EditableRow] = []
    @Published var editorStatus = ""
    @Published var editorBody = ""
    @Published var editorNote = ""
    @Published var editorBodyTouched = false
    @Published var editorStartedAt = Date()

    // Composer
    @Published var composer = ComposerState()
    @Published var composerResult: ComposerResult?
    @Published var composerSending = false
    @Published var composerHistory: [ComposerState] = []

    let demoMode = CommandLine.arguments.contains("-FlowkitDemo")
    private var server: ProxyServer?
    private var authority: CertificateAuthority?
    private var listenerID: UUID?
    private let relay = EnvelopeRelay()
    private var editorInitialHeaders: [Header] = []
    private var editorInitialStatus = ""
    private var editorOriginal = HTTPMessage()
    private var proxyRecoveryDone = false
    private var recomputeScheduled = false
    private var recomputeWorkItem: DispatchWorkItem?
    private var lastRecomputeAt: TimeInterval = 0
    private var pageSaveScheduled = false
    /// Page to open once the sidebar is on screen (restored page or -FlowkitShot). Setting the
    /// selection before the sidebar exists gets overwritten when the sidebar list first loads.
    private var launchPage: SidebarItem?

    init() {
        relay.bind(self)
        load()
        loadQXBundles()
        loadExistingAuthority()
        if !demoMode && !Distribution.isAppStore {
            startMCPBridge()
        }
        if Distribution.isAppStore {
            // The user changes the proxy in System Settings; re-read it whenever they come back.
            NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshManualProxyState() }
            }
        }
        if !demoMode && SystemProxy.hasSnapshot {
            statusMessage = "正在恢复上次的系统代理…"
            Task.detached {
                let message = SystemProxy.restoreIfNeeded()
                await MainActor.run { [weak self] in
                    self?.finishRecovery(message)
                }
            }
        } else {
            proxyRecoveryDone = true
        }
        if demoMode {
            flows = DemoSession.flows()
            pinned = [flows[0].id]
            marks[flows[3].id] = .red
            selection = [flows[0].id]
            statusMessage = "演示数据（未启动代理）"
            sessionName = "演示会话"
            #if DEBUG
            // Screenshot helper (debug builds, demo data only): -FlowkitShot phone|assistant|rules|setup|empty
            let args = CommandLine.arguments
            if let index = args.firstIndex(of: "-FlowkitShot"), index + 1 < args.count {
                launchPage = SidebarItem(storageKey: args[index + 1])
                // The device chooser shown before anything is captured.
                if args[index + 1] == "empty" { flows = [] }
            }
            #endif
        } else {
            refreshMacVPNEnvironment()
            if !onboarded { showOnboarding = true }
            if autoStart {
                Task {
                    await start()
                    if autoSystemProxy && running { setSystemProxy(true, userInitiated: false) }
                }
            }
        }
        recompute()
    }

    // MARK: - Selection

    var selected: Flow? {
        guard selection.count == 1, let id = selection.first else { return nil }
        return flow(id)
    }

    func flow(_ id: UUID) -> Flow? {
        flows.first { $0.id == id }
    }

    var selectedFlows: [Flow] {
        flows.filter { selection.contains($0.id) }
    }

    func select(_ id: UUID) {
        selection = [id]
    }

    var waitingBreakpoints: [Flow] {
        flows.filter { $0.phase == .waitingBreakpoint }
    }

    // MARK: - Filtering

    private func scheduleRecompute(immediate: Bool = true) {
        if immediate {
            recomputeWorkItem?.cancel()
            recomputeWorkItem = nil
            guard !recomputeScheduled else { return }
            recomputeScheduled = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.recomputeScheduled = false
                    self.recompute()
                }
            }
            return
        }

        if recomputeScheduled || recomputeWorkItem != nil { return }
        let elapsed = CFAbsoluteTimeGetCurrent() - lastRecomputeAt
        let minInterval = 0.08
        if elapsed >= minInterval {
            recomputeScheduled = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.recomputeScheduled = false
                    self.recompute()
                }
            }
        } else {
            let delay = max(0.01, minInterval - elapsed)
            let item = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.recomputeWorkItem = nil
                    self.recompute()
                }
            }
            recomputeWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    func recompute() {
        lastRecomputeAt = CFAbsoluteTimeGetCurrent()
        let needle = search.trimmingCharacters(in: .whitespaces)
        let method = methodFilter.trimmingCharacters(in: .whitespaces)
        let status = statusFilter.trimmingCharacters(in: .whitespaces)
        var list = flows.filter { flow in
            if hideConnect && flow.method == "CONNECT" && sidebar != .errors { return false }
            if onlyRewritten && !(flow.rewritten || flow.mappedNote != nil) { return false }
            switch sidebar ?? .all {
            case .all, .phone, .assistant, .rules, .setup: break
            case .pinned: if !pinned.contains(flow.id) { return false }
            case .modified: if !(flow.rewritten || flow.mappedNote != nil || flow.isReplay) { return false }
            case .errors: if !flow.isError { return false }
            case .domain(let root): if Self.rootDomain(flow.host) != root { return false }
            case .host(let host): if flow.host != host { return false }
            }
            if let kindFilter, flow.kind != kindFilter { return false }
            if !method.isEmpty && flow.method.caseInsensitiveCompare(method) != .orderedSame { return false }
            if !status.isEmpty {
                let code = flow.statusCode.map(String.init) ?? ""
                if !code.hasPrefix(status) { return false }
            }
            if !needle.isEmpty && !Self.matches(flow, needle: needle, scope: searchScope) { return false }
            return true
        }
        list.sort(using: sortOrder)
        visible = list
        domainTree = Self.buildTree(flows)
        refreshAssistantMetrics()
    }

    private static func matches(_ flow: Flow, needle: String, scope: SearchScope) -> Bool {
        let head = "\(flow.method) \(flow.urlString) \(flow.statusCode ?? 0)"
        if head.localizedCaseInsensitiveContains(needle) { return true }
        guard scope == .everything else { return false }
        for message in [flow.requestFinal, flow.responseFinal ?? flow.responseOriginal].compactMap({ $0 }) {
            if message.headers.contains(where: { "\($0.name): \($0.value)".localizedCaseInsensitiveContains(needle) }) { return true }
            if message.body.count < 2_000_000, let text = Inspect.bodyText(message), text.localizedCaseInsensitiveContains(needle) { return true }
        }
        return false
    }

    static func rootDomain(_ host: String) -> String {
        if host.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" }) { return host }
        let parts = host.split(separator: ".")
        guard parts.count > 2 else { return host }
        let twoLevel: Set<String> = ["com.cn", "net.cn", "org.cn", "gov.cn", "co.uk", "co.jp", "com.hk", "com.tw", "com.au"]
        let lastTwo = parts.suffix(2).joined(separator: ".")
        if twoLevel.contains(lastTwo), parts.count > 3 { return parts.suffix(3).joined(separator: ".") }
        return lastTwo
    }

    private static func buildTree(_ flows: [Flow]) -> [DomainNode] {
        var hosts: [String: Int] = [:]
        for flow in flows where flow.method != "CONNECT" || flow.breakpointNote == "旁路，未解密" {
            hosts[flow.host, default: 0] += 1
        }
        var roots: [String: [String: Int]] = [:]
        for (host, count) in hosts {
            roots[rootDomain(host), default: [:]][host] = count
        }
        return roots.map { root, children in
            let total = children.values.reduce(0, +)
            let nodes = children.map { DomainNode(name: $0.key, count: $0.value, hosts: nil) }
                .sorted { $0.name < $1.name }
            let single = nodes.count == 1 && nodes[0].name == root
            return DomainNode(name: root, count: total, hosts: single ? nil : nodes)
        }
        .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    var activeFilterCount: Int {
        [!methodFilter.isEmpty, !statusFilter.isEmpty, !hideConnect, onlyRewritten].filter { $0 }.count
    }

    func resetFilters() {
        methodFilter = ""
        statusFilter = ""
        hideConnect = true
        onlyRewritten = false
        kindFilter = nil
        search = ""
        sidebar = .all
    }

    // MARK: - Proxy lifecycle

    var listenAddress: String {
        guard running else { return "未监听" }
        return allowLAN ? "0.0.0.0:\(activePort)" : "127.0.0.1:\(activePort)"
    }

    var activePort: Int {
        server?.port ?? Int(portText) ?? 8899
    }

    var phoneLines: PhoneGuide? {
        guard running, allowLAN, let server else { return nil }
        return server.phoneGuide
    }

    /// The pairing QR payload, or nil until LAN access is on and the proxy has a LAN address.
    var phonePairing: PhonePairing? {
        if demoMode {
            return PhonePairing(
                address: "192.168.1.23", port: 8899, username: "flowkit", password: "demo",
                url: "http://192.168.1.23:8899/flowkit/pair?token=demo", isDemo: true
            )
        }
        guard let guide = phoneLines, let address = guide.lanAddress else { return nil }
        let token = password.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? password
        return PhonePairing(
            address: address, port: guide.port, username: guide.username, password: password,
            url: "http://\(address):\(guide.port)/flowkit/pair?token=\(token)", isDemo: false
        )
    }

    var phoneLink: PhoneLink {
        guard allowLAN else { return .off }
        guard running else { return .notListening }
        if !phoneStatus.activeProxyPhones.isEmpty { return .capturing(phoneStatus.activeProxyPhones) }
        if phoneStatus.liveViewerCount > 0 { return .appOnline(phoneStatus.liveViewerCount) }
        if !phoneStatus.pairedAddresses.isEmpty { return .remembered(phoneStatus.pairedAddresses) }
        return .waitingForScan
    }

    /// Opening the 连接手机 page: turn on LAN access and start the proxy so the QR code shows at once.
    /// Never touches the macOS system proxy; a running capture keeps its system proxy across the restart.
    /// Synchronous so the "preparing" state is set before the page's first frame.
    func ensurePhonePairing() {
        guard !demoMode, !preparingPhonePairing else { return }
        guard !allowLAN || !running else { phonePairingError = nil; return }
        preparingPhonePairing = true
        phonePairingError = nil
        Task {
            if !allowLAN { await setAllowLAN(true) }
            if !running {
                await start()
                if !running {
                    // Show the reason next to the QR code instead of a separate alert.
                    phonePairingError = errorText ?? "代理没能启动，请检查端口是否被占用。"
                    errorText = nil
                }
            }
            preparingPhonePairing = false
        }
    }

    /// Called by the main window once it has appeared.
    func applyLaunchPage() {
        guard let page = launchPage else { return }
        launchPage = nil
        sidebar = page
    }

    func navigate(_ item: SidebarItem) {
        if item == .assistant && Distribution.isAppStore { return }
        sidebar = item
    }

    /// Shown on the sidebar's 证书与设置 row.
    var setupWarningCount: Int {
        caTrusted == true ? 0 : 1
    }

    private func savePageSoon() {
        guard !pageSaveScheduled else { return }
        pageSaveScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.pageSaveScheduled = false
                self?.save()
            }
        }
    }

    var certificateURL: URL? {
        authority?.certificateURL
    }

    var setupIssues: Int {
        var count = 0
        if caTrusted != true { count += 1 }
        if !running { count += 1 }
        if running && !systemProxy && !allowLAN { count += 1 }
        return count
    }

    var activeRuleCount: Int {
        rules.filter(\.enabled).count
    }

    func openOnboarding(step: Int = 0) {
        onboardingStep = max(0, min(3, step))
        refreshTrust()
        showOnboarding = true
    }

    /// Unified primary button: stops if running, otherwise starts proxy and enables system proxy.
    func toggleQuickCapture() async {
        if running {
            await stop()
        } else {
            await quickStart()
        }
    }

    func toggleRun() async {
        if running {
            await stop()
        } else {
            await start()
        }
    }

    func start() async {
        guard !running else { return }
        guard !demoMode else {
            errorText = "演示模式不会启动代理。去掉 -FlowkitDemo 参数后再试。"
            return
        }
        let port = Int(portText) ?? 8899
        guard (1...65535).contains(port) else {
            errorText = "端口要在 1 到 65535 之间。"
            return
        }
        if allowLAN && password.isEmpty {
            password = Self.randomPassword()
        }
        do {
            let authority = try CertificateAuthority(directory: AppPaths.ca)
            self.authority = authority
            caExists = true
            let (tun, detectedProxy) = await Task.detached {
                (NetworkInspector.activeTUNInterfaces(), SystemProxy.detectExternalProxy(excludingPort: port))
            }.value
            detectedTUNInterfaces = tun
            detectedSystemUpstream = detectedProxy
            let configuration = ProxyConfiguration(
                host: allowLAN ? "0.0.0.0" : "127.0.0.1",
                port: port,
                username: username.isEmpty ? "flowkit" : username,
                password: password,
                requireLoopbackAuth: false,
                advertiseBonjour: allowLAN,
                breakpointTimeout: 120,
                upstreamProxy: effectiveUpstreamProxy,
                vpnSummary: vpnStatusSummary
            )
            let server = try await ProxyServer.start(
                configuration: configuration,
                authority: authority,
                rules: combinedProxyRules(),
                bypassHosts: bypassHosts,
                initialPairedAddresses: Set(savedPairedPhones),
                onPhoneStatusChange: { [weak self] snapshot in
                    Task { @MainActor [weak self] in
                        self?.applyPhoneStatus(snapshot)
                    }
                }
            )
            server.update(qxBundles: qxBundles, policyMapping: qxPolicyMapping)
            self.server = server
            phoneStatus = server.phoneStatus
            listenerID = server.hub.addListener { [relay] envelope in
                relay.emit(envelope)
            }
            portText = String(server.port)
            running = true
            statusMessage = allowLAN ? "正在监听局域网 \(server.port)" : "正在监听本机 \(server.port)"
            save()
            refreshTrust()
        } catch {
            errorText = "启动失败：\(error.localizedDescription)"
            running = false
        }
    }

    func stop() async {
        await shutdown(restoreProxy: true)
        statusMessage = "已停止"
    }

    private func shutdown(restoreProxy: Bool) async {
        if restoreProxy && (systemProxy || SystemProxy.hasSnapshot) {
            await restoreSystemProxy()
        }
        if let listenerID {
            server?.hub.removeListener(listenerID)
            self.listenerID = nil
        }
        let stopping = server
        server = nil
        running = false
        editorToken = nil
        // Stopped: no phone can be online. Remembered pairings come back with the next start.
        phoneStatus = PhoneConnectionSnapshot()
        await stopping?.stop()
    }

    private func applyPhoneStatus(_ snapshot: PhoneConnectionSnapshot) {
        let hadTraffic = !phoneStatus.activeProxyPhones.isEmpty
        phoneStatus = snapshot
        if snapshot.pairedAddresses != savedPairedPhones {
            savedPairedPhones = snapshot.pairedAddresses
            save()
        }
        if !hadTraffic, let ip = snapshot.activeProxyPhones.first {
            statusMessage = "已收到手机 (\(ip)) 的代理流量"
        }
    }

    func restartIfRunning() async {
        guard running else { return }
        let keepProxy = systemProxy
        await shutdown(restoreProxy: false)
        await start()
        if keepProxy && running {
            setSystemProxy(true)
        }
    }

    func updateCredentials() async {
        if username.trimmingCharacters(in: .whitespaces).isEmpty {
            username = "flowkit"
        }
        save()
        if running {
            await restartIfRunning()
        }
    }

    func rotatePassword() async {
        password = Self.randomPassword()
        savedPairedPhones = []
        phoneStatus = PhoneConnectionSnapshot()
        save()
        if running {
            await restartIfRunning()
        }
    }

    struct PendingDeletion: Identifiable {
        let id = UUID()
        /// `nil` means clear every record.
        let ids: Set<UUID>?
        let pinnedCount: Int
        let markedCount: Int

        var title: String { ids == nil ? "清空全部记录？" : "删除所选的 \(ids!.count) 条记录？" }
        var actionTitle: String { ids == nil ? "清空" : "删除" }
        var message: String {
            var parts: [String] = []
            if pinnedCount > 0 { parts.append("\(pinnedCount) 条收藏") }
            if markedCount > 0 { parts.append("\(markedCount) 条颜色标记") }
            return "其中 \(parts.joined(separator: "、"))也会一起清除，且无法恢复。"
        }
    }

    /// Clears right away unless favorites or marks would be lost; then asks first.
    func requestClear() {
        let deletion = PendingDeletion(ids: nil, pinnedCount: pinned.count, markedCount: marks.count)
        if deletion.pinnedCount + deletion.markedCount == 0 { clear() } else { pendingDeletion = deletion }
    }

    /// Deletes right away unless favorites or marks would be lost; then asks first.
    func requestDelete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let deletion = PendingDeletion(
            ids: ids,
            pinnedCount: pinned.intersection(ids).count,
            markedCount: ids.filter { marks[$0] != nil }.count
        )
        if deletion.pinnedCount + deletion.markedCount == 0 { delete(ids) } else { pendingDeletion = deletion }
    }

    func confirmPendingDeletion() {
        guard let deletion = pendingDeletion else { return }
        pendingDeletion = nil
        if let ids = deletion.ids { delete(ids) } else { clear() }
    }

    func clear() {
        server?.hub.reset()
        flows = []
        selection = []
        editorToken = nil
        pinned = []
        marks = [:]
        sessionName = nil
        statusMessage = running ? "已清空，继续抓包中" : "已清空"
    }

    func delete(_ ids: Set<UUID>) {
        flows.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
        pinned.subtract(ids)
        for id in ids { marks[id] = nil }
    }

    func togglePin(_ ids: Set<UUID>) {
        let allPinned = ids.allSatisfy { pinned.contains($0) }
        if allPinned { pinned.subtract(ids) } else { pinned.formUnion(ids) }
    }

    func mark(_ ids: Set<UUID>, _ mark: FlowMark?) {
        for id in ids { marks[id] = mark }
    }

    func pushRuntime() {
        server?.update(rules: combinedProxyRules(), bypassHosts: bypassHosts)
        server?.update(upstreamProxy: effectiveUpstreamProxy, vpnSummary: vpnStatusSummary)
        server?.update(qxBundles: qxBundles, policyMapping: qxPolicyMapping)
        save()
    }

    // MARK: - Mac VPN / Upstream Proxy Sharing

    var effectiveUpstreamProxy: UpstreamProxy? {
        switch upstreamMode {
        case .auto:
            return detectedSystemUpstream
        case .direct:
            return nil
        case .http, .socks5:
            let host = upstreamHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty, let port = Int(upstreamPortText.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65535).contains(port) else {
                return nil
            }
            return UpstreamProxy(
                scheme: upstreamMode == .http ? .http : .socks5,
                host: host,
                port: port,
                username: upstreamUsername,
                password: upstreamPassword,
                bypassLocal: upstreamBypassLocal
            )
        }
    }

    var vpnSharingActive: Bool {
        upstreamMode != .direct && (effectiveUpstreamProxy != nil || !detectedTUNInterfaces.isEmpty)
    }

    var vpnStatusSummary: String {
        switch upstreamMode {
        case .direct:
            return "直连模式（仅走本机路由）"
        case .auto:
            if let proxy = effectiveUpstreamProxy {
                return "共享电脑代理 VPN (\(proxy.displayAddress))"
            }
            if let tun = detectedTUNInterfaces.first {
                return "共享电脑 TUN VPN (\(tun))"
            }
            return "跟随电脑当前网络"
        case .http, .socks5:
            if let proxy = effectiveUpstreamProxy {
                return "上游代理 \(proxy.displayAddress)"
            }
            return "上游代理地址未填完整"
        }
    }

    var vpnCompactLabel: String {
        switch upstreamMode {
        case .direct:
            return "直连出口"
        case .auto:
            if let proxy = effectiveUpstreamProxy {
                return "共享 VPN · \(proxy.port)"
            }
            if !detectedTUNInterfaces.isEmpty {
                return "共享电脑 VPN"
            }
            return "跟随电脑网络"
        case .http, .socks5:
            if let proxy = effectiveUpstreamProxy {
                return "上游 \(proxy.scheme.title):\(proxy.port)"
            }
            return "上游未配置"
        }
    }

    func refreshMacVPNEnvironment() {
        guard !demoMode else { return }
        let excludedPort = activePort
        Task.detached {
            let tun = NetworkInspector.activeTUNInterfaces()
            let detected = SystemProxy.detectExternalProxy(excludingPort: excludedPort)
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.detectedTUNInterfaces = tun
                self.detectedSystemUpstream = detected
                self.server?.update(upstreamProxy: self.effectiveUpstreamProxy, vpnSummary: self.vpnStatusSummary)
            }
        }
    }

    func applyUpstreamSettings() {
        vpnTestState = .idle
        server?.update(upstreamProxy: effectiveUpstreamProxy, vpnSummary: vpnStatusSummary)
        save()
        statusMessage = "出口已更新：\(vpnStatusSummary)"
    }

    func testVPNConnectivity() async {
        guard running else {
            vpnTestState = .failed("请先启动 Flowkit 抓包后再测试。")
            return
        }
        vpnTestState = .testing
        let port = activePort
        let caDER = authority?.certificateDER
        let result: VPNTestState = await Task.detached {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 4
            config.timeoutIntervalForResource = 4
            config.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 1,
                kCFNetworkProxiesHTTPProxy as String: "127.0.0.1",
                kCFNetworkProxiesHTTPPort as String: port,
                kCFNetworkProxiesHTTPSEnable as String: 1,
                kCFNetworkProxiesHTTPSProxy as String: "127.0.0.1",
                kCFNetworkProxiesHTTPSPort as String: port,
            ]
            let delegate = LocalCATrustDelegate(caDER: caDER)
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }

            let started = Date()
            do {
                guard let checkURL = URL(string: "https://www.google.com/generate_204") else {
                    return .failed("检测地址无效")
                }
                async let ipTask: String? = {
                    guard let ipURL = URL(string: "https://api.ipify.org") else { return nil }
                    var ipReq = URLRequest(url: ipURL)
                    ipReq.timeoutInterval = 2.2
                    guard let (ipData, ipResp) = try? await session.data(for: ipReq),
                          (ipResp as? HTTPURLResponse)?.statusCode == 200,
                          let raw = String(data: ipData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !raw.isEmpty else {
                        return nil
                    }
                    return raw
                }()

                let (_, response) = try await session.data(from: checkURL)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
                guard (200..<400).contains(code) else {
                    return .failed("外网返回状态码 \(code)，请检查电脑 VPN 是否已开启。")
                }
                let ipText = await ipTask
                return .reachable(egressIP: ipText, latencyMs: ms)
            } catch {
                return .failed("无法通过 Flowkit 连通外网：\(error.localizedDescription)")
            }
        }.value
        vpnTestState = result
    }

    func setAllowLAN(_ enabled: Bool) async {
        allowLAN = enabled
        if enabled && password.isEmpty {
            password = Self.randomPassword()
        }
        save()
        if running {
            await restartIfRunning()
        }
    }

    /// App Store build: reflect whether the system proxy (set by hand) points at the running proxy.
    func refreshManualProxyState() {
        guard Distribution.isAppStore, !demoMode else { return }
        systemProxy = running && SystemProxy.pointsToLocal(port: activePort)
    }

    /// `userInitiated: false` (e.g. auto-start at launch) never opens the manual-setup guide.
    func setSystemProxy(_ enabled: Bool, userInitiated: Bool = true) {
        guard !demoMode else {
            errorText = "演示模式不会修改系统代理。"
            return
        }
        guard proxyRecoveryDone else {
            statusMessage = "正在恢复上次的系统代理…"
            return
        }
        guard !enabled || running else {
            errorText = "请先开始抓包，再打开系统代理。"
            return
        }
        if Distribution.isAppStore {
            refreshManualProxyState()
            if userInitiated && enabled != systemProxy { showManualProxy = true }
            return
        }
        let port = activePort
        statusMessage = enabled ? "正在设置系统代理…" : "正在恢复系统代理…"
        Task.detached {
            do {
                if enabled {
                    try SystemProxy.install(host: "127.0.0.1", port: port)
                } else {
                    try SystemProxy.restore()
                }
                await MainActor.run {
                    self.systemProxy = enabled
                    self.statusMessage = enabled ? "系统代理已指向 127.0.0.1:\(port)" : "已恢复原来的系统代理"
                    self.refreshMacVPNEnvironment()
                }
            } catch {
                await MainActor.run {
                    self.systemProxy = SystemProxy.hasSnapshot
                    self.errorText = error.localizedDescription
                }
            }
        }
    }

    /// One-click capture: start the proxy and point the system at it.
    func quickStart() async {
        if !running { await start() }
        refreshManualProxyState()
        if running && !systemProxy { setSystemProxy(true) }
    }

    // MARK: - Live updates

    func apply(_ envelope: LiveEnvelope) {
        applyBatch([envelope])
    }

    func applyBatch(_ envelopes: [LiveEnvelope]) {
        guard !envelopes.isEmpty else { return }
        var updatedFlows = flows
        var didChangeFlows = false
        var latestBreakpoint: Flow?
        var overflowIDs: [UUID] = []

        for envelope in envelopes {
            switch envelope.type {
            case "remove":
                // The hub trims to a short history for phones; the Mac keeps its own longer list.
                continue
            case "upsert":
                guard let flow = envelope.flow else { continue }
                let wasWaiting = updatedFlows.first(where: { $0.id == flow.id })?.phase == .waitingBreakpoint
                let isNewBreakpoint = flow.phase == .waitingBreakpoint && !wasWaiting
                LiveCoding.apply(envelope, to: &updatedFlows)
                didChangeFlows = true
                if isNewBreakpoint {
                    latestBreakpoint = flow
                }
            default:
                LiveCoding.apply(envelope, to: &updatedFlows)
                didChangeFlows = true
            }
        }

        if didChangeFlows {
            if updatedFlows.count > maxFlows {
                overflowIDs = updatedFlows.suffix(updatedFlows.count - maxFlows).map(\.id)
                updatedFlows.removeLast(updatedFlows.count - maxFlows)
            }
            flows = updatedFlows
            if !overflowIDs.isEmpty {
                pinned.subtract(overflowIDs)
            }
        }

        if let bp = latestBreakpoint {
            if editorToken == nil { selection = [bp.id] }
            NSApp.requestUserAttention(.informationalRequest)
            statusMessage = "断点：\(bp.method) \(bp.host)\(bp.pathOnly)"
        }

        let validSelection = selection.filter { id in flows.contains { $0.id == id } }
        if validSelection != selection {
            selection = validSelection
        }
        if let selected {
            syncEditor(selected)
        } else if let editorFlowID, flow(editorFlowID)?.phase != .waitingBreakpoint {
            editorToken = nil
        }
    }

    // MARK: - Certificate

    private func loadExistingAuthority() {
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: AppPaths.ca.path)) ?? []
        guard !contents.isEmpty, let authority = try? CertificateAuthority(directory: AppPaths.ca) else { return }
        self.authority = authority
        caExists = true
        refreshTrust()
    }

    func prepareCertificate() {
        do {
            authority = try CertificateAuthority(directory: AppPaths.ca)
            caExists = true
            refreshTrust()
        } catch {
            errorText = "生成证书失败：\(error.localizedDescription)"
        }
    }

    func revealCertificate() {
        guard let url = certificateURL else {
            errorText = "请先生成证书。"
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openCertificate() {
        guard let url = certificateURL else {
            errorText = "请先生成证书。"
            return
        }
        NSWorkspace.shared.open(url)
    }

    nonisolated private static func evaluateCATrust(der: Data?, path: String) -> Bool {
        let inProcessTrusted: Bool = {
            guard let der, let cert = SecCertificateCreateWithData(nil, der as CFData) else { return false }
            var trust: SecTrust?
            guard SecTrustCreateWithCertificates(cert, SecPolicyCreateBasicX509(), &trust) == errSecSuccess, let trust else { return false }
            return SecTrustEvaluateWithError(trust, nil)
        }()
        if inProcessTrusted { return true }
        #if APP_STORE
        _ = path
        return false
        #else
        return Shell.run("/usr/bin/security", ["verify-cert", "-c", path]).status == 0
        #endif
    }

    private func applyTrustResult(_ trusted: Bool) {
        if trusted {
            caTrusted = true
            caTrustError = nil
            caTrustText = "系统已信任 Flowkit CA，可以解密 HTTPS。"
        } else {
            caTrusted = false
            caTrustText = "系统还没有信任 Flowkit CA，HTTPS 正文会看不到。"
        }
    }

    func refreshTrust() {
        guard let path = certificateURL?.path else {
            caTrustText = "还没有生成证书。"
            caTrusted = nil
            return
        }
        let der = authority?.certificateDER
        Task.detached(priority: .userInitiated) {
            let trusted = Self.evaluateCATrust(der: der, path: path)
            await MainActor.run { [weak self] in
                self?.applyTrustResult(trusted)
            }
        }
    }

    /// Adds the CA to the login keychain and marks it Always Trust in User Trust Settings
    /// via native Security.framework (triggers macOS Touch ID / password sheet directly in GUI session).
    func installTrust() {
        guard !demoMode else {
            caTrustError = "演示模式不会修改钥匙串。"
            return
        }
        if certificateURL == nil { prepareCertificate() }
        guard let der = authority?.certificateDER, let path = certificateURL?.path else { return }
        installingTrust = true
        caTrustError = nil
        Task.detached {
            let outcome = TrustInstaller.installAndTrust(derData: der, certificatePath: path)
            let trusted = Self.evaluateCATrust(der: der, path: path)
            await MainActor.run {
                self.installingTrust = false
                self.applyTrustResult(trusted)
                if self.caTrusted == true {
                    self.caTrustError = nil
                    self.statusMessage = "Flowkit CA 证书已信任"
                } else if let message = outcome.errorMessage {
                    self.caTrustError = message
                } else if !outcome.cancelled {
                    self.caTrustError = "系统尚未生效，请点「打开证书」在钥匙串里将 Flowkit CA 设为「始终信任」，再点「重新检查」。"
                }
            }
        }
    }

    func finishOnboarding() {
        onboarded = true
        showOnboarding = false
        save()
    }

    // MARK: - Export / sessions

    func exportHAR(_ ids: Set<UUID>? = nil) {
        let list = ids.map { set in flows.filter { set.contains($0.id) } } ?? visible
        guard !list.isEmpty else {
            errorText = "没有可导出的记录。"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "har") ?? .json]
        panel.nameFieldStringValue = "flowkit-\(Self.stamp()).har"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try HAR.export(flows: list).write(to: url)
            statusMessage = "已导出 \(list.count) 条到 \(url.lastPathComponent)"
        } catch {
            errorText = "导出失败：\(error.localizedDescription)"
        }
    }

    func saveSession() {
        guard !flows.isEmpty else {
            errorText = "没有可保存的记录。"
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: SessionArchive.fileExtension) ?? .json]
        panel.nameFieldStringValue = "flowkit-\(Self.stamp()).\(SessionArchive.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SessionArchive(flows: flows).encoded().write(to: url, options: .atomic)
            sessionName = url.deletingPathExtension().lastPathComponent
            statusMessage = "已保存 \(flows.count) 条到 \(url.lastPathComponent)"
        } catch {
            errorText = "保存失败：\(error.localizedDescription)"
        }
    }

    func openSession() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [
            UTType(filenameExtension: SessionArchive.fileExtension) ?? .json,
            UTType(filenameExtension: "har") ?? .json,
            .json,
        ]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openSession(at: url)
    }

    func openSession(at url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let loaded = try SessionArchive.load(data)
            let known = Set(flows.map(\.id))
            let fresh = loaded.filter { !known.contains($0.id) }
            flows = (fresh + flows).sorted { $0.startedAt > $1.startedAt }
            sessionName = url.deletingPathExtension().lastPathComponent
            statusMessage = "已打开 \(url.lastPathComponent)：\(fresh.count) 条"
            if let first = fresh.first { selection = [first.id] }
        } catch {
            errorText = "打不开 \(url.lastPathComponent)：\(error.localizedDescription)"
        }
    }

    func copy(_ text: String, note: String = "已复制") {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        statusMessage = note
    }

    func copyCode(_ language: CodeExport.Language, flow: Flow) {
        copy(CodeExport.render(language, flow: flow), note: "已复制为 \(language.title)")
    }

    // MARK: - Breakpoints

    func syncEditor(_ flow: Flow) {
        guard flow.phase == .waitingBreakpoint, let breakpoint = flow.breakpoint else {
            if editorFlowID == flow.id || editorToken != nil && editorFlowID != flow.id {
                editorToken = nil
            }
            return
        }
        guard editorToken != breakpoint.token else { return }
        editorToken = breakpoint.token
        editorFlowID = flow.id
        editorPhase = breakpoint.phase
        editorStartedAt = Date()
        editorOriginal = breakpoint.draft
        editorInitialHeaders = breakpoint.draft.headers
        editorHeaders = EditableRow.rows(breakpoint.draft.headers)
        editorInitialStatus = breakpoint.draft.status.map(String.init) ?? ""
        editorStatus = editorInitialStatus
        editorBodyTouched = false
        let decoded = Inspect.bodyText(breakpoint.draft)
        if let text = String(data: breakpoint.draft.body, encoding: .utf8), breakpoint.draft.body.count <= 512_000 {
            editorBody = text
            editorNote = ""
        } else if breakpoint.draft.body.isEmpty {
            editorBody = ""
            editorNote = ""
        } else {
            editorBody = ""
            let hint = decoded != nil ? "正文是压缩过的文本。" : "正文是二进制。"
            editorNote = "\(hint)（\(ByteText.format(breakpoint.draft.body.count))）保持空白会原样放行；输入内容或点「清空正文」才会替换。"
        }
    }

    func continueBreakpoint() {
        guard let token = editorToken, let server else { return }
        var message = HTTPMessage()
        let headers = EditableRow.headers(editorHeaders)
        message.headers = headers == editorInitialHeaders ? editorOriginal.headers : headers
        if editorPhase == .response {
            if editorStatus == editorInitialStatus {
                message.status = editorOriginal.status
            } else {
                message.status = Int(editorStatus) ?? editorOriginal.status
            }
        }
        message.body = editorBodyTouched ? Data(editorBody.utf8) : editorOriginal.body
        message.bodyTruncated = editorBodyTouched ? false : editorOriginal.bodyTruncated
        if editorBodyTouched {
            message.headers.removeAll {
                let name = $0.name.lowercased()
                return name == "content-encoding" || name == "content-length" || name == "transfer-encoding"
            }
            message.headers.append(Header(name: "Content-Length", value: String(message.body.count)))
        }
        server.breakpoints.resolve(token: token, decision: .forward(message))
        editorToken = nil
        statusMessage = "已放行"
        selectNextBreakpoint()
    }

    func dropBreakpoint() {
        guard let token = editorToken, let server else { return }
        server.breakpoints.resolve(token: token, decision: .drop)
        editorToken = nil
        statusMessage = "已丢弃"
        selectNextBreakpoint()
    }

    func selectNextBreakpoint() {
        if let next = waitingBreakpoints.first(where: { $0.id != editorFlowID }) {
            selection = [next.id]
            syncEditor(next)
        }
    }

    func markBodyTouched() {
        editorBodyTouched = true
    }

    func clearEditorBody() {
        editorBody = ""
        editorBodyTouched = true
    }

    func formatEditorJSON() {
        guard let data = editorBody.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: pretty, encoding: .utf8) else {
            statusMessage = "正文不是有效的 JSON"
            return
        }
        editorBody = text
        editorBodyTouched = true
    }

    // MARK: - Persistence

    var bypassHosts: [String] {
        bypassText.split(whereSeparator: \.isNewline).map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
    }

    func addBypass(_ host: String) {
        guard !bypassHosts.contains(host) else { return }
        bypassText = (bypassHosts + [host]).joined(separator: "\n")
        pushRuntime()
        statusMessage = "\(host) 之后只隧道转发，不再解密"
    }

    private func finishRecovery(_ message: String?) {
        proxyRecoveryDone = true
        guard let message else { return }
        if SystemProxy.hasSnapshot {
            systemProxy = true
            errorText = message
        } else {
            systemProxy = false
            statusMessage = message
        }
    }

    private func restoreSystemProxy() async {
        if Distribution.isAppStore {
            // Flowkit stopped but the system may still send traffic to it: walk the user through turning it off.
            systemProxy = false
            if SystemProxy.pointsToAnyLocal() { showManualProxy = true }
            return
        }
        await withCheckedContinuation { continuation in
            Task.detached {
                try? SystemProxy.restore()
                continuation.resume()
            }
        }
        systemProxy = SystemProxy.hasSnapshot
    }

    private func load() {
        guard let data = try? Data(contentsOf: AppPaths.settings),
              let file = try? JSONDecoder().decode(SettingsFile.self, from: data) else { return }
        portText = String(file.port == 0 ? 8899 : file.port)
        allowLAN = file.allowLAN
        username = file.username.isEmpty ? "flowkit" : file.username
        password = file.password
        bypassText = file.bypass
        rules = file.rules
        selectedRuleID = file.rules.first?.id
        autoStart = file.autoStart
        autoSystemProxy = file.autoSystemProxy
        maxFlows = max(200, file.maxFlows)
        onboarded = file.onboarded
        // Older builds also recorded the Mac's own loopback address as a phone.
        savedPairedPhones = file.pairedPhones.filter { !LANAddress.isLoopback($0) }
        upstreamMode = file.upstreamMode
        upstreamHost = file.upstreamHost.isEmpty ? "127.0.0.1" : file.upstreamHost
        upstreamPortText = String(file.upstreamPort == 0 ? 7890 : file.upstreamPort)
        upstreamUsername = file.upstreamUsername
        upstreamPassword = file.upstreamPassword
        upstreamBypassLocal = file.upstreamBypassLocal
        // 连接手机 turns on LAN listening when shown, so a relaunch never lands there on its own.
        let page = SidebarItem(storageKey: file.lastPage)
        launchPage = page == .phone ? nil : page
        qxPolicyMapping = file.qxPolicyMapping
    }

    func save() {
        guard !demoMode else { return }
        var file = SettingsFile()
        file.port = Int(portText) ?? 8899
        file.allowLAN = allowLAN
        file.username = username.isEmpty ? "flowkit" : username
        file.password = password
        file.bypass = bypassText
        file.rules = rules
        file.autoStart = autoStart
        file.autoSystemProxy = autoSystemProxy
        file.maxFlows = maxFlows
        file.onboarded = onboarded
        file.pairedPhones = savedPairedPhones
        file.upstreamMode = upstreamMode
        file.upstreamHost = upstreamHost.trimmingCharacters(in: .whitespacesAndNewlines)
        file.upstreamPort = Int(upstreamPortText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 7890
        file.upstreamUsername = upstreamUsername
        file.upstreamPassword = upstreamPassword
        file.upstreamBypassLocal = upstreamBypassLocal
        file.lastPage = (launchPage ?? sidebar ?? .all).storageKey
        file.qxPolicyMapping = qxPolicyMapping
        guard let data = try? JSONEncoder.pretty.encode(file) else { return }
        try? FileManager.default.createDirectory(at: AppPaths.root, withIntermediateDirectories: true)
        try? data.write(to: AppPaths.settings, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: AppPaths.settings.path)
    }

    private static func randomPassword() -> String {
        let alphabet = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<8).compactMap { _ in alphabet.randomElement() })
    }

    static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}

private final class EnvelopeRelay: @unchecked Sendable {
    private let lock = NSLock()
    private weak var model: AppModel?
    private var pending: [LiveEnvelope] = []
    private var drainScheduled = false

    func bind(_ model: AppModel) {
        lock.lock()
        self.model = model
        lock.unlock()
    }

    func emit(_ envelope: LiveEnvelope) {
        lock.lock()
        pending.append(envelope)
        let shouldSchedule = !drainScheduled
        if shouldSchedule {
            drainScheduled = true
        }
        lock.unlock()
        guard shouldSchedule else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let batch = self.pending
            self.pending.removeAll(keepingCapacity: true)
            self.drainScheduled = false
            let model = self.model
            self.lock.unlock()
            guard !batch.isEmpty else { return }
            MainActor.assumeIsolated {
                model?.applyBatch(batch)
            }
        }
    }
}

enum AppPaths {
    static var root: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flowkit", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var settings: URL { root.appendingPathComponent("settings.json") }
    static var qxBundles: URL { root.appendingPathComponent("qx-bundles.json") }
    static var ca: URL { root.appendingPathComponent("CA", isDirectory: true) }
    static var mapLocal: URL {
        let url = root.appendingPathComponent("MapLocal", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension JSONEncoder {
    static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

enum TrustInstaller {
    struct Outcome: Sendable {
        var succeeded: Bool
        var cancelled: Bool
        var errorMessage: String?
    }

    /// Installs Flowkit CA into the current user's login keychain and marks it Always Trust in
    /// User Trust Settings (`SecTrustSettingsDomain.user`), triggering the native macOS Touch ID / password sheet.
    /// Avoids `NSAppleScript` root shells which fail to write trust settings on modern macOS (Sonoma/Sequoia/Tahoe).
    static func installAndTrust(derData: Data, certificatePath: String) -> Outcome {
        guard let cert = SecCertificateCreateWithData(nil, derData as CFData) else {
            return Outcome(succeeded: false, cancelled: false, errorMessage: "无法解析 Flowkit CA 证书文件。")
        }

        // 1. Add to current user's login keychain (ignore duplicate if already installed).
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: cert,
        ]
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        if addStatus != errSecSuccess && addStatus != errSecDuplicateItem {
            // Non-fatal: cert may already live in System.keychain; still proceed to trust settings.
            _ = addStatus
        }

        // 2. Write Always Trust (nil = trust root for all policies) to User Trust Settings.
        let trustStatus = SecTrustSettingsSetTrustSettings(cert, .user, nil)
        if trustStatus == errSecSuccess {
            return Outcome(succeeded: true, cancelled: false, errorMessage: nil)
        }
        if trustStatus == errSecUserCanceled {
            return Outcome(succeeded: false, cancelled: true, errorMessage: nil)
        }

        #if APP_STORE
        // 3. The sandbox cannot run `security`; hand over to Keychain Access instead.
        _ = certificatePath
        let reason = (SecCopyErrorMessageString(trustStatus, nil) as String?) ?? "OSStatus \(trustStatus)"
        return Outcome(
            succeeded: false,
            cancelled: false,
            errorMessage: "没能自动信任（\(reason)）。请点「打开证书」，在钥匙串访问里双击 Flowkit CA → 信任 → 设为「始终信任」，再点「重新检查」。"
        )
        #else
        // 3. Fallback: invoke `security add-trusted-cert` directly inside the user's GUI session (no root AppleScript).
        let fallback = Shell.run("/usr/bin/security", ["add-trusted-cert", "-r", "trustRoot", certificatePath])
        if fallback.status == 0 {
            return Outcome(succeeded: true, cancelled: false, errorMessage: nil)
        }
        let reason = (SecCopyErrorMessageString(trustStatus, nil) as String?) ?? "OSStatus \(trustStatus)"
        let extra = fallback.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = extra.isEmpty ? reason : "\(reason)（\(extra)）"
        return Outcome(succeeded: false, cancelled: false, errorMessage: "写入信任设置失败：\(detail)")
        #endif
    }
}

private final class LocalCATrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let caCert: SecCertificate?

    init(caDER: Data?) {
        self.caCert = caDER.flatMap { SecCertificateCreateWithData(nil, $0 as CFData) }
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        if let caCert {
            SecTrustSetAnchorCertificates(trust, [caCert] as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, false)
            var error: CFError?
            if SecTrustEvaluateWithError(trust, &error) {
                completionHandler(.useCredential, URLCredential(trust: trust))
                return
            }
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
