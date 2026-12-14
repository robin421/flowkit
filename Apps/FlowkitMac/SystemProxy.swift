import CFNetwork
import Darwin
import FlowCore
import Foundation

struct FlowkitError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

enum SystemProxy {
    private static let snapshotKey = "flowkit.systemProxySnapshot"

    struct Snapshot: Codable {
        struct Service: Codable {
            var name: String
            var webEnabled: Bool
            var webServer: String
            var webPort: String
            var secureEnabled: Bool
            var secureServer: String
            var securePort: String
            var socksEnabled: Bool = false
            var socksServer: String = ""
            var socksPort: String = ""

            init(
                name: String,
                webEnabled: Bool,
                webServer: String,
                webPort: String,
                secureEnabled: Bool,
                secureServer: String,
                securePort: String,
                socksEnabled: Bool = false,
                socksServer: String = "",
                socksPort: String = ""
            ) {
                self.name = name
                self.webEnabled = webEnabled
                self.webServer = webServer
                self.webPort = webPort
                self.secureEnabled = secureEnabled
                self.secureServer = secureServer
                self.securePort = securePort
                self.socksEnabled = socksEnabled
                self.socksServer = socksServer
                self.socksPort = socksPort
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = try c.decode(String.self, forKey: .name)
                webEnabled = try c.decodeIfPresent(Bool.self, forKey: .webEnabled) ?? false
                webServer = try c.decodeIfPresent(String.self, forKey: .webServer) ?? ""
                webPort = try c.decodeIfPresent(String.self, forKey: .webPort) ?? ""
                secureEnabled = try c.decodeIfPresent(Bool.self, forKey: .secureEnabled) ?? false
                secureServer = try c.decodeIfPresent(String.self, forKey: .secureServer) ?? ""
                securePort = try c.decodeIfPresent(String.self, forKey: .securePort) ?? ""
                socksEnabled = try c.decodeIfPresent(Bool.self, forKey: .socksEnabled) ?? false
                socksServer = try c.decodeIfPresent(String.self, forKey: .socksServer) ?? ""
                socksPort = try c.decodeIfPresent(String.self, forKey: .socksPort) ?? ""
            }
        }

        var services: [Service]
    }

    static var hasSnapshot: Bool {
        UserDefaults.standard.data(forKey: snapshotKey) != nil
    }

    static func install(host: String, port: Int) throws {
        #if APP_STORE
        throw FlowkitError(message: "App Store 版不能修改系统代理，请在 系统设置 → 网络 里手动设置。")
        #else
        let names = try serviceNames()
        if !hasSnapshot {
            let snapshot = try capture(names)
            UserDefaults.standard.set(try JSONEncoder().encode(snapshot), forKey: snapshotKey)
        }
        try runLines(installLines(names, host: host, port: port))
        #endif
    }

    static func restore() throws {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey) else { return }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            UserDefaults.standard.removeObject(forKey: snapshotKey)
            return
        }
        #if APP_STORE
        _ = snapshot
        UserDefaults.standard.removeObject(forKey: snapshotKey)
        #else
        try runLines(restoreLines(snapshot))
        UserDefaults.standard.removeObject(forKey: snapshotKey)
        #endif
    }

    static func restoreIfNeeded() -> String? {
        guard hasSnapshot else { return nil }
        do {
            try restore()
            return "已恢复上次退出前的系统代理"
        } catch {
            return "没能恢复系统代理：\(error.localizedDescription)"
        }
    }

    /// Read-only check (works in the App Sandbox): do the active HTTP and HTTPS proxies point at this Mac's Flowkit port?
    static func pointsToLocal(port: Int) -> Bool {
        guard let dict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return false }
        func matches(_ enable: String, _ hostKey: String, _ portKey: String) -> Bool {
            guard (dict[enable] as? NSNumber)?.intValue == 1,
                  let host = (dict[hostKey] as? String)?.lowercased(),
                  (dict[portKey] as? NSNumber)?.intValue == port else { return false }
            return host == "127.0.0.1" || host == "localhost" || host == "::1"
        }
        return matches("HTTPEnable", "HTTPProxy", "HTTPPort") && matches("HTTPSEnable", "HTTPSProxy", "HTTPSPort")
    }

    /// Read-only check: does either active web proxy point at any local port (i.e. at a Flowkit that may no longer run)?
    static func pointsToAnyLocal() -> Bool {
        guard let dict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return false }
        return [("HTTPEnable", "HTTPProxy"), ("HTTPSEnable", "HTTPSProxy")].contains { enable, hostKey in
            guard (dict[enable] as? NSNumber)?.intValue == 1, let host = (dict[hostKey] as? String)?.lowercased() else { return false }
            return host == "127.0.0.1" || host == "localhost" || host == "::1"
        }
    }

    /// Read-only inspection of any LIVE external macOS HTTP/HTTPS/SOCKS5 proxy (such as Clash/Surge/V2Ray)
    /// so Flowkit can automatically chain to it instead of cutting off proxy-mode Mac VPNs.
    /// Rejects dead/stale ports (e.g. an old uninstalled proxy left in an inactive service) via a fast TCP probe.
    /// Never modifies system proxy or TUN interfaces.
    static func detectExternalProxy(excludingPort: Int) -> UpstreamProxy? {
        var candidates: [UpstreamProxy] = []

        if let data = UserDefaults.standard.data(forKey: snapshotKey),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            // Prioritize active Wi-Fi / Ethernet services over stale secondary interfaces.
            let ordered = saved.services.sorted { lhs, rhs in
                servicePriority(lhs.name) < servicePriority(rhs.name)
            }
            for service in ordered {
                if service.secureEnabled, let proxy = validExternal(scheme: .http, host: service.secureServer, portText: service.securePort, excludingPort: excludingPort) {
                    candidates.append(proxy)
                }
                if service.webEnabled, let proxy = validExternal(scheme: .http, host: service.webServer, portText: service.webPort, excludingPort: excludingPort) {
                    candidates.append(proxy)
                }
                if service.socksEnabled, let proxy = validExternal(scheme: .socks5, host: service.socksServer, portText: service.socksPort, excludingPort: excludingPort) {
                    candidates.append(proxy)
                }
            }
        } else if let dict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] {
            // Live active macOS system proxy dictionary (automatically ignores inactive network services).
            if (dict["HTTPSEnable"] as? NSNumber)?.intValue == 1,
               let host = dict["HTTPSProxy"] as? String,
               let port = (dict["HTTPSPort"] as? NSNumber)?.intValue,
               let proxy = validExternal(scheme: .http, host: host, portText: String(port), excludingPort: excludingPort) {
                candidates.append(proxy)
            }
            if (dict["HTTPEnable"] as? NSNumber)?.intValue == 1,
               let host = dict["HTTPProxy"] as? String,
               let port = (dict["HTTPPort"] as? NSNumber)?.intValue,
               let proxy = validExternal(scheme: .http, host: host, portText: String(port), excludingPort: excludingPort) {
                candidates.append(proxy)
            }
            if (dict["SOCKSEnable"] as? NSNumber)?.intValue == 1,
               let host = dict["SOCKSProxy"] as? String,
               let port = (dict["SOCKSPort"] as? NSNumber)?.intValue,
               let proxy = validExternal(scheme: .socks5, host: host, portText: String(port), excludingPort: excludingPort) {
                candidates.append(proxy)
            }
        }

        // Only auto-select an external proxy that is ACTUALLY listening right now.
        var seen: Set<String> = []
        for candidate in candidates {
            let key = "\(candidate.scheme.rawValue):\(candidate.host):\(candidate.port)"
            if seen.contains(key) { continue }
            seen.insert(key)
            let lower = candidate.host.lowercased()
            let isLoopback = lower == "127.0.0.1" || lower == "localhost" || lower == "::1"
            if isTCPPortReachable(host: candidate.host, port: candidate.port, timeoutMs: isLoopback ? 80 : 150) {
                return candidate
            }
        }
        return nil
    }

    private static func servicePriority(_ name: String) -> Int {
        let lower = name.lowercased()
        if lower == "wi-fi" || lower == "wifi" { return 0 }
        if lower.contains("ethernet") || lower.contains("lan") || lower.contains("thunderbolt ethernet") { return 1 }
        return 2
    }

    private static func isVPNServiceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        let keywords = ["quantumult", "clash", "surge", "shadowrocket", "wireguard", "vpn", "tailscale", "zerotier", "tunnel", "utun", "quickfox", "雷神", "sing-box", "mihomo", "v2ray", "nekoray"]
        return keywords.contains { lower.contains($0) }
    }

    private static func isTCPPortReachable(host: String, port: Int, timeoutMs: Int32) -> Bool {
        var ipv4 = sockaddr_in()
        ipv4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        ipv4.sin_family = sa_family_t(AF_INET)
        ipv4.sin_port = UInt16(port).bigEndian
        if inet_pton(AF_INET, host, &ipv4.sin_addr) == 1 {
            return withUnsafePointer(to: &ipv4) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    probeSocket(
                        family: AF_INET,
                        socktype: SOCK_STREAM,
                        proto: IPPROTO_TCP,
                        addr: sa,
                        addrLen: socklen_t(MemoryLayout<sockaddr_in>.size),
                        timeoutMs: timeoutMs
                    )
                }
            }
        }

        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else { return false }
        defer { freeaddrinfo(first) }
        var cur: UnsafeMutablePointer<addrinfo>? = first
        while let info = cur {
            if probeSocket(
                family: info.pointee.ai_family,
                socktype: info.pointee.ai_socktype,
                proto: info.pointee.ai_protocol,
                addr: info.pointee.ai_addr,
                addrLen: info.pointee.ai_addrlen,
                timeoutMs: timeoutMs
            ) {
                return true
            }
            cur = info.pointee.ai_next
        }
        return false
    }

    private static func probeSocket(
        family: Int32,
        socktype: Int32,
        proto: Int32,
        addr: UnsafePointer<sockaddr>?,
        addrLen: socklen_t,
        timeoutMs: Int32
    ) -> Bool {
        guard let addr else { return false }
        let fd = Darwin.socket(family, socktype, proto)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let rc = Darwin.connect(fd, addr, addrLen)
        if rc == 0 { return true }
        if errno == EINPROGRESS {
            var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            if poll(&pfd, 1, timeoutMs) > 0 {
                var soError: Int32 = 0
                var len = socklen_t(MemoryLayout<Int32>.size)
                if getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0, soError == 0 {
                    return true
                }
            }
        }
        return false
    }

    private static func validExternal(scheme: UpstreamProxy.Scheme, host: String, portText: String, excludingPort: Int) -> UpstreamProxy? {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, let port = Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65535).contains(port) else {
            return nil
        }
        let lower = trimmedHost.lowercased()
        let isLoopback = lower == "127.0.0.1" || lower == "localhost" || lower == "::1"
        if isLoopback && port == excludingPort { return nil }
        return UpstreamProxy(scheme: scheme, host: trimmedHost, port: port, bypassLocal: true)
    }

    // Everything below spawns networksetup/osascript, which the App Sandbox forbids.
    #if !APP_STORE
    private static func serviceNames() throws -> [String] {
        let result = Shell.run("/usr/sbin/networksetup", ["-listallnetworkservices"])
        guard result.status == 0 else {
            throw FlowkitError(message: "读不到网络服务。\(result.output)")
        }
        let names = result.output.split(separator: "\n").map(String.init).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty
                && !trimmed.hasPrefix("*")
                && !trimmed.contains("asterisk")
                && !isVPNServiceName(trimmed)
        }
        guard !names.isEmpty else {
            throw FlowkitError(message: "没有可用的网络服务。")
        }
        return names
    }

    private static func capture(_ names: [String]) throws -> Snapshot {
        var services: [Snapshot.Service] = []
        for name in names {
            let web = Shell.run("/usr/sbin/networksetup", ["-getwebproxy", name]).output
            let secure = Shell.run("/usr/sbin/networksetup", ["-getsecurewebproxy", name]).output
            let socks = Shell.run("/usr/sbin/networksetup", ["-getsocksfirewallproxy", name]).output
            services.append(Snapshot.Service(
                name: name,
                webEnabled: flag(web, "Enabled") == "Yes",
                webServer: flag(web, "Server"),
                webPort: flag(web, "Port"),
                secureEnabled: flag(secure, "Enabled") == "Yes",
                secureServer: flag(secure, "Server"),
                securePort: flag(secure, "Port"),
                socksEnabled: flag(socks, "Enabled") == "Yes",
                socksServer: flag(socks, "Server"),
                socksPort: flag(socks, "Port")
            ))
        }
        return Snapshot(services: services)
    }

    private static func flag(_ text: String, _ name: String) -> String {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces) == name {
                return parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    private static func installLines(_ names: [String], host: String, port: Int) -> [String] {
        names.flatMap { name in
            let quoted = shellQuote(name)
            return [
                "/usr/sbin/networksetup -setwebproxy \(quoted) \(shellQuote(host)) \(port) off && ok=1",
                "/usr/sbin/networksetup -setsecurewebproxy \(quoted) \(shellQuote(host)) \(port) off && ok=1",
                "/usr/sbin/networksetup -setwebproxystate \(quoted) on && ok=1",
                "/usr/sbin/networksetup -setsecurewebproxystate \(quoted) on && ok=1",
            ]
        }
    }

    private static func restoreLines(_ snapshot: Snapshot) -> [String] {
        snapshot.services.flatMap { service in
            let quoted = shellQuote(service.name)
            var lines: [String] = []
            if service.webEnabled, !service.webServer.isEmpty, !service.webPort.isEmpty {
                lines.append("/usr/sbin/networksetup -setwebproxy \(quoted) \(shellQuote(service.webServer)) \(shellQuote(service.webPort)) off && ok=1")
                lines.append("/usr/sbin/networksetup -setwebproxystate \(quoted) on && ok=1")
            } else {
                lines.append("/usr/sbin/networksetup -setwebproxystate \(quoted) off && ok=1")
            }
            if service.secureEnabled, !service.secureServer.isEmpty, !service.securePort.isEmpty {
                lines.append("/usr/sbin/networksetup -setsecurewebproxy \(quoted) \(shellQuote(service.secureServer)) \(shellQuote(service.securePort)) off && ok=1")
                lines.append("/usr/sbin/networksetup -setsecurewebproxystate \(quoted) on && ok=1")
            } else {
                lines.append("/usr/sbin/networksetup -setsecurewebproxystate \(quoted) off && ok=1")
            }
            return lines
        }
    }

    private static func runLines(_ lines: [String]) throws {
        var script = "#!/bin/bash\nok=0\n"
        script += lines.joined(separator: "\n")
        script += "\nif [ \"$ok\" -eq 1 ]; then exit 0; else exit 1; fi\n"
        let path = "/tmp/flowkit-networksetup.sh"
        try script.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        let direct = Shell.run("/bin/bash", [path])
        if direct.status == 0 { return }
        let admin = Shell.run("/usr/bin/osascript", [
            "-e",
            "do shell script \"/bin/bash \(path)\" with administrator privileges",
        ])
        guard admin.status == 0 else {
            let detail = admin.output.trimmingCharacters(in: .whitespacesAndNewlines)
            throw FlowkitError(message: detail.isEmpty ? "修改系统代理失败。" : detail)
        }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
    #endif
}

#if !APP_STORE
enum Shell {
    struct Result {
        var status: Int32
        var output: String
    }

    static func run(_ launch: String, _ arguments: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launch)
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do {
            try process.run()
        } catch {
            return Result(status: 1, output: error.localizedDescription)
        }
        process.waitUntilExit()
        let data = out.fileHandleForReading.readDataToEndOfFile() + err.fileHandleForReading.readDataToEndOfFile()
        return Result(status: process.terminationStatus, output: String(data: data, encoding: .utf8) ?? "")
    }
}
#endif
