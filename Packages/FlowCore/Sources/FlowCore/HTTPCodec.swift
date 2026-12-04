import Foundation

enum HTTPError: Error, Equatable, CustomStringConvertible {
    case malformed
    case tooLarge

    var description: String {
        switch self {
        case .malformed: return "HTTP 报文无法解析"
        case .tooLarge: return "正文超过 32MB，已拒绝转发"
        }
    }
}

struct RawHead {
    var startLine: String
    var headers: [Header]
    var headEnd: Int
}

enum HTTPCodec {
    static let storeLimit = 8 * 1024 * 1024
    static let relayLimit = 32 * 1024 * 1024

    static func takeRequest(_ data: Data, limit: Int = relayLimit) throws -> (request: RawRequest, consumed: Int)? {
        let data = zeroBased(data)
        guard let head = try splitHead(data) else { return nil }
        let fields = head.headers
        let length = contentLength(fields)
        let chunked = isChunked(fields)
        let total: Int
        if chunked {
            guard let end = try chunkedEnd(data, bodyStart: head.headEnd, limit: limit) else { return nil }
            total = end
        } else if let length {
            if length > limit { throw HTTPError.tooLarge }
            total = head.headEnd + length
            if data.count < total { return nil }
        } else {
            total = head.headEnd
        }
        let body = decodeBody(data, headEnd: head.headEnd, total: total, chunked: chunked)
        let parts = head.startLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2 else { throw HTTPError.malformed }
        let request = RawRequest(
            method: String(parts[0]),
            uri: String(parts[1]),
            headers: fields,
            body: body,
            bodyTruncated: false
        )
        return (request, total)
    }

    static func tryParseResponse(_ data: Data, expectBody: Bool, limit: Int = relayLimit) throws -> RawResponse? {
        let data = zeroBased(data)
        guard let head = try splitHead(data) else { return nil }
        let status = statusCode(head.startLine)
        if status < 200 || !expectBody {
            if data.count < head.headEnd { return nil }
            return RawResponse(status: status, headers: head.headers, body: Data(), bodyTruncated: false, raw: Data(data.prefix(head.headEnd)), consumed: head.headEnd, completeOnClose: false)
        }
        if isChunked(head.headers) {
            guard let end = try chunkedEnd(data, bodyStart: head.headEnd, limit: limit) else { return nil }
            let body = decodeBody(data, headEnd: head.headEnd, total: end, chunked: true)
            return RawResponse(status: status, headers: head.headers, body: body, bodyTruncated: false, raw: Data(data.prefix(end)), consumed: end, completeOnClose: false)
        }
        if let length = contentLength(head.headers) {
            if length > limit { throw HTTPError.tooLarge }
            let total = head.headEnd + length
            if data.count < total { return nil }
            let stored = Data(data[head.headEnd..<total])
            return RawResponse(
                status: status,
                headers: head.headers,
                body: stored,
                bodyTruncated: false,
                raw: Data(data.prefix(total)),
                consumed: total,
                completeOnClose: false
            )
        }
        return nil
    }

    static func finishResponse(_ data: Data, expectBody: Bool) throws -> RawResponse {
        let data = zeroBased(data)
        guard let head = try splitHead(data) else { throw HTTPError.malformed }
        let status = statusCode(head.startLine)
        let body = expectBody && status >= 200 ? Data(data[head.headEnd...]) : Data()
        return RawResponse(
            status: status,
            headers: head.headers,
            body: body,
            bodyTruncated: false,
            raw: data,
            consumed: data.count,
            completeOnClose: true
        )
    }

    static func encodeRequest(method: String, path: String, headers: [Header], body: Data) -> Data {
        var lines = ["\(method) \(path) HTTP/1.1"]
        var fields = stripHop(headers)
        if !fields.contains(where: { $0.name.caseInsensitiveCompare("Content-Length") == .orderedSame }) {
            fields.append(Header(name: "Content-Length", value: String(body.count)))
        } else {
            fields.removeAll { $0.name.caseInsensitiveCompare("Content-Length") == .orderedSame }
            fields.append(Header(name: "Content-Length", value: String(body.count)))
        }
        for field in fields {
            lines.append("\(field.name): \(field.value)")
        }
        var data = Data(lines.joined(separator: "\r\n").utf8)
        data.append(Data("\r\n\r\n".utf8))
        data.append(body)
        return data
    }

    static func encodeResponse(status: Int, headers: [Header], body: Data) -> Data {
        var fields = stripHop(headers, keepUpgrade: false)
        fields.removeAll { $0.name.caseInsensitiveCompare("Content-Length") == .orderedSame }
        fields.append(Header(name: "Content-Length", value: String(body.count)))
        var lines = ["HTTP/1.1 \(status) \(reason(status))"]
        for field in fields {
            lines.append("\(field.name): \(field.value)")
        }
        var data = Data(lines.joined(separator: "\r\n").utf8)
        data.append(Data("\r\n\r\n".utf8))
        data.append(body)
        return data
    }

    static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 304: return "Not Modified"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 407: return "Proxy Authentication Required"
        case 500: return "Internal Server Error"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        default: return "Status"
        }
    }

    static func splitHostPort(_ authority: String, defaultPort: Int) -> (String, Int) {
        if authority.hasPrefix("[") {
            guard let end = authority.firstIndex(of: "]") else { return (authority, defaultPort) }
            let host = String(authority[authority.index(after: authority.startIndex)..<end])
            let rest = authority[authority.index(after: end)...]
            if rest.hasPrefix(":"), let port = Int(rest.dropFirst()) { return (host, port) }
            return (host, defaultPort)
        }
        let parts = authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, let port = Int(parts[1]) {
            return (String(parts[0]), port)
        }
        return (authority, defaultPort)
    }

    static func basicMatches(header: String?, username: String, password: String) -> Bool {
        guard let header else { return false }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard let space = trimmed.firstIndex(of: " ") else { return false }
        let scheme = trimmed[..<space]
        guard scheme.caseInsensitiveCompare("Basic") == .orderedSame else { return false }
        let token = trimmed[trimmed.index(after: space)...].trimmingCharacters(in: .whitespaces)
        guard let data = Data(base64Encoded: String(token)), let text = String(data: data, encoding: .utf8) else {
            return false
        }
        guard let colon = text.firstIndex(of: ":") else { return false }
        let user = String(text[..<colon])
        let pass = String(text[text.index(after: colon)...])
        return secureEqual(user, username) && secureEqual(pass, password)
    }

    static func stripHop(_ headers: [Header], keepUpgrade: Bool = false) -> [Header] {
        let blocked: Set<String> = [
            "connection", "proxy-connection", "keep-alive", "transfer-encoding", "te", "trailer",
            "proxy-authorization", "proxy-authenticate", "x-flowkit-replay-of",
        ]
        return headers.filter { header in
            let name = header.name.lowercased()
            if name == "upgrade" { return keepUpgrade }
            return !blocked.contains(name)
        }
    }

    private static func zeroBased(_ data: Data) -> Data {
        data.startIndex == 0 ? data : Data(data)
    }

    private static func secureEqual(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in a.indices {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }

    private static func splitHead(_ data: Data) throws -> RawHead? {
        guard let marker = data.range(of: Data([13, 10, 13, 10])) else {
            if data.count > 64 * 1024 { throw HTTPError.tooLarge }
            return nil
        }
        let head = data[..<marker.lowerBound]
        guard let text = String(data: head, encoding: .isoLatin1) else { throw HTTPError.malformed }
        let lines = text.components(separatedBy: "\r\n")
        guard let start = lines.first, !start.isEmpty else { throw HTTPError.malformed }
        var headers: [Header] = []
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { throw HTTPError.malformed }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers.append(Header(name: String(name), value: String(value)))
        }
        return RawHead(startLine: start, headers: headers, headEnd: marker.upperBound)
    }

    private static func contentLength(_ headers: [Header]) -> Int? {
        guard let value = headers.first(where: { $0.name.caseInsensitiveCompare("Content-Length") == .orderedSame })?.value else {
            return nil
        }
        return Int(value.trimmingCharacters(in: .whitespaces))
    }

    private static func isChunked(_ headers: [Header]) -> Bool {
        guard let value = headers.first(where: { $0.name.caseInsensitiveCompare("Transfer-Encoding") == .orderedSame })?.value else {
            return false
        }
        return value.lowercased().contains("chunked")
    }

    private static func statusCode(_ start: String) -> Int {
        let parts = start.split(separator: " ")
        guard parts.count >= 2, let code = Int(parts[1]) else { return 0 }
        return code
    }

    private static func chunkedEnd(_ data: Data, bodyStart: Int, limit: Int) throws -> Int? {
        var index = bodyStart
        var total = 0
        while true {
            guard let lineEnd = findCRLF(data, from: index) else { return nil }
            let line = String(data: Data(data[index..<lineEnd]), encoding: .ascii) ?? ""
            let sizeToken = line.split(separator: ";").first.map(String.init) ?? ""
            guard let size = Int(sizeToken.trimmingCharacters(in: .whitespaces), radix: 16) else {
                throw HTTPError.malformed
            }
            index = lineEnd + 2
            if size == 0 {
                while true {
                    guard let trailerEnd = findCRLF(data, from: index) else { return nil }
                    let lineLength = trailerEnd - index
                    index = trailerEnd + 2
                    if lineLength == 0 { return index }
                }
            }
            total += size
            if total > limit { throw HTTPError.tooLarge }
            guard data.count >= index + size + 2 else { return nil }
            index += size + 2
        }
    }

    private static func findCRLF(_ data: Data, from: Int) -> Int? {
        guard from < data.count else { return nil }
        var index = from
        while index + 1 < data.count {
            if data[index] == 13 && data[index + 1] == 10 { return index }
            index += 1
        }
        return nil
    }

    private static func decodeBody(_ data: Data, headEnd: Int, total: Int, chunked: Bool) -> Data {
        if !chunked {
            return Data(data[headEnd..<min(total, data.count)])
        }
        var index = headEnd
        var output = Data()
        while index < total {
            guard let lineEnd = findCRLF(data, from: index) else { break }
            let lineData = Data(data[index..<lineEnd])
            let line = String(data: lineData, encoding: .ascii) ?? ""
            let sizeToken = line.split(separator: ";").first.map(String.init) ?? "0"
            let size = Int(sizeToken.trimmingCharacters(in: .whitespaces), radix: 16) ?? 0
            index = lineEnd + 2
            if size == 0 { break }
            let end = min(index + size, data.count)
            output.append(data[index..<end])
            index = end + 2
        }
        return output
    }
}

struct RawRequest {
    var method: String
    var uri: String
    var headers: [Header]
    var body: Data
    var bodyTruncated: Bool

    func value(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    var wantsWebSocket: Bool {
        let upgrade = value("Upgrade")?.lowercased() ?? ""
        return upgrade.contains("websocket")
    }
}

struct RawResponse {
    var status: Int
    var headers: [Header]
    var body: Data
    var bodyTruncated: Bool
    var raw: Data
    var consumed: Int
    var completeOnClose: Bool
}
