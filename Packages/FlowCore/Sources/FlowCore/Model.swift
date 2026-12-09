import Foundation

public struct Header: Codable, Hashable, Sendable, Equatable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct HTTPMessage: Codable, Hashable, Sendable, Equatable {
    public var status: Int?
    public var headers: [Header]
    public var body: Data
    public var bodyTruncated: Bool

    public init(status: Int? = nil, headers: [Header] = [], body: Data = Data(), bodyTruncated: Bool = false) {
        self.status = status
        self.headers = headers
        self.body = body
        self.bodyTruncated = bodyTruncated
    }

    public func value(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public enum FlowPhase: String, Codable, Sendable, Equatable {
    case active
    case waitingBreakpoint
    case complete
    case failed
    case dropped
}

public enum FlowSource: Codable, Hashable, Sendable, Equatable {
    case proxy
    case replay(UUID)
}

public enum BreakPhase: String, Codable, Sendable, Equatable {
    case request
    case response
}

public struct FlowBreakpoint: Codable, Hashable, Sendable, Equatable {
    public var token: UUID
    public var phase: BreakPhase
    public var draft: HTTPMessage

    public init(token: UUID, phase: BreakPhase, draft: HTTPMessage) {
        self.token = token
        self.phase = phase
        self.draft = draft
    }
}

public struct Flow: Codable, Identifiable, Hashable, Sendable, Equatable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var method: String
    public var scheme: String
    public var host: String
    public var port: Int
    public var path: String
    public var phase: FlowPhase
    public var error: String?
    public var requestOriginal: HTTPMessage
    public var requestFinal: HTTPMessage
    public var responseOriginal: HTTPMessage?
    public var responseFinal: HTTPMessage?
    public var rewritten: Bool
    public var breakpoint: FlowBreakpoint?
    public var breakpointNote: String?
    public var source: FlowSource
    /// Set when Map Local / Map Remote handled this flow.
    public var mappedNote: String?
    public var timing: FlowTiming?
    /// IDs of trial `QXRuleBundle` instances that matched and intercepted/rewrote this flow.
    public var matchedBundleIDs: [UUID]?

    public init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        method: String,
        scheme: String,
        host: String,
        port: Int,
        path: String,
        phase: FlowPhase = .active,
        error: String? = nil,
        requestOriginal: HTTPMessage,
        requestFinal: HTTPMessage,
        responseOriginal: HTTPMessage? = nil,
        responseFinal: HTTPMessage? = nil,
        rewritten: Bool = false,
        breakpoint: FlowBreakpoint? = nil,
        breakpointNote: String? = nil,
        source: FlowSource = .proxy,
        mappedNote: String? = nil,
        timing: FlowTiming? = nil,
        matchedBundleIDs: [UUID]? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.method = method
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path = path
        self.phase = phase
        self.error = error
        self.requestOriginal = requestOriginal
        self.requestFinal = requestFinal
        self.responseOriginal = responseOriginal
        self.responseFinal = responseFinal
        self.rewritten = rewritten
        self.breakpoint = breakpoint
        self.breakpointNote = breakpointNote
        self.source = source
        self.mappedNote = mappedNote
        self.timing = timing
        self.matchedBundleIDs = matchedBundleIDs
    }

    public var urlString: String {
        var text = "\(scheme)://\(host)"
        let defaultPort = scheme == "https" ? 443 : 80
        if port != defaultPort {
            text += ":\(port)"
        }
        text += path.isEmpty ? "/" : path
        return text
    }

    public var statusCode: Int? {
        responseFinal?.status ?? responseOriginal?.status
    }

    public var durationText: String {
        guard let endedAt else { return "…" }
        let ms = endedAt.timeIntervalSince(startedAt) * 1000
        if ms < 1000 { return "\(Int(ms.rounded())) ms" }
        return String(format: "%.2f s", ms / 1000)
    }

    public var sizeText: String {
        ByteText.format(responseFinal?.body.count ?? responseOriginal?.body.count ?? 0)
    }

    public var isReplay: Bool {
        if case .replay = source { return true }
        return false
    }

    public var durationMs: Double? {
        guard let endedAt else { return nil }
        return endedAt.timeIntervalSince(startedAt) * 1000
    }

    public var responseSize: Int {
        responseFinal?.body.count ?? responseOriginal?.body.count ?? 0
    }

    public var requestSize: Int {
        requestFinal.body.count
    }

    public var isError: Bool {
        phase == .failed || phase == .dropped || (statusCode ?? 0) >= 400
    }

    public var kind: FlowKind {
        FlowKind.classify(self)
    }

    /// Path without the query string.
    public var pathOnly: String {
        guard let index = path.firstIndex(of: "?") else { return path.isEmpty ? "/" : path }
        return String(path[..<index])
    }

    public var contentType: String {
        let response = responseFinal ?? responseOriginal
        return response?.value("Content-Type")?.split(separator: ";").first.map {
            $0.trimmingCharacters(in: .whitespaces)
        } ?? ""
    }
}

public struct FlowTiming: Codable, Hashable, Sendable, Equatable {
    /// TCP + TLS handshake with the upstream, milliseconds.
    public var connectMs: Double
    /// From sending the request to the first response byte.
    public var waitMs: Double
    /// From first byte to the complete response.
    public var receiveMs: Double

    public init(connectMs: Double, waitMs: Double, receiveMs: Double) {
        self.connectMs = connectMs
        self.waitMs = waitMs
        self.receiveMs = receiveMs
    }
}

public enum FlowKind: String, CaseIterable, Codable, Sendable, Equatable, Identifiable {
    case json
    case document
    case script
    case style
    case image
    case media
    case font
    case websocket
    case tunnel
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .json: return "JSON/XHR"
        case .document: return "文档"
        case .script: return "JS"
        case .style: return "CSS"
        case .image: return "图片"
        case .media: return "媒体"
        case .font: return "字体"
        case .websocket: return "WS"
        case .tunnel: return "隧道"
        case .other: return "其他"
        }
    }

    public var symbol: String {
        switch self {
        case .json: return "curlybraces"
        case .document: return "doc.richtext"
        case .script: return "chevron.left.forwardslash.chevron.right"
        case .style: return "paintbrush"
        case .image: return "photo"
        case .media: return "play.rectangle"
        case .font: return "textformat"
        case .websocket: return "arrow.left.arrow.right"
        case .tunnel: return "lock"
        case .other: return "doc"
        }
    }

    public static func classify(_ flow: Flow) -> FlowKind {
        if flow.method == "CONNECT" { return .tunnel }
        if flow.requestOriginal.value("Upgrade")?.lowercased() == "websocket" { return .websocket }
        let type = flow.contentType.lowercased()
        if !type.isEmpty {
            if type.contains("json") || type.contains("protobuf") || type.contains("grpc") { return .json }
            if type.contains("html") { return .document }
            if type.contains("javascript") || type.contains("ecmascript") { return .script }
            if type.contains("css") { return .style }
            if type.hasPrefix("image/") { return .image }
            if type.hasPrefix("video/") || type.hasPrefix("audio/") || type.contains("mpegurl") { return .media }
            if type.hasPrefix("font/") || type.contains("font") { return .font }
            if type.contains("xml") || type.hasPrefix("text/plain") { return .json }
        }
        let ext = (flow.pathOnly as NSString).pathExtension.lowercased()
        switch ext {
        case "json": return .json
        case "html", "htm": return .document
        case "js", "mjs": return .script
        case "css": return .style
        case "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "avif": return .image
        case "mp4", "m3u8", "ts", "mp3", "m4a", "webm": return .media
        case "woff", "woff2", "ttf", "otf": return .font
        default: break
        }
        let accept = flow.requestOriginal.value("Accept")?.lowercased() ?? ""
        if accept.contains("json") || flow.requestOriginal.value("X-Requested-With") != nil { return .json }
        return .other
    }
}

public struct PhoneGuide: Codable, Hashable, Sendable, Equatable {
    public var lanAddress: String?
    public var port: Int
    public var username: String
    public var certPath: String

    public init(lanAddress: String?, port: Int, username: String, certPath: String = "/flowkit/install") {
        self.lanAddress = lanAddress
        self.port = port
        self.username = username
        self.certPath = certPath
    }
}

public struct LiveEnvelope: Codable, Sendable, Equatable {
    public var type: String
    public var flows: [Flow]?
    public var flow: Flow?
    public var removed: [UUID]?

    public init(type: String, flows: [Flow]? = nil, flow: Flow? = nil, removed: [UUID]? = nil) {
        self.type = type
        self.flows = flows
        self.flow = flow
        self.removed = removed
    }
}

public enum LiveCoding {
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.dataEncodingStrategy = .base64
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.dataDecodingStrategy = .base64
        return decoder
    }

    public static func apply(_ envelope: LiveEnvelope, to flows: inout [Flow]) {
        switch envelope.type {
        case "snapshot":
            flows = envelope.flows ?? []
        case "upsert":
            guard let flow = envelope.flow else { return }
            if let index = flows.firstIndex(where: { $0.id == flow.id }) {
                flows[index] = flow
            } else {
                flows.insert(flow, at: 0)
            }
        case "remove":
            let ids = Set(envelope.removed ?? [])
            flows.removeAll { ids.contains($0.id) }
        case "reset":
            flows = []
        default:
            break
        }
    }
}

public enum HeaderText {
    public static func encode(_ headers: [Header]) -> String {
        headers.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
    }

    public static func decode(_ text: String) -> [Header] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let raw = String(line).trimmingCharacters(in: .whitespaces)
            guard let colon = raw.firstIndex(of: ":") else { return nil }
            let name = raw[..<colon].trimmingCharacters(in: .whitespaces)
            let value = raw[raw.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return Header(name: String(name), value: String(value))
        }
    }
}

public struct BodyPresentation: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable {
        case empty
        case json
        case text
        case image
        case hex
    }

    public var kind: Kind
    public var text: String
    public var imageData: Data?

    public init(kind: Kind, text: String, imageData: Data? = nil) {
        self.kind = kind
        self.text = text
        self.imageData = imageData
    }

    public static func make(message: HTTPMessage?) -> BodyPresentation {
        guard let message else {
            return BodyPresentation(kind: .empty, text: "")
        }
        let decoded = BodyCodec.decodeForDisplay(body: message.body, headers: message.headers)
        var note = decoded.note ?? ""
        if message.bodyTruncated {
            note = note.isEmpty ? "正文已截断，只保留前 8MB。" : note + " 正文已截断，只保留前 8MB。"
        }
        let data = decoded.data
        if data.isEmpty {
            return BodyPresentation(kind: .empty, text: note)
        }
        if isImage(data) {
            return BodyPresentation(kind: .image, text: note, imageData: data)
        }
        if let json = prettyJSON(data) {
            return BodyPresentation(kind: .json, text: prefix(note, json))
        }
        if let text = String(data: data, encoding: .utf8), isMostlyText(text) {
            return BodyPresentation(kind: .text, text: prefix(note, text))
        }
        return BodyPresentation(kind: .hex, text: prefix(note, hexDump(data)))
    }

    private static func prefix(_ note: String, _ body: String) -> String {
        let clipped: String
        if body.count > 200_000 {
            clipped = String(body.prefix(200_000)) + "\n… 预览已截断"
        } else {
            clipped = body
        }
        if note.isEmpty { return clipped }
        return note + "\n\n" + clipped
    }

    private static func prettyJSON(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        guard JSONSerialization.isValidJSONObject(object),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: pretty, encoding: .utf8) else { return nil }
        return text
    }

    private static func isImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(12))
        if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return true }
        if bytes.starts(with: [0xFF, 0xD8, 0xFF]) { return true }
        if bytes.starts(with: [0x47, 0x49, 0x46]) { return true }
        if bytes.count >= 12, bytes.starts(with: [0x52, 0x49, 0x46, 0x46]),
           bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
            return true
        }
        return false
    }

    private static func isMostlyText(_ text: String) -> Bool {
        if text.isEmpty { return false }
        let sample = text.prefix(2000)
        let bad = sample.unicodeScalars.filter { scalar in
            let value = scalar.value
            if value == 9 || value == 10 || value == 13 { return false }
            return value < 32
        }.count
        return bad * 20 < sample.count
    }

    private static func hexDump(_ data: Data) -> String {
        let shown = data.prefix(4096)
        var lines: [String] = []
        var offset = 0
        let bytes = [UInt8](shown)
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = chunk.map { byte -> String in
                let scalar = UnicodeScalar(byte)
                if byte >= 32, byte < 127 { return String(Character(scalar)) }
                return "."
            }.joined()
            let padded = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            lines.append(String(format: "%04x  ", offset) + padded + "  " + ascii)
            offset = end
        }
        if data.count > shown.count {
            lines.append("… 还有 \(data.count - shown.count) 字节")
        }
        return lines.joined(separator: "\n")
    }
}

public enum ByteText {
    public static func format(_ count: Int) -> String {
        if count < 1024 { return "\(count) B" }
        if count < 1024 * 1024 { return String(format: "%.1f KB", Double(count) / 1024) }
        return String(format: "%.1f MB", Double(count) / 1024 / 1024)
    }
}
