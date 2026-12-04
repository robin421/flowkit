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
        }

        var services: [Service]
    }

    static var hasSnapshot: Bool {
        UserDefaults.standard.data(forKey: snapshotKey) != nil
    }

    static func install(host: String, port: Int) throws {
        let names = try serviceNames()
        if !hasSnapshot {
            let snapshot = try capture(names)
            UserDefaults.standard.set(try JSONEncoder().encode(snapshot), forKey: snapshotKey)
        }
        try runLines(installLines(names, host: host, port: port))
    }

    static func restore() throws {
        guard let data = UserDefaults.standard.data(forKey: snapshotKey) else { return }
        guard let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            UserDefaults.standard.removeObject(forKey: snapshotKey)
            return
        }
        try runLines(restoreLines(snapshot))
        UserDefaults.standard.removeObject(forKey: snapshotKey)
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

    private static func serviceNames() throws -> [String] {
        let result = Shell.run("/usr/sbin/networksetup", ["-listallnetworkservices"])
        guard result.status == 0 else {
            throw FlowkitError(message: "读不到网络服务。\(result.output)")
        }
        let names = result.output.split(separator: "\n").map(String.init).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return !trimmed.isEmpty && !trimmed.hasPrefix("*") && !trimmed.contains("asterisk")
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
            services.append(Snapshot.Service(
                name: name,
                webEnabled: flag(web, "Enabled") == "Yes",
                webServer: flag(web, "Server"),
                webPort: flag(web, "Port"),
                secureEnabled: flag(secure, "Enabled") == "Yes",
                secureServer: flag(secure, "Server"),
                securePort: flag(secure, "Port")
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
}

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
