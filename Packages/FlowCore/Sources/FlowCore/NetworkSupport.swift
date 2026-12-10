import Foundation

public enum LANAddress {
    private static let ignoredPrefixes = ["utun", "awdl", "llw", "bridge", "ap", "p2p", "ipsec", "lo", "anpi"]

    /// 169.254.x.x: a self-assigned address (USB, Thunderbolt Bridge, a port with no DHCP), not the Wi‑Fi LAN.
    public static func isLinkLocal(_ ip: String) -> Bool {
        ip.hasPrefix("169.254.")
    }

    public static func isLoopback(_ ip: String) -> Bool {
        ip.hasPrefix("127.") || ip == "::1"
    }

    /// Picks the address a phone should use from a Bonjour resolution: the first routable IPv4,
    /// or a link-local one only when nothing else was resolved.
    public static func preferredIPv4(from addresses: [String]) -> String? {
        let usable = addresses.filter { !$0.isEmpty && !isLoopback($0) }
        return usable.first { !isLinkLocal($0) } ?? usable.first
    }

    public static func primaryIPv4() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        var fallback: String?
        while let current = cursor {
            let flags = Int32(current.pointee.ifa_flags)
            let name = String(cString: current.pointee.ifa_name)
            if let address = current.pointee.ifa_addr,
               address.pointee.sa_family == UInt8(AF_INET),
               (flags & IFF_UP) != 0,
               (flags & IFF_LOOPBACK) == 0,
               !ignoredPrefixes.contains(where: { name.hasPrefix($0) }) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let length = socklen_t(address.pointee.sa_len)
                if getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: host)
                    if !isLinkLocal(ip) {
                        if name == "en0" { return ip }
                        if fallback == nil { fallback = ip }
                    }
                }
            }
            cursor = current.pointee.ifa_next
        }
        return fallback
    }
}

public enum NetworkInspector {
    /// Detects active IPv4 TUN VPN interfaces (e.g. Quantumult X / Surge / Clash TUN `utun6`).
    /// Ignores macOS built-in IPv6-only `utun` interfaces that have no IPv4 tunnel address.
    public static func activeTUNInterfaces() -> [String] {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return [] }
        defer { freeifaddrs(first) }
        var found: [String] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let flags = Int32(current.pointee.ifa_flags)
            let name = String(cString: current.pointee.ifa_name)
            if name.hasPrefix("utun"),
               (flags & IFF_UP) != 0,
               (flags & IFF_RUNNING) != 0,
               let address = current.pointee.ifa_addr,
               address.pointee.sa_family == UInt8(AF_INET) {
                if !found.contains(name) {
                    found.append(name)
                }
            }
            cursor = current.pointee.ifa_next
        }
        return found.sorted()
    }
}

final class BonjourAdvertiser: NSObject, NetServiceDelegate {
    private var service: NetService?

    func start(port: Int) {
        DispatchQueue.main.async {
            let service = NetService(domain: "local.", type: "_flowkit._tcp.", name: "Flowkit", port: Int32(port))
            service.delegate = self
            service.publish()
            self.service = service
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.service?.stop()
            self.service = nil
        }
    }
}
