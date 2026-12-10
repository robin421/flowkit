import Foundation
import Network

public enum RecordingGoal: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case adblock
    case routing
    case rewrite
    case checkin
    case general

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adblock: return "去广告"
        case .routing: return "域名分流"
        case .rewrite: return "改请求 / 响应"
        case .checkin: return "自动签到"
        case .general: return "综合分析"
        }
    }

    public var symbol: String {
        switch self {
        case .adblock: return "hand.raised.slash.fill"
        case .routing: return "globe.asia.australia.fill"
        case .rewrite: return "wand.and.stars"
        case .checkin: return "calendar.badge.checkmark"
        case .general: return "sparkles"
        }
    }

    public var promptHint: String {
        switch self {
        case .adblock:
            return "找出这次录制里的开屏广告、信息流广告域名和广告接口，先开启 Flowkit 本地试跑让我手机验证效果，确认后再导出 Quantumult X 去广告规则。"
        case .routing:
            return "分析这次录制出现的所有域名，结合连通性判断哪些该走代理、哪些直连、哪些拦截，生成带白话理由的 Quantumult X 分流规则。"
        case .rewrite:
            return "分析这次录制里的关键 JSON 接口，帮我编写 Quantumult X 重写规则与 JS 脚本，先用沙盒自测再开启本地试跑让我验证。"
        case .checkin:
            return "从这次录制中找出签到请求接口，用脱敏方式分析所需请求头和参数，生成一套标准的 Quantumult X 获取 Cookie 脚本（使用 $prefs）+ 定时自动签到任务。"
        case .general:
            return "帮我梳理这次录制的域名和核心接口，给出可落地的 Quantumult X 规则建议。"
        }
    }
}

public struct RecordingSession: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    /// The app the user recorded, when known; goes into the AI instruction.
    public var appName: String?
    public var goal: RecordingGoal
    public var startedAt: Date
    public var endedAt: Date?
    public var flowCount: Int
    public var domainCount: Int
    public var suspiciousAdCount: Int

    public init(
        id: UUID = UUID(),
        name: String,
        appName: String? = nil,
        goal: RecordingGoal = .general,
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        flowCount: Int = 0,
        domainCount: Int = 0,
        suspiciousAdCount: Int = 0
    ) {
        self.id = id
        self.name = name
        self.appName = appName
        self.goal = goal
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.flowCount = flowCount
        self.domainCount = domainCount
        self.suspiciousAdCount = suspiciousAdCount
    }

    public var isActive: Bool { endedAt == nil }

    public func contains(_ flow: Flow) -> Bool {
        if flow.startedAt < startedAt { return false }
        if let endedAt, flow.startedAt > endedAt { return false }
        return true
    }
}

public struct DomainSummary: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: String { host }
    public var host: String
    public var rootDomain: String
    public var requestCount: Int
    public var jsonCount: Int
    public var errorCount: Int
    public var avgDurationMs: Int
    public var totalBytes: Int
    public var statusCodes: [Int]
    public var samplePaths: [String]
    public var errorSamples: [String]
    public var tags: [String]

    public init(
        host: String,
        rootDomain: String,
        requestCount: Int,
        jsonCount: Int,
        errorCount: Int,
        avgDurationMs: Int,
        totalBytes: Int,
        statusCodes: [Int],
        samplePaths: [String],
        errorSamples: [String],
        tags: [String]
    ) {
        self.host = host
        self.rootDomain = rootDomain
        self.requestCount = requestCount
        self.jsonCount = jsonCount
        self.errorCount = errorCount
        self.avgDurationMs = avgDurationMs
        self.totalBytes = totalBytes
        self.statusCodes = statusCodes
        self.samplePaths = samplePaths
        self.errorSamples = errorSamples
        self.tags = tags
    }
}

public struct RecordingDigest: Codable, Hashable, Sendable, Equatable {
    public var recordingID: UUID?
    public var name: String
    public var goal: RecordingGoal
    public var totalFlows: Int
    public var uniqueDomains: Int
    public var suspiciousAdDomains: [String]
    public var errorDomains: [String]
    public var checkinCandidates: [FlowHeadline]
    public var topJSONFlows: [FlowHeadline]
    public var domains: [DomainSummary]

    public init(
        recordingID: UUID?,
        name: String,
        goal: RecordingGoal,
        totalFlows: Int,
        uniqueDomains: Int,
        suspiciousAdDomains: [String],
        errorDomains: [String],
        checkinCandidates: [FlowHeadline],
        topJSONFlows: [FlowHeadline],
        domains: [DomainSummary]
    ) {
        self.recordingID = recordingID
        self.name = name
        self.goal = goal
        self.totalFlows = totalFlows
        self.uniqueDomains = uniqueDomains
        self.suspiciousAdDomains = suspiciousAdDomains
        self.errorDomains = errorDomains
        self.checkinCandidates = checkinCandidates
        self.topJSONFlows = topJSONFlows
        self.domains = domains
    }
}

public struct FlowHeadline: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var method: String
    public var host: String
    public var path: String
    public var url: String
    public var status: Int?
    public var contentType: String
    public var durationMs: Int?
    public var responseSize: Int
    public var rewritten: Bool
    public var error: String?
    public var startedAt: Date

    public init(flow: Flow, redacted: Bool = true) {
        self.id = flow.id
        self.method = flow.method
        self.host = flow.host
        self.path = redacted ? TrafficRedactor.redactURL(flow.path) : flow.path
        self.url = redacted ? TrafficRedactor.redactURL(flow.urlString) : flow.urlString
        self.status = flow.statusCode
        self.contentType = flow.contentType
        self.durationMs = flow.durationMs.map { Int($0.rounded()) }
        self.responseSize = flow.responseSize
        self.rewritten = flow.rewritten || flow.mappedNote != nil
        self.error = flow.error
        self.startedAt = flow.startedAt
    }
}

public struct DomainProbeResult: Codable, Hashable, Sendable, Equatable {
    public var domain: String
    public var resolvedIPs: [String]
    public var tcpReachable: Bool
    public var latencyMs: Int?
    public var isFakeOrPrivateIP: Bool
    public var error: String?
    public var hint: String

    public init(
        domain: String,
        resolvedIPs: [String],
        tcpReachable: Bool,
        latencyMs: Int?,
        isFakeOrPrivateIP: Bool,
        error: String?,
        hint: String
    ) {
        self.domain = domain
        self.resolvedIPs = resolvedIPs
        self.tcpReachable = tcpReachable
        self.latencyMs = latencyMs
        self.isFakeOrPrivateIP = isFakeOrPrivateIP
        self.error = error
        self.hint = hint
    }
}

/// Zero-cost local traffic classifier & summarizer that compresses noisy packet captures
/// into compact, high-signal domain profiles for AI MCP clients.
public enum TrafficAnalyzer {
    private static let adHostFragments: [String] = [
        "pangolin-sdk", "pglstatp", "csjplatform", "snssdk.com/api/ad", "ad.toutiao",
        "gdt.qq.com", "e.qq.com", "ad.qq.com", "mi.gdt", "v.gdt", "gdtimg.com", "ugdtimg.com",
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google",
        "applovin.com", "applvn.com", "unityads", "vungle.com", "mbridge", "rayjump",
        "ironsrc", "chartboost", "inmobi", "adcolony", "mopub", "tapjoy",
        "admaster.com", "miaozhen.com", "talkingdata", "openinstall", "cpatrk.net",
        "ads.", "adx.", "adapi.", "adserver.", "adse.", "splashad", "openad", "adservice",
        "mobads", "pos.baidu.com", "cpro.baidu.com", "tanx.com", "alimama.com",
        "union.jd.com", "janapi.jd.com", "dsp-x.jd.com", "tmead", "iadsdk.apple.com",
        "ad.xiaomi", "ad.huawei", "adsfs.oppomobile", "ad.vivo",
        "beizi.biz", "sigmob", "kwai-ad", "kuaishouzt", "anythinktech", "toponad",
    ]

    static let adPathFragments: [String] = [
        "/splash", "/openad", "/open_ad", "/ad/", "/ads/", "/advert", "/feedad",
        "/feed_ad", "/sdk/ad", "/get_ads", "/adinfo", "/ad_info", "/adconfig",
        "/launch_ad", "/startup_ad", "/banner_ad", "/interstitial", "/reward_ad",
    ]

    private static let trackerHostFragments: [String] = [
        "umeng.com", "umengcloud", "bugly.qq.com", "crashlytics", "app-measurement.com",
        "app-analytics-services.com", "firebaseinstallations", "sentry.io", "sensorsdata",
        "growingio", "gio.ren", "cnzz.com", "51.la", "hm.baidu.com", "log.snssdk",
        "mon.snssdk", "xlog.jd.com", "qchannel01.cn", "ali-stats.jpush.cn",
        "apm.", "metrics.", "telemetry.", "analytics.", "track.", "beacon.",
    ]

    private static let directCNHostSuffixes: [String] = [
        ".cn", "qq.com", "weixin.qq.com", "wechat.com", "alipay.com", "alicdn.com",
        "alibaba.com", "taobao.com", "tmall.com", "jd.com", "360buyimg.com",
        "baidu.com", "bdstatic.com", "bcebos.com", "bytedance.com", "byteimg.com",
        "douyin.com", "toutiao.com", "xiaohongshu.com", "xhscdn.com",
        "bilibili.com", "hdslb.com", "zhihu.com", "zhimg.com", "weibo.com",
        "sinaimg.cn", "163.com", "126.net", "meituan.com", "dianping.com",
        "pinduoduo.com", "yangkeduo.com", "mi.com", "xiaomi.com", "huawei.com",
        "apple.com.cn", "icloud.com.cn",
    ]

    private static let proxyHostSuffixes: [String] = [
        "google.com", "googleapis.com", "gstatic.com", "googleusercontent.com", "youtube.com",
        "ytimg.com", "googlevideo.com", "openai.com", "chatgpt.com", "oaiusercontent.com",
        "anthropic.com", "claude.ai", "github.com", "githubusercontent.com", "githubassets.com",
        "twitter.com", "x.com", "twimg.com", "t.me", "telegram.org",
        "discord.com", "discordapp.com", "reddit.com", "redd.it",
        "instagram.com", "cdninstagram.com", "facebook.com", "fbcdn.net", "whatsapp.net",
        "tiktok.com", "tiktokcdn.com", "netflix.com", "spotify.com", "wikipedia.org",
        "medium.com", "substack.com", "notion.so", "dropbox.com", "figma.com",
        "cloudflare.com", "amazonaws.com",
    ]

    private static let checkinPathFragments: [String] = [
        "sign", "checkin", "check_in", "check-in", "daily", "attendance",
        "reward", "bonus", "task", "point", "coin", "credit", "lottery", "welfare",
    ]

    public static func rootDomain(of host: String) -> String {
        let lower = host.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = lower.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return lower }
        let twoPartTLDs: Set<String> = ["com.cn", "net.cn", "org.cn", "gov.cn", "co.jp", "co.uk", "com.hk", "com.tw"]
        let lastTwo = parts.suffix(2).joined(separator: ".")
        if twoPartTLDs.contains(lastTwo), parts.count >= 3 {
            return parts.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    public static func summarizeDomains(
        flows: [Flow],
        limit: Int = 80,
        excludeAdsAndTrackers: Bool = false
    ) -> [DomainSummary] {
        let grouped = Dictionary(grouping: flows.filter { !$0.host.isEmpty }) { $0.host.lowercased() }
        var summaries: [DomainSummary] = []
        summaries.reserveCapacity(grouped.count)

        for (host, items) in grouped {
            let nonConnect = items.filter { $0.method != "CONNECT" }
            let basis = nonConnect.isEmpty ? items : nonConnect
            var jsonCount = 0
            var errorCount = 0
            var totalBytes = 0
            var durationSum = 0.0
            var durationCount = 0
            var statusSet: Set<Int> = []
            var pathSamples: [String] = []
            var pathSeen: Set<String> = []
            var errorSamples: [String] = []
            var tags: Set<String> = []

            if matchesAdHost(host) { tags.insert("likelyAd") }
            if matchesTrackerHost(host) { tags.insert("likelyTracker") }
            if matchesDirectCN(host) { tags.insert("likelyDirectCN") }
            if matchesProxyHost(host) { tags.insert("likelyProxy") }

            for flow in basis {
                if flow.kind == .json { jsonCount += 1 }
                if flow.isError {
                    errorCount += 1
                    if let err = flow.error, !err.isEmpty, errorSamples.count < 3, !errorSamples.contains(err) {
                        errorSamples.append(err)
                    }
                }
                if let code = flow.statusCode { statusSet.insert(code) }
                totalBytes += flow.responseSize
                if let ms = flow.durationMs {
                    durationSum += ms
                    durationCount += 1
                }
                let p = flow.pathOnly
                if !p.isEmpty && p != "/" && !pathSeen.contains(p) {
                    pathSeen.insert(p)
                    if pathSamples.count < 5 { pathSamples.append(p) }
                }
                let lowerPath = p.lowercased()
                if adPathFragments.contains(where: { lowerPath.contains($0) }) {
                    tags.insert("likelyAd")
                }
                if checkinPathFragments.contains(where: { lowerPath.contains($0) }) && (flow.kind == .json || flow.method == "POST") {
                    tags.insert("likelyCheckin")
                }
            }

            if jsonCount > 0 { tags.insert("hasJSONBody") }
            if errorCount > 0 { tags.insert("hasErrors") }
            let avgMs = durationCount > 0 ? Int((durationSum / Double(durationCount)).rounded()) : 0
            if avgMs > 1800 { tags.insert("slowResponse") }

            summaries.append(DomainSummary(
                host: host,
                rootDomain: rootDomain(of: host),
                requestCount: basis.count,
                jsonCount: jsonCount,
                errorCount: errorCount,
                avgDurationMs: avgMs,
                totalBytes: totalBytes,
                statusCodes: statusSet.sorted(),
                samplePaths: pathSamples,
                errorSamples: errorSamples,
                tags: tags.sorted()
            ))
        }

        if excludeAdsAndTrackers {
            summaries.removeAll { $0.tags.contains("likelyAd") || $0.tags.contains("likelyTracker") }
        }

        summaries.sort { lhs, rhs in
            let lPriority = priorityScore(lhs)
            let rPriority = priorityScore(rhs)
            if lPriority != rPriority { return lPriority > rPriority }
            if lhs.requestCount != rhs.requestCount { return lhs.requestCount > rhs.requestCount }
            return lhs.host < rhs.host
        }
        return Array(summaries.prefix(max(1, limit)))
    }

    public static func buildDigest(
        flows: [Flow],
        recording: RecordingSession?,
        domainLimit: Int = 50
    ) -> RecordingDigest {
        let scoped: [Flow]
        if let recording {
            scoped = flows.filter { recording.contains($0) && $0.method != "CONNECT" }
        } else {
            scoped = flows.filter { $0.method != "CONNECT" }
        }
        let domains = summarizeDomains(flows: scoped, limit: domainLimit)
        let suspiciousAds = domains.filter { $0.tags.contains("likelyAd") || $0.tags.contains("likelyTracker") }.map(\.host)
        let errorDomains = domains.filter { $0.errorCount > 0 }.map(\.host)

        let checkinFlows = scoped
            .filter { flow in
                let lower = flow.pathOnly.lowercased()
                return checkinPathFragments.contains(where: { lower.contains($0) }) && (flow.kind == .json || flow.method == "POST")
            }
            .prefix(15)
            .map { FlowHeadline(flow: $0, redacted: true) }

        let jsonFlows = scoped
            .filter { $0.kind == .json || $0.contentType.lowercased().contains("json") }
            .prefix(25)
            .map { FlowHeadline(flow: $0, redacted: true) }

        return RecordingDigest(
            recordingID: recording?.id,
            name: recording?.name ?? "当前抓包会话",
            goal: recording?.goal ?? .general,
            totalFlows: scoped.count,
            uniqueDomains: domains.count,
            suspiciousAdDomains: suspiciousAds,
            errorDomains: errorDomains,
            checkinCandidates: Array(checkinFlows),
            topJSONFlows: Array(jsonFlows),
            domains: domains
        )
    }

    private static func priorityScore(_ s: DomainSummary) -> Int {
        var score = 0
        if s.tags.contains("likelyAd") { score += 50 }
        if s.tags.contains("likelyCheckin") { score += 45 }
        if s.tags.contains("hasErrors") { score += 30 }
        if s.tags.contains("hasJSONBody") { score += 20 }
        if s.tags.contains("likelyProxy") { score += 15 }
        if s.tags.contains("likelyTracker") { score += 10 }
        return score
    }

    static func matchesAdHost(_ host: String) -> Bool {
        adHostFragments.contains { host.contains($0) }
    }

    static func matchesTrackerHost(_ host: String) -> Bool {
        trackerHostFragments.contains { host.contains($0) }
    }

    private static func matchesDirectCN(_ host: String) -> Bool {
        directCNHostSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") || ($0.hasPrefix(".") && host.hasSuffix($0)) }
    }

    private static func matchesProxyHost(_ host: String) -> Bool {
        proxyHostSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}

/// Probes domains concurrently for DNS resolution, Fake-IP (TUN VPN) detection, and TCP 443 latency.
public enum DomainProbe {
    public static func probeAll(_ domains: [String]) async -> [DomainProbeResult] {
        let cleaned = Array(
            NSOrderedSet(array: domains.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }.filter { !$0.isEmpty })
        ).compactMap { $0 as? String }.prefix(20)

        return await withTaskGroup(of: DomainProbeResult.self) { group in
            for domain in cleaned {
                group.addTask { await probeSingle(domain) }
            }
            var results: [DomainProbeResult] = []
            for await item in group {
                results.append(item)
            }
            let order = Dictionary(uniqueKeysWithValues: cleaned.enumerated().map { ($0.element, $0.offset) })
            return results.sorted { (order[$0.domain] ?? 0) < (order[$1.domain] ?? 0) }
        }
    }

    public static func probeSingle(_ domain: String) async -> DomainProbeResult {
        let ips = resolveIPs(domain)
        let isFakeOrPrivate = ips.contains { ip in
            ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") || ip.hasPrefix("127.") || ip.hasPrefix("10.") || ip.hasPrefix("192.168.")
        }
        let started = Date()
        let (ok, errorText) = await tcpProbe(host: domain, port: 443, timeoutSeconds: 2.5)
        let latency = ok ? Int((Date().timeIntervalSince(started) * 1000).rounded()) : nil

        let hint: String
        if !ok {
            hint = "443 端口连接失败或超时，通常需要走代理（或该域名已失效）"
        } else if isFakeOrPrivate {
            hint = "解析到 Fake-IP (198.18/19.x.x)，当前已由本机 TUN VPN 接管解析"
        } else if let latency, latency > 350 {
            hint = "延迟较高 (\(latency)ms)，疑似海外服务，建议按需走代理"
        } else if let latency {
            hint = "直连响应快 (\(latency)ms)，大概率为国内/就近节点可直连"
        } else {
            hint = "可连通"
        }

        return DomainProbeResult(
            domain: domain,
            resolvedIPs: ips,
            tcpReachable: ok,
            latencyMs: latency,
            isFakeOrPrivateIP: isFakeOrPrivate,
            error: errorText,
            hint: hint
        )
    }

    private static func resolveIPs(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_socktype = SOCK_STREAM
        hints.ai_family = AF_UNSPEC
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else {
            return []
        }
        defer { freeaddrinfo(result) }
        var ips: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let current = cursor {
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(current.pointee.ai_addr, current.pointee.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buffer)
                if !ips.contains(ip) { ips.append(ip) }
            }
            cursor = current.pointee.ai_next
        }
        return Array(ips.prefix(4))
    }

    private static func tcpProbe(host: String, port: UInt16, timeoutSeconds: Double) async -> (Bool, String?) {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return (false, "非法端口") }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "dev.flowkit.probe.\(host)")

        return await withCheckedContinuation { continuation in
            let lock = NSLock()
            var finished = false
            let finish: (Bool, String?) -> Void = { ok, err in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: (ok, err))
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(true, nil)
                case .failed(let err):
                    finish(false, err.localizedDescription)
                case .waiting(let err):
                    finish(false, err.localizedDescription)
                case .cancelled:
                    finish(false, "已取消")
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                finish(false, "连接超时")
            }
        }
    }
}
