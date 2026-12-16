import Foundation

// MARK: - Quantumult X Rule Bundle Models

public enum QXBundleCategory: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case adblock
    case routing
    case rewrite
    case checkin
    case mixed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .adblock: return "去广告"
        case .routing: return "域名分流"
        case .rewrite: return "响应重写"
        case .checkin: return "自动签到"
        case .mixed: return "综合规则包"
        }
    }

    public var symbol: String {
        switch self {
        case .adblock: return "hand.raised.slash.fill"
        case .routing: return "globe.asia.australia.fill"
        case .rewrite: return "wand.and.stars"
        case .checkin: return "calendar.badge.checkmark"
        case .mixed: return "shippingbox.fill"
        }
    }
}

public enum QXFilterMatchType: String, Codable, CaseIterable, Hashable, Sendable {
    case host
    case hostSuffix = "host-suffix"
    case hostKeyword = "host-keyword"
    case ipCidr = "ip-cidr"

    public var title: String {
        switch self {
        case .host: return "精确域名"
        case .hostSuffix: return "域名后缀"
        case .hostKeyword: return "关键字"
        case .ipCidr: return "IP 段"
        }
    }
}

public enum QXPolicyRole: String, Codable, CaseIterable, Hashable, Sendable {
    case reject
    case proxy
    case direct

    public var title: String {
        switch self {
        case .reject: return "拦截"
        case .proxy: return "走代理"
        case .direct: return "直连"
        }
    }
}

public struct QXPolicyMapping: Codable, Hashable, Sendable, Equatable {
    public var proxyPolicy: String
    public var directPolicy: String
    public var rejectPolicy: String

    public init(proxyPolicy: String = "proxy", directPolicy: String = "direct", rejectPolicy: String = "reject") {
        self.proxyPolicy = proxyPolicy
        self.directPolicy = directPolicy
        self.rejectPolicy = rejectPolicy
    }

    public func resolve(_ role: QXPolicyRole, customOverride: String? = nil) -> String {
        if let customOverride, !customOverride.trimmingCharacters(in: .whitespaces).isEmpty {
            return customOverride.trimmingCharacters(in: .whitespaces)
        }
        switch role {
        case .proxy: return proxyPolicy.trimmingCharacters(in: .whitespaces).isEmpty ? "proxy" : proxyPolicy
        case .direct: return directPolicy.trimmingCharacters(in: .whitespaces).isEmpty ? "direct" : directPolicy
        case .reject: return rejectPolicy.trimmingCharacters(in: .whitespaces).isEmpty ? "reject" : rejectPolicy
        }
    }
}

public struct QXFilterRule: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var matchType: QXFilterMatchType
    public var pattern: String
    public var policy: QXPolicyRole
    public var customPolicy: String?
    public var reason: String
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        matchType: QXFilterMatchType = .hostSuffix,
        pattern: String,
        policy: QXPolicyRole,
        customPolicy: String? = nil,
        reason: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.matchType = matchType
        self.pattern = pattern
        self.policy = policy
        self.customPolicy = customPolicy
        self.reason = reason
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, matchType, pattern, policy, customPolicy, reason, enabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        matchType = try c.decodeIfPresent(QXFilterMatchType.self, forKey: .matchType) ?? .hostSuffix
        pattern = try c.decode(String.self, forKey: .pattern)
        policy = try c.decodeIfPresent(QXPolicyRole.self, forKey: .policy) ?? .reject
        customPolicy = try c.decodeIfPresent(String.self, forKey: .customPolicy)
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

public enum QXRewriteAction: String, Codable, CaseIterable, Hashable, Sendable {
    case reject
    case reject200 = "reject-200"
    case rejectImg = "reject-img"
    case rejectDict = "reject-dict"
    case rejectArray = "reject-array"
    case requestHeader = "request-header"
    case responseHeader = "response-header"
    case responseBody = "response-body"
    case scriptRequestHeader = "script-request-header"
    case scriptRequestBody = "script-request-body"
    case scriptResponseHeader = "script-response-header"
    case scriptResponseBody = "script-response-body"
    case redirect302 = "302"

    public var title: String {
        switch self {
        case .reject: return "拦截 (403)"
        case .reject200: return "静默拦截 (200 空)"
        case .rejectImg: return "空白图片拦截"
        case .rejectDict: return "空对象拦截 {}"
        case .rejectArray: return "空数组拦截 []"
        case .requestHeader: return "正则改请求头"
        case .responseHeader: return "正则改响应头"
        case .responseBody: return "正则改响应"
        case .scriptRequestHeader: return "JS 抓/改请求头"
        case .scriptRequestBody: return "JS 改请求体"
        case .scriptResponseHeader: return "JS 改响应头"
        case .scriptResponseBody: return "JS 改响应"
        case .redirect302: return "302 跳转"
        }
    }

    public var isReject: Bool {
        switch self {
        case .reject, .reject200, .rejectImg, .rejectDict, .rejectArray: return true
        default: return false
        }
    }

    public var isScript: Bool {
        switch self {
        case .scriptResponseBody, .scriptResponseHeader, .scriptRequestHeader, .scriptRequestBody: return true
        default: return false
        }
    }

    public var scriptPhase: QXScriptPhase? {
        switch self {
        case .scriptResponseBody: return .responseBody
        case .scriptResponseHeader: return .responseHeader
        case .scriptRequestHeader: return .requestHeader
        case .scriptRequestBody: return .requestBody
        default: return nil
        }
    }
}

public struct QXRewriteRule: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var urlRegex: String
    public var action: QXRewriteAction
    /// For script-* actions: script filename (auto-normalized to flowkit_*.js).
    public var scriptFilename: String?
    /// For response-body regex replacement or 302 redirect target.
    public var replacementRegex: String?
    public var replacementValue: String?
    public var reason: String
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        urlRegex: String,
        action: QXRewriteAction,
        scriptFilename: String? = nil,
        replacementRegex: String? = nil,
        replacementValue: String? = nil,
        reason: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.urlRegex = urlRegex
        self.action = action
        self.scriptFilename = scriptFilename
        self.replacementRegex = replacementRegex
        self.replacementValue = replacementValue
        self.reason = reason
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, urlRegex, action, scriptFilename, replacementRegex, replacementValue, reason, enabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        urlRegex = try c.decode(String.self, forKey: .urlRegex)
        action = try c.decode(QXRewriteAction.self, forKey: .action)
        scriptFilename = try c.decodeIfPresent(String.self, forKey: .scriptFilename)
        replacementRegex = try c.decodeIfPresent(String.self, forKey: .replacementRegex)
        replacementValue = try c.decodeIfPresent(String.self, forKey: .replacementValue)
        reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

public enum QXScriptKind: String, Codable, CaseIterable, Hashable, Sendable {
    case responseRewrite
    case responseHeaderRewrite
    case requestRewrite
    case requestHeaderCapture
    case checkinTask

    public var title: String {
        switch self {
        case .responseRewrite: return "响应改写脚本"
        case .responseHeaderRewrite: return "响应头改写脚本"
        case .requestRewrite: return "请求改写脚本"
        case .requestHeaderCapture: return "获取 Cookie/Token 脚本"
        case .checkinTask: return "定时签到脚本"
        }
    }
}

public struct QXScriptFile: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var filename: String
    public var kind: QXScriptKind
    public var content: String
    public var description: String

    public init(
        id: UUID = UUID(),
        filename: String,
        kind: QXScriptKind = .responseRewrite,
        content: String,
        description: String = ""
    ) {
        self.id = id
        self.filename = filename
        self.kind = kind
        self.content = content
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case id, filename, kind, content, description
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        filename = try c.decode(String.self, forKey: .filename)
        kind = try c.decodeIfPresent(QXScriptKind.self, forKey: .kind) ?? .responseRewrite
        content = try c.decode(String.self, forKey: .content)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
    }
}

public struct QXTaskRule: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var cron: String
    public var scriptFilename: String
    public var tag: String
    public var imgURL: String?
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        cron: String = "0 8 * * *",
        scriptFilename: String,
        tag: String,
        imgURL: String? = nil,
        enabled: Bool = true
    ) {
        self.id = id
        self.cron = cron
        self.scriptFilename = scriptFilename
        self.tag = tag
        self.imgURL = imgURL
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, cron, scriptFilename, tag, imgURL, enabled
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        cron = try c.decodeIfPresent(String.self, forKey: .cron) ?? "0 8 * * *"
        scriptFilename = try c.decode(String.self, forKey: .scriptFilename)
        tag = try c.decode(String.self, forKey: .tag)
        imgURL = try c.decodeIfPresent(String.self, forKey: .imgURL)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
    }
}

public struct QXRuleBundle: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var category: QXBundleCategory
    public var summary: String
    public var filters: [QXFilterRule]
    public var rewrites: [QXRewriteRule]
    public var hostnames: [String]
    public var scripts: [QXScriptFile]
    public var tasks: [QXTaskRule]
    public var trialEnabled: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var exportedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        category: QXBundleCategory = .mixed,
        summary: String = "",
        filters: [QXFilterRule] = [],
        rewrites: [QXRewriteRule] = [],
        hostnames: [String] = [],
        scripts: [QXScriptFile] = [],
        tasks: [QXTaskRule] = [],
        trialEnabled: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        exportedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.summary = summary
        self.filters = filters
        self.rewrites = rewrites
        self.hostnames = hostnames
        self.scripts = scripts
        self.tasks = tasks
        self.trialEnabled = trialEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.exportedAt = exportedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, category, summary, filters, rewrites, hostnames, scripts, tasks
        case trialEnabled, createdAt, updatedAt, exportedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let rawID = try? c.decodeIfPresent(String.self, forKey: .id), let parsed = UUID(uuidString: rawID) {
            id = parsed
        } else {
            id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        }
        name = try c.decode(String.self, forKey: .name)
        category = try c.decodeIfPresent(QXBundleCategory.self, forKey: .category) ?? .mixed
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        filters = try c.decodeIfPresent([QXFilterRule].self, forKey: .filters) ?? []
        rewrites = try c.decodeIfPresent([QXRewriteRule].self, forKey: .rewrites) ?? []
        hostnames = try c.decodeIfPresent([String].self, forKey: .hostnames) ?? []
        scripts = try c.decodeIfPresent([QXScriptFile].self, forKey: .scripts) ?? []
        tasks = try c.decodeIfPresent([QXTaskRule].self, forKey: .tasks) ?? []
        trialEnabled = try c.decodeIfPresent(Bool.self, forKey: .trialEnabled) ?? false
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt)
    }

    public var totalRuleCount: Int {
        filters.filter(\.enabled).count + rewrites.filter(\.enabled).count + tasks.filter(\.enabled).count
    }

    public var directFilters: [QXFilterRule] { filters.filter { $0.policy == .direct } }
    public var proxyFilters: [QXFilterRule] { filters.filter { $0.policy == .proxy } }
    public var rejectFilters: [QXFilterRule] { filters.filter { $0.policy == .reject } }

    public var enabledDirectCount: Int { filters.filter { $0.enabled && $0.policy == .direct }.count }
    public var enabledProxyCount: Int { filters.filter { $0.enabled && $0.policy == .proxy }.count }
    public var enabledRejectCount: Int { filters.filter { $0.enabled && $0.policy == .reject }.count }

    /// Whether Flowkit's local proxy trial engine can actively execute rules in this bundle
    /// (reject filters and/or HTTP rewrites). Pure direct/proxy routing bundles import straight into QX.
    public var hasTrialEligibleRules: Bool {
        enabledRejectCount > 0 || rewrites.contains(where: \.enabled)
    }
}

// MARK: - Validation & Normalization

public struct QXValidationReport: Codable, Hashable, Sendable, Equatable {
    public var valid: Bool
    public var errors: [String]
    public var warnings: [String]
    public var resolvedHostnames: [String]

    public init(valid: Bool, errors: [String], warnings: [String], resolvedHostnames: [String]) {
        self.valid = valid
        self.errors = errors
        self.warnings = warnings
        self.resolvedHostnames = resolvedHostnames
    }
}

public enum QXValidator {
    /// Normalizes filenames to safe `flowkit_<name>.js`, deduplicates hostnames extracted from rewrite regexes,
    /// and ensures cross-references between rewrites/tasks and scripts stay consistent.
    public static func normalize(_ input: QXRuleBundle) -> QXRuleBundle {
        var bundle = input
        var filenameMap: [String: String] = [:]

        bundle.scripts = bundle.scripts.map { script in
            var copy = script
            let safe = sanitizeScriptFilename(script.filename)
            filenameMap[script.filename] = safe
            filenameMap[(script.filename as NSString).lastPathComponent] = safe
            copy.filename = safe
            return copy
        }

        bundle.rewrites = bundle.rewrites.map { rewrite in
            var copy = rewrite
            if let raw = rewrite.scriptFilename, !raw.isEmpty {
                copy.scriptFilename = filenameMap[raw] ?? sanitizeScriptFilename(raw)
            }
            return copy
        }

        bundle.tasks = bundle.tasks.map { task in
            var copy = task
            copy.scriptFilename = filenameMap[task.scriptFilename] ?? sanitizeScriptFilename(task.scriptFilename)
            return copy
        }

        bundle.hostnames = resolvedHostnames(for: bundle)
        return bundle
    }

    public static func sanitizeScriptFilename(_ raw: String) -> String {
        let base = (raw as NSString).lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let withoutExt = base.lowercased().hasSuffix(".js") ? String(base.dropLast(3)) : base
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let filtered = String(withoutExt.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" })
            .trimmingCharacters(in: CharacterSet(charactersIn: "._-"))
        let core = filtered.isEmpty ? "script" : String(filtered.prefix(64))
        let prefixed = core.lowercased().hasPrefix("flowkit_") ? core : "flowkit_\(core)"
        return "\(prefixed).js"
    }

    public static func resolvedHostnames(for bundle: QXRuleBundle) -> [String] {
        var set: [String] = []
        let add: (String) -> Void = { candidate in
            let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !cleaned.isEmpty, cleaned.contains("."), !set.contains(cleaned) else { return }
            set.append(cleaned)
        }
        for host in bundle.hostnames { add(host) }
        for rewrite in bundle.rewrites where rewrite.enabled {
            for extracted in extractHosts(fromRegex: rewrite.urlRegex) {
                add(extracted)
            }
        }
        return set
    }

    public static func extractHosts(fromRegex regex: String) -> [String] {
        // Matches host portion right after https?:// or http:// or https://
        guard let expr = try? NSRegularExpression(pattern: #"https?\??:\\?/\\?/([a-zA-Z0-9\.\-\\_\*\?]+)"#) else {
            return []
        }
        let range = NSRange(regex.startIndex..., in: regex)
        var hosts: [String] = []
        for match in expr.matches(in: regex, range: range) {
            guard match.numberOfRanges >= 2, let r = Range(match.range(at: 1), in: regex) else { continue }
            let rawHost = String(regex[r])
                .replacingOccurrences(of: #"\."#, with: ".")
                .replacingOccurrences(of: #"\-"#, with: "-")
            let cleaned = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "^$/:?"))
            if cleaned.contains(".") && !cleaned.contains("\\") && !hosts.contains(cleaned.lowercased()) {
                hosts.append(cleaned.lowercased())
            }
        }
        return hosts
    }

    public static func validate(_ bundle: QXRuleBundle) -> QXValidationReport {
        var errors: [String] = []
        var warnings: [String] = []
        let normalized = normalize(bundle)
        let scriptNames = Set(normalized.scripts.map(\.filename))

        if normalized.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("规则包名称不能为空。")
        }

        for filter in normalized.filters where filter.enabled {
            let p = filter.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.isEmpty {
                errors.append("存在空的分流匹配条件。")
            }
        }

        for rewrite in normalized.rewrites where rewrite.enabled {
            if (try? NSRegularExpression(pattern: rewrite.urlRegex)) == nil {
                errors.append("重写正则语法无效：\(rewrite.urlRegex)")
            }
            if rewrite.action.isScript {
                guard let filename = rewrite.scriptFilename, !filename.isEmpty else {
                    errors.append("脚本重写缺少 scriptFilename：\(rewrite.urlRegex)")
                    continue
                }
                if !scriptNames.contains(filename) {
                    errors.append("重写引用了不存在的脚本文件：\(filename)")
                }
            }
            if rewrite.action == .responseBody || rewrite.action == .requestHeader || rewrite.action == .responseHeader {
                let pat = rewrite.replacementRegex ?? ""
                if pat.isEmpty || (try? NSRegularExpression(pattern: pat)) == nil {
                    errors.append("\(rewrite.action.rawValue) 缺少有效替换正则：\(rewrite.urlRegex)")
                }
            }
        }

        for script in normalized.scripts {
            if let syntaxError = QXScriptEngine.validateSyntax(script.content) {
                errors.append("脚本 \(script.filename) 存在语法错误：\(syntaxError)")
            }
            let secretIssues = TrafficRedactor.scanScriptForHardcodedSecrets(script.content)
            for issue in secretIssues {
                errors.append("脚本 \(script.filename) 安全检查未通过：\(issue)")
            }
        }

        for task in normalized.tasks where task.enabled {
            let fields = task.cron.split(whereSeparator: { $0.isWhitespace })
            if fields.count != 5 && fields.count != 6 {
                errors.append("定时任务 \(task.tag) 的 Cron 表达式格式应为 5 或 6 段：\(task.cron)")
            }
            if !scriptNames.contains(task.scriptFilename) {
                errors.append("定时任务 \(task.tag) 引用了不存在的脚本：\(task.scriptFilename)")
            }
        }

        if !normalized.rewrites.filter(\.enabled).isEmpty && normalized.hostnames.isEmpty {
            warnings.append("未能自动从重写正则中提取出 MITM hostname，导入 Quantumult X 后请手动确认 hostname。")
        }

        return QXValidationReport(
            valid: errors.isEmpty,
            errors: errors,
            warnings: warnings,
            resolvedHostnames: normalized.hostnames
        )
    }
}

// MARK: - Exporter & Local Trial Compiler

public struct QXExportResult: Codable, Hashable, Sendable, Equatable {
    public var bundleID: UUID
    public var bundleName: String
    public var filterListText: String
    public var rewriteSnippetText: String
    public var taskLocalText: String
    public var taskGalleryJSON: String
    public var hostnames: [String]
    public var writtenScriptPaths: [String]
    public var usedICloudDirectory: Bool
    public var iCloudScriptsDirectory: String
    public var addResourceURL: String?
    public var mobileImportURL: String?
    public var taskGalleryURL: String?
    public var warnings: [String]
    public var instructions: [String]

    public init(
        bundleID: UUID,
        bundleName: String,
        filterListText: String,
        rewriteSnippetText: String,
        taskLocalText: String,
        taskGalleryJSON: String,
        hostnames: [String],
        writtenScriptPaths: [String],
        usedICloudDirectory: Bool,
        iCloudScriptsDirectory: String,
        addResourceURL: String?,
        mobileImportURL: String? = nil,
        taskGalleryURL: String? = nil,
        warnings: [String],
        instructions: [String]
    ) {
        self.bundleID = bundleID
        self.bundleName = bundleName
        self.filterListText = filterListText
        self.rewriteSnippetText = rewriteSnippetText
        self.taskLocalText = taskLocalText
        self.taskGalleryJSON = taskGalleryJSON
        self.hostnames = hostnames
        self.writtenScriptPaths = writtenScriptPaths
        self.usedICloudDirectory = usedICloudDirectory
        self.iCloudScriptsDirectory = iCloudScriptsDirectory
        self.addResourceURL = addResourceURL
        self.mobileImportURL = mobileImportURL
        self.taskGalleryURL = taskGalleryURL
        self.warnings = warnings
        self.instructions = instructions
    }
}

public enum QXExporter {
    public static var defaultICloudScriptsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Library/Mobile Documents/iCloud~com~crossutility~quantumult-x/Documents/Scripts", isDirectory: true)
    }

    public static var fallbackLocalScriptsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent("Documents/FlowkitQX/Scripts", isDirectory: true)
    }

    public static func isICloudScriptsAvailable() -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: defaultICloudScriptsURL.path, isDirectory: &isDir) && isDir.boolValue
    }

    public static func renderFilterList(
        _ rawBundle: QXRuleBundle,
        policyFilter: QXPolicyRole? = nil,
        policyMapping: QXPolicyMapping = QXPolicyMapping()
    ) -> String {
        let bundle = QXValidator.normalize(rawBundle)
        let active = bundle.filters.filter { rule in
            guard rule.enabled else { return false }
            if let policyFilter { return rule.policy == policyFilter }
            return true
        }
        guard !active.isEmpty else { return "" }
        let scopeTitle: String = {
            switch policyFilter {
            case .direct: return "（国内直连）"
            case .proxy: return "（走代理）"
            case .reject: return "（去广告拦截）"
            case nil: return ""
            }
        }()
        var lines: [String] = [
            "# Flowkit 生成的 Quantumult X 分流规则\(scopeTitle)",
            "# 名称：\(bundle.name)",
        ]
        if !bundle.summary.isEmpty {
            lines.append("# 说明：\(bundle.summary)")
        }
        lines.append("")
        for rule in active {
            let policy = policyMapping.resolve(rule.policy, customOverride: rule.customPolicy)
            if !rule.reason.isEmpty {
                lines.append("# \(rule.reason)")
            }
            lines.append("\(rule.matchType.rawValue), \(rule.pattern.trimmingCharacters(in: .whitespaces)), \(policy)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderRewriteSnippet(_ rawBundle: QXRuleBundle) -> String {
        let bundle = QXValidator.normalize(rawBundle)
        let active = bundle.rewrites.filter(\.enabled)
        guard !active.isEmpty else { return "" }
        var lines: [String] = [
            "#!name=Flowkit - \(bundle.name)",
            "#!desc=\(bundle.summary.isEmpty ? "由 Flowkit AI 规则管家自动生成" : bundle.summary)",
            "",
        ]
        if !bundle.hostnames.isEmpty {
            lines.append("hostname = \(bundle.hostnames.joined(separator: ", "))")
            lines.append("")
        }
        for rule in active {
            if !rule.reason.isEmpty {
                lines.append("# \(rule.reason)")
            }
            switch rule.action {
            case .reject, .reject200, .rejectImg, .rejectDict, .rejectArray:
                lines.append("\(rule.urlRegex) url \(rule.action.rawValue)")
            case .requestHeader:
                let pat = rule.replacementRegex ?? ""
                let rep = rule.replacementValue ?? ""
                lines.append("\(rule.urlRegex) url request-header \(pat) request-header \(rep)")
            case .responseHeader:
                let pat = rule.replacementRegex ?? ""
                let rep = rule.replacementValue ?? ""
                lines.append("\(rule.urlRegex) url response-header \(pat) response-header \(rep)")
            case .responseBody:
                let pat = rule.replacementRegex ?? ""
                let rep = rule.replacementValue ?? ""
                lines.append("\(rule.urlRegex) url response-body \(pat) response-body \(rep)")
            case .scriptResponseBody, .scriptResponseHeader, .scriptRequestHeader, .scriptRequestBody:
                let script = rule.scriptFilename ?? "flowkit_script.js"
                lines.append("\(rule.urlRegex) url \(rule.action.rawValue) \(script)")
            case .redirect302:
                let target = rule.replacementValue ?? ""
                lines.append("\(rule.urlRegex) url 302 \(target)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderTaskLocal(_ rawBundle: QXRuleBundle) -> String {
        let bundle = QXValidator.normalize(rawBundle)
        let active = bundle.tasks.filter(\.enabled)
        guard !active.isEmpty else { return "" }
        var lines: [String] = [
            "# Flowkit 生成的 Quantumult X 定时任务 ([task_local])",
            "# 名称：\(bundle.name)",
            "",
        ]
        for task in active {
            var parts = ["\(task.cron) \(task.scriptFilename)", "tag=\(task.tag)"]
            if let img = task.imgURL, !img.isEmpty {
                parts.append("img-url=\(img)")
            }
            parts.append("enabled=true")
            lines.append(parts.joined(separator: ", "))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func renderTaskGalleryJSON(_ rawBundle: QXRuleBundle) -> String {
        let bundle = QXValidator.normalize(rawBundle)
        let active = bundle.tasks.filter(\.enabled)
        guard !active.isEmpty else { return "" }
        let entries: [[String: Any]] = active.map { task in
            var config = "\(task.cron) \(task.scriptFilename), tag=\(task.tag), enabled=true"
            if let img = task.imgURL, !img.isEmpty {
                config = "\(task.cron) \(task.scriptFilename), tag=\(task.tag), img-url=\(img), enabled=true"
            }
            return ["config": config]
        }
        let payload: [String: Any] = [
            "name": "Flowkit - \(bundle.name)",
            "description": bundle.summary.isEmpty ? "由 Flowkit 生成的自动任务" : bundle.summary,
            "task": entries,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Sanitizes a bundle name for safe Quantumult X `tag=` parameter usage.
    public static func sanitizeTag(_ raw: String, maxLength: Int = 22) -> String {
        let forbidden = CharacterSet(charactersIn: ",/\\\"\'\r\n=")
        let cleaned = raw.unicodeScalars
            .map { forbidden.contains($0) ? "·" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = cleaned.replacingOccurrences(of: "··", with: "·")
        let base = collapsed.isEmpty ? "Rule" : collapsed
        if base.count <= maxLength { return base }
        return String(base.prefix(maxLength))
    }

    /// Mobile landing page URL (`http://<host>:<port>/qx/import/<uuid>`) for iPhone Camera QR / Safari / AirDrop.
    public static func buildMobileImportURL(bundleID: UUID, hostAddress: String, port: Int) -> String {
        "http://\(hostAddress):\(port)/qx/import/\(bundleID.uuidString)"
    }

    /// Task Gallery JSON URL (`http://<host>:<port>/qx/bundle/<uuid>/task.json`) when the bundle has scheduled tasks.
    public static func buildTaskGalleryURL(bundleID: UUID, hostAddress: String, port: Int) -> String {
        "http://\(hostAddress):\(port)/qx/bundle/\(bundleID.uuidString)/task.json"
    }

    /// Builds an official `quantumult-x:///add-resource?remote-resource=...` deep link
    /// with per-policy `filter_remote` entries (`force-policy` + `update-interval=-1` for permanent offline cache)
    /// and `rewrite_remote` (`opt-parser=false`, `update-interval=-1`).
    public static func buildAddResourceURL(
        bundle rawBundle: QXRuleBundle,
        hostAddress: String,
        port: Int,
        policyMapping: QXPolicyMapping = QXPolicyMapping(),
        includeReject: Bool = true
    ) -> String? {
        let bundle = QXValidator.normalize(rawBundle)
        var root: [String: Any] = [:]
        let tag = sanitizeTag(bundle.name)
        let base = "http://\(hostAddress):\(port)/qx/bundle/\(bundle.id.uuidString)"

        var filterRemotes: [String] = []
        if bundle.enabledDirectCount > 0 {
            let policy = policyMapping.resolve(.direct)
            filterRemotes.append("\(base)/filter-direct.list, tag=Flowkit-\(tag)(直连), force-policy=\(policy), update-interval=-1, opt-parser=false, enabled=true")
        }
        if bundle.enabledProxyCount > 0 {
            let policy = policyMapping.resolve(.proxy)
            filterRemotes.append("\(base)/filter-proxy.list, tag=Flowkit-\(tag)(代理), force-policy=\(policy), update-interval=-1, opt-parser=false, enabled=true")
        }
        if includeReject && bundle.enabledRejectCount > 0 {
            let policy = policyMapping.resolve(.reject)
            filterRemotes.append("\(base)/filter-reject.list, tag=Flowkit-\(tag)(去广告), force-policy=\(policy), update-interval=-1, opt-parser=false, enabled=true")
        }
        if !filterRemotes.isEmpty {
            root["filter_remote"] = filterRemotes
        }

        if !bundle.rewrites.filter(\.enabled).isEmpty {
            root["rewrite_remote"] = [
                "\(base)/rewrite.snippet, tag=Flowkit-\(tag), update-interval=-1, opt-parser=false, enabled=true"
            ]
        }

        guard !root.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: root, options: [.sortedKeys, .withoutEscapingSlashes]),
              let json = String(data: data, encoding: .utf8) else {
            return nil
        }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        guard let encoded = json.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return "quantumult-x:///add-resource?remote-resource=\(encoded)"
    }

    /// Self-contained mobile Safari landing page that auto-opens Quantumult X to import the bundle in one tap.
    public static func renderMobileImportHTML(
        bundle rawBundle: QXRuleBundle,
        policyMapping: QXPolicyMapping = QXPolicyMapping(),
        hostAddress: String,
        port: Int
    ) -> String {
        let bundle = QXValidator.normalize(rawBundle)
        let fullURL = buildAddResourceURL(
            bundle: bundle,
            hostAddress: hostAddress,
            port: port,
            policyMapping: policyMapping,
            includeReject: true
        )
        let routingOnlyURL = (bundle.enabledRejectCount > 0 && (bundle.enabledDirectCount + bundle.enabledProxyCount) > 0)
            ? buildAddResourceURL(
                bundle: bundle,
                hostAddress: hostAddress,
                port: port,
                policyMapping: policyMapping,
                includeReject: false
            )
            : nil

        let filterText = renderFilterList(bundle, policyMapping: policyMapping)
        let rewriteText = renderRewriteSnippet(bundle)
        let taskText = renderTaskLocal(bundle)
        let hasTasks = !bundle.tasks.filter(\.enabled).isEmpty
        let galleryURL = hasTasks ? buildTaskGalleryURL(bundleID: bundle.id, hostAddress: hostAddress, port: port) : nil

        var badges: [String] = []
        if bundle.enabledDirectCount > 0 {
            badges.append("<span class=\"pill green\">国内直连 \(bundle.enabledDirectCount) 条</span>")
        }
        if bundle.enabledProxyCount > 0 {
            badges.append("<span class=\"pill blue\">走代理 \(bundle.enabledProxyCount) 条</span>")
        }
        if bundle.enabledRejectCount > 0 {
            badges.append("<span class=\"pill red\">去广告拦截 \(bundle.enabledRejectCount) 条</span>")
        }
        let rewriteCount = bundle.rewrites.filter(\.enabled).count
        if rewriteCount > 0 {
            badges.append("<span class=\"pill purple\">重写 \(rewriteCount) 条</span>")
        }
        if hasTasks {
            badges.append("<span class=\"pill orange\">定时任务 \(bundle.tasks.filter(\.enabled).count) 个</span>")
        }

        let primaryButtonHTML: String
        let autoRedirectScript: String
        if let fullURL {
            let escapedHref = htmlEscape(fullURL)
            let jsURL = jsStringEscape(fullURL)
            primaryButtonHTML = """
            <a id="qx-launch" class="btn-primary" href="\(escapedHref)">一键添加到 Quantumult X</a>
            """
            autoRedirectScript = """
            <script>
            (function() {
              var target = "\(jsURL)";
              setTimeout(function() {
                window.location.href = target;
              }, 180);
            })();
            </script>
            """
        } else {
            primaryButtonHTML = """
            <div class="notice">当前规则包仅包含定时任务，请展开下方一键复制任务配置或使用 Task Gallery 订阅。</div>
            """
            autoRedirectScript = ""
        }

        let secondaryRoutingHTML: String
        if let routingOnlyURL {
            secondaryRoutingHTML = """
            <a class="btn-secondary" href="\(htmlEscape(routingOnlyURL))">仅导入直连 / 代理分流（不含去广告）</a>
            """
        } else {
            secondaryRoutingHTML = ""
        }

        var copyBlocks = ""
        if !filterText.isEmpty {
            copyBlocks += """
            <div class="code-box">
              <div class="code-head"><span>分流与拦截规则</span><button type="button" class="btn-mini" onclick="copyText('code-filter', this)">复制</button></div>
              <pre id="code-filter">\(htmlEscape(filterText))</pre>
            </div>
            """
        }
        if !rewriteText.isEmpty {
            copyBlocks += """
            <div class="code-box">
              <div class="code-head"><span>重写规则（含 hostname）</span><button type="button" class="btn-mini" onclick="copyText('code-rewrite', this)">复制</button></div>
              <pre id="code-rewrite">\(htmlEscape(rewriteText))</pre>
            </div>
            """
        }
        if !taskText.isEmpty {
            let galleryTip = galleryURL.map { "<p class=\"sub\" style=\"margin:6px 0 8px\">Task Gallery 链接：<code>\(htmlEscape($0))</code></p>" } ?? ""
            copyBlocks += """
            <div class="code-box">
              <div class="code-head"><span>定时签到任务 ([task_local])</span><button type="button" class="btn-mini" onclick="copyText('code-task', this)">复制</button></div>
              \(galleryTip)
              <pre id="code-task">\(htmlEscape(taskText))</pre>
            </div>
            """
        }

        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <title>导入到 Quantumult X · \(htmlEscape(bundle.name))</title>
        <style>
          :root { color-scheme: light dark; --bg:#f2f2f7; --card:#ffffff; --ink:#111111; --sub:#6e6e73; --line:rgba(60,60,67,.14); --subtle:#f5f5f7; }
          @media (prefers-color-scheme: dark) {
            :root { --bg:#000000; --card:#1c1c1e; --ink:#f5f5f7; --sub:#98989d; --line:rgba(255,255,255,.14); --subtle:#2c2c2e; }
          }
          * { box-sizing:border-box; }
          body { margin:0; padding:20px 16px 40px; font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif; background:var(--bg); color:var(--ink); }
          .wrap { max-width:520px; margin:0 auto; }
          .card { background:var(--card); border-radius:20px; padding:22px 20px; box-shadow:0 2px 14px rgba(0,0,0,.06); border:1px solid var(--line); }
          .brand { display:flex; align-items:center; gap:10px; margin-bottom:14px; }
          .icon { width:38px; height:38px; border-radius:11px; background:#007aff; color:#fff; display:flex; align-items:center; justify-content:center; font-weight:700; font-size:18px; }
          h1 { margin:0; font-size:19px; line-height:1.3; }
          .sub { margin:6px 0 0; font-size:13.5px; line-height:1.55; color:var(--sub); }
          .pills { display:flex; flex-wrap:wrap; gap:8px; margin:16px 0 18px; }
          .pill { font-size:12px; font-weight:600; padding:5px 10px; border-radius:999px; }
          .pill.green { background:rgba(52,199,89,.16); color:#248a3d; }
          .pill.blue { background:rgba(0,122,255,.15); color:#0066d6; }
          .pill.red { background:rgba(255,59,48,.15); color:#d70015; }
          .pill.purple { background:rgba(175,82,222,.16); color:#8944ab; }
          .pill.orange { background:rgba(255,149,0,.16); color:#c96900; }
          @media (prefers-color-scheme: dark) {
            .pill.green { color:#30d158; } .pill.blue { color:#0a84ff; } .pill.red { color:#ff453a; } .pill.purple { color:#bf5af2; } .pill.orange { color:#ff9f0a; }
          }
          .btn-primary { display:block; width:100%; text-align:center; padding:15px 16px; border-radius:14px; background:#007aff; color:#fff; font-size:16px; font-weight:600; text-decoration:none; }
          .btn-secondary { display:block; width:100%; text-align:center; margin-top:10px; padding:12px 14px; border-radius:12px; background:var(--subtle); color:var(--ink); font-size:14px; font-weight:500; text-decoration:none; }
          .tip { margin-top:14px; padding:12px 13px; border-radius:12px; background:var(--subtle); font-size:12.5px; line-height:1.55; color:var(--sub); }
          .tip strong { color:var(--ink); }
          .notice { padding:12px; border-radius:12px; background:var(--subtle); font-size:13.5px; color:var(--sub); }
          details { margin-top:16px; border-top:1px solid var(--line); padding-top:12px; }
          summary { cursor:pointer; font-size:13.5px; font-weight:600; color:var(--sub); }
          .code-box { margin-top:12px; }
          .code-head { display:flex; align-items:center; justify-content:space-between; margin-bottom:6px; font-size:12.5px; font-weight:600; }
          .btn-mini { border:0; border-radius:8px; padding:5px 10px; font-size:12px; font-weight:600; background:var(--subtle); color:var(--ink); cursor:pointer; }
          pre { margin:0; padding:10px 12px; border-radius:10px; background:var(--subtle); font-family:ui-monospace,SFMono-Regular,Menlo,monospace; font-size:11.5px; line-height:1.45; overflow:auto; max-height:240px; white-space:pre; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="card">
            <div class="brand">
              <div class="icon">F</div>
              <div>
                <h1>\(htmlEscape(bundle.name))</h1>
                <div class="sub">Flowkit → Quantumult X 一键添加</div>
              </div>
            </div>
            \(bundle.summary.isEmpty ? "" : "<p class=\"sub\">\(htmlEscape(bundle.summary))</p>")
            <div class="pills">\(badges.joined())</div>
            \(primaryButtonHTML)
            \(secondaryRoutingHTML)
            <div class="tip">
              <strong>使用提示：</strong>如果 Safari 弹出「在 Quantumult X 中打开？」，点 <strong>打开</strong> 并在圈 X 弹窗点 <strong>确定</strong> 即可完成。<br>
              已自动设为 <strong>离线永久缓存（不定时刷新）</strong>，离开家切 5G 也不会报错。
            </div>
            \(copyBlocks.isEmpty ? "" : "<details><summary>查看或手动复制纯文本规则（兜底备用）</summary>\(copyBlocks)</details>")
          </div>
        </div>
        <script>
        function copyText(id, btn) {
          var el = document.getElementById(id);
          if (!el) return;
          var txt = el.innerText;
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(txt).then(function() { btn.innerText = "已复制 ✓"; });
          } else {
            var ta = document.createElement("textarea");
            ta.value = txt; document.body.appendChild(ta); ta.select();
            document.execCommand("copy"); document.body.removeChild(ta);
            btn.innerText = "已复制 ✓";
          }
        }
        </script>
        \(autoRedirectScript)
        </body>
        </html>
        """
    }

    private static func htmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func jsStringEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
    }

    /// Exports scripts safely into Quantumult X iCloud `Scripts/` (strictly `flowkit_*.js`, never touching `Profiles/` or `.conf`),
    /// and returns rendered snippets plus one-tap URL Scheme.
    public static func export(
        bundle rawBundle: QXRuleBundle,
        policyMapping: QXPolicyMapping = QXPolicyMapping(),
        writeScripts: Bool = true,
        customScriptsDirectory: URL? = nil,
        resourceHost: String? = nil,
        resourcePort: Int? = nil
    ) throws -> QXExportResult {
        let bundle = QXValidator.normalize(rawBundle)
        let validation = QXValidator.validate(bundle)
        if !validation.valid {
            throw NSError(
                domain: "Flowkit.QXExporter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: validation.errors.joined(separator: "\n")]
            )
        }

        var warnings = validation.warnings
        var writtenPaths: [String] = []
        let useICloud: Bool
        let targetDir: URL
        if let customScriptsDirectory {
            useICloud = false
            targetDir = customScriptsDirectory
        } else if isICloudScriptsAvailable() {
            useICloud = true
            targetDir = defaultICloudScriptsURL
        } else {
            useICloud = false
            targetDir = fallbackLocalScriptsURL
            if !bundle.scripts.isEmpty {
                warnings.append("未检测到 Quantumult X iCloud Scripts 目录，脚本已保存到 \(targetDir.path)，请手动拖入 Quantumult X 的 Scripts 目录。")
            }
        }

        if writeScripts && !bundle.scripts.isEmpty {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            for script in bundle.scripts {
                let safeName = QXValidator.sanitizeScriptFilename(script.filename)
                guard safeName.hasPrefix("flowkit_"), safeName.hasSuffix(".js"), !safeName.contains("/") else {
                    continue
                }
                let destination = targetDir.appendingPathComponent(safeName, isDirectory: false)
                try Data(script.content.utf8).write(to: destination, options: .atomic)
                writtenPaths.append(destination.path)
            }
        }

        let filterText = renderFilterList(bundle, policyMapping: policyMapping)
        let rewriteText = renderRewriteSnippet(bundle)
        let taskText = renderTaskLocal(bundle)
        let taskGallery = renderTaskGalleryJSON(bundle)
        let addURL: String? = {
            guard let host = resourceHost, !host.isEmpty, let port = resourcePort, port > 0 else { return nil }
            return buildAddResourceURL(bundle: bundle, hostAddress: host, port: port, policyMapping: policyMapping)
        }()
        let mobileURL: String? = {
            guard let host = resourceHost, !host.isEmpty, let port = resourcePort, port > 0 else { return nil }
            return buildMobileImportURL(bundleID: bundle.id, hostAddress: host, port: port)
        }()
        let galleryURL: String? = {
            guard !bundle.tasks.filter(\.enabled).isEmpty,
                  let host = resourceHost, !host.isEmpty, let port = resourcePort, port > 0 else { return nil }
            return buildTaskGalleryURL(bundleID: bundle.id, hostAddress: host, port: port)
        }()

        var instructions: [String] = []
        if let mobileURL {
            instructions.append("手机一键导入链接：\(mobileURL)（iPhone 相机扫码或 Safari 打开，自动拉起 Quantumult X 点「确定」即完成，已设为离线永久缓存）。")
        }
        if !writtenPaths.isEmpty {
            instructions.append(useICloud
                ? "已写入 \(writtenPaths.count) 个 JS 脚本到 Quantumult X iCloud Scripts 目录，Mac 和 iPhone 会自动同步且离线可用。"
                : "已保存 \(writtenPaths.count) 个 JS 脚本到 \(targetDir.path)。")
        }
        if !rewriteText.isEmpty {
            instructions.append("重写片段已自动附带 hostname = \(bundle.hostnames.joined(separator: ", "))，可一键发送到 Quantumult X 或直接粘贴进重写配置。")
        }
        if !filterText.isEmpty {
            instructions.append("分流规则已按策略分组映射（代理=\(policyMapping.proxyPolicy) / 直连=\(policyMapping.directPolicy) / 拦截=\(policyMapping.rejectPolicy)）。")
        }
        if !taskText.isEmpty {
            instructions.append("自动签到提示：先确保已启用“获取 Cookie”重写并打开一次目标 App 触发保存 Cookie，再在 Quantumult X 中手动点一次签到任务验证。")
        }

        return QXExportResult(
            bundleID: bundle.id,
            bundleName: bundle.name,
            filterListText: filterText,
            rewriteSnippetText: rewriteText,
            taskLocalText: taskText,
            taskGalleryJSON: taskGallery,
            hostnames: bundle.hostnames,
            writtenScriptPaths: writtenPaths,
            usedICloudDirectory: useICloud,
            iCloudScriptsDirectory: targetDir.path,
            addResourceURL: addURL,
            mobileImportURL: mobileURL,
            taskGalleryURL: galleryURL,
            warnings: warnings,
            instructions: instructions
        )
    }

    /// Compiles a `QXRuleBundle` into live `RewriteRule` items for Flowkit's proxy engine
    /// so users can verify adblock/rewrite effects on their phone immediately before exporting to QX.
    public static func compileTrialRules(for rawBundle: QXRuleBundle) -> [RewriteRule] {
        let bundle = QXValidator.normalize(rawBundle)
        let scriptsByName = Dictionary(uniqueKeysWithValues: bundle.scripts.map { ($0.filename, $0.content) })
        var out: [RewriteRule] = []

        // 1. Reject filter rules -> instant local reject-200/reject trial
        for filter in bundle.filters where filter.enabled && filter.policy == .reject {
            let pat = filter.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !pat.isEmpty else { continue }
            let hostGlob: String
            switch filter.matchType {
            case .host:
                hostGlob = pat
            case .hostSuffix:
                hostGlob = pat.hasPrefix("*.") ? pat : "*\(pat.hasPrefix(".") ? pat : "." + pat)"
            case .hostKeyword:
                hostGlob = "*\(pat)*"
            case .ipCidr:
                continue
            }
            if filter.matchType == .hostSuffix {
                // Match both apex domain and subdomains
                out.append(RewriteRule(
                    enabled: true,
                    kind: .mapLocal,
                    name: "[试跑·拦截] \(pat)",
                    hostPattern: pat.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                    pathPattern: "*",
                    useRegex: false,
                    bundleID: bundle.id,
                    qxRejectMode: "reject"
                ))
            }
            out.append(RewriteRule(
                enabled: true,
                kind: .mapLocal,
                name: "[试跑·拦截] \(pat)",
                hostPattern: hostGlob,
                pathPattern: "*",
                useRegex: false,
                bundleID: bundle.id,
                qxRejectMode: "reject"
            ))
        }

        // 2. Rewrite rules -> mapLocal reject / regex body replace / JavaScriptCore trial
        for rewrite in bundle.rewrites where rewrite.enabled {
            let urlRegex = rewrite.urlRegex.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !urlRegex.isEmpty else { continue }

            switch rewrite.action {
            case .reject, .reject200, .rejectImg, .rejectDict, .rejectArray:
                out.append(RewriteRule(
                    enabled: true,
                    kind: .mapLocal,
                    name: "[试跑·\(rewrite.action.title)] \(rewrite.reason.isEmpty ? urlRegex : rewrite.reason)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex,
                    qxRejectMode: rewrite.action.rawValue
                ))
            case .requestHeader:
                let find = rewrite.replacementRegex ?? ""
                let replace = rewrite.replacementValue ?? ""
                guard !find.isEmpty else { continue }
                out.append(RewriteRule(
                    enabled: true,
                    kind: .rewrite,
                    name: "[试跑·改请求头] \(rewrite.reason.isEmpty ? urlRegex : rewrite.reason)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex,
                    qxRequestHeaderReplacement: BodyReplacement(find: find, replace: replace, regex: true)
                ))
            case .responseHeader:
                let find = rewrite.replacementRegex ?? ""
                let replace = rewrite.replacementValue ?? ""
                guard !find.isEmpty else { continue }
                out.append(RewriteRule(
                    enabled: true,
                    kind: .rewrite,
                    name: "[试跑·改响应头] \(rewrite.reason.isEmpty ? urlRegex : rewrite.reason)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex,
                    qxResponseHeaderReplacement: BodyReplacement(find: find, replace: replace, regex: true)
                ))
            case .responseBody:
                let find = rewrite.replacementRegex ?? ""
                let replace = rewrite.replacementValue ?? ""
                guard !find.isEmpty else { continue }
                out.append(RewriteRule(
                    enabled: true,
                    kind: .rewrite,
                    name: "[试跑·正则] \(rewrite.reason.isEmpty ? urlRegex : rewrite.reason)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    responseBodyReplacements: [BodyReplacement(find: find, replace: replace, regex: true)],
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex
                ))
            case .scriptResponseBody, .scriptResponseHeader, .scriptRequestHeader, .scriptRequestBody:
                guard let filename = rewrite.scriptFilename, let js = scriptsByName[filename], let phase = rewrite.action.scriptPhase else {
                    continue
                }
                out.append(RewriteRule(
                    enabled: true,
                    kind: .rewrite,
                    name: "[试跑·JS] \(filename)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex,
                    qxScript: js,
                    qxScriptPhase: phase
                ))
            case .redirect302:
                let target = rewrite.replacementValue ?? ""
                guard !target.isEmpty else { continue }
                out.append(RewriteRule(
                    enabled: true,
                    kind: .mapLocal,
                    name: "[试跑·302] \(rewrite.reason.isEmpty ? urlRegex : rewrite.reason)",
                    hostPattern: "",
                    pathPattern: "",
                    useRegex: true,
                    responseHeaderSet: [Header(name: "Location", value: target)],
                    responseBody: "",
                    statusOverride: 302,
                    bundleID: bundle.id,
                    qxURLRegex: urlRegex
                ))
            }
        }

        return out
    }

    // MARK: - Deterministic Native RewriteRule -> QXRuleBundle Converter (Zero AI)

    /// Deterministically converts a Flowkit local `RewriteRule` (`.rewrite` or `.mapLocal`)
    /// into a ready-to-validate `QXRuleBundle` with Quantumult X rewrite rules and JS scripts,
    /// without invoking any external AI model.
    public static func bundleFromRewriteRule(_ rule: RewriteRule) -> QXRuleBundle? {
        guard rule.kind == .rewrite || rule.kind == .mapLocal else { return nil }

        let (urlRegex, hostnames) = buildQXMatcher(for: rule)
        let slug = String(rule.id.uuidString.prefix(8)).lowercased()
        var rewrites: [QXRewriteRule] = []
        var scripts: [QXScriptFile] = []

        if rule.kind == .mapLocal {
            var bodyText = rule.responseBody ?? ""
            if let path = rule.localFilePath, !path.isEmpty,
               let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let text = String(data: data, encoding: .utf8) {
                bodyText = text
            }
            let statusCode = rule.statusOverride ?? 200
            var headers = rule.responseHeaderSet
            if let ct = rule.responseContentType, !ct.isEmpty,
               !headers.contains(where: { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
                headers.append(Header(name: "Content-Type", value: ct))
            }
            let filename = "flowkit_rule_\(slug)_mock.js"
            let js = renderResponseScript(
                setHeaders: headers,
                removeHeaders: rule.responseHeaderRemove,
                statusOverride: statusCode,
                bodyOverride: bodyText,
                bodyReplacements: [],
                includeBody: true
            )
            scripts.append(QXScriptFile(filename: filename, kind: .responseRewrite, content: js, description: "本地 Map Local 响应模板"))
            rewrites.append(QXRewriteRule(
                urlRegex: urlRegex,
                action: .scriptResponseBody,
                scriptFilename: filename,
                reason: "返回自定义本地 Mock 响应（状态码 \(statusCode)）"
            ))
        } else {
            // 1. Request headers & query parameters
            let hasReqHeaders = !rule.requestHeaderSet.isEmpty || !rule.requestHeaderRemove.isEmpty
            let hasQueryChanges = !rule.queryParamSet.isEmpty || !rule.queryParamRemove.isEmpty
            if hasReqHeaders || hasQueryChanges {
                let filename = "flowkit_rule_\(slug)_req.js"
                let js = renderRequestHeaderScript(
                    setHeaders: rule.requestHeaderSet,
                    removeHeaders: rule.requestHeaderRemove,
                    setQuery: rule.queryParamSet,
                    removeQuery: rule.queryParamRemove
                )
                scripts.append(QXScriptFile(filename: filename, kind: .requestRewrite, content: js, description: "修改请求头或 URL 参数"))
                rewrites.append(QXRewriteRule(
                    urlRegex: urlRegex,
                    action: .scriptRequestHeader,
                    scriptFilename: filename,
                    reason: "按本地规则修改请求头/参数"
                ))
            }

            // 2. Request body
            let activeReqReps = rule.requestBodyReplacements.filter { !$0.find.isEmpty }
            if rule.requestBody != nil || !activeReqReps.isEmpty {
                let filename = "flowkit_rule_\(slug)_req_body.js"
                let js = renderRequestBodyScript(bodyOverride: rule.requestBody, bodyReplacements: activeReqReps)
                scripts.append(QXScriptFile(filename: filename, kind: .requestRewrite, content: js, description: "修改请求正文"))
                rewrites.append(QXRewriteRule(
                    urlRegex: urlRegex,
                    action: .scriptRequestBody,
                    scriptFilename: filename,
                    reason: "按本地规则修改请求正文"
                ))
            }

            // 3. Response headers, status, and body
            let hasRespHeadersOrStatus = !rule.responseHeaderSet.isEmpty || !rule.responseHeaderRemove.isEmpty || rule.statusOverride != nil
            let activeRespReps = rule.responseBodyReplacements.filter { !$0.find.isEmpty }
            let hasRespBody = rule.responseBody != nil || !activeRespReps.isEmpty

            if hasRespBody {
                if !hasRespHeadersOrStatus, rule.responseBody == nil, activeRespReps.count == 1 {
                    let rep = activeRespReps[0]
                    let pattern = rep.regex ? rep.find : NSRegularExpression.escapedPattern(for: rep.find)
                    rewrites.append(QXRewriteRule(
                        urlRegex: urlRegex,
                        action: .responseBody,
                        replacementRegex: pattern,
                        replacementValue: rep.replace,
                        reason: "替换响应正文中的「\(rep.find)」"
                    ))
                } else {
                    let filename = "flowkit_rule_\(slug)_resp.js"
                    var headers = rule.responseHeaderSet
                    if let ct = rule.responseContentType, !ct.isEmpty,
                       !headers.contains(where: { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }) {
                        headers.append(Header(name: "Content-Type", value: ct))
                    }
                    let js = renderResponseScript(
                        setHeaders: headers,
                        removeHeaders: rule.responseHeaderRemove,
                        statusOverride: rule.statusOverride,
                        bodyOverride: rule.responseBody,
                        bodyReplacements: activeRespReps,
                        includeBody: true
                    )
                    scripts.append(QXScriptFile(filename: filename, kind: .responseRewrite, content: js, description: "修改响应头、状态码与响应正文"))
                    rewrites.append(QXRewriteRule(
                        urlRegex: urlRegex,
                        action: .scriptResponseBody,
                        scriptFilename: filename,
                        reason: "按本地规则改写响应"
                    ))
                }
            } else if hasRespHeadersOrStatus {
                let filename = "flowkit_rule_\(slug)_resp_hdr.js"
                let js = renderResponseScript(
                    setHeaders: rule.responseHeaderSet,
                    removeHeaders: rule.responseHeaderRemove,
                    statusOverride: rule.statusOverride,
                    bodyOverride: nil,
                    bodyReplacements: [],
                    includeBody: false
                )
                scripts.append(QXScriptFile(filename: filename, kind: .responseHeaderRewrite, content: js, description: "修改响应头与状态码"))
                rewrites.append(QXRewriteRule(
                    urlRegex: urlRegex,
                    action: .scriptResponseHeader,
                    scriptFilename: filename,
                    reason: "按本地规则修改响应头/状态码"
                ))
            }
        }

        guard !rewrites.isEmpty else { return nil }
        let title = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let bundle = QXRuleBundle(
            name: title.isEmpty ? "自定义改包规则" : title,
            category: .rewrite,
            summary: rule.naturalLanguageSummary,
            filters: [],
            rewrites: rewrites,
            hostnames: hostnames,
            scripts: scripts,
            tasks: [],
            trialEnabled: false
        )
        return QXValidator.normalize(bundle)
    }

    private static func buildQXMatcher(for rule: RewriteRule) -> (urlRegex: String, hostnames: [String]) {
        let rawHost = rule.hostPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawPath = rule.pathPattern.trimmingCharacters(in: .whitespacesAndNewlines)

        let hostRegex: String
        var hostnames: [String] = []
        if rawHost.isEmpty || rawHost == "*" {
            hostRegex = #"[^/]+"#
        } else if rule.useRegex {
            let stripped = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: "^$"))
            hostRegex = stripped.isEmpty ? #"[^/]+"# : stripped
            let unescaped = stripped.replacingOccurrences(of: #"\."#, with: ".").replacingOccurrences(of: #"\-"#, with: "-")
            let regexMeta = CharacterSet(charactersIn: "()[]{}|+?\\")
            if unescaped.contains("."), unescaped.rangeOfCharacter(from: regexMeta) == nil {
                hostnames.append(unescaped.lowercased())
            }
        } else {
            hostRegex = globToRegex(rawHost, wildcard: #"[^/]*"#, single: #"[^/]"#)
            if rawHost.contains(".") {
                hostnames.append(rawHost.lowercased())
            }
        }

        let pathRegex: String
        if rawPath.isEmpty || rawPath == "*" {
            pathRegex = #"(/.*)?"#
        } else if rule.useRegex {
            let stripped = rawPath.hasPrefix("^") ? String(rawPath.dropFirst()) : rawPath
            pathRegex = stripped.hasPrefix("/") ? stripped : "/\(stripped)"
        } else {
            let normalizedPath = rawPath.hasPrefix("/") ? rawPath : "/\(rawPath)"
            let converted = globToRegex(normalizedPath, wildcard: ".*", single: ".")
            pathRegex = converted.hasSuffix(".*") ? converted : "\(converted)(\\?.*)?$"
        }

        return ("^https?://\(hostRegex)\(pathRegex)", hostnames)
    }

    private static func globToRegex(_ pattern: String, wildcard: String, single: String) -> String {
        var out = ""
        for ch in pattern {
            switch ch {
            case "*": out += wildcard
            case "?": out += single
            case ".", "+", "(", ")", "[", "]", "{", "}", "^", "$", "|", "\\":
                out += "\\\(ch)"
            default:
                out.append(ch)
            }
        }
        return out
    }

    private static func jsLiteral(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
              let raw = String(data: data, encoding: .utf8),
              raw.count >= 2 else {
            return "null"
        }
        return String(raw.dropFirst().dropLast())
    }

    private static func renderRequestHeaderScript(
        setHeaders: [Header],
        removeHeaders: [String],
        setQuery: [Header],
        removeQuery: [String]
    ) -> String {
        let setPairs = setHeaders.map { ["name": $0.name, "value": $0.value] }
        let removeLower = removeHeaders.map { $0.lowercased() }
        let querySetPairs = setQuery.map { ["name": $0.name, "value": $0.value] }
        let queryRemoveLower = removeQuery.map { $0.lowercased() }

        var lines: [String] = [
            "// 由 Flowkit 本地改包规则自动生成（script-request-header）",
            "const removeHeaders = \(jsLiteral(removeLower));",
            "const setHeaders = \(jsLiteral(setPairs));",
            "const headers = Object.assign({}, ($request && $request.headers) || {});",
            "Object.keys(headers).forEach(function (k) {",
            "  if (removeHeaders.indexOf(k.toLowerCase()) !== -1) delete headers[k];",
            "});",
            "setHeaders.forEach(function (item) {",
            "  const target = item.name.toLowerCase();",
            "  Object.keys(headers).forEach(function (k) {",
            "    if (k.toLowerCase() === target) delete headers[k];",
            "  });",
            "  headers[item.name] = item.value;",
            "});",
        ]

        if !setQuery.isEmpty || !removeQuery.isEmpty {
            lines.append(contentsOf: [
                "const removeQuery = \(jsLiteral(queryRemoveLower));",
                "const setQuery = \(jsLiteral(querySetPairs));",
                "let out = { headers: headers };",
                "if ($request && typeof $request.path === 'string') {",
                "  const qIdx = $request.path.indexOf('?');",
                "  const base = qIdx >= 0 ? $request.path.slice(0, qIdx) : $request.path;",
                "  const rawQ = qIdx >= 0 ? $request.path.slice(qIdx + 1) : '';",
                "  let pairs = rawQ ? rawQ.split('&').filter(Boolean).map(function (seg) {",
                "    const eq = seg.indexOf('=');",
                "    const k = decodeURIComponent(eq >= 0 ? seg.slice(0, eq) : seg);",
                "    const v = decodeURIComponent(eq >= 0 ? seg.slice(eq + 1) : '');",
                "    return [k, v];",
                "  }) : [];",
                "  pairs = pairs.filter(function (p) { return removeQuery.indexOf(p[0].toLowerCase()) === -1; });",
                "  setQuery.forEach(function (item) {",
                "    let updated = false;",
                "    for (let i = 0; i < pairs.length; i++) {",
                "      if (pairs[i][0] === item.name) { pairs[i][1] = item.value; updated = true; }",
                "    }",
                "    if (!updated) pairs.push([item.name, item.value]);",
                "  });",
                "  out.path = pairs.length ? (base + '?' + pairs.map(function (p) { return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]); }).join('&')) : base;",
                "}",
                "$done(out);",
            ])
        } else {
            lines.append("$done({ headers: headers });")
        }
        return lines.joined(separator: "\n")
    }

    private static func renderRequestBodyScript(bodyOverride: String?, bodyReplacements: [BodyReplacement]) -> String {
        var lines: [String] = [
            "// 由 Flowkit 本地改包规则自动生成（script-request-body）",
            "let body = ($request && typeof $request.body === 'string') ? $request.body : '';",
        ]
        if let bodyOverride {
            lines.append("body = \(jsLiteral(bodyOverride));")
        } else {
            let reps = bodyReplacements.map { ["find": $0.find, "replace": $0.replace, "regex": $0.regex] as [String: Any] }
            lines.append("const replacements = \(jsLiteral(reps));")
            lines.append("replacements.forEach(function (r) {")
            lines.append("  if (!r.find) return;")
            lines.append("  body = r.regex ? body.replace(new RegExp(r.find, 'g'), r.replace) : body.split(r.find).join(r.replace);")
            lines.append("});")
        }
        lines.append("$done({ body: body });")
        return lines.joined(separator: "\n")
    }

    private static func renderResponseScript(
        setHeaders: [Header],
        removeHeaders: [String],
        statusOverride: Int?,
        bodyOverride: String?,
        bodyReplacements: [BodyReplacement],
        includeBody: Bool
    ) -> String {
        let setPairs = setHeaders.map { ["name": $0.name, "value": $0.value] }
        let removeLower = removeHeaders.map { $0.lowercased() }
        let phaseLabel = includeBody ? "script-response-body" : "script-response-header"
        var lines: [String] = [
            "// 由 Flowkit 本地改包规则自动生成（\(phaseLabel)）",
            "const out = {};",
        ]
        if !setHeaders.isEmpty || !removeHeaders.isEmpty {
            lines.append(contentsOf: [
                "const removeHeaders = \(jsLiteral(removeLower));",
                "const setHeaders = \(jsLiteral(setPairs));",
                "const headers = Object.assign({}, ($response && $response.headers) || {});",
                "Object.keys(headers).forEach(function (k) {",
                "  if (removeHeaders.indexOf(k.toLowerCase()) !== -1) delete headers[k];",
                "});",
                "setHeaders.forEach(function (item) {",
                "  const target = item.name.toLowerCase();",
                "  Object.keys(headers).forEach(function (k) {",
                "    if (k.toLowerCase() === target) delete headers[k];",
                "  });",
                "  headers[item.name] = item.value;",
                "});",
                "out.headers = headers;",
            ])
        }
        if let code = statusOverride {
            lines.append("out.status = \(jsLiteral("HTTP/1.1 \(code) OK"));")
        }
        if includeBody {
            lines.append("let body = ($response && typeof $response.body === 'string') ? $response.body : '';")
            if let bodyOverride {
                lines.append("body = \(jsLiteral(bodyOverride));")
            } else if !bodyReplacements.isEmpty {
                let reps = bodyReplacements.map { ["find": $0.find, "replace": $0.replace, "regex": $0.regex] as [String: Any] }
                lines.append("const replacements = \(jsLiteral(reps));")
                lines.append("replacements.forEach(function (r) {")
                lines.append("  if (!r.find) return;")
                lines.append("  body = r.regex ? body.replace(new RegExp(r.find, 'g'), r.replace) : body.split(r.find).join(r.replace);")
                lines.append("});")
            }
            lines.append("out.body = body;")
        }
        lines.append("$done(out);")
        return lines.joined(separator: "\n")
    }
}
