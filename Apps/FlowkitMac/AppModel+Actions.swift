import AppKit
import FlowCore
import Foundation
import UniformTypeIdentifiers

enum RulesCategory: Hashable {
    case kind(RuleKind)
    case bypass
}

enum RuleTemplate: String, CaseIterable, Identifiable {
    case rewriteResponseHeader
    case rewriteAddHeader
    case rewriteReplaceJSON
    case rewriteMock500
    case mapLocalJSON
    case mapLocalFile
    case mapRemoteLocalhost
    case breakpointResponse

    var id: String { rawValue }

    var kind: RuleKind {
        switch self {
        case .rewriteResponseHeader, .rewriteReplaceJSON, .rewriteAddHeader, .rewriteMock500: return .rewrite
        case .mapLocalJSON, .mapLocalFile: return .mapLocal
        case .mapRemoteLocalhost: return .mapRemote
        case .breakpointResponse: return .breakpoint
        }
    }

    var title: String {
        switch self {
        case .rewriteResponseHeader: return "修改响应头（CORS / 禁缓存）"
        case .rewriteReplaceJSON: return "替换响应 JSON 字段"
        case .rewriteAddHeader: return "追加调试请求头"
        case .rewriteMock500: return "模拟 500 服务端报错"
        case .mapLocalJSON: return "Mock 一个 JSON 接口"
        case .mapLocalFile: return "本地文件替换线上资源"
        case .mapRemoteLocalhost: return "线上接口切到 localhost"
        case .breakpointResponse: return "拦截响应手动改数据"
        }
    }

    var subtitle: String {
        switch self {
        case .rewriteResponseHeader: return "追加跨域响应头或禁用浏览器与客户端响应缓存"
        case .rewriteReplaceJSON: return "替换接口返回字段，验证前端空状态或功能开关"
        case .rewriteAddHeader: return "为匹配请求自动注入 X-Debug 等自定义 Header"
        case .rewriteMock500: return "强制把响应状态码改为 500，验证前端容错界面"
        case .mapLocalJSON: return "不连服务器，直接返回自定义的 200 JSON 假数据"
        case .mapLocalFile: return "用本机文件替代线上 JS / CSS / JSON 静态资源"
        case .mapRemoteLocalhost: return "将生产域名 API 透明转发到本机 3000 端口服务"
        case .breakpointResponse: return "接口返回前自动暂停，修改正文或状态码再放行"
        }
    }

    var symbol: String {
        switch self {
        case .rewriteResponseHeader: return "arrow.down.doc"
        case .rewriteReplaceJSON: return "curlybraces"
        case .rewriteAddHeader: return "tag"
        case .rewriteMock500: return "exclamationmark.triangle"
        case .mapLocalJSON: return "doc.text"
        case .mapLocalFile: return "folder.badge.gearshape"
        case .mapRemoteLocalhost: return "arrow.triangle.branch"
        case .breakpointResponse: return "pause.circle"
        }
    }

    static func templates(for kind: RuleKind) -> [RuleTemplate] {
        allCases.filter { $0.kind == kind }
    }
}

enum ComposerTemplate: String, CaseIterable, Identifiable {
    case getJSON
    case postJSON

    var id: String { rawValue }

    var title: String {
        switch self {
        case .getJSON: return "示例：GET 请求"
        case .postJSON: return "示例：POST JSON"
        }
    }
}

enum ComposerBodyMode: String, CaseIterable, Identifiable {
    case none = "无"
    case json = "JSON"
    case form = "表单"
    case raw = "文本"
    var id: String { rawValue }
}

struct ComposerState: Identifiable, Hashable {
    var id = UUID()
    var method = "GET"
    var url = ""
    var query: [EditableRow] = []
    var headers: [EditableRow] = [EditableRow(name: "Accept", value: "*/*")]
    var bodyMode: ComposerBodyMode = .none
    var body = ""
    var viaProxy = true
    var sourceFlow: UUID?
    var originalBody: Data?
    var initialBody = ""
    var sentAt: Date?

    var title: String {
        let path = URLComponents(string: url)?.path ?? url
        return "\(method) \(path.isEmpty ? url : path)"
    }

    /// Final URL: base URL plus enabled query rows.
    var resolvedURL: URL? {
        guard var components = URLComponents(string: url.trimmingCharacters(in: .whitespaces)) else { return nil }
        let rows = query.filter { $0.enabled && !$0.name.isEmpty }
        if !rows.isEmpty {
            components.queryItems = (components.queryItems ?? []) + rows.map { URLQueryItem(name: $0.name, value: $0.value) }
        }
        guard let url = components.url, url.host != nil else { return nil }
        return url
    }
}

struct ComposerResult: Hashable {
    var status: Int
    var headers: [Header]
    var body: Data
    var milliseconds: Double
    var error: String?

    var message: HTTPMessage {
        HTTPMessage(status: status, headers: headers, body: body)
    }
}

extension AppModel {
    // MARK: - Composer

    func loadComposer(from flow: Flow) {
        let message = flow.requestOriginal
        var components = URLComponents(string: flow.urlString)
        let queryRows = (components?.queryItems ?? []).map { EditableRow(name: $0.name, value: $0.value ?? "") }
        components?.query = nil
        let skip: Set<String> = ["host", "content-length", "connection", "proxy-authorization", "proxy-connection", "transfer-encoding", "x-flowkit-replay-of"]
        let headers = message.headers.filter { !skip.contains($0.name.lowercased()) }
        let type = (message.value("Content-Type") ?? "").lowercased()
        var state = ComposerState()
        state.method = flow.method
        state.url = components?.string ?? flow.urlString
        state.query = queryRows
        state.headers = EditableRow.rows(headers)
        state.sourceFlow = flow.id
        if message.body.isEmpty {
            state.bodyMode = .none
        } else if let text = String(data: message.body, encoding: .utf8), message.body.count <= 512_000 {
            state.body = text
            state.initialBody = text
            state.bodyMode = type.contains("json") ? .json : type.contains("form-urlencoded") ? .form : .raw
        } else {
            state.bodyMode = .raw
            state.originalBody = message.body
        }
        composer = state
        composerResult = nil
    }

    func newComposer() {
        composer = ComposerState()
        composerResult = nil
    }

    func loadComposerTemplate(_ template: ComposerTemplate) {
        var state = ComposerState()
        switch template {
        case .getJSON:
            state.method = "GET"
            state.url = "https://httpbin.org/get"
            state.query = [EditableRow(name: "from", value: "flowkit")]
            state.headers = [EditableRow(name: "Accept", value: "application/json")]
            state.bodyMode = .none
        case .postJSON:
            state.method = "POST"
            state.url = "https://httpbin.org/post"
            state.headers = [
                EditableRow(name: "Accept", value: "application/json"),
                EditableRow(name: "Content-Type", value: "application/json"),
            ]
            state.bodyMode = .json
            state.body = "{\n  \"name\": \"flowkit\",\n  \"debug\": true\n}"
        }
        state.viaProxy = running
        composer = state
        composerResult = nil
    }

    func sendComposer() async {
        let state = composer
        guard let url = state.resolvedURL else {
            errorText = "URL 不完整，需要类似 https://example.com/path 的地址。"
            return
        }
        if state.viaProxy && !running {
            errorText = "「经过 Flowkit」需要先开始抓包。也可以关掉这个开关直接发送。"
            return
        }
        var headers = EditableRow.headers(state.headers)
        var body = Data()
        switch state.bodyMode {
        case .none:
            break
        case .json, .form, .raw:
            if let original = state.originalBody, state.body.isEmpty {
                body = original
            } else {
                body = Data(state.body.utf8)
            }
            let hasType = headers.contains { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }
            if !hasType && state.bodyMode == .json {
                headers.append(Header(name: "Content-Type", value: "application/json"))
            } else if !hasType && state.bodyMode == .form {
                headers.append(Header(name: "Content-Type", value: "application/x-www-form-urlencoded"))
            }
        }
        composerSending = true
        defer { composerSending = false }
        let draft = ReplayClient.Draft(
            method: state.method.isEmpty ? "GET" : state.method.uppercased(),
            url: url,
            headers: headers,
            body: body,
            replayOf: state.viaProxy ? state.sourceFlow : nil
        )
        let began = Date()
        do {
            let response = try await ReplayClient.send(draft: draft, proxyPort: state.viaProxy ? activePort : nil)
            composerResult = ComposerResult(
                status: response.status,
                headers: response.headers,
                body: response.body,
                milliseconds: Date().timeIntervalSince(began) * 1000
            )
            statusMessage = "已发送 \(draft.method) \(url.host ?? "")，状态 \(response.status)"
        } catch {
            let hint = state.viaProxy && url.scheme == "https" ? "。经过 Flowkit 发 HTTPS 需要系统已信任 Flowkit CA。" : ""
            composerResult = ComposerResult(status: 0, headers: [], body: Data(), milliseconds: Date().timeIntervalSince(began) * 1000, error: error.localizedDescription + hint)
        }
        var saved = state
        saved.id = UUID()
        saved.sentAt = Date()
        composerHistory.insert(saved, at: 0)
        if composerHistory.count > 50 { composerHistory.removeLast() }
    }

    /// Re-sends a flow unchanged through the proxy (rules apply again).
    func quickReplay(_ flow: Flow) async {
        guard running else {
            errorText = "重放需要先开始抓包。"
            return
        }
        loadComposer(from: flow)
        composer.viaProxy = true
        await sendComposer()
    }

    // MARK: - Rules

    func addRule(kind: RuleKind) {
        var rule = RewriteRule(kind: kind, name: "新\(kind.title)规则")
        if kind == .breakpoint { rule.breakOnRequest = true }
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(kind)
        pushRuntime()
    }

    func addRule(from template: RuleTemplate) {
        var rule: RewriteRule
        switch template {
        case .rewriteResponseHeader:
            rule = RewriteRule(
                kind: .rewrite,
                name: "修改响应头（CORS / 禁缓存）",
                hostPattern: "*.example.com",
                pathPattern: "/api/*",
                responseHeaderSet: [
                    Header(name: "Access-Control-Allow-Origin", value: "*"),
                    Header(name: "Cache-Control", value: "no-store"),
                ],
                responseHeaderRemove: ["ETag"]
            )
        case .rewriteReplaceJSON:
            rule = RewriteRule(
                kind: .rewrite,
                name: "替换响应 JSON 字段",
                hostPattern: "*.example.com",
                pathPattern: "/api/*",
                responseBodyReplacements: [BodyReplacement(find: "\"feature_enabled\":false", replace: "\"feature_enabled\":true")]
            )
        case .rewriteAddHeader:
            rule = RewriteRule(
                kind: .rewrite,
                name: "追加调试请求头",
                hostPattern: "*.example.com",
                pathPattern: "/api/*",
                requestHeaderSet: [Header(name: "X-Debug", value: "1")]
            )
        case .rewriteMock500:
            rule = RewriteRule(
                kind: .rewrite,
                name: "模拟 500 异常",
                hostPattern: "*.example.com",
                pathPattern: "/api/checkout",
                statusOverride: 500
            )
        case .mapLocalJSON:
            rule = RewriteRule(
                kind: .mapLocal,
                name: "本地 JSON Mock",
                hostPattern: "api.example.com",
                pathPattern: "/v1/feed",
                responseBody: "{\n  \"ok\": true,\n  \"items\": [\n    { \"id\": 1, \"title\": \"本地 Mock 数据\" }\n  ]\n}",
                responseContentType: "application/json; charset=utf-8",
                statusOverride: 200
            )
        case .mapLocalFile:
            rule = RewriteRule(
                kind: .mapLocal,
                name: "本地文件替换线上资源",
                hostPattern: "cdn.example.com",
                pathPattern: "/app.js",
                statusOverride: 200
            )
        case .mapRemoteLocalhost:
            rule = RewriteRule(
                enabled: false,
                kind: .mapRemote,
                name: "转发到本机 localhost:3000",
                hostPattern: "api.example.com",
                pathPattern: "/api/*",
                remoteScheme: "http",
                remoteHost: "127.0.0.1",
                remotePort: 3000
            )
        case .breakpointResponse:
            rule = RewriteRule(
                kind: .breakpoint,
                name: "拦截接口响应",
                hostPattern: "api.example.com",
                pathPattern: "/api/*",
                breakOnResponse: true
            )
        }
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(rule.kind)
        pushRuntime()
        statusMessage = "已创建模板规则「\(rule.name)」，可按需修改域名与路径"
    }

    func updateRule(_ rule: RewriteRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        pushRuntime()
    }

    func deleteRule(_ id: UUID) {
        rules.removeAll { $0.id == id }
        if selectedRuleID == id { selectedRuleID = nil }
        pushRuntime()
    }

    func duplicateRule(_ id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        var copy = rules[index]
        copy.id = UUID()
        copy.name += " 副本"
        rules.insert(copy, at: index + 1)
        selectedRuleID = copy.id
        pushRuntime()
    }

    func moveRule(_ id: UUID, delta: Int) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        let kind = rules[index].kind
        var next = index + delta
        while rules.indices.contains(next) && rules[next].kind != kind { next += delta }
        guard rules.indices.contains(next) else { return }
        rules.swapAt(index, next)
        pushRuntime()
    }

    private func ruleBase(for flow: Flow, kind: RuleKind, name: String) -> RewriteRule {
        RewriteRule(kind: kind, name: name, hostPattern: flow.host, pathPattern: flow.pathOnly)
    }

    /// Returns the new rule id so the UI can open it.
    @discardableResult
    func addBreakpoint(for flow: Flow, request: Bool, response: Bool) -> UUID {
        var rule = ruleBase(for: flow, kind: .breakpoint, name: "断点 \(flow.host)\(flow.pathOnly)")
        rule.method = flow.method
        rule.breakOnRequest = request
        rule.breakOnResponse = response
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(.breakpoint)
        pushRuntime()
        statusMessage = running ? "断点已添加，下次请求会停下" : "断点已添加，开始抓包后生效"
        return rule.id
    }

    @discardableResult
    func addMapLocal(for flow: Flow) -> UUID {
        let response = flow.responseFinal ?? flow.responseOriginal
        let data = Inspect.decodedBody(response)
        let type = response?.value("Content-Type") ?? MimeGuess.type(forPath: flow.pathOnly, data: data)
        let ext = Self.fileExtension(forType: type, path: flow.pathOnly)
        let base = (flow.pathOnly as NSString).lastPathComponent
        let stem = (base.isEmpty || base == "/") ? "index" : (base as NSString).deletingPathExtension
        let file = AppPaths.mapLocal.appendingPathComponent("\(flow.host)-\(stem)-\(Int(Date().timeIntervalSince1970)).\(ext)")
        var payload = data
        if ext == "json", let object = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes]) {
            payload = pretty
        }
        try? payload.write(to: file)
        var rule = ruleBase(for: flow, kind: .mapLocal, name: "Map Local \(flow.host)\(flow.pathOnly)")
        rule.localFilePath = file.path
        rule.statusOverride = response?.status ?? 200
        rule.responseContentType = type
        rule.enabled = true
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(.mapLocal)
        pushRuntime()
        statusMessage = "已用当前响应生成 \(file.lastPathComponent)，修改文件即可"
        return rule.id
    }

    @discardableResult
    func addMapRemote(for flow: Flow) -> UUID {
        var rule = RewriteRule(kind: .mapRemote, name: "Map Remote \(flow.host)", hostPattern: flow.host, pathPattern: "")
        rule.enabled = false
        rule.remoteScheme = flow.scheme
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(.mapRemote)
        pushRuntime()
        statusMessage = "填好目标主机后打开这条规则"
        return rule.id
    }

    @discardableResult
    func addRewrite(for flow: Flow) -> UUID {
        let rule = ruleBase(for: flow, kind: .rewrite, name: "重写 \(flow.host)\(flow.pathOnly)")
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(.rewrite)
        pushRuntime()
        return rule.id
    }

    /// Creates or merges into an existing rewrite rule for `flow.host + flow.pathOnly`
    /// with pre-filled request/response header edits, then opens Rules workspace directly.
    @discardableResult
    func addOrUpdateHeaderRewrite(
        for flow: Flow,
        response: Bool,
        setHeaders: [Header] = [],
        removeNames: [String] = []
    ) -> UUID {
        let idx = rules.firstIndex {
            $0.bundleID == nil && $0.kind == .rewrite && !$0.useRegex
                && $0.hostPattern == flow.host && $0.pathPattern == flow.pathOnly
        }
        var rule = idx.map { rules[$0] }
            ?? ruleBase(for: flow, kind: .rewrite, name: "改\(response ? "响应" : "请求")头 \(flow.host)\(flow.pathOnly)")
        rule.enabled = true

        if response {
            for h in setHeaders {
                rule.responseHeaderSet.removeAll { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }
                rule.responseHeaderSet.append(h)
            }
            for name in removeNames where !rule.responseHeaderRemove.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                rule.responseHeaderRemove.append(name)
            }
        } else {
            for h in setHeaders {
                rule.requestHeaderSet.removeAll { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }
                rule.requestHeaderSet.append(h)
            }
            for name in removeNames where !rule.requestHeaderRemove.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                rule.requestHeaderRemove.append(name)
            }
        }

        if let idx {
            rules[idx] = rule
        } else {
            rules.append(rule)
        }
        selectedRuleID = rule.id
        rulesCategory = .kind(.rewrite)
        pushRuntime()
        navigate(.rules)
        let side = response ? "响应头" : "请求头"
        statusMessage = "已填入\(side)改写规则「\(rule.name)」，可直接修改值并立即生效"
        return rule.id
    }

    @discardableResult
    func addOrUpdateQueryRewrite(
        for flow: Flow,
        setParams: [Header] = [],
        removeNames: [String] = []
    ) -> UUID {
        let idx = rules.firstIndex {
            $0.bundleID == nil && $0.kind == .rewrite && !$0.useRegex
                && $0.hostPattern == flow.host && $0.pathPattern == flow.pathOnly
        }
        var rule = idx.map { rules[$0] }
            ?? ruleBase(for: flow, kind: .rewrite, name: "改参数 \(flow.host)\(flow.pathOnly)")
        rule.enabled = true

        for p in setParams {
            rule.queryParamSet.removeAll { $0.name == p.name }
            rule.queryParamSet.append(p)
        }
        for name in removeNames where !rule.queryParamRemove.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            rule.queryParamRemove.append(name)
        }

        if let idx {
            rules[idx] = rule
        } else {
            rules.append(rule)
        }
        selectedRuleID = rule.id
        rulesCategory = .kind(.rewrite)
        pushRuntime()
        navigate(.rules)
        statusMessage = "已填入 URL 参数改写规则「\(rule.name)」，可直接修改值并立即生效"
        return rule.id
    }

    func addRule(forHost host: String, kind: RuleKind) {
        var rule = RewriteRule(kind: kind, name: "\(kind.title) \(host)", hostPattern: host)
        if kind == .breakpoint { rule.breakOnRequest = true }
        if kind == .mapRemote { rule.enabled = false }
        rules.append(rule)
        selectedRuleID = rule.id
        rulesCategory = .kind(kind)
        pushRuntime()
    }

    func matchingRules(for flow: Flow) -> [RewriteRule] {
        rules.filter { RuleEngine.matches($0, method: flow.method, host: flow.host, path: flow.path) }
    }

    func importRules() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try JSONDecoder().decode([RewriteRule].self, from: Data(contentsOf: url))
            let existing = Set(rules.map(\.id))
            let fresh = imported.map { rule -> RewriteRule in
                var copy = rule
                if existing.contains(copy.id) { copy.id = UUID() }
                return copy
            }
            rules.append(contentsOf: fresh)
            pushRuntime()
            statusMessage = "已导入 \(fresh.count) 条规则"
        } catch {
            errorText = "导入规则失败：\(error.localizedDescription)"
        }
    }

    func exportRules() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "flowkit-rules.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try JSONEncoder.pretty.encode(rules).write(to: url)
            statusMessage = "已导出 \(rules.count) 条规则"
        } catch {
            errorText = "导出规则失败：\(error.localizedDescription)"
        }
    }

    func chooseLocalFile(for id: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              var rule = rules.first(where: { $0.id == id }) else { return }
        rule.localFilePath = url.path
        if rule.responseContentType?.isEmpty ?? true {
            rule.responseContentType = MimeGuess.type(forPath: url.path, data: (try? Data(contentsOf: url)) ?? Data())
        }
        updateRule(rule)
    }

    static func fileExtension(forType type: String, path: String) -> String {
        let lower = type.lowercased()
        if lower.contains("json") { return "json" }
        if lower.contains("html") { return "html" }
        if lower.contains("javascript") { return "js" }
        if lower.contains("css") { return "css" }
        if lower.contains("xml") { return "xml" }
        if lower.contains("png") { return "png" }
        if lower.contains("jpeg") { return "jpg" }
        if lower.contains("webp") { return "webp" }
        if lower.contains("gif") { return "gif" }
        let ext = (path as NSString).pathExtension
        if !ext.isEmpty { return ext }
        return lower.hasPrefix("text/") ? "txt" : "bin"
    }
}

enum ReplayClient {
    struct Draft: Sendable {
        var method: String
        var url: URL
        var headers: [Header]
        var body: Data
        var replayOf: UUID?
    }

    struct Response: Sendable {
        var status: Int
        var headers: [Header]
        var body: Data
    }

    /// Sends a request, through the local proxy when `proxyPort` is set.
    static func send(draft: Draft, proxyPort: Int?) async throws -> Response {
        var request = URLRequest(url: draft.url)
        request.httpMethod = draft.method
        let skip: Set<String> = ["host", "content-length", "connection", "proxy-authorization", "transfer-encoding", "x-flowkit-replay-of"]
        for header in draft.headers where !skip.contains(header.name.lowercased()) {
            request.setValue(header.value, forHTTPHeaderField: header.name)
        }
        if let replayOf = draft.replayOf {
            request.setValue(replayOf.uuidString, forHTTPHeaderField: "X-Flowkit-Replay-Of")
        }
        let method = draft.method.uppercased()
        if method != "GET" && method != "HEAD" {
            request.httpBody = draft.body
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        if let proxyPort {
            config.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 1,
                kCFNetworkProxiesHTTPProxy as String: "127.0.0.1",
                kCFNetworkProxiesHTTPPort as String: proxyPort,
                kCFNetworkProxiesHTTPSEnable as String: 1,
                kCFNetworkProxiesHTTPSProxy as String: "127.0.0.1",
                kCFNetworkProxiesHTTPSPort as String: proxyPort,
            ]
        }
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        let headers = (http?.allHeaderFields ?? [:]).compactMap { key, value -> Header? in
            guard let name = key as? String else { return nil }
            return Header(name: name, value: "\(value)")
        }.sorted { $0.name.lowercased() < $1.name.lowercased() }
        // URLSession already inflated the body; drop the encoding header so viewers do not inflate twice.
        let cleaned = headers.filter { $0.name.caseInsensitiveCompare("Content-Encoding") != .orderedSame }
        return Response(status: http?.statusCode ?? 0, headers: cleaned, body: data)
    }
}
