import Foundation

public enum RuleKind: String, Codable, CaseIterable, Sendable, Equatable {
    case rewrite
    case mapLocal
    case mapRemote
    case breakpoint

    public var title: String {
        switch self {
        case .rewrite: return "重写"
        case .mapLocal: return "Map Local"
        case .mapRemote: return "Map Remote"
        case .breakpoint: return "断点"
        }
    }
}

public struct BodyReplacement: Codable, Hashable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var find: String
    public var replace: String
    public var regex: Bool

    public init(id: UUID = UUID(), find: String = "", replace: String = "", regex: Bool = false) {
        self.id = id
        self.find = find
        self.replace = replace
        self.regex = regex
    }

    public func apply(_ text: String) -> String {
        guard !find.isEmpty else { return text }
        if regex {
            guard let expression = try? NSRegularExpression(pattern: find) else { return text }
            let range = NSRange(text.startIndex..., in: text)
            return expression.stringByReplacingMatches(in: text, range: range, withTemplate: replace)
        }
        return text.replacingOccurrences(of: find, with: replace)
    }
}

public struct RewriteRule: Codable, Hashable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var enabled: Bool
    public var kind: RuleKind
    public var name: String
    public var method: String?
    public var hostPattern: String
    public var pathPattern: String
    /// When true, host/path patterns are regular expressions (path is matched with its query).
    public var useRegex: Bool
    /// Response-phase status filter such as "404" or "4xx". Empty means any.
    public var statusMatch: String
    public var requestHeaderSet: [Header]
    public var requestHeaderRemove: [String]
    public var queryParamSet: [Header]
    public var queryParamRemove: [String]
    public var requestBody: String?
    public var requestContentType: String?
    public var requestBodyReplacements: [BodyReplacement]
    public var responseHeaderSet: [Header]
    public var responseHeaderRemove: [String]
    public var responseBody: String?
    public var responseContentType: String?
    public var responseBodyReplacements: [BodyReplacement]
    public var statusOverride: Int?
    public var breakOnRequest: Bool
    public var breakOnResponse: Bool
    /// Map Local: file served instead of contacting upstream. Falls back to responseBody.
    public var localFilePath: String?
    /// Map Remote target. Empty values keep the original part.
    public var remoteScheme: String
    public var remoteHost: String
    public var remotePort: Int?
    public var remotePath: String
    /// Optional Quantumult X trial rule extensions.
    public var bundleID: UUID?
    public var qxURLRegex: String?
    public var qxRejectMode: String?
    public var qxScript: String?
    public var qxScriptPhase: QXScriptPhase?
    public var qxRequestHeaderReplacement: BodyReplacement?
    public var qxResponseHeaderReplacement: BodyReplacement?

    public init(
        id: UUID = UUID(),
        enabled: Bool = true,
        kind: RuleKind = .rewrite,
        name: String = "新规则",
        method: String? = nil,
        hostPattern: String = "",
        pathPattern: String = "",
        useRegex: Bool = false,
        statusMatch: String = "",
        requestHeaderSet: [Header] = [],
        requestHeaderRemove: [String] = [],
        queryParamSet: [Header] = [],
        queryParamRemove: [String] = [],
        requestBody: String? = nil,
        requestContentType: String? = nil,
        requestBodyReplacements: [BodyReplacement] = [],
        responseHeaderSet: [Header] = [],
        responseHeaderRemove: [String] = [],
        responseBody: String? = nil,
        responseContentType: String? = nil,
        responseBodyReplacements: [BodyReplacement] = [],
        statusOverride: Int? = nil,
        breakOnRequest: Bool = false,
        breakOnResponse: Bool = false,
        localFilePath: String? = nil,
        remoteScheme: String = "",
        remoteHost: String = "",
        remotePort: Int? = nil,
        remotePath: String = "",
        bundleID: UUID? = nil,
        qxURLRegex: String? = nil,
        qxRejectMode: String? = nil,
        qxScript: String? = nil,
        qxScriptPhase: QXScriptPhase? = nil,
        qxRequestHeaderReplacement: BodyReplacement? = nil,
        qxResponseHeaderReplacement: BodyReplacement? = nil
    ) {
        self.id = id
        self.enabled = enabled
        self.kind = kind
        self.name = name
        self.method = method
        self.hostPattern = hostPattern
        self.pathPattern = pathPattern
        self.useRegex = useRegex
        self.statusMatch = statusMatch
        self.requestHeaderSet = requestHeaderSet
        self.requestHeaderRemove = requestHeaderRemove
        self.queryParamSet = queryParamSet
        self.queryParamRemove = queryParamRemove
        self.requestBody = requestBody
        self.requestContentType = requestContentType
        self.requestBodyReplacements = requestBodyReplacements
        self.responseHeaderSet = responseHeaderSet
        self.responseHeaderRemove = responseHeaderRemove
        self.responseBody = responseBody
        self.responseContentType = responseContentType
        self.responseBodyReplacements = responseBodyReplacements
        self.statusOverride = statusOverride
        self.breakOnRequest = breakOnRequest
        self.breakOnResponse = breakOnResponse
        self.localFilePath = localFilePath
        self.remoteScheme = remoteScheme
        self.remoteHost = remoteHost
        self.remotePort = remotePort
        self.remotePath = remotePath
        self.bundleID = bundleID
        self.qxURLRegex = qxURLRegex
        self.qxRejectMode = qxRejectMode
        self.qxScript = qxScript
        self.qxScriptPhase = qxScriptPhase
        self.qxRequestHeaderReplacement = qxRequestHeaderReplacement
        self.qxResponseHeaderReplacement = qxResponseHeaderReplacement
    }

    private enum CodingKeys: String, CodingKey {
        case id, enabled, kind, name, method, hostPattern, pathPattern, useRegex, statusMatch
        case requestHeaderSet, requestHeaderRemove, queryParamSet, queryParamRemove
        case requestBody, requestContentType, requestBodyReplacements
        case responseHeaderSet, responseHeaderRemove, responseBody, responseContentType, responseBodyReplacements
        case statusOverride, breakOnRequest, breakOnResponse
        case localFilePath, remoteScheme, remoteHost, remotePort, remotePath
        case bundleID, qxURLRegex, qxRejectMode, qxScript, qxScriptPhase
        case qxRequestHeaderReplacement, qxResponseHeaderReplacement
    }

    /// Tolerant decoding so settings written by older versions keep loading.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        kind = try c.decodeIfPresent(RuleKind.self, forKey: .kind) ?? .rewrite
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "规则"
        method = try c.decodeIfPresent(String.self, forKey: .method)
        hostPattern = try c.decodeIfPresent(String.self, forKey: .hostPattern) ?? ""
        pathPattern = try c.decodeIfPresent(String.self, forKey: .pathPattern) ?? ""
        useRegex = try c.decodeIfPresent(Bool.self, forKey: .useRegex) ?? false
        statusMatch = try c.decodeIfPresent(String.self, forKey: .statusMatch) ?? ""
        requestHeaderSet = try c.decodeIfPresent([Header].self, forKey: .requestHeaderSet) ?? []
        requestHeaderRemove = try c.decodeIfPresent([String].self, forKey: .requestHeaderRemove) ?? []
        queryParamSet = try c.decodeIfPresent([Header].self, forKey: .queryParamSet) ?? []
        queryParamRemove = try c.decodeIfPresent([String].self, forKey: .queryParamRemove) ?? []
        requestBody = try c.decodeIfPresent(String.self, forKey: .requestBody)
        requestContentType = try c.decodeIfPresent(String.self, forKey: .requestContentType)
        requestBodyReplacements = try c.decodeIfPresent([BodyReplacement].self, forKey: .requestBodyReplacements) ?? []
        responseHeaderSet = try c.decodeIfPresent([Header].self, forKey: .responseHeaderSet) ?? []
        responseHeaderRemove = try c.decodeIfPresent([String].self, forKey: .responseHeaderRemove) ?? []
        responseBody = try c.decodeIfPresent(String.self, forKey: .responseBody)
        responseContentType = try c.decodeIfPresent(String.self, forKey: .responseContentType)
        responseBodyReplacements = try c.decodeIfPresent([BodyReplacement].self, forKey: .responseBodyReplacements) ?? []
        statusOverride = try c.decodeIfPresent(Int.self, forKey: .statusOverride)
        breakOnRequest = try c.decodeIfPresent(Bool.self, forKey: .breakOnRequest) ?? false
        breakOnResponse = try c.decodeIfPresent(Bool.self, forKey: .breakOnResponse) ?? false
        localFilePath = try c.decodeIfPresent(String.self, forKey: .localFilePath)
        remoteScheme = try c.decodeIfPresent(String.self, forKey: .remoteScheme) ?? ""
        remoteHost = try c.decodeIfPresent(String.self, forKey: .remoteHost) ?? ""
        remotePort = try c.decodeIfPresent(Int.self, forKey: .remotePort)
        remotePath = try c.decodeIfPresent(String.self, forKey: .remotePath) ?? ""
        bundleID = try c.decodeIfPresent(UUID.self, forKey: .bundleID)
        qxURLRegex = try c.decodeIfPresent(String.self, forKey: .qxURLRegex)
        qxRejectMode = try c.decodeIfPresent(String.self, forKey: .qxRejectMode)
        qxScript = try c.decodeIfPresent(String.self, forKey: .qxScript)
        qxScriptPhase = try c.decodeIfPresent(QXScriptPhase.self, forKey: .qxScriptPhase)
        qxRequestHeaderReplacement = try c.decodeIfPresent(BodyReplacement.self, forKey: .qxRequestHeaderReplacement)
        qxResponseHeaderReplacement = try c.decodeIfPresent(BodyReplacement.self, forKey: .qxResponseHeaderReplacement)
    }

    public var naturalLanguageSummary: String {
        let methodText = (method?.isEmpty == false) ? method! : "任意方法"
        let hostText = hostPattern.isEmpty ? "任意域名" : hostPattern
        let pathText = pathPattern.isEmpty ? "任意路径" : pathPattern
        let target = "当 \(methodText) 请求匹配 \(hostText)\(pathPattern.isEmpty ? "" : " · \(pathText)") 时，"

        switch kind {
        case .rewrite:
            var actions: [String] = []
            if !requestHeaderSet.isEmpty { actions.append("设置 \(requestHeaderSet.count) 个请求头") }
            if !requestHeaderRemove.isEmpty { actions.append("删除请求头") }
            if !queryParamSet.isEmpty { actions.append("设置 URL 参数") }
            if !queryParamRemove.isEmpty { actions.append("删除 URL 参数") }
            if requestBody != nil { actions.append("整段替换请求正文") }
            else if !requestBodyReplacements.isEmpty { actions.append("按规则替换请求正文") }
            if let code = statusOverride { actions.append("将状态码改为 \(code)") }
            if !responseHeaderSet.isEmpty { actions.append("设置 \(responseHeaderSet.count) 个响应头") }
            if !responseHeaderRemove.isEmpty { actions.append("删除响应头") }
            if responseBody != nil { actions.append("整段替换响应正文") }
            else if !responseBodyReplacements.isEmpty {
                let first = responseBodyReplacements[0]
                if !first.find.isEmpty {
                    actions.append("将响应正文中的「\(first.find)」替换为「\(first.replace)」")
                } else {
                    actions.append("按规则替换响应正文")
                }
            }
            if breakOnRequest || breakOnResponse { actions.append("并触发断点暂停") }
            return target + (actions.isEmpty ? "尚未配置改写动作，请在下方添加修改项。" : "自动" + actions.joined(separator: "、") + "。")

        case .mapLocal:
            let code = statusOverride ?? 200
            if let path = localFilePath, !path.isEmpty {
                let name = (path as NSString).lastPathComponent
                return target + "不连真实服务器，直接返回本地文件 \(name)（状态码 \(code)）。"
            }
            return target + "不连真实服务器，直接返回下方填写的本地正文（状态码 \(code)）。"

        case .mapRemote:
            if remoteHost.isEmpty {
                return target + "请在下方填写目标主机（如 127.0.0.1），即可将流量转发过去。"
            }
            let scheme = remoteScheme.isEmpty ? "原协议" : remoteScheme
            let port = remotePort.map { ":\($0)" } ?? ""
            let path = remotePath.isEmpty ? "" : remotePath
            return target + "透明转发到 \(scheme)://\(remoteHost)\(port)\(path)。"

        case .breakpoint:
            let phases: [String] = [breakOnRequest ? "请求发出前" : nil, breakOnResponse ? "响应返回前" : nil].compactMap { $0 }
            if phases.isEmpty {
                return target + "请勾选至少一个断点阶段（请求或响应）。"
            }
            return target + "在\(phases.joined(separator: "和"))暂停等待，让你手动编辑头部、正文或状态码后再放行。"
        }
    }

    /// Short text for lists: "GET *.example.com/api/*".
    public var matchSummary: String {
        let verb = method.flatMap { $0.isEmpty ? nil : $0 } ?? "*"
        let host = hostPattern.isEmpty ? "*" : hostPattern
        let path = pathPattern.isEmpty ? (useRegex ? "" : "*") : pathPattern
        return "\(verb) \(host)\(path)" + (useRegex ? "  (正则)" : "")
    }

    public var remoteSummary: String {
        let scheme = remoteScheme.isEmpty ? "同协议" : remoteScheme
        let host = remoteHost.isEmpty ? "同主机" : remoteHost
        let port = remotePort.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)\(remotePath)"
    }
}

public enum RewriteTarget: Sendable {
    case request
    case response
}

public struct RewriteOutcome: Sendable, Equatable {
    public var message: HTTPMessage
    /// Path including query; changes when query rules apply.
    public var path: String
    public var changed: Bool
    public var shouldBreak: Bool
    public var matchedBundleIDs: [UUID]
    public var scriptNote: String?

    public init(
        message: HTTPMessage,
        path: String,
        changed: Bool,
        shouldBreak: Bool,
        matchedBundleIDs: [UUID] = [],
        scriptNote: String? = nil
    ) {
        self.message = message
        self.path = path
        self.changed = changed
        self.shouldBreak = shouldBreak
        self.matchedBundleIDs = matchedBundleIDs
        self.scriptNote = scriptNote
    }
}

/// Where a request goes after Map Local / Map Remote rules.
public enum RouteDecision: Sendable, Equatable {
    case upstream(scheme: String, host: String, port: Int, path: String, note: String?)
    case local(HTTPMessage, note: String, matchedBundleID: UUID? = nil)
}

public enum RuleEngine {
    /// 1x1 transparent GIF for Quantumult X `reject-img` compatibility.
    private static let transparentGif1x1 = Data([
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x01, 0x00, 0x01, 0x00,
        0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x21,
        0xF9, 0x04, 0x01, 0x00, 0x00, 0x00, 0x00, 0x2C, 0x00, 0x00,
        0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x02, 0x02, 0x44,
        0x01, 0x00, 0x3B,
    ])

    public static func matches(_ rule: RewriteRule, method: String, host: String, path: String, url: String? = nil) -> Bool {
        guard rule.enabled else { return false }
        if let expected = rule.method, !expected.isEmpty, expected != "*",
           expected.caseInsensitiveCompare(method) != .orderedSame {
            return false
        }
        if let qxURL = rule.qxURLRegex, !qxURL.isEmpty {
            let full = url ?? "https://\(host)\(path.isEmpty ? "/" : path)"
            return regex(qxURL, full, caseInsensitive: false)
        }
        if rule.useRegex {
            if !regex(rule.hostPattern, host, caseInsensitive: true) { return false }
            if !regex(rule.pathPattern, path, caseInsensitive: false) { return false }
            return true
        }
        if !glob(rule.hostPattern, host, caseInsensitive: true) { return false }
        // Glob path ignores the query unless the pattern itself contains "?" followed by text.
        let target = rule.pathPattern.contains("?") ? path : stripQuery(path)
        if !glob(rule.pathPattern, target, caseInsensitive: false) && !glob(rule.pathPattern, path, caseInsensitive: false) {
            return false
        }
        return true
    }

    public static func statusMatches(_ pattern: String, status: Int?) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespaces).lowercased()
        if trimmed.isEmpty { return true }
        guard let status else { return false }
        let code = String(status)
        guard trimmed.count == code.count else { return false }
        for (p, c) in zip(trimmed, code) where p != "x" && p != c {
            return false
        }
        return true
    }

    public static func bypassed(_ patterns: [String], host: String) -> Bool {
        patterns.contains { glob($0, host, caseInsensitive: true) }
    }

    /// Map Local / Map Remote decision. The first matching routing rule wins.
    public static func route(
        rules: [RewriteRule],
        method: String,
        scheme: String,
        host: String,
        port: Int,
        path: String,
        readFile: (String) -> Data? = { try? Data(contentsOf: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) }
    ) -> RouteDecision {
        let defaultPort = scheme == "https" ? 443 : 80
        let fullURL = "\(scheme)://\(host)\(port == defaultPort ? "" : ":\(port)")\(path.isEmpty ? "/" : path)"
        for rule in rules where rule.kind == .mapLocal || rule.kind == .mapRemote {
            guard matches(rule, method: method, host: host, path: path, url: fullURL) else { continue }
            if rule.kind == .mapLocal {
                if let rejectMode = rule.qxRejectMode?.lowercased(), !rejectMode.isEmpty {
                    let message = qxRejectMessage(mode: rejectMode)
                    return .local(message, note: "试跑拦截 · \(rejectMode)", matchedBundleID: rule.bundleID)
                }
                var body = Data()
                var type = rule.responseContentType ?? ""
                var source = "内联正文"
                if let file = rule.localFilePath, !file.isEmpty {
                    if let data = readFile(file) {
                        body = data
                        source = (file as NSString).lastPathComponent
                        if type.isEmpty { type = MimeGuess.type(forPath: file, data: data) }
                    } else {
                        let text = "Flowkit Map Local：读不到文件 \(file)\n"
                        let message = HTTPMessage(
                            status: 404,
                            headers: [
                                Header(name: "Content-Type", value: "text/plain; charset=utf-8"),
                                Header(name: "Content-Length", value: String(Data(text.utf8).count)),
                            ],
                            body: Data(text.utf8)
                        )
                        return .local(message, note: "Map Local 失败：找不到文件", matchedBundleID: rule.bundleID)
                    }
                } else if let inline = rule.responseBody {
                    body = Data(inline.utf8)
                }
                if type.isEmpty { type = MimeGuess.type(forPath: path, data: body) }
                var headers = rule.responseHeaderSet
                headers.removeAll {
                    let name = $0.name.lowercased()
                    return name == "content-type" || name == "content-length"
                }
                headers.insert(Header(name: "Content-Type", value: type), at: 0)
                headers.append(Header(name: "Content-Length", value: String(body.count)))
                headers.append(Header(name: "X-Flowkit-Map", value: "local"))
                let message = HTTPMessage(status: rule.statusOverride ?? 200, headers: headers, body: body)
                return .local(message, note: "Map Local · \(source)", matchedBundleID: rule.bundleID)
            }
            let newScheme = rule.remoteScheme.isEmpty ? scheme : rule.remoteScheme.lowercased()
            let newHost = rule.remoteHost.isEmpty ? host : rule.remoteHost
            let newPort: Int
            if let explicit = rule.remotePort {
                newPort = explicit
            } else if newScheme != scheme || !rule.remoteHost.isEmpty {
                newPort = newScheme == "https" ? 443 : 80
            } else {
                newPort = port
            }
            var newPath = path
            if !rule.remotePath.isEmpty {
                let query = queryPart(path)
                let target = rule.remotePath.hasPrefix("/") ? rule.remotePath : "/" + rule.remotePath
                newPath = target.contains("?") ? target : target + query
            }
            let defaultPort = newScheme == "https" ? 443 : 80
            let shown = "\(newScheme)://\(newHost)\(newPort == defaultPort ? "" : ":\(newPort)")"
            return .upstream(scheme: newScheme, host: newHost, port: newPort, path: newPath, note: "Map Remote → \(shown)")
        }
        return .upstream(scheme: scheme, host: host, port: port, path: path, note: nil)
    }

    public static func apply(
        rules: [RewriteRule],
        target: RewriteTarget,
        method: String,
        host: String,
        path: String,
        url: String? = nil,
        requestHeaders: [Header] = [],
        requestBody: Data = Data(),
        message: HTTPMessage
    ) -> RewriteOutcome {
        var current = message
        var currentPath = path
        var changed = false
        var shouldBreak = false
        var matchedBundles: [UUID] = []
        var scriptNote: String?
        let fullURL = url ?? "https://\(host)\(path.isEmpty ? "/" : path)"

        for rule in rules where rule.kind != .mapLocal && rule.kind != .mapRemote
            && matches(rule, method: method, host: host, path: path, url: fullURL) {
            var ruleChanged = false
            switch target {
            case .request:
                if !rule.queryParamSet.isEmpty || !rule.queryParamRemove.isEmpty {
                    let next = applyQuery(currentPath, set: rule.queryParamSet, remove: rule.queryParamRemove)
                    if next != currentPath {
                        currentPath = next
                        changed = true
                        ruleChanged = true
                    }
                }
                if !rule.requestHeaderSet.isEmpty || !rule.requestHeaderRemove.isEmpty || rule.requestBody != nil {
                    current.headers = applyHeaders(
                        current.headers,
                        set: rule.requestHeaderSet,
                        remove: rule.requestHeaderRemove
                    )
                    if let body = rule.requestBody {
                        current.body = Data(body.utf8)
                        current.bodyTruncated = false
                        current.headers = setBodyHeaders(current.headers, contentType: rule.requestContentType, count: current.body.count)
                    }
                    changed = true
                    ruleChanged = true
                }
                if let headerRep = rule.qxRequestHeaderReplacement,
                   applyRawHeaderRegex(&current.headers, replacement: headerRep) {
                    changed = true
                    ruleChanged = true
                }
                if !rule.requestBodyReplacements.isEmpty, rule.requestBody == nil,
                   replaceBody(&current, with: rule.requestBodyReplacements) {
                    changed = true
                    ruleChanged = true
                }
                if let js = rule.qxScript, !js.isEmpty,
                   let phase = rule.qxScriptPhase, phase == .requestHeader || phase == .requestBody {
                    let decodedBody = BodyCodec.decodeForDisplay(body: current.body, headers: current.headers)
                    let bodyStr = String(data: decodedBody.data, encoding: .utf8) ?? ""
                    let res = QXScriptEngine.run(
                        script: js,
                        phase: phase,
                        url: fullURL,
                        method: method,
                        requestHeaders: current.headers,
                        requestBody: bodyStr
                    )
                    if res.ok {
                        if let newHeaders = res.modifiedHeaders {
                            current.headers = newHeaders
                            changed = true
                            ruleChanged = true
                        }
                        if let newBody = res.modifiedBody {
                            current.body = Data(newBody.utf8)
                            current.bodyTruncated = false
                            current.headers = setBodyHeaders(current.headers, contentType: current.value("Content-Type"), count: current.body.count)
                            changed = true
                            ruleChanged = true
                        }
                        if !res.prefsWrites.isEmpty {
                            scriptNote = "试跑脚本已捕获 \(res.prefsWrites.keys.sorted().joined(separator: ", "))"
                            ruleChanged = true
                        }
                    } else if let err = res.error {
                        scriptNote = "试跑脚本报错：\(err)"
                    }
                }
                if rule.breakOnRequest { shouldBreak = true }
            case .response:
                guard statusMatches(rule.statusMatch, status: current.status) else { continue }
                if !rule.responseHeaderSet.isEmpty || !rule.responseHeaderRemove.isEmpty || rule.responseBody != nil || rule.statusOverride != nil {
                    current.headers = applyHeaders(
                        current.headers,
                        set: rule.responseHeaderSet,
                        remove: rule.responseHeaderRemove
                    )
                    if let body = rule.responseBody {
                        current.body = Data(body.utf8)
                        current.bodyTruncated = false
                        current.headers = setBodyHeaders(current.headers, contentType: rule.responseContentType, count: current.body.count)
                    }
                    if let status = rule.statusOverride {
                        current.status = status
                    }
                    changed = true
                    ruleChanged = true
                }
                if let headerRep = rule.qxResponseHeaderReplacement,
                   applyRawHeaderRegex(&current.headers, replacement: headerRep) {
                    changed = true
                    ruleChanged = true
                }
                if !rule.responseBodyReplacements.isEmpty, rule.responseBody == nil,
                   replaceBody(&current, with: rule.responseBodyReplacements) {
                    changed = true
                    ruleChanged = true
                }
                if let js = rule.qxScript, !js.isEmpty,
                   let phase = rule.qxScriptPhase, phase == .responseBody || phase == .responseHeader {
                    let respStr: String
                    if phase == .responseBody {
                        let decodedResp = BodyCodec.decodeForDisplay(body: current.body, headers: current.headers)
                        respStr = String(data: decodedResp.data, encoding: .utf8) ?? ""
                    } else {
                        respStr = ""
                    }
                    let decodedReq = BodyCodec.decodeForDisplay(body: requestBody, headers: requestHeaders)
                    let reqStr = String(data: decodedReq.data, encoding: .utf8) ?? ""
                    let res = QXScriptEngine.run(
                        script: js,
                        phase: phase,
                        url: fullURL,
                        method: method,
                        requestHeaders: requestHeaders,
                        requestBody: reqStr,
                        responseStatus: current.status,
                        responseHeaders: current.headers,
                        responseBody: respStr
                    )
                    if res.ok {
                        if let newHeaders = res.modifiedHeaders {
                            current.headers = newHeaders
                            changed = true
                            ruleChanged = true
                            if scriptNote == nil {
                                scriptNote = "试跑 JS 已改写响应头 (\(rule.name))"
                            }
                        }
                        if let newStatus = res.modifiedStatus {
                            current.status = newStatus
                            changed = true
                            ruleChanged = true
                            if scriptNote == nil {
                                scriptNote = "试跑 JS 已改写响应状态 (\(rule.name))"
                            }
                        }
                        if phase == .responseBody, let newBody = res.modifiedBody {
                            current.body = Data(newBody.utf8)
                            current.bodyTruncated = false
                            current.headers = setBodyHeaders(current.headers, contentType: current.value("Content-Type"), count: current.body.count)
                            changed = true
                            ruleChanged = true
                            scriptNote = "试跑 JS 已改写响应 (\(rule.name))"
                        }
                    } else if let err = res.error {
                        scriptNote = "试跑脚本报错：\(err)"
                    }
                }
                if rule.breakOnResponse { shouldBreak = true }
            }
            if ruleChanged, let bid = rule.bundleID, !matchedBundles.contains(bid) {
                matchedBundles.append(bid)
            }
        }
        return RewriteOutcome(
            message: current,
            path: currentPath,
            changed: changed,
            shouldBreak: shouldBreak,
            matchedBundleIDs: matchedBundles,
            scriptNote: scriptNote
        )
    }

    private static func qxRejectMessage(mode: String) -> HTTPMessage {
        let status: Int
        let contentType: String
        let body: Data
        switch mode {
        case "reject-200":
            status = 200
            contentType = "text/plain; charset=utf-8"
            body = Data()
        case "reject-dict":
            status = 200
            contentType = "application/json; charset=utf-8"
            body = Data("{}".utf8)
        case "reject-array":
            status = 200
            contentType = "application/json; charset=utf-8"
            body = Data("[]".utf8)
        case "reject-img":
            status = 200
            contentType = "image/gif"
            body = transparentGif1x1
        default:
            status = 403
            contentType = "text/plain; charset=utf-8"
            body = Data()
        }
        return HTTPMessage(
            status: status,
            headers: [
                Header(name: "Content-Type", value: contentType),
                Header(name: "Content-Length", value: String(body.count)),
                Header(name: "X-Flowkit-QX-Trial", value: mode),
            ],
            body: body
        )
    }

    public static func glob(_ pattern: String, _ value: String, caseInsensitive: Bool) -> Bool {
        if pattern.isEmpty || pattern == "*" { return true }
        let pat = caseInsensitive ? pattern.lowercased() : pattern
        let text = caseInsensitive ? value.lowercased() : value
        return match(Array(pat), Array(text))
    }

    public static func regex(_ pattern: String, _ value: String, caseInsensitive: Bool) -> Bool {
        if pattern.isEmpty { return true }
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let expression = try? NSRegularExpression(pattern: pattern, options: options) else { return false }
        return expression.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil
    }

    /// Replaces text in a (possibly compressed) body. Returns true when the body changed.
    static func replaceBody(_ message: inout HTTPMessage, with replacements: [BodyReplacement]) -> Bool {
        let decoded = BodyCodec.decodeForDisplay(body: message.body, headers: message.headers)
        guard let text = String(data: decoded.data, encoding: .utf8) else { return false }
        var next = text
        for replacement in replacements {
            next = replacement.apply(next)
        }
        guard next != text else { return false }
        message.body = Data(next.utf8)
        message.bodyTruncated = false
        let type = message.value("Content-Type")
        message.headers = setBodyHeaders(message.headers, contentType: type, count: message.body.count)
        return true
    }

    static func stripQuery(_ path: String) -> String {
        guard let index = path.firstIndex(of: "?") else { return path }
        return String(path[..<index])
    }

    static func queryPart(_ path: String) -> String {
        guard let index = path.firstIndex(of: "?") else { return "" }
        return String(path[index...])
    }

    static func applyQuery(_ path: String, set: [Header], remove: [String]) -> String {
        var components = URLComponents()
        let base = stripQuery(path)
        let query = queryPart(path)
        components.percentEncodedQuery = query.isEmpty ? nil : String(query.dropFirst())
        var items = components.queryItems ?? []
        let removeSet = Set(remove.map { $0.lowercased() })
        items.removeAll { removeSet.contains($0.name.lowercased()) }
        for header in set {
            if let index = items.firstIndex(where: { $0.name == header.name }) {
                items[index].value = header.value
            } else {
                items.append(URLQueryItem(name: header.name, value: header.value))
            }
        }
        if items.isEmpty { return base }
        components.queryItems = items
        return base + "?" + (components.percentEncodedQuery ?? "")
    }

    private static func match(_ pattern: [Character], _ value: [Character]) -> Bool {
        var p = 0
        var v = 0
        var star = -1
        var mark = 0
        while v < value.count {
            if p < pattern.count, (pattern[p] == value[v] || pattern[p] == "?") {
                p += 1
                v += 1
            } else if p < pattern.count, pattern[p] == "*" {
                star = p
                mark = v
                p += 1
            } else if star >= 0 {
                p = star + 1
                mark += 1
                v = mark
            } else {
                return false
            }
        }
        while p < pattern.count, pattern[p] == "*" {
            p += 1
        }
        return p == pattern.count
    }

    private static func applyRawHeaderRegex(_ headers: inout [Header], replacement: BodyReplacement) -> Bool {
        let rawBlock = "\r\n" + headers.map { "\($0.name): \($0.value)" }.joined(separator: "\r\n") + "\r\n"
        var normalized = replacement
        if normalized.regex {
            normalized.replace = normalized.replace
                .replacingOccurrences(of: #"\\r\\n"#, with: "\r\n")
                .replacingOccurrences(of: #"\r\n"#, with: "\r\n")
        }
        let nextBlock = normalized.apply(rawBlock)
        guard nextBlock != rawBlock else { return false }
        var parsed: [Header] = []
        for rawLine in nextBlock.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            parsed.append(Header(name: name, value: value))
        }
        headers = parsed
        return true
    }

    private static func applyHeaders(_ headers: [Header], set: [Header], remove: [String]) -> [Header] {
        let removeSet = Set(remove.map { $0.lowercased() })
        var kept = headers.filter { !removeSet.contains($0.name.lowercased()) }
        for header in set {
            kept.removeAll { $0.name.caseInsensitiveCompare(header.name) == .orderedSame }
            kept.append(header)
        }
        return kept
    }

    private static func setBodyHeaders(_ headers: [Header], contentType: String?, count: Int) -> [Header] {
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

public enum MimeGuess {
    public static func type(forPath path: String, data: Data = Data()) -> String {
        let ext = (RuleEngine.stripQuery(path) as NSString).pathExtension.lowercased()
        switch ext {
        case "json": return "application/json; charset=utf-8"
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "xml": return "application/xml; charset=utf-8"
        case "txt", "log": return "text/plain; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "mp4": return "video/mp4"
        case "mp3": return "audio/mpeg"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        default: break
        }
        if let first = data.first(where: { !($0 == 32 || $0 == 9 || $0 == 10 || $0 == 13) }), first == UInt8(ascii: "{") || first == UInt8(ascii: "[") {
            return "application/json; charset=utf-8"
        }
        if data.isEmpty || String(data: data, encoding: .utf8) != nil {
            return "text/plain; charset=utf-8"
        }
        return "application/octet-stream"
    }
}
