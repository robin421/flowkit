import CFNetwork
import FlowCore
import Foundation
import Network
import SwiftUI
import UIKit

struct DiscoveredMac: Identifiable, Equatable {
    var id: String { "\(host):\(port)" }
    var host: String
    var port: Int
    var name: String
}

struct RemoteQXBundleSummary: Identifiable, Equatable, Codable {
    var id: String
    var name: String
    var category: String
    var categoryTitle: String
    var summary: String
    var directCount: Int
    var proxyCount: Int
    var rejectCount: Int
    var rewriteCount: Int
    var taskCount: Int
    var addResourceURL: String?
    var routingOnlyURL: String?
    var mobileImportURL: String
}

/// A step towards the Mac that waits while the phone's own VPN is on.
enum ConnectStep: Equatable {
    case scan
    case connect
    case useMac(DiscoveredMac)
    case pair(host: String, port: Int, token: String)
}

/// The 先关掉手机 VPN prompt; `step` continues by itself once the VPN is off.
struct VPNPrompt: Identifiable, Equatable {
    let id = UUID()
    var step: ConnectStep?
}

enum ProxyProbeState: Equatable {
    case idle
    case checking
    case ready(vpnSummary: String?)
    case proxyNotSet(currentProxy: String?)
    case blocked(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var vpnSummary: String? {
        if case .ready(let summary) = self { return summary }
        return nil
    }
}

@MainActor
final class IOSModel: ObservableObject {
    @Published var flows: [Flow] = []
    @Published var selectedID: UUID?
    @Published var host = ""
    @Published var portText = "8899"
    @Published var password = ""
    @Published var status = "正在寻找局域网内的 Mac…"
    @Published var connectError: String?
    @Published var connected = false
    @Published var connecting = false
    @Published var reconnecting = false
    @Published var pairing = false
    @Published var scanning = false
    @Published var macName: String?
    @Published var search = ""
    @Published var discovered: [DiscoveredMac] = []
    @Published var kindFilter: FlowKind?
    @Published var pinned: Set<UUID> = []
    @Published var onlyPinned = false
    @Published var onlyErrors = false
    @Published var showOnboarding = false
    @Published var onboardingStep = 0
    @Published var certTrusted = false
    @Published var proxyProbe: ProxyProbeState = .idle
    @Published var showSetupSheet = false
    @Published var showQXBundlesSheet = false
    @Published var remoteQXBundles: [RemoteQXBundleSummary] = []
    @Published var loadingQXBundles = false

    let demoMode = ProcessInfo.processInfo.arguments.contains("-FlowkitDemo")

    private let browser = ServiceBrowser()
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private let defaults = UserDefaults.standard
    private var autoOpenedSetup = false
    private var userInitiatedDisconnect = false
    private var hasConnectedOnce = false
    private var reconnectTask: Task<Void, Never>?
    private var isAppActive = true

    /// Another VPN (Quantumult X, Shadowrocket…) runs on this phone. It takes over the Wi‑Fi proxy,
    /// so the Mac would receive nothing.
    @Published private(set) var otherVPNActive = false
    @Published var vpnPrompt: VPNPrompt?
    /// The user runs Quantumult X chained to Flowkit on purpose: stop asking until the app restarts.
    private(set) var vpnAllowed = false
    private let pathMonitor = NWPathMonitor()
    private var vpnPollTask: Task<Void, Never>?
    #if DEBUG
    private let fakeVPN = ProcessInfo.processInfo.arguments.contains("-FlowkitFakeVPN")
    #else
    private let fakeVPN = false
    #endif

    /// Shown while a VPN would make the capture fail.
    var showsVPNWarning: Bool { otherVPNActive && !vpnAllowed }

    init() {
        host = defaults.string(forKey: "host") ?? ""
        portText = defaults.string(forKey: "port") ?? "8899"
        password = defaults.string(forKey: "password") ?? ""
        certTrusted = defaults.bool(forKey: "ios_cert_trusted")
        hasConnectedOnce = defaults.bool(forKey: "ios_ever_connected")
        if demoMode {
            flows = DemoSession.flows()
            connected = true
            status = "演示数据"
            proxyProbe = .ready(vpnSummary: "共享电脑 TUN VPN")
            showSetupSheet = false
            #if DEBUG
            // Screenshot helper (debug builds, demo data only): -FlowkitShot detail|setup|connect
            let args = ProcessInfo.processInfo.arguments
            if let index = args.firstIndex(of: "-FlowkitShot"), index + 1 < args.count {
                switch args[index + 1] {
                case "detail":
                    selectedID = (flows.first { $0.kind == .json && $0.statusCode == 200 } ?? flows.first)?.id
                case "setup":
                    host = "192.168.1.8"
                    macName = "MacBook Pro"
                    certTrusted = true
                    showSetupSheet = true
                case "connect":
                    connected = false
                    status = "正在寻找局域网内的 Mac…"
                case "vpn":
                    connected = false
                    status = "正在寻找局域网内的 Mac…"
                    vpnPrompt = VPNPrompt(step: .scan)
                default:
                    break
                }
            }
            #endif
            otherVPNActive = fakeVPN
            return
        }
        otherVPNActive = fakeVPN || Self.detectOtherVPN()
        pathMonitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in self?.refreshVPN() }
        }
        pathMonitor.start(queue: DispatchQueue(label: "dev.flowkit.ios.path"))
        if !defaults.bool(forKey: "ios_onboarded") {
            showOnboarding = true
        }
        browser.onFound = { [weak self] found in
            Task { @MainActor in
                self?.note(found)
            }
        }
        browser.start()
        if hasConnectedOnce && !host.isEmpty && !password.isEmpty {
            connect()
        }
    }

    var selected: Flow? {
        guard let selectedID else { return nil }
        return flows.first { $0.id == selectedID }
    }

    var filtered: [Flow] {
        flows.filter { flow in
            if flow.method == "CONNECT" && kindFilter != .tunnel { return false }
            if let kindFilter, flow.kind != kindFilter { return false }
            if onlyPinned && !pinned.contains(flow.id) { return false }
            if onlyErrors && !flow.isError { return false }
            guard !search.isEmpty else { return true }
            let blob = "\(flow.method) \(flow.urlString) \(flow.statusCode ?? 0)"
            return blob.localizedCaseInsensitiveContains(search)
        }
    }

    func togglePin(_ id: UUID) {
        if pinned.contains(id) { pinned.remove(id) } else { pinned.insert(id) }
    }

    func openOnboarding(step: Int = 0) {
        onboardingStep = max(0, min(2, step))
        showOnboarding = true
    }

    func finishOnboarding() {
        defaults.set(true, forKey: "ios_onboarded")
        showOnboarding = false
    }

    func setCertTrusted(_ trusted: Bool) {
        certTrusted = trusted
        defaults.set(trusted, forKey: "ios_cert_trusted")
    }

    /// Short confirmation shown at the bottom of the screen (e.g. after copying).
    @Published var toast: String?
    private var toastTask: Task<Void, Never>?

    /// The one way to copy on iOS: clipboard + success haptic + "已复制" toast.
    func copy(_ text: String, note: String = "已复制", showToast: Bool = true) {
        UIPasteboard.general.string = text
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        guard showToast else { return }
        toast = note
        AccessibilityNotification.Announcement(note).post()
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// Clears the phone's copy only; the Mac keeps its history.
    func clearLocal() {
        flows = []
        selectedID = nil
        pinned = []
    }

    var certURL: String {
        let host = host.trimmingCharacters(in: .whitespaces)
        let port = portText.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !port.isEmpty else { return "" }
        return "http://\(host):\(port)/flowkit/install"
    }

    /// Direct .cer download link that triggers iOS profile install prompt immediately in Safari.
    var certDirectURL: String {
        let host = host.trimmingCharacters(in: .whitespaces)
        let port = portText.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, !port.isEmpty else { return "" }
        return "http://\(host):\(port)/flowkit/ca.cer"
    }

    func note(_ found: DiscoveredMac) {
        if let index = discovered.firstIndex(where: { $0.id == found.id }) {
            discovered[index] = found
        } else {
            discovered.append(found)
        }
        if host.isEmpty {
            host = found.host
            portText = String(found.port)
        }
        if !connected {
            status = "发现附近的 Mac：\(found.name)"
        }
    }

    func use(_ found: DiscoveredMac) {
        host = found.host
        portText = String(found.port)
        macName = found.name
    }

    // MARK: - Phone VPN

    /// Quantumult X, Shadowrocket, Surge and similar apps run a TUN with an IPv4 address; iOS's own `utun`
    /// interfaces only have IPv6. System VPN profiles (IKEv2, L2TP) show up as scoped proxy entries instead.
    static func detectOtherVPN() -> Bool {
        if !NetworkInspector.activeTUNInterfaces().isEmpty { return true }
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = settings["__SCOPED__"] as? [String: Any] else { return false }
        return scoped.keys.contains { key in
            let name = key.lowercased()
            return ["tap", "tun", "ppp", "ipsec"].contains { name.hasPrefix($0) }
        }
    }

    /// Runs a step towards the Mac, or first asks the user to turn off the phone's VPN.
    func request(_ step: ConnectStep) {
        refreshVPN()
        guard showsVPNWarning else {
            perform(step)
            return
        }
        // iOS cannot show a sheet while another one closes: let the scanner go first.
        let scannerOpen = scanning
        scanning = false
        Task {
            if scannerOpen { try? await Task.sleep(for: Self.sheetSwapDelay) }
            vpnPrompt = VPNPrompt(step: step)
            pollVPNWhilePrompting()
        }
    }

    /// Opened from the banner or the status strip: explains how to turn the VPN off.
    func showVPNHelp() {
        vpnPrompt = VPNPrompt(step: nil)
        pollVPNWhilePrompting()
    }

    private static let sheetSwapDelay: Duration = .milliseconds(600)

    /// Continues the step the VPN prompt interrupted, once the prompt has closed.
    private func continueAfterPrompt(_ step: ConnectStep?) {
        guard let step else { return }
        Task {
            try? await Task.sleep(for: Self.sheetSwapDelay)
            perform(step)
        }
    }

    func refreshVPN() {
        let active = fakeVPN || Self.detectOtherVPN()
        let wasActive = otherVPNActive
        if active != wasActive { otherVPNActive = active }
        guard !active else { return }
        if let prompt = vpnPrompt {
            vpnPrompt = nil
            continueAfterPrompt(prompt.step)
        }
        if wasActive && connected && !demoMode {
            Task { await verifyProxyPath() }
        }
    }

    /// The user chains Quantumult X to Flowkit and keeps it on.
    func continueWithVPN() {
        vpnAllowed = true
        let step = vpnPrompt?.step
        vpnPrompt = nil
        continueAfterPrompt(step)
    }

    /// Path changes usually report a VPN going away; polling covers the cases where they do not.
    private func pollVPNWhilePrompting() {
        vpnPollTask?.cancel()
        vpnPollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                guard let self, self.vpnPrompt != nil else { return }
                self.refreshVPN()
            }
        }
    }

    private func perform(_ step: ConnectStep) {
        switch step {
        case .scan:
            scanning = true
        case .connect:
            connect()
        case .useMac(let mac):
            use(mac)
            connect()
        case .pair(let host, let port, let token):
            Task { await pairAndConnect(host: host, port: port, token: token) }
        }
    }

    // MARK: - QR & Deep Link Pairing

    func handleScannedCode(_ raw: String) {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            connectError = "未识别到 Flowkit 配对二维码，请对准 Mac 版 Flowkit 里的二维码。"
            return
        }
        handlePairURL(url)
    }

    func handlePairURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            connectError = "配对链接无效。"
            return
        }
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let value = item.value else { return nil }
            return (item.name, value)
        })
        let parsedHost: String?
        let parsedPort: Int?
        if components.scheme?.lowercased() == "flowkit" {
            parsedHost = query["host"]
            parsedPort = query["port"].flatMap(Int.init)
        } else {
            parsedHost = components.host
            parsedPort = components.port ?? 8899
        }
        guard let targetHost = parsedHost, !targetHost.isEmpty,
              let targetPort = parsedPort, (1...65535).contains(targetPort),
              let token = query["token"], !token.isEmpty else {
            connectError = "这不是有效的 Flowkit 配对二维码，请在 Mac 侧栏打开「连接手机」，扫上面的二维码。"
            return
        }
        host = targetHost
        portText = String(targetPort)
        password = token
        connectError = nil
        request(.pair(host: targetHost, port: targetPort, token: token))
    }

    func pairAndConnect(host: String, port: Int, token: String) async {
        pairing = true
        status = "正在与 \(host):\(port) 配对…"
        defer { pairing = false }
        let ok = await registerPairWithMac(host: host, port: port, token: token)
        if ok {
            connect()
        }
    }

    @discardableResult
    private func registerPairWithMac(host: String, port: Int, token: String) async -> Bool {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = host
        parts.port = port
        parts.path = "/flowkit/pair"
        parts.queryItems = [URLQueryItem(name: "token", value: token)]
        guard let url = parts.url else { return false }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.connectionProxyDictionary = [:] // Direct LAN call, ignore stale proxy
        let direct = URLSession(configuration: config)
        defer { direct.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await direct.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let name = obj["name"] as? String, !name.isEmpty {
                    macName = name
                }
                connectError = nil
                return true
            }
            if code == 401 {
                connectError = "配对密码已变更或失效，请在 Mac 侧栏重新打开「连接手机」扫码。"
                status = "配对失败"
                return false
            }
            connectError = "Mac 返回异常状态 (\(code))，请确认 Mac 版 Flowkit 正在抓包。"
            status = "配对失败"
            return false
        } catch {
            connectError = "连不上 \(host):\(port)。请确认：① 手机和 Mac 在同一 Wi-Fi；② 暂时关闭手机上的 VPN / Quantumult X；③ 已允许 Flowkit「本地网络」权限。"
            status = "无法连上 Mac"
            return false
        }
    }

    // MARK: - Live WebSocket Connection & Lifecycle

    func handleScenePhase(_ phase: ScenePhase) {
        isAppActive = (phase == .active)
        guard phase == .active, !demoMode else { return }
        refreshVPN()
        if connected {
            if reconnecting || socket == nil {
                reconnectTask?.cancel()
                connect(preserveSession: true)
            } else {
                Task { await verifyProxyPath() }
            }
        } else if !connecting && !pairing && !userInitiatedDisconnect && hasConnectedOnce && !host.isEmpty && !password.isEmpty {
            connect()
        }
    }

    func connect(preserveSession: Bool = false) {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, let port = Int(portText), (1...65535).contains(port) else {
            connectError = "请填写 Mac 的 IP 和端口，或直接扫码连接。"
            return
        }
        guard !password.isEmpty else {
            connectError = "请填写 Mac 上显示的配对密码，或直接扫码免填密码。"
            return
        }
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        connectError = nil
        defaults.set(host, forKey: "host")
        defaults.set(String(port), forKey: "port")
        defaults.set(password, forKey: "password")
        var parts = URLComponents()
        parts.scheme = "ws"
        parts.host = host
        parts.port = port
        parts.path = "/flowkit/live"
        parts.queryItems = [URLQueryItem(name: "token", value: password)]
        guard let url = parts.url else {
            connectError = "地址格式无效。"
            return
        }
        teardownSocket()
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:] // Direct LAN WebSocket even if system proxy is misconfigured
        let session = URLSession(configuration: config)
        let task = session.webSocketTask(with: url)
        self.session = session
        self.socket = task
        if preserveSession && connected {
            reconnecting = true
            connecting = false
            status = "正在重连 \(macName ?? host)…"
        } else {
            connecting = true
            reconnecting = false
            status = "正在连接 \(host):\(port)…"
        }
        task.resume()
        receive(on: task)
    }

    func disconnect(quiet: Bool = false) {
        if demoMode {
            connected = false
            return
        }
        if !quiet {
            userInitiatedDisconnect = true
        }
        reconnectTask?.cancel()
        reconnectTask = nil
        teardownSocket()
        connected = false
        connecting = false
        reconnecting = false
        proxyProbe = .idle
        showSetupSheet = false
        autoOpenedSetup = false
        if !quiet {
            connectError = nil
            status = "已断开连接"
        }
    }

    private func teardownSocket() {
        let oldSocket = socket
        let oldSession = session
        socket = nil
        session = nil
        oldSocket?.cancel(with: .goingAway, reason: nil)
        oldSession?.invalidateAndCancel()
    }

    func apply(_ envelope: LiveEnvelope) {
        let justConnected = !connected || reconnecting
        if justConnected {
            connected = true
            connecting = false
            reconnecting = false
            connectError = nil
            hasConnectedOnce = true
            defaults.set(true, forKey: "ios_ever_connected")
            status = "已连接 \(macName ?? host)"
            Task {
                await verifyProxyPath()
                await refreshRemoteQXBundles()
            }
        }
        LiveCoding.apply(envelope, to: &flows)
        if let selectedID, !flows.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
    }

    // MARK: - Real-time Proxy & VPN Auto-Diagnostics

    func currentSystemProxy() -> (host: String, port: Int)? {
        guard let dict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return nil }
        if let top = Self.extractProxy(from: dict) { return top }
        if let scoped = dict["__SCOPED__"] as? [String: Any] {
            for (_, entry) in scoped {
                if let sub = entry as? [String: Any], let found = Self.extractProxy(from: sub) {
                    return found
                }
            }
        }
        return nil
    }

    private static func extractProxy(from dict: [String: Any]) -> (host: String, port: Int)? {
        if let enabledNum = dict["HTTPEnable"] as? NSNumber, enabledNum.intValue == 0 {
            return nil
        }
        if let proxyHost = dict["HTTPProxy"] as? String, !proxyHost.isEmpty,
           let proxyPort = (dict["HTTPPort"] as? NSNumber)?.intValue, proxyPort > 0 {
            return (proxyHost, proxyPort)
        }
        if let proxyHost = dict["HTTPSProxy"] as? String, !proxyHost.isEmpty,
           let proxyPort = (dict["HTTPSPort"] as? NSNumber)?.intValue, proxyPort > 0 {
            return (proxyHost, proxyPort)
        }
        return nil
    }

    func verifyProxyPath() async {
        guard connected, !demoMode else { return }
        let expectedHost = host.trimmingCharacters(in: .whitespaces)
        let expectedPort = Int(portText) ?? 8899
        if !proxyProbe.isReady {
            proxyProbe = .checking
        }

        // Dual verification:
        // 1. Live proxy probe (`http://flowkit.probe/check`) to test active proxy path & auto-whitelist IP.
        // 2. Direct-LAN authoritative status (`GET /flowkit/status`) so if Mac is already receiving this phone's
        //    proxy traffic, iOS NEVER falsely reports "not connected" due to transient probe/DNS hiccups.
        async let probeResult = runProbeOnce()
        async let statusResult = fetchMacStatus(host: expectedHost, port: expectedPort)
        let (code, probeVPN, errorDetail) = await probeResult
        let macStatus = await statusResult

        if let name = macStatus?.macName, !name.isEmpty {
            macName = name
        }

        if code == 200 {
            proxyProbe = .ready(vpnSummary: probeVPN ?? macStatus?.vpnSummary)
            connectError = nil
            return
        }
        if macStatus?.proxyActive == true {
            proxyProbe = .ready(vpnSummary: macStatus?.vpnSummary)
            connectError = nil
            return
        }
        if code == 407 {
            proxyProbe = .blocked("Mac 要求代理认证（407）。请点击断开后重新扫码，或在 Wi-Fi 代理中打开认证。")
            if !autoOpenedSetup {
                autoOpenedSetup = true
                showSetupSheet = true
            }
            return
        }

        // Neither path saw proxy traffic yet; inspect iOS system proxy settings to diagnose the exact cause.
        let sysProxy = currentSystemProxy()
        let proxyMatches = sysProxy?.host == expectedHost && sysProxy?.port == expectedPort
        if showsVPNWarning {
            // A running VPN replaces the Wi‑Fi proxy, so "proxy not set" would send people to the wrong place.
            proxyProbe = .blocked("手机 VPN（如 Quantumult X）正在运行，Wi-Fi 代理被它接管，流量到不了 Mac。请从控制中心或 设置 → VPN 关掉它，回来会自动重新检测。")
        } else if !proxyMatches {
            let desc = sysProxy.map { "\($0.host):\($0.port)" }
            proxyProbe = .proxyNotSet(currentProxy: desc)
        } else if let code {
            proxyProbe = .blocked("Wi-Fi 代理已连上，但 Mac 返回了状态码 \(code)。请确认 Mac 版 Flowkit 已更新重启并正在抓包。")
        } else {
            let hint = errorDetail.map { "（\($0)）" } ?? ""
            proxyProbe = .blocked("Wi-Fi 代理已填好，但流量未到达 Mac\(hint)。请先关闭手机上的 VPN / Quantumult X / iCloud 专用代理，再点「重新检测」。")
        }
        if !autoOpenedSetup {
            autoOpenedSetup = true
            showSetupSheet = true
        }
    }

    private struct MacStatusInfo {
        var macName: String?
        var proxyActive: Bool
        var vpnSummary: String?
    }

    func refreshRemoteQXBundles() async {
        let targetHost = host.trimmingCharacters(in: .whitespaces)
        guard !targetHost.isEmpty, let port = Int(portText), (1...65535).contains(port) else { return }
        guard let url = URL(string: "http://\(targetHost):\(port)/qx/bundles.json") else { return }
        loadingQXBundles = true
        defer { loadingQXBundles = false }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4
        config.connectionProxyDictionary = [:] // Direct LAN call
        let direct = URLSession(configuration: config)
        defer { direct.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await direct.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            struct Envelope: Codable {
                var ok: Bool
                var bundles: [RemoteQXBundleSummary]
            }
            if let decoded = try? JSONDecoder().decode(Envelope.self, from: data), decoded.ok {
                remoteQXBundles = decoded.bundles
            }
        } catch {
            // Silently keep existing list if temporarily unreachable
        }
    }

    private func fetchMacStatus(host: String, port: Int) async -> MacStatusInfo? {
        guard !host.isEmpty, (1...65535).contains(port) else { return nil }
        var parts = URLComponents()
        parts.scheme = "http"
        parts.host = host
        parts.port = port
        parts.path = "/flowkit/status"
        if !password.isEmpty {
            parts.queryItems = [URLQueryItem(name: "token", value: password)]
        }
        guard let url = parts.url else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 3
        config.connectionProxyDictionary = [:] // Direct LAN call
        let direct = URLSession(configuration: config)
        defer { direct.finishTasksAndInvalidate() }
        do {
            let (data, response) = try await direct.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["ok"] as? Bool == true else {
                return nil
            }
            return MacStatusInfo(
                macName: obj["mac"] as? String,
                proxyActive: obj["proxyActive"] as? Bool ?? false,
                vpnSummary: obj["vpnSummary"] as? String
            )
        } catch {
            return nil
        }
    }

    private func runProbeOnce() async -> (Int?, String?, String?) {
        guard let url = URL(string: "http://flowkit.probe/check") else { return (nil, nil, nil) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3.5
        config.timeoutIntervalForResource = 3.5
        let probeSession = URLSession(configuration: config)
        defer { probeSession.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        if !password.isEmpty {
            request.setValue(password, forHTTPHeaderField: "X-Flowkit-Token")
        }
        do {
            let (data, response) = try await probeSession.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode
            var summary: String?
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let raw = obj["vpnSummary"] as? String, !raw.isEmpty {
                summary = raw
            }
            return (code, summary, nil)
        } catch {
            return (nil, nil, error.localizedDescription)
        }
    }

    private func receive(on task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                self?.handle(result, from: task)
            }
        }
    }

    private func handle(_ result: Result<URLSessionWebSocketTask.Message, Error>, from task: URLSessionWebSocketTask) {
        // Ignore late callbacks from superseded sockets (prevents false "disconnected" flashes).
        guard self.socket === task else { return }
        switch result {
        case .success(let message):
            let text: String?
            switch message {
            case .string(let value): text = value
            case .data(let data): text = String(data: data, encoding: .utf8)
            @unknown default: text = nil
            }
            if let text, let data = text.data(using: .utf8),
               let envelope = try? LiveCoding.decoder().decode(LiveEnvelope.self, from: data) {
                apply(envelope)
            }
            receive(on: task)
        case .failure:
            teardownSocket()
            guard !userInitiatedDisconnect else { return }
            if connected {
                // Keep the user in SessionView and auto-reconnect cleanly (handles iOS background suspend).
                reconnecting = true
                connecting = false
                status = "正在重连 \(macName ?? host)…"
                scheduleAutoReconnect()
            } else {
                connecting = false
                reconnecting = false
                status = "连接失败"
                connectError = "连不上 \(host):\(portText)。请确认：① 手机和 Mac 在同一 Wi-Fi；② Mac 版 Flowkit 正在抓包；③ 若刚修改过密码请重新扫码。"
            }
        }
    }

    private func scheduleAutoReconnect() {
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            let delays: [UInt64] = [400_000_000, 1_200_000_000, 2_500_000_000]
            for delay in delays {
                try? await Task.sleep(nanoseconds: delay)
                guard let self, !Task.isCancelled, !self.userInitiatedDisconnect else { return }
                // Wait quietly if app is still suspended in background; handleScenePhase(.active) will reconnect immediately on return.
                if !self.isAppActive { return }
                if !self.reconnecting && self.connected && self.socket != nil { return }
                self.connect(preserveSession: true)
                // Give this attempt 2.5s to receive initial snapshot before retrying.
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { return }
                if !self.reconnecting && self.connected { return }
            }
            guard let self, !Task.isCancelled, !self.userInitiatedDisconnect, self.reconnecting else { return }
            // Final check: if Mac is still unreachable after 3 foreground retries, surface the error gracefully.
            self.teardownSocket()
            self.connected = false
            self.reconnecting = false
            self.connecting = false
            self.status = "与 Mac 的连接已断开"
            self.connectError = "与 \(self.host):\(self.portText) 断开且重连失败。请确认 Mac 版 Flowkit 仍在运行，再点下方卡片重连或重新扫码。"
        }
    }
}

final class ServiceBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    var onFound: ((DiscoveredMac) -> Void)?
    private let browser = NetServiceBrowser()
    private var pending: [NetService] = []

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_flowkit._tcp.", inDomain: "local.")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        service.delegate = self
        pending.append(service)
        service.resolve(withTimeout: 8)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        pending.removeAll { $0 == service }
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        // A Mac with a USB / Thunderbolt Bridge port also resolves to 169.254.x.x; prefer its Wi‑Fi address.
        guard let host = LANAddress.preferredIPv4(from: sender.addresses?.compactMap(ipv4) ?? []) else { return }
        let found = DiscoveredMac(host: host, port: sender.port, name: sender.name)
        DispatchQueue.main.async {
            self.onFound?(found)
        }
    }

    private func ipv4(_ data: Data) -> String? {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            let family = base.assumingMemoryBound(to: sockaddr.self).pointee.sa_family
            guard family == UInt8(AF_INET) else { return nil }
            var address = base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &address, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
            return String(cString: buffer)
        }
    }
}
