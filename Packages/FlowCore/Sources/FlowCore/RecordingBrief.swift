import Foundation

// MARK: - Recording brief: everything an AI needs from one recording, in one small answer

/// One recording boiled down for an AI assistant: the few endpoints that matter for the goal, with
/// parameter names, redacted sample values and hints such as "this looks like a signature".
/// It replaces listing every domain and searching every request, which is what made MCP sessions slow.
public struct RecordingBrief: Codable, Sendable, Equatable {
    public var recordingID: UUID?
    public var name: String
    public var appName: String?
    public var goal: RecordingGoal
    public var totalFlows: Int
    public var uniqueDomains: Int
    public var candidates: [EndpointBrief]
    /// Hosts tagged as ads or trackers.
    public var adDomains: [String]
    /// Domain table, only for goals that need it (routing, general).
    public var domains: [CompactDomain]
    public var notes: [String]
    public var nextSteps: [String]
}

public struct EndpointBrief: Codable, Sendable, Equatable {
    public var method: String
    public var host: String
    public var path: String
    /// How many times the endpoint was called during the recording.
    public var count: Int
    /// Up to 3 flows of this endpoint, latest first, for `flowkit_inspect_flow` or script trials.
    public var flowIDs: [UUID]
    public var status: Int?
    public var contentType: String
    public var queryKeys: [String]
    public var bodyKeys: [String]
    /// `form`, `json` or `text` when the request has a body.
    public var bodyFormat: String?
    /// Query and body parameters of the latest call; secret-looking values show only their length.
    public var params: [String: String]
    /// Request headers worth knowing (redacted, shortened); Cookie is listed by key name instead.
    public var headers: [String: String]
    /// Response headers worth knowing (redacted, shortened), e.g. Cache-Control, CORS, CSP, Location, Set-Cookie.
    public var responseHeaders: [String: String]
    public var cookieNames: [String]
    /// Plain-language hints: signatures, timestamps, how the endpoint authenticates.
    public var signals: [String]
    /// Redacted, single-line response body, at most 600 characters.
    public var responsePreview: String?
}

public struct CompactDomain: Codable, Sendable, Equatable {
    public var host: String
    public var requests: Int
    public var errors: Int?
    public var avgMs: Int?
    public var suggestedPolicy: String?
    public var tags: [String]
}

extension TrafficAnalyzer {
    public static func buildBrief(
        flows: [Flow],
        recording: RecordingSession?,
        appName: String? = nil,
        candidateLimit: Int = 5
    ) -> RecordingBrief {
        let goal = recording?.goal ?? .general
        let scoped = flows.filter { flow in
            flow.method != "CONNECT" && !flow.host.isEmpty && (recording?.contains(flow) ?? true)
        }
        let domains = summarizeDomains(flows: scoped, limit: 200)

        let groups = Dictionary(grouping: scoped) { "\($0.method) \($0.host.lowercased())\($0.pathOnly)" }
        var ranked: [(score: Int, flows: [Flow])] = []
        for (_, items) in groups {
            let ordered = items.sorted { $0.startedAt < $1.startedAt }
            let score = endpointScore(ordered, goal: goal)
            if score > 0 { ranked.append((score, ordered)) }
        }
        var notes: [String] = []
        if ranked.isEmpty && goal != .routing {
            // Nothing matched the goal: fall back to the busiest JSON endpoints so the AI still has a start.
            for (_, items) in groups {
                let ordered = items.sorted { $0.startedAt < $1.startedAt }
                guard let last = ordered.last, isJSON(last) else { continue }
                ranked.append((ordered.count, ordered))
            }
            if goal == .checkin {
                notes.append("没找到明显的签到接口。请确认录制时在 App 里点过「签到」，或让用户重新录一次。")
            }
        }
        ranked.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.flows.count != rhs.flows.count { return lhs.flows.count > rhs.flows.count }
            return (lhs.flows.last?.urlString ?? "") < (rhs.flows.last?.urlString ?? "")
        }
        let candidates = ranked.prefix(max(1, candidateLimit)).map { describeEndpoint($0.flows) }

        if candidates.contains(where: { $0.signals.contains(where: { $0.contains("签名") }) }) {
            notes.append("接口带签名参数。如果从抓包推不出签名算法，请先停下来告诉用户并询问是否继续深挖，不要上网搜索或逆向。")
        }

        let adDomains = domains
            .filter { $0.tags.contains("likelyAd") || $0.tags.contains("likelyTracker") }
            .prefix(30)
            .map(\.host)

        let domainLimit: Int
        switch goal {
        case .routing: domainLimit = 40
        case .general: domainLimit = 15
        default: domainLimit = 0
        }
        let compactDomains = domains.prefix(domainLimit).map { summary in
            CompactDomain(
                host: summary.host,
                requests: summary.requestCount,
                errors: summary.errorCount > 0 ? summary.errorCount : nil,
                avgMs: summary.avgDurationMs > 0 ? summary.avgDurationMs : nil,
                suggestedPolicy: summary.suggestedPolicy,
                tags: summary.tags.filter { $0 != "hasJSONBody" }
            )
        }

        return RecordingBrief(
            recordingID: recording?.id,
            name: recording?.name ?? "当前抓包会话",
            appName: (appName ?? recording?.appName).flatMap { $0.isEmpty ? nil : $0 },
            goal: goal,
            totalFlows: scoped.count,
            uniqueDomains: domains.count,
            candidates: Array(candidates),
            adDomains: Array(adDomains),
            domains: Array(compactDomains),
            notes: notes,
            nextSteps: nextSteps(for: goal)
        )
    }

    // MARK: Scoring

    private static let strongCheckinFragments = [
        "checkin", "check_in", "check-in", "signin", "sign_in", "sign-in", "attendance", "qiandao", "daily_sign", "dailysign",
    ]
    private static let weakCheckinFragments = [
        "sign", "reward", "bonus", "task", "point", "coin", "credit", "lottery", "welfare", "daily", "mission",
    ]
    private static let checkinBodyWords = ["签到", "已签", "连续", "checkin", "check_in", "sign_in", "签到成功"]
    private static let adBodyWords = ["\"ad", "_ad\"", "\"ads", "banner", "splash", "advert", "\"adid", "ad_info", "adlist"]
    private static let staticKinds: Set<FlowKind> = [.image, .media, .font, .style, .script, .tunnel, .websocket]

    private static func isJSON(_ flow: Flow) -> Bool {
        flow.kind == .json || flow.contentType.lowercased().contains("json")
    }

    private static func endpointScore(_ flows: [Flow], goal: RecordingGoal) -> Int {
        guard let latest = flows.last else { return 0 }
        let kind = latest.kind
        if staticKinds.contains(kind) { return 0 }
        let host = latest.host.lowercased()
        let path = latest.pathOnly.lowercased()
        let json = isJSON(latest)
        let adHost = matchesAdHost(host) || matchesTrackerHost(host)

        func loadResponseText() -> String {
            (Inspect.bodyText(latest.responseFinal ?? latest.responseOriginal) ?? "")
                .prefix(4000)
                .lowercased()
        }

        switch goal {
        case .checkin:
            var score = 0
            if strongCheckinFragments.contains(where: { path.contains($0) }) {
                score += 60
            } else if weakCheckinFragments.contains(where: { path.contains($0) }) {
                score += 20
            }
            let responseText = loadResponseText()
            if checkinBodyWords.contains(where: { responseText.contains($0) }) { score += 35 }
            guard score > 0 else { return 0 }
            if latest.method == "POST" { score += 15 }
            if json { score += 15 }
            if kind == .document { score -= 30 }
            if adHost { score -= 40 }
            return score
        case .adblock:
            var score = 0
            if adHost { score += 60 }
            if adPathFragments.contains(where: { path.contains($0) }) { score += 50 }
            if json {
                let responseText = loadResponseText()
                if adBodyWords.contains(where: { responseText.contains($0) }) { score += 30 }
            }
            return score
        case .rewrite, .general:
            var score = json ? (30 + min(flows.count, 10)) : (latest.statusCode != nil ? (15 + min(flows.count, 5)) : 0)
            guard score > 0 else { return 0 }
            if latest.responseSize > 2000 { score += 10 }
            if adHost { score -= 25 }
            return max(1, score)
        case .routing:
            return 0
        }
    }

    // MARK: Endpoint description

    private static let noiseHeaders: Set<String> = [
        "host", "connection", "proxy-connection", "content-length", "accept", "accept-language", "accept-encoding",
        "cookie", "priority", "sec-fetch-site", "sec-fetch-mode", "sec-fetch-dest",
    ]

    private static let noiseResponseHeaders: Set<String> = [
        "content-length", "connection", "proxy-connection", "keep-alive", "transfer-encoding", "date",
    ]

    private static func describeEndpoint(_ flows: [Flow]) -> EndpointBrief {
        let latest = flows.last(where: { $0.statusCode != nil }) ?? flows[flows.count - 1]
        let request = latest.requestFinal
        let query = queryPairs(latest.path)
        let body = bodyPairs(request)

        var params: [String: String] = [:]
        for (key, value) in query + body.pairs where params.count < 25 {
            params[key] = TrafficRedactor.redactedValue(key: key, value: value)
        }

        var headers: [String: String] = [:]
        for header in TrafficRedactor.redactHeaders(request.headers) {
            let lower = header.name.lowercased()
            guard !noiseHeaders.contains(lower), headers.count < 15 else { continue }
            headers[header.name] = header.value.count > 80 ? String(header.value.prefix(80)) + "…" : header.value
        }

        let cookieNames = (request.value("Cookie") ?? "")
            .split(separator: ";")
            .compactMap { part -> String? in
                let name = part.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                return name.isEmpty ? nil : name
            }

        let response = latest.responseFinal ?? latest.responseOriginal
        var respHeaders: [String: String] = [:]
        if let response {
            for header in TrafficRedactor.redactHeaders(response.headers) {
                let lower = header.name.lowercased()
                guard !noiseResponseHeaders.contains(lower), respHeaders.count < 15 else { continue }
                respHeaders[header.name] = header.value.count > 100 ? String(header.value.prefix(100)) + "…" : header.value
            }
        }
        let preview = Inspect.bodyText(response).map { raw -> String in
            let compact = TrafficRedactor.redactBodyText(raw, contentType: latest.contentType, pretty: false)
                .replacingOccurrences(of: "\n", with: " ")
            return compact.count > 600 ? String(compact.prefix(600)) + "…" : compact
        }

        return EndpointBrief(
            method: latest.method,
            host: latest.host,
            path: latest.pathOnly,
            count: flows.count,
            flowIDs: Array(flows.reversed().prefix(3).map(\.id)),
            status: latest.statusCode,
            contentType: latest.contentType,
            queryKeys: query.map(\.0),
            bodyKeys: body.pairs.map(\.0),
            bodyFormat: body.format,
            params: params,
            headers: headers,
            responseHeaders: respHeaders,
            cookieNames: Array(cookieNames.prefix(30)),
            signals: signals(flows: flows),
            responsePreview: preview.flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    // MARK: Signals

    private static let signatureHeaderNames: Set<String> = [
        "x-sign", "x-signature", "sign", "signature", "x-s", "x-t", "x-ca-signature", "x-sig",
    ]

    private static func signals(flows: [Flow]) -> [String] {
        var values: [String: [String]] = [:]
        var order: [String] = []
        for flow in flows {
            for (key, value) in queryPairs(flow.path) + bodyPairs(flow.requestFinal).pairs {
                if values[key] == nil { order.append(key) }
                values[key, default: []].append(value)
            }
        }

        var out: [String] = []
        let now = Date().timeIntervalSince1970
        for key in order {
            guard let all = values[key], let sample = all.last else { continue }
            let lower = key.lowercased()
            let distinct = Set(all).count
            let repeatNote = all.count > 1 ? (distinct > 1 ? "，每次请求都不同" : "，多次请求相同") : ""
            if let hash = hashKind(sample), lower.contains("sign") || lower == "sig" || lower == "s" || distinct > 1 {
                out.append("参数 \(key) 像签名（\(hash)）\(repeatNote)")
            } else if lower.contains("sign") || lower == "sig" {
                out.append("参数 \(key) 像签名（长度 \(sample.count)）\(repeatNote)")
            } else if let seconds = Double(sample), sample.allSatisfy(\.isNumber) {
                if sample.count == 10, abs(seconds - now) < 10 * 365 * 86_400 {
                    out.append("参数 \(key) 是秒级时间戳")
                } else if sample.count == 13, abs(seconds / 1000 - now) < 10 * 365 * 86_400 {
                    out.append("参数 \(key) 是毫秒时间戳")
                }
            } else if ["nonce", "noncestr", "nonce_str", "rand", "random"].contains(lower) {
                out.append("参数 \(key) 是随机数")
            }
        }

        if let latest = flows.last {
            for header in latest.requestFinal.headers where signatureHeaderNames.contains(header.name.lowercased()) {
                out.append("请求头 \(header.name) 像签名")
            }
            if latest.requestFinal.value("Authorization") != nil {
                out.append("用 Authorization 请求头鉴权")
            }
            if let cookie = latest.requestFinal.value("Cookie"), !cookie.isEmpty {
                let count = cookie.split(separator: ";").count
                out.append("带 Cookie（\(count) 个键），需要先用脚本抓取保存")
            }
        }
        return Array(out.prefix(8))
    }

    private static func hashKind(_ value: String) -> String? {
        guard value.allSatisfy(\.isHexDigit) else { return nil }
        switch value.count {
        case 32: return "32 位十六进制，可能是 MD5"
        case 40: return "40 位十六进制，可能是 SHA-1"
        case 64: return "64 位十六进制，可能是 SHA-256"
        default: return nil
        }
    }

    // MARK: Parameter parsing

    static func queryPairs(_ path: String) -> [(String, String)] {
        guard let index = path.firstIndex(of: "?") else { return [] }
        return formPairs(String(path[path.index(after: index)...]))
    }

    private static let formEncodedRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^[^=&\s]+=[^&\s]*(&[^=&\s]+=[^&\s]*)*$"#
    )

    static func bodyPairs(_ message: HTTPMessage) -> (pairs: [(String, String)], format: String?) {
        guard let text = Inspect.bodyText(message)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return ([], nil)
        }
        let contentType = (message.value("Content-Type") ?? "").lowercased()
        if contentType.contains("json") || text.hasPrefix("{") {
            if let data = text.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let pairs = object.keys.sorted().map { key -> (String, String) in
                    let value = object[key]
                    if let string = value as? String { return (key, string) }
                    if let number = value as? NSNumber { return (key, number.stringValue) }
                    return (key, value.map { "\(type(of: $0))" } ?? "null")
                }
                return (pairs, "json")
            }
        }
        if contentType.contains("x-www-form-urlencoded") {
            return (formPairs(text), "form")
        }
        if text.count <= 8192, text.contains("="), let regex = formEncodedRegex {
            let range = NSRange(text.startIndex..., in: text)
            if regex.firstMatch(in: text, range: range) != nil {
                return (formPairs(text), "form")
            }
        }
        return ([], "text")
    }

    private static func formPairs(_ text: String) -> [(String, String)] {
        text.split(separator: "&").compactMap { pair -> (String, String)? in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let rawKey = parts.first, !rawKey.isEmpty else { return nil }
            let key = String(rawKey).removingPercentEncoding ?? String(rawKey)
            let rawValue = parts.count > 1 ? String(parts[1]).replacingOccurrences(of: "+", with: " ") : ""
            return (key, rawValue.removingPercentEncoding ?? rawValue)
        }
    }

    private static func nextSteps(for goal: RecordingGoal) -> [String] {
        switch goal {
        case .checkin:
            return [
                "选排名第一的签到接口，必要时用 flowkit_inspect_flow 看 1～2 条细节。",
                "写 Cookie 抓取脚本（script-request-header，$prefs 保存）和签到脚本（$task.fetch），各用 flowkit_test_qx_script 试跑一次；带 flow_id 时 $task.fetch 会返回这条抓包的真实响应。",
                "flowkit_save_qx_bundle 保存（含 tasks 定时计划），再 flowkit_export_qx_bundle 导出。",
            ]
        case .adblock:
            return [
                "按 adDomains 和候选广告接口写 reject 规则；需要改 JSON 时先用 flowkit_test_qx_script 试跑。",
                "flowkit_save_qx_bundle 保存后用 flowkit_set_trial_mode 开启本地试跑，让用户在手机上验证，确认后 flowkit_export_qx_bundle。",
            ]
        case .routing:
            return [
                "按 domains 里的 suggestedPolicy、实测 avgMs 和错误数直接归类代理/直连/拦截；仅对无 suggestedPolicy 且归属不明的少量陌生域名调用一次 flowkit_probe_domains（不要全量探测）。",
                "flowkit_save_qx_bundle(category: routing) 保存，每条规则写白话理由，用户确认后 flowkit_export_qx_bundle。",
            ]
        case .rewrite:
            return [
                "选要调试的接口，先看 brief 里的 headers/responseHeaders，必要时用 flowkit_inspect_flow 看细节。",
                "若只需在 Flowkit 本机代理实时改请求头/响应头/参数/状态码或返回 Mock，直接调用 flowkit_save_rewrite_rule（无需写 JS）。",
                "若需要导出到 Quantumult X，按需写 request-header/response-header/script-response-header/script-response-body 并用 flowkit_test_qx_script 试跑，再 flowkit_save_qx_bundle + flowkit_set_trial_mode 验证后导出。",
            ]
        case .general:
            return ["根据候选接口和 domains 给出规则建议，用户选定方向后再调用对应工具。"]
        }
    }
}

// MARK: - Compact JSON for AI tools

/// Drops nulls and empty values so tool answers cost an AI fewer tokens.
/// Empty strings, arrays and objects are kept directly under the top level, where an empty list
/// is itself the answer (for example "no bundles yet").
public enum CompactJSON {
    public static func prune(_ value: Any) -> Any {
        prune(value, depth: 0) ?? value
    }

    private static func prune(_ raw: Any, depth: Int) -> Any? {
        guard let value = unwrap(raw) else { return nil }
        if value is NSNull { return nil }
        let removeEmpty = depth >= 2
        if let string = value as? String {
            return string.isEmpty && removeEmpty ? nil : string
        }
        if let array = value as? [Any] {
            let pruned = array.compactMap { prune($0, depth: depth + 1) }
            return pruned.isEmpty && removeEmpty ? nil : pruned
        }
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, item) in dict {
                if let kept = prune(item, depth: depth + 1) { out[key] = kept }
            }
            return out.isEmpty && removeEmpty ? nil : out
        }
        return value
    }

    /// `Optional` values boxed in `Any` (from `x as Any`) arrive as `Optional<T>`, not as nil.
    private static func unwrap(_ value: Any) -> Any? {
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return value }
        guard let child = mirror.children.first else { return nil }
        return unwrap(child.value)
    }
}

// MARK: - Prompts handed to an AI assistant

public enum AssistantPrompt {
    /// The one-line instruction the Mac copies after a recording, and the body of the MCP prompts.
    public static func workflow(
        goal: RecordingGoal,
        appName: String?,
        recordingID: UUID?,
        recordingName: String? = nil,
        extraGoal: String? = nil
    ) -> String {
        let app = appName.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? "这个 App"
        var lines: [String] = []
        let target = extraGoal.flatMap { $0.isEmpty ? nil : "目标：\($0)。" } ?? goal.promptHint
        lines.append("请用 flowkit MCP 帮我处理「\(app)」：\(target)")
        if let recordingID {
            let label = recordingName.map { "「\($0)」，" } ?? ""
            lines.append("录制批次：\(label)ID \(recordingID.uuidString)")
        }
        lines.append("请按这个顺序做，尽量少调用工具：")
        if let recordingID {
            lines.append("1. 先调用 flowkit_get_recording_brief(recording_id: \"\(recordingID.uuidString)\")，它已经列出候选接口、参数和签名线索，不需要再列全部域名或搜索全部请求。")
        } else {
            lines.append("1. 先调用 flowkit_get_recording_brief()（最近一次录制）；如果还没录过，用 flowkit_start_recording 开始录制，让我去手机上操作，完成后 flowkit_stop_recording 会返回同样的要点。不需要再列全部域名或搜索全部请求。")
        }
        switch goal {
        case .routing:
            lines.append("2. 优先按 brief 里的 domains（已含抓包实测 avgMs 与 suggestedPolicy 预判）直接判断代理、直连或拦截；仅对没有预判且拿不准的少量陌生域名调用一次 flowkit_probe_domains 补测。")
        default:
            lines.append("2. 只对最可能的 1～2 条调用 flowkit_inspect_flow 看细节（保持脱敏）。")
        }
        lines.append("3. 如果接口带签名参数（比如 sign），而签名算法无法从抓包推出，不要上网搜索或逆向，先告诉我情况，问我要不要继续深挖。")
        switch goal {
        case .checkin:
            lines.append("4. 写两个脚本：Cookie 脚本（script-request-header，监听签到接口的域名，用 $prefs 保存 Cookie 并 $notify 提示）和签到脚本（从 $prefs 读取，用 $task.fetch 签到，$notify 播报结果），绝不硬编码 Cookie 或 Token。各用 flowkit_test_qx_script 试跑一次，通过后直接 flowkit_save_qx_bundle（含每天早上 8 点的定时任务）并 flowkit_export_qx_bundle，再告诉我怎么首次获取 Cookie。")
        case .adblock:
            lines.append("4. 规则或脚本用 flowkit_test_qx_script 试跑一次，通过后直接 flowkit_save_qx_bundle，再用 flowkit_set_trial_mode 开启本地试跑让我在手机上验证，我确认后再 flowkit_export_qx_bundle。")
        case .rewrite:
            lines.append("4. 如果只需在本机/联调代理上改请求头、响应头（如 CORS/Cache-Control/自定义 Header）、状态码或返回 Mock，直接调用 flowkit_save_rewrite_rule；如要导出 Quantumult X，则用 flowkit_test_qx_script（支持 script-response-header / script-request-header / script-response-body）试跑通过后 flowkit_save_qx_bundle 并开启本地试跑验证。")
        case .routing:
            lines.append("4. 直接 flowkit_save_qx_bundle 保存分流方案（每条规则写白话理由），列出汇总给我确认后再 flowkit_export_qx_bundle。")
        case .general:
            lines.append("4. 先给我两三条可落地的建议，我选定后再调用对应工具。")
        }
        lines.append("请直接调用对应工具落地，并用简明中文跟我说明结果。")
        return lines.joined(separator: "\n")
    }
}
