import Foundation

/// Key/value row used by header, query, cookie and form tables.
public struct KeyValue: Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var value: String

    public init(id: Int, name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

public enum Inspect {
    public static func headers(_ message: HTTPMessage?) -> [KeyValue] {
        (message?.headers ?? []).enumerated().map { KeyValue(id: $0.offset, name: $0.element.name, value: $0.element.value) }
    }

    public static func query(_ path: String) -> [KeyValue] {
        guard let index = path.firstIndex(of: "?") else { return [] }
        var components = URLComponents()
        components.percentEncodedQuery = String(path[path.index(after: index)...])
        return (components.queryItems ?? []).enumerated().map {
            KeyValue(id: $0.offset, name: $0.element.name, value: $0.element.value ?? "")
        }
    }

    public static func requestCookies(_ message: HTTPMessage?) -> [KeyValue] {
        guard let message else { return [] }
        var rows: [KeyValue] = []
        for header in message.headers where header.name.caseInsensitiveCompare("Cookie") == .orderedSame {
            for pair in header.value.split(separator: ";") {
                let parts = pair.split(separator: "=", maxSplits: 1)
                guard let name = parts.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
                let value = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
                rows.append(KeyValue(id: rows.count, name: name, value: value))
            }
        }
        return rows
    }

    public static func responseCookies(_ message: HTTPMessage?) -> [KeyValue] {
        guard let message else { return [] }
        var rows: [KeyValue] = []
        for header in message.headers where header.name.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
            let first = header.value.split(separator: ";", maxSplits: 1)
            let pair = first.first.map(String.init) ?? ""
            let parts = pair.split(separator: "=", maxSplits: 1)
            guard let name = parts.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { continue }
            var value = parts.count > 1 ? String(parts[1]) : ""
            if first.count > 1 { value += "  ·" + first[1] }
            rows.append(KeyValue(id: rows.count, name: name, value: value))
        }
        return rows
    }

    /// application/x-www-form-urlencoded fields.
    public static func form(_ message: HTTPMessage?) -> [KeyValue] {
        guard let message,
              (message.value("Content-Type") ?? "").lowercased().contains("x-www-form-urlencoded"),
              let text = String(data: message.body, encoding: .utf8) else { return [] }
        var components = URLComponents()
        components.percentEncodedQuery = text.replacingOccurrences(of: "+", with: "%20")
        return (components.queryItems ?? []).enumerated().map {
            KeyValue(id: $0.offset, name: $0.element.name, value: $0.element.value ?? "")
        }
    }

    /// Decoded body text (gzip/deflate/br handled), nil for binary.
    public static func bodyText(_ message: HTTPMessage?) -> String? {
        guard let message, !message.body.isEmpty else { return nil }
        let decoded = BodyCodec.decodeForDisplay(body: message.body, headers: message.headers)
        return String(data: decoded.data, encoding: .utf8)
    }

    public static func decodedBody(_ message: HTTPMessage?) -> Data {
        guard let message else { return Data() }
        return BodyCodec.decodeForDisplay(body: message.body, headers: message.headers).data
    }
}

/// Lightweight JSON tree for outline views.
public struct JSONNode: Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case object, array, string, number, bool, null }

    public var id: String
    public var key: String
    public var kind: Kind
    public var value: String
    public var children: [JSONNode]?

    public var summary: String {
        switch kind {
        case .object: return "{\(children?.count ?? 0)}"
        case .array: return "[\(children?.count ?? 0)]"
        case .string: return "\"\(value)\""
        default: return value
        }
    }

    public static func parse(_ data: Data, limit: Int = 20_000) -> JSONNode? {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        var budget = limit
        return build(object, key: "根", path: "$", budget: &budget)
    }

    private static func build(_ object: Any, key: String, path: String, budget: inout Int) -> JSONNode {
        budget -= 1
        if let dict = object as? [String: Any] {
            var children: [JSONNode] = []
            for name in dict.keys.sorted() where budget > 0 {
                children.append(build(dict[name]!, key: name, path: path + "." + name, budget: &budget))
            }
            return JSONNode(id: path, key: key, kind: .object, value: "", children: children)
        }
        if let array = object as? [Any] {
            var children: [JSONNode] = []
            for (index, item) in array.enumerated() where budget > 0 {
                children.append(build(item, key: "[\(index)]", path: path + "[\(index)]", budget: &budget))
            }
            return JSONNode(id: path, key: key, kind: .array, value: "", children: children)
        }
        if let string = object as? String {
            return JSONNode(id: path, key: key, kind: .string, value: string, children: nil)
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return JSONNode(id: path, key: key, kind: .bool, value: number.boolValue ? "true" : "false", children: nil)
            }
            return JSONNode(id: path, key: key, kind: .number, value: number.stringValue, children: nil)
        }
        return JSONNode(id: path, key: key, kind: .null, value: "null", children: nil)
    }
}
