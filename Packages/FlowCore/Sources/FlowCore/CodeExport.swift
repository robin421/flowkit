import Foundation

public enum CodeExport {
    public enum Language: String, CaseIterable, Identifiable, Sendable {
        case curl
        case httpie
        case fetch
        case python
        case swift

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .curl: return "cURL"
            case .httpie: return "HTTPie"
            case .fetch: return "JavaScript fetch"
            case .python: return "Python requests"
            case .swift: return "Swift URLSession"
            }
        }
    }

    /// Headers that make no sense to copy into a standalone request.
    static let skipped: Set<String> = [
        "host", "content-length", "connection", "proxy-connection", "proxy-authorization",
        "transfer-encoding", "accept-encoding", "x-flowkit-replay-of",
    ]

    public static func render(_ language: Language, method: String, url: String, headers: [Header], body: Data) -> String {
        let fields = headers.filter { !skipped.contains($0.name.lowercased()) }
        let text = body.isEmpty ? nil : (String(data: body, encoding: .utf8) ?? nil)
        switch language {
        case .curl: return curl(method: method, url: url, headers: fields, body: text, binary: !body.isEmpty && text == nil)
        case .httpie: return httpie(method: method, url: url, headers: fields, body: text)
        case .fetch: return fetch(method: method, url: url, headers: fields, body: text)
        case .python: return python(method: method, url: url, headers: fields, body: text)
        case .swift: return swift(method: method, url: url, headers: fields, body: text)
        }
    }

    public static func render(_ language: Language, flow: Flow) -> String {
        render(language, method: flow.method, url: flow.urlString, headers: flow.requestFinal.headers, body: flow.requestFinal.body)
    }

    static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func curl(method: String, url: String, headers: [Header], body: String?, binary: Bool) -> String {
        var parts = ["curl"]
        if method != "GET" || body != nil { parts.append("-X \(method)") }
        parts.append(shellQuote(url))
        for header in headers {
            parts.append("-H " + shellQuote("\(header.name): \(header.value)"))
        }
        if let body {
            parts.append("--data-raw " + shellQuote(body))
        } else if binary {
            parts.append("# 正文是二进制，未包含")
        }
        return parts.joined(separator: " \\\n  ")
    }

    static func httpie(method: String, url: String, headers: [Header], body: String?) -> String {
        var parts = ["http", method, shellQuote(url)]
        for header in headers {
            parts.append(shellQuote("\(header.name):\(header.value)"))
        }
        var line = parts.joined(separator: " ")
        if let body { line = "printf %s \(shellQuote(body)) | " + line }
        return line
    }

    static func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }

    static func fetch(method: String, url: String, headers: [Header], body: String?) -> String {
        var lines = ["await fetch(\(jsString(url)), {", "  method: \(jsString(method)),", "  headers: {"]
        for header in headers {
            lines.append("    \(jsString(header.name)): \(jsString(header.value)),")
        }
        lines.append("  },")
        if let body { lines.append("  body: \(jsString(body)),") }
        lines.append("});")
        return lines.joined(separator: "\n")
    }

    static func python(method: String, url: String, headers: [Header], body: String?) -> String {
        var lines = ["import requests", "", "headers = {"]
        for header in headers {
            lines.append("    \(jsString(header.name)): \(jsString(header.value)),")
        }
        lines.append("}")
        var call = "response = requests.request(\(jsString(method)), \(jsString(url)), headers=headers"
        if let body {
            lines.append("data = \(jsString(body))")
            call += ", data=data.encode(\"utf-8\")"
        }
        lines.append(call + ")")
        lines.append("print(response.status_code, response.text)")
        return lines.joined(separator: "\n")
    }

    static func swift(method: String, url: String, headers: [Header], body: String?) -> String {
        var lines = [
            "var request = URLRequest(url: URL(string: \(jsString(url)))!)",
            "request.httpMethod = \(jsString(method))",
        ]
        for header in headers {
            lines.append("request.setValue(\(jsString(header.value)), forHTTPHeaderField: \(jsString(header.name)))")
        }
        if let body {
            lines.append("request.httpBody = Data(\(jsString(body)).utf8)")
        }
        lines.append("let (data, response) = try await URLSession.shared.data(for: request)")
        return lines.joined(separator: "\n")
    }
}
