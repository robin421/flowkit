import Foundation

/// Privacy-first redaction utilities for traffic exported to external AI assistants via MCP
/// and secret scanning before saving/exporting Quantumult X scripts.
public enum TrafficRedactor {
    private static let sensitiveHeaderNames: Set<String> = [
        "authorization",
        "proxy-authorization",
        "cookie",
        "set-cookie",
        "x-auth-token",
        "x-access-token",
        "x-refresh-token",
        "x-session-id",
        "x-session-token",
        "x-csrf-token",
        "x-xsrf-token",
        "x-api-key",
        "api-key",
        "apikey",
        "token",
        "access-token",
        "session",
        "sessionid",
        "session-id",
        "ticket",
        "x-token",
        "x-ticket",
        "x-sign",
        "x-signature",
        "x-s",
        "x-s-common",
        "x-t",
    ]

    private static let sensitiveKeyFragments: [String] = [
        "password",
        "passwd",
        "secret",
        "access_token",
        "accesstoken",
        "refresh_token",
        "refreshtoken",
        "id_token",
        "auth_token",
        "authtoken",
        "session_id",
        "sessionid",
        "session_key",
        "cookie",
        "authorization",
        "bearer",
        "api_key",
        "apikey",
        "private_key",
        "credential",
        "phone",
        "mobile",
        "telephone",
        "id_card",
        "idcard",
        "passport",
        "bank_card",
    ]

    private static let exactSensitiveKeys: Set<String> = [
        "token",
        "auth",
        "sign",
        "signature",
        "sid",
        "ssid",
        "ticket",
        "pwd",
        "key",
        "sk",
        "ak",
        "jwt",
        "csrf",
        "xsrf",
        "sess",
        "session",
    ]

    /// Redacts sensitive HTTP headers while preserving key names (including Cookie key names)
    /// and value lengths so an AI can inspect auth structure without seeing real credentials.
    public static func redactHeaders(_ headers: [Header]) -> [Header] {
        headers.map { header in
            let lower = header.name.lowercased()
            if lower == "cookie" {
                return Header(name: header.name, value: summarizeCookie(header.value))
            }
            if lower == "set-cookie" {
                let firstName = header.value.split(separator: "=", maxSplits: 1).first.map {
                    $0.trimmingCharacters(in: .whitespaces)
                } ?? "cookie"
                return Header(name: header.name, value: "\(firstName)=<REDACTED:len=\(header.value.count)>")
            }
            if lower == "authorization" || lower == "proxy-authorization" {
                let parts = header.value.split(separator: " ", maxSplits: 1)
                if parts.count == 2 {
                    return Header(name: header.name, value: "\(parts[0]) <REDACTED:len=\(parts[1].count)>")
                }
                return Header(name: header.name, value: "<REDACTED:len=\(header.value.count)>")
            }
            if sensitiveHeaderNames.contains(lower) || containsSensitiveFragment(lower) {
                return Header(name: header.name, value: "<REDACTED:len=\(header.value.count)>")
            }
            return header
        }
    }

    /// Redacts sensitive query parameters inside a URL or path.
    public static func redactURL(_ raw: String) -> String {
        guard let qIndex = raw.firstIndex(of: "?") else { return raw }
        let prefix = String(raw[..<qIndex])
        let queryString = String(raw[raw.index(after: qIndex)...])
        guard !queryString.isEmpty else { return raw }
        let pairs = queryString.split(separator: "&", omittingEmptySubsequences: false).map { pair -> String in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return String(pair) }
            let key = String(parts[0])
            let value = String(parts[1])
            if isSensitiveKey(key) {
                return "\(key)=<REDACTED:len=\(value.count)>"
            }
            return String(pair)
        }
        return prefix + "?" + pairs.joined(separator: "&")
    }

    /// Redacts sensitive JSON fields or form parameters in a UTF-8 body string.
    /// `pretty: false` keeps JSON on one line, which costs an AI far fewer tokens.
    public static func redactBodyText(_ text: String, contentType: String, pretty: Bool = true) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }

        let lowerType = contentType.lowercased()
        if lowerType.contains("json") || trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if let data = text.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                let sanitized = redactJSONObject(object)
                if JSONSerialization.isValidJSONObject(sanitized),
                   let out = try? JSONSerialization.data(
                       withJSONObject: sanitized,
                       options: pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
                   ),
                   let formatted = String(data: out, encoding: .utf8) {
                    return formatted
                }
            }
        }

        if lowerType.contains("x-www-form-urlencoded") {
            let pairs = text.split(separator: "&", omittingEmptySubsequences: false).map { pair -> String in
                let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { return String(pair) }
                let key = String(parts[0])
                let value = String(parts[1])
                if isSensitiveKey(key) {
                    return "\(key)=<REDACTED:len=\(value.count)>"
                }
                return String(pair)
            }
            return pairs.joined(separator: "&")
        }

        return redactInlineSecrets(text)
    }

    private static let jwtInlineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#
    )

    private static let hardcodedSecretRegexes: [(label: String, regex: NSRegularExpression)] = [
        ("疑似硬编码 Bearer Token", #"(?i)bearer\s+[a-z0-9\-_\.=]{24,}"#),
        ("疑似硬编码 JWT Token", #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#),
        ("疑似硬编码明文 Cookie", #"(?i)['\"]cookie['\"]\s*:\s*['\"][^'\"\n]{24,}['\"]"#),
        ("疑似硬编码明文 Authorization", #"(?i)['\"]authorization['\"]\s*:\s*['\"][^'\"\n]{20,}['\"]"#),
    ].compactMap { label, pattern in
        (try? NSRegularExpression(pattern: pattern)).map { (label, $0) }
    }

    /// Scans generated Quantumult X JS scripts for hardcoded credentials before saving/exporting.
    /// Returns human-readable warnings/issues; empty means clean.
    public static func scanScriptForHardcodedSecrets(_ script: String) -> [String] {
        var issues: [String] = []
        let range = NSRange(script.startIndex..., in: script)
        for item in hardcodedSecretRegexes {
            let matches = item.regex.matches(in: script, range: range)
            for match in matches {
                guard let swiftRange = Range(match.range, in: script) else { continue }
                let snippet = String(script[swiftRange])
                // Allow placeholders or dynamic $prefs reads
                let lower = snippet.lowercased()
                if lower.contains("$prefs") || lower.contains("redacted") || lower.contains("your_") || lower.contains("placeholder") {
                    continue
                }
                issues.append("\(item.label)：请改用 $prefs.valueForKey(\"...\") 动态读取，勿把个人凭证写死在脚本里。")
                break
            }
        }
        return issues
    }

    private static func summarizeCookie(_ raw: String) -> String {
        let names = raw
            .split(separator: ";")
            .compactMap { part -> String? in
                let name = part.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces)
                return (name?.isEmpty == false) ? name : nil
            }
        let preview = names.prefix(16).joined(separator: ", ")
        let suffix = names.count > 16 ? ", +\(names.count - 16) more" : ""
        return "Cookie keys=[\(preview)\(suffix)] <REDACTED:len=\(raw.count)>"
    }

    /// A parameter value safe to show an AI: the value itself, or its length when the key looks secret.
    public static func redactedValue(key: String, value: String, maxLength: Int = 40) -> String {
        if isSensitiveKey(key) { return "<REDACTED:len=\(value.count)>" }
        let safe = redactInlineSecrets(value)
        return safe.count > maxLength ? String(safe.prefix(maxLength)) + "…" : safe
    }

    static func isSensitiveKey(_ key: String) -> Bool {
        let lower = key.lowercased()
        if exactSensitiveKeys.contains(lower) { return true }
        return containsSensitiveFragment(lower)
    }

    private static func containsSensitiveFragment(_ lower: String) -> Bool {
        sensitiveKeyFragments.contains { lower.contains($0) }
    }

    private static func redactJSONObject(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (k, v) in dict {
                if isSensitiveKey(k) {
                    if let s = v as? String {
                        out[k] = "<REDACTED:len=\(s.count)>"
                    } else if v is NSNull {
                        out[k] = NSNull()
                    } else if let n = v as? NSNumber {
                        out[k] = "<REDACTED:num=\(n.stringValue.count)>"
                    } else {
                        out[k] = "<REDACTED>"
                    }
                } else {
                    out[k] = redactJSONObject(v)
                }
            }
            return out
        }
        if let array = value as? [Any] {
            return array.map { redactJSONObject($0) }
        }
        if let str = value as? String {
            return redactInlineSecrets(str)
        }
        return value
    }

    private static func redactInlineSecrets(_ text: String) -> String {
        guard text.contains("eyJ"), let jwtRegex = jwtInlineRegex else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return jwtRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "<REDACTED:JWT>")
    }
}
