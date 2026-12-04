import FlowCore
import Foundation
import SwiftUI

struct DiscoveredMac: Identifiable, Equatable {
    var id: String { "\(host):\(port)" }
    var host: String
    var port: Int
    var name: String
}

@MainActor
final class IOSModel: ObservableObject {
    @Published var flows: [Flow] = []
    @Published var selectedID: UUID?
    @Published var host = ""
    @Published var portText = "8899"
    @Published var password = ""
    @Published var status = "正在寻找 Mac…"
    @Published var connected = false
    @Published var search = ""
    @Published var discovered: [DiscoveredMac] = []
    @Published var kindFilter: FlowKind?
    @Published var pinned: Set<UUID> = []
    @Published var onlyPinned = false
    @Published var onlyErrors = false

    let demoMode = ProcessInfo.processInfo.arguments.contains("-FlowkitDemo")

    private let browser = ServiceBrowser()
    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private let defaults = UserDefaults.standard

    init() {
        host = defaults.string(forKey: "host") ?? ""
        portText = defaults.string(forKey: "port") ?? "8899"
        password = defaults.string(forKey: "password") ?? ""
        if demoMode {
            flows = DemoSession.flows()
            connected = true
            status = "演示数据"
            return
        }
        browser.onFound = { [weak self] found in
            Task { @MainActor in
                self?.note(found)
            }
        }
        browser.start()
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
        status = "找到 \(found.name)"
    }

    func use(_ found: DiscoveredMac) {
        host = found.host
        portText = String(found.port)
    }

    func connect() {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, let port = Int(portText), (1...65535).contains(port) else {
            status = "填写 Mac 的 IP 和端口。"
            return
        }
        guard !password.isEmpty else {
            status = "填写 Mac 上显示的密码。"
            return
        }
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
            status = "地址无效。"
            return
        }
        disconnect(quiet: true)
        let session = URLSession(configuration: .ephemeral)
        let task = session.webSocketTask(with: url)
        self.session = session
        socket = task
        status = "正在连接 \(host):\(port)"
        task.resume()
        receive()
    }

    func disconnect(quiet: Bool = false) {
        if demoMode {
            connected = false
            return
        }
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
        connected = false
        if !quiet { status = "已断开" }
    }

    func apply(_ envelope: LiveEnvelope) {
        if !connected {
            connected = true
            status = "已连接"
        }
        LiveCoding.apply(envelope, to: &flows)
        if let selectedID, !flows.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
        }
    }

    private func receive() {
        socket?.receive { [weak self] result in
            Task { @MainActor in
                self?.handle(result)
            }
        }
    }

    private func handle(_ result: Result<URLSessionWebSocketTask.Message, Error>) {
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
            receive()
        case .failure:
            connected = false
            status = "连接断开。请核对 IP、端口和 Mac 上的密码。"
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
        guard let host = sender.addresses?.compactMap(ipv4).first else { return }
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
