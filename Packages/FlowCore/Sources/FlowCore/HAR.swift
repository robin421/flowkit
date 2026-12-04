import Foundation

public enum HAR {
    public static func export(flows: [Flow]) throws -> Data {
        let entries = flows.map { entry($0) }
        let root: [String: Any] = [
            "log": [
                "version": "1.2",
                "creator": ["name": "Flowkit", "version": "1.0"],
                "entries": entries,
            ],
        ]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    private static func entry(_ flow: Flow) -> [String: Any] {
        let finalRequest = flow.requestFinal
        let finalResponse = flow.responseFinal ?? flow.responseOriginal
        var record: [String: Any] = [
            "startedDateTime": iso(flow.startedAt),
            "time": time(flow),
            "request": message(
                method: flow.method,
                url: flow.urlString,
                headers: finalRequest.headers,
                body: finalRequest.body,
                status: nil
            ),
            "response": response(finalResponse),
            "cache": [String: Any](),
            "timings": ["send": 0, "wait": time(flow), "receive": 0],
        ]
        record["_flowkit"] = [
            "id": flow.id.uuidString,
            "rewritten": flow.rewritten,
            "phase": flow.phase.rawValue,
            "note": flow.breakpointNote ?? flow.error ?? "",
            "originalRequest": message(method: flow.method, url: flow.urlString, headers: flow.requestOriginal.headers, body: flow.requestOriginal.body, status: nil),
            "originalResponse": response(flow.responseOriginal),
        ]
        return record
    }

    private static func response(_ message: HTTPMessage?) -> [String: Any] {
        guard let message else {
            return [
                "status": 0,
                "statusText": "",
                "httpVersion": "HTTP/1.1",
                "headers": [],
                "content": ["size": 0, "mimeType": "", "text": ""],
                "redirectURL": "",
                "headersSize": -1,
                "bodySize": 0,
            ]
        }
        let mime = message.value("Content-Type") ?? ""
        var content: [String: Any] = ["size": message.body.count, "mimeType": mime]
        if let text = String(data: message.body, encoding: .utf8) {
            content["text"] = text
        } else {
            content["text"] = message.body.base64EncodedString()
            content["encoding"] = "base64"
        }
        return [
            "status": message.status ?? 0,
            "statusText": HTTPCodec.reason(message.status ?? 0),
            "httpVersion": "HTTP/1.1",
            "headers": message.headers.map { ["name": $0.name, "value": $0.value] },
            "content": content,
            "redirectURL": message.value("Location") ?? "",
            "headersSize": -1,
            "bodySize": message.body.count,
        ]
    }

    private static func message(method: String, url: String, headers: [Header], body: Data, status: Int?) -> [String: Any] {
        var record: [String: Any] = [
            "method": method,
            "url": url,
            "httpVersion": "HTTP/1.1",
            "headers": headers.map { ["name": $0.name, "value": $0.value] },
            "queryString": Inspect.query(URLComponents(string: url).map { ($0.percentEncodedPath.isEmpty ? "/" : $0.percentEncodedPath) + ($0.percentEncodedQuery.map { "?" + $0 } ?? "") } ?? "").map { ["name": $0.name, "value": $0.value] },
            "cookies": [],
            "headersSize": -1,
            "bodySize": body.count,
        ]
        if !body.isEmpty {
            let mime = headers.first { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }?.value ?? ""
            if let text = String(data: body, encoding: .utf8) {
                record["postData"] = ["mimeType": mime, "text": text]
            } else {
                record["postData"] = ["mimeType": mime, "text": body.base64EncodedString(), "_encoding": "base64"]
            }
        }
        _ = status
        return record
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func time(_ flow: Flow) -> Int {
        guard let endedAt = flow.endedAt else { return 0 }
        return Int((endedAt.timeIntervalSince(flow.startedAt) * 1000).rounded())
    }

    public enum ImportError: LocalizedError {
        case notHAR
        public var errorDescription: String? { "这不是有效的 HAR 文件。" }
    }

    /// Reads a HAR 1.2 log (from Flowkit, browsers or other proxies).
    public static func `import`(data: Data) throws -> [Flow] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let log = root["log"] as? [String: Any],
              let entries = log["entries"] as? [[String: Any]] else { throw ImportError.notHAR }
        return entries.compactMap(flow(from:))
    }

    private static func flow(from entry: [String: Any]) -> Flow? {
        guard let request = entry["request"] as? [String: Any],
              let urlText = request["url"] as? String,
              let url = URLComponents(string: urlText),
              let host = url.host else { return nil }
        let method = (request["method"] as? String ?? "GET").uppercased()
        let scheme = url.scheme?.lowercased() ?? "https"
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        var path = url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath
        if let query = url.percentEncodedQuery { path += "?" + query }
        let started = parseDate(entry["startedDateTime"] as? String) ?? Date()
        let total = (entry["time"] as? Double) ?? Double(entry["time"] as? Int ?? 0)
        let requestMessage = HTTPMessage(headers: headers(request["headers"]), body: postData(request["postData"]))
        let responseValue = (entry["response"] as? [String: Any]).flatMap { Self.responseMessage($0) }
        var flow = Flow(
            method: method,
            scheme: scheme,
            host: host,
            port: port,
            path: path,
            phase: responseValue == nil ? .failed : .complete,
            requestOriginal: requestMessage,
            requestFinal: requestMessage,
            responseOriginal: responseValue,
            responseFinal: responseValue
        )
        flow.startedAt = started
        flow.endedAt = started.addingTimeInterval(max(0, total) / 1000)
        if let timings = entry["timings"] as? [String: Any] {
            func ms(_ key: String) -> Double { max(0, (timings[key] as? Double) ?? Double(timings[key] as? Int ?? 0)) }
            flow.timing = FlowTiming(connectMs: ms("connect") + ms("ssl"), waitMs: ms("wait"), receiveMs: ms("receive"))
        }
        if let extra = entry["_flowkit"] as? [String: Any] {
            if let id = (extra["id"] as? String).flatMap(UUID.init(uuidString:)) { flow.id = id }
            flow.rewritten = extra["rewritten"] as? Bool ?? false
            if let phase = (extra["phase"] as? String).flatMap(FlowPhase.init(rawValue:)), phase != .waitingBreakpoint, phase != .active {
                flow.phase = phase
            }
            if let original = extra["originalRequest"] as? [String: Any] {
                flow.requestOriginal = HTTPMessage(headers: headers(original["headers"]), body: postData(original["postData"]))
            }
            if let original = extra["originalResponse"] as? [String: Any], let message = responseMessage(original) {
                flow.responseOriginal = message
            }
            if let note = extra["note"] as? String, !note.isEmpty { flow.breakpointNote = note }
        }
        return flow
    }

    private static func responseMessage(_ response: [String: Any]) -> HTTPMessage? {
        let status = (response["status"] as? Int) ?? Int(response["status"] as? Double ?? 0)
        guard status > 0 else { return nil }
        var body = Data()
        if let content = response["content"] as? [String: Any], let text = content["text"] as? String {
            if (content["encoding"] as? String)?.lowercased() == "base64" {
                body = Data(base64Encoded: text) ?? Data(text.utf8)
            } else {
                body = Data(text.utf8)
            }
        }
        var fields = headers(response["headers"])
        // HAR bodies are stored decoded; drop encodings so the viewer does not try to inflate them.
        fields.removeAll { $0.name.caseInsensitiveCompare("Content-Encoding") == .orderedSame }
        return HTTPMessage(status: status, headers: fields, body: body)
    }

    private static func headers(_ value: Any?) -> [Header] {
        (value as? [[String: Any]] ?? []).compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            return Header(name: name, value: item["value"] as? String ?? "")
        }
    }

    private static func postData(_ value: Any?) -> Data {
        guard let post = value as? [String: Any], let text = post["text"] as? String else { return Data() }
        if (post["_encoding"] as? String) == "base64" || (post["encoding"] as? String) == "base64" {
            return Data(base64Encoded: text) ?? Data(text.utf8)
        }
        return Data(text.utf8)
    }

    private static func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
