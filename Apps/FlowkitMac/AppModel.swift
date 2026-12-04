import AppKit
import FlowCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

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
    }
}

enum SidebarItem: Hashable {
    case all
    case pinned
    case modified
    case errors
    case domain(String)
    case host(String)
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
    @Published var flows: [Flow] = [] { didSet { scheduleRecompute() } }
    @Published private(set) var visible: [Flow] = []
    @Published private(set) var domainTree: [DomainNode] = []
    @Published var selection: Set<UUID> = []
    @Published var sidebar: SidebarItem? = .all { didSet { scheduleRecompute() } }
    @Published var kindFilter: FlowKind? { didSet { scheduleRecompute() } }
    @Published var search = "" { didSet { scheduleRecompute() } }
    @Published var searchScope: SearchScope = .url { didSet { scheduleRecompute() } }
    @Published var methodFilter = "" { didSet { scheduleRecompute() } }
    @Published var statusFilter = "" { didSet { scheduleRecompute() } }
    @Published var hideConnect = true { didSet { scheduleRecompute() } }
    @Published var onlyRewritten = false { didSet { scheduleRecompute() } }
    @Published var sortOrder: [KeyPathComparator<Flow>] = [KeyPathComparator(\Flow.startedAt, order: .reverse)] {
        didSet { scheduleRecompute() }
    }
    @Published var pinned: Set<UUID> = [] { didSet { scheduleRecompute() } }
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
    @Published var errorText: String?
    @Published var caTrustText = "启动一次后会生成证书。"
    @Published var caTrusted: Bool?
    @Published var caExists = false
    @Published var installingTrust = false

    // Preferences
    @Published var autoStart = false
    @Published var autoSystemProxy = false
    @Published var maxFlows = 5000
    @Published var onboarded = false

    // Sheets
    @Published var showPhone = false
    @Published var showOnboarding = false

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

    init() {
        relay.bind(self)
        load()
        loadExistingAuthority()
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
        } else {
            if !onboarded { showOnboarding = true }
            if autoStart {
                Task {
                    await start()
                    if autoSystemProxy && running { setSystemProxy(true) }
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

    private func scheduleRecompute() {
        guard !recomputeScheduled else { return }
        recomputeScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.recomputeScheduled = false
                self?.recompute()
            }
        }
    }

    func recompute() {
        let needle = search.trimmingCharacters(in: .whitespaces)
        let method = methodFilter.trimmingCharacters(in: .whitespaces)
        let status = statusFilter.trimmingCharacters(in: .whitespaces)
        var list = flows.filter { flow in
            if hideConnect && flow.method == "CONNECT" && sidebar != .errors { return false }
            if onlyRewritten && !(flow.rewritten || flow.mappedNote != nil) { return false }
            switch sidebar ?? .all {
            case .all: break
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

    var certificateURL: URL? {
        authority?.certificateURL
    }

    var setupIssues: Int {
        var count = 0
        if caTrusted != true { count += 1 }
        if !running { count += 1 }
        if running && !systemProxy { count += 1 }
        return count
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
            let configuration = ProxyConfiguration(
                host: allowLAN ? "0.0.0.0" : "127.0.0.1",
                port: port,
                username: username.isEmpty ? "flowkit" : username,
                password: password,
                requireLoopbackAuth: false,
                advertiseBonjour: allowLAN,
                breakpointTimeout: 120
            )
            let server = try await ProxyServer.start(
                configuration: configuration,
                authority: authority,
                rules: rules,
                bypassHosts: bypassHosts
            )
            self.server = server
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
        await stopping?.stop()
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
        save()
        if running {
            await restartIfRunning()
        }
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
        server?.update(rules: rules, bypassHosts: bypassHosts)
        save()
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

    func setSystemProxy(_ enabled: Bool) {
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
        if running && !systemProxy { setSystemProxy(true) }
    }

    // MARK: - Live updates

    func apply(_ envelope: LiveEnvelope) {
        switch envelope.type {
        case "remove":
            // The hub trims to a short history for phones; the Mac keeps its own longer list.
            return
        case "upsert":
            guard let flow = envelope.flow else { return }
            let isNewBreakpoint = flow.phase == .waitingBreakpoint
                && self.flow(flow.id)?.phase != .waitingBreakpoint
            LiveCoding.apply(envelope, to: &flows)
            if flows.count > maxFlows {
                let overflow = flows.suffix(flows.count - maxFlows).map(\.id)
                flows.removeLast(flows.count - maxFlows)
                pinned.subtract(overflow)
            }
            if isNewBreakpoint {
                if editorToken == nil { selection = [flow.id] }
                NSApp.requestUserAttention(.informationalRequest)
                statusMessage = "断点：\(flow.method) \(flow.host)\(flow.pathOnly)"
            }
        default:
            LiveCoding.apply(envelope, to: &flows)
        }
        selection = selection.filter { id in flows.contains { $0.id == id } }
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

    func refreshTrust() {
        guard let path = certificateURL?.path else {
            caTrustText = "还没有生成证书。"
            caTrusted = nil
            return
        }
        let result = Shell.run("/usr/bin/security", ["verify-cert", "-c", path])
        if result.status == 0 {
            caTrusted = true
            caTrustText = "系统已信任 Flowkit CA，可以解密 HTTPS。"
        } else {
            caTrusted = false
            caTrustText = "系统还没有信任 Flowkit CA，HTTPS 正文会看不到。"
        }
    }

    /// Adds the CA to the System keychain as a trusted root. macOS asks for an administrator password.
    func installTrust() {
        guard !demoMode else {
            errorText = "演示模式不会修改钥匙串。"
            return
        }
        if certificateURL == nil { prepareCertificate() }
        guard let path = certificateURL?.path else { return }
        installingTrust = true
        let source = TrustInstaller.appleScript(certificatePath: path)
        Task.detached {
            var error: NSDictionary?
            let script = NSAppleScript(source: source)
            script?.executeAndReturnError(&error)
            let message = error?[NSAppleScript.errorMessage] as? String
            await MainActor.run {
                self.installingTrust = false
                self.refreshTrust()
                if let message, self.caTrusted != true {
                    if !message.contains("-128") && !message.lowercased().contains("cancel") {
                        self.errorText = "没有完成信任：\(message)\n也可以点「打开证书」，在钥匙串里把 Flowkit CA 设为始终信任。"
                    }
                } else if self.caTrusted == true {
                    self.statusMessage = "证书已信任"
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

    func bind(_ model: AppModel) {
        lock.lock()
        self.model = model
        lock.unlock()
    }

    func emit(_ envelope: LiveEnvelope) {
        lock.lock()
        let model = self.model
        lock.unlock()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                model?.apply(envelope)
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
    /// AppleScript that trusts the CA in the System keychain; macOS shows its own admin prompt.
    static func appleScript(certificatePath: String) -> String {
        let quoted = "'" + certificatePath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = "/usr/bin/security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain \(quoted)"
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges with prompt \"Flowkit 要把自己的根证书设为受信任，用于解密 HTTPS。\""
    }
}
