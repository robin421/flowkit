import Foundation
import JavaScriptCore

public enum QXScriptPhase: String, Codable, CaseIterable, Hashable, Sendable, Equatable {
    case requestHeader = "script-request-header"
    case requestBody = "script-request-body"
    case responseHeader = "script-response-header"
    case responseBody = "script-response-body"

    public var title: String {
        switch self {
        case .requestHeader: return "请求头脚本"
        case .requestBody: return "请求体脚本"
        case .responseHeader: return "响应头脚本"
        case .responseBody: return "响应体脚本"
        }
    }
}

public struct QXScriptNotification: Codable, Hashable, Sendable, Equatable {
    public var title: String
    public var subtitle: String
    public var message: String

    public init(title: String, subtitle: String, message: String) {
        self.title = title
        self.subtitle = subtitle
        self.message = message
    }
}

/// A `$task.fetch` call a script made in the sandbox. Nothing is sent; this records what would be.
public struct QXFetchCall: Codable, Hashable, Sendable, Equatable {
    public var url: String
    public var method: String
    public var headerNames: [String]
    public var bodyLength: Int

    public init(url: String, method: String, headerNames: [String], bodyLength: Int) {
        self.url = url
        self.method = method
        self.headerNames = headerNames
        self.bodyLength = bodyLength
    }
}

public struct QXScriptRunResult: Codable, Hashable, Sendable, Equatable {
    public var ok: Bool
    public var error: String?
    public var doneCalled: Bool
    public var modifiedBody: String?
    public var modifiedHeaders: [Header]?
    public var modifiedStatus: Int?
    public var consoleLogs: [String]
    public var notifications: [QXScriptNotification]
    public var prefsWrites: [String: String]
    /// `$task.fetch` calls, in order; nil when the script made none.
    public var fetchCalls: [QXFetchCall]?
    public var durationMs: Double

    public init(
        ok: Bool,
        error: String? = nil,
        doneCalled: Bool = false,
        modifiedBody: String? = nil,
        modifiedHeaders: [Header]? = nil,
        modifiedStatus: Int? = nil,
        consoleLogs: [String] = [],
        notifications: [QXScriptNotification] = [],
        prefsWrites: [String: String] = [:],
        fetchCalls: [QXFetchCall]? = nil,
        durationMs: Double = 0
    ) {
        self.ok = ok
        self.error = error
        self.doneCalled = doneCalled
        self.modifiedBody = modifiedBody
        self.modifiedHeaders = modifiedHeaders
        self.modifiedStatus = modifiedStatus
        self.consoleLogs = consoleLogs
        self.notifications = notifications
        self.prefsWrites = prefsWrites
        self.fetchCalls = fetchCalls
        self.durationMs = durationMs
    }
}

/// Lightweight sandboxed Quantumult X JS runtime powered by Apple's built-in JavaScriptCore.
/// Supports $request, $response, $prefs, $notify, $task.fetch (recorded, never sent), console.log, and $done for safe local testing
/// and live Flowkit trial execution before exporting to Quantumult X.
public enum QXScriptEngine {
    /// Checks JavaScript syntax without executing side effects.
    public static func validateSyntax(_ script: String) -> String? {
        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "脚本内容不能为空。" }
        guard let context = JSContext() else { return "无法初始化 JavaScriptCore 引擎。" }
        var syntaxError: String?
        context.exceptionHandler = { _, exception in
            syntaxError = exception?.toString() ?? "未知语法错误"
        }
        let escaped = encodeJSString(script)
        _ = context.evaluateScript("new Function(\(escaped));")
        return syntaxError
    }

    /// Executes a Quantumult X script against a request or response payload in an isolated JSContext.
    public static func run(
        script: String,
        phase: QXScriptPhase,
        url: String,
        method: String,
        requestHeaders: [Header],
        requestBody: String,
        responseStatus: Int? = nil,
        responseHeaders: [Header] = [],
        responseBody: String = "",
        initialPrefs: [String: String] = [:],
        mockFetchStatus: Int = 200,
        mockFetchBody: String = "{}",
        timeoutMs: Int = 500
    ) -> QXScriptRunResult {
        let started = Date()
        let runner = DispatchQueue(label: "dev.flowkit.qx-js", qos: .userInitiated)
        let semaphore = DispatchSemaphore(value: 0)
        var outcome: QXScriptRunResult?

        runner.async {
            outcome = executeSync(
                script: script,
                phase: phase,
                url: url,
                method: method,
                requestHeaders: requestHeaders,
                requestBody: requestBody,
                responseStatus: responseStatus,
                responseHeaders: responseHeaders,
                responseBody: responseBody,
                initialPrefs: initialPrefs,
                mockFetchStatus: mockFetchStatus,
                mockFetchBody: mockFetchBody,
                started: started
            )
            semaphore.signal()
        }

        let waitResult = semaphore.wait(timeout: .now() + .milliseconds(max(100, timeoutMs)))
        if waitResult == .timedOut {
            return QXScriptRunResult(
                ok: false,
                error: "脚本执行超过 \(timeoutMs) ms 已自动中止（请检查是否存在死循环或阻塞等待）。",
                durationMs: Date().timeIntervalSince(started) * 1000
            )
        }
        return outcome ?? QXScriptRunResult(
            ok: false,
            error: "脚本执行未返回结果。",
            durationMs: Date().timeIntervalSince(started) * 1000
        )
    }

    private static func executeSync(
        script: String,
        phase: QXScriptPhase,
        url: String,
        method: String,
        requestHeaders: [Header],
        requestBody: String,
        responseStatus: Int?,
        responseHeaders: [Header],
        responseBody: String,
        initialPrefs: [String: String],
        mockFetchStatus: Int,
        mockFetchBody: String,
        started: Date
    ) -> QXScriptRunResult {
        guard let vm = JSVirtualMachine(), let context = JSContext(virtualMachine: vm) else {
            return QXScriptRunResult(ok: false, error: "无法创建 JS 沙盒环境。")
        }

        var jsError: String?
        var consoleLogs: [String] = []
        var notifications: [QXScriptNotification] = []
        var prefsStore = initialPrefs
        var prefsWrites: [String: String] = [:]
        var doneCalled = false
        var modifiedBody: String?
        var modifiedHeaders: [Header]?
        var modifiedStatus: Int?
        var fetchCalls: [QXFetchCall] = []

        context.exceptionHandler = { _, exception in
            jsError = exception?.toString() ?? "JS 运行异常"
        }

        // $request
        let reqHeadersDict = headersToDict(requestHeaders)
        var requestObject: [String: Any] = [
            "url": url,
            "method": method,
            "headers": reqHeadersDict,
        ]
        if phase != .requestHeader {
            requestObject["body"] = requestBody
        }
        context.setObject(requestObject, forKeyedSubscript: "$request" as NSString)

        // $response
        if phase == .responseBody || phase == .responseHeader {
            let respHeadersDict = headersToDict(responseHeaders)
            let code = responseStatus ?? 200
            var responseObject: [String: Any] = [
                "status": "HTTP/1.1 \(code) OK",
                "statusCode": code,
                "headers": respHeadersDict,
            ]
            if phase == .responseBody {
                responseObject["body"] = responseBody
            }
            context.setObject(responseObject, forKeyedSubscript: "$response" as NSString)
        }

        // $prefs
        let prefsRead: @convention(block) (String) -> Any = { key in
            if let value = prefsStore[key] { return value }
            return JSValue(undefinedIn: context) as Any
        }
        let prefsWrite: @convention(block) (String, String) -> Bool = { value, key in
            prefsStore[key] = value
            prefsWrites[key] = value
            return true
        }
        let prefsRemove: @convention(block) (String) -> Bool = { key in
            prefsStore.removeValue(forKey: key)
            return true
        }
        context.setObject(prefsRead, forKeyedSubscript: "__fk_prefs_read" as NSString)
        context.setObject(prefsWrite, forKeyedSubscript: "__fk_prefs_write" as NSString)
        context.setObject(prefsRemove, forKeyedSubscript: "__fk_prefs_remove" as NSString)

        // $notify
        let notifyBlock: @convention(block) (JSValue, JSValue, JSValue) -> Void = { t, s, m in
            let title = t.isUndefined || t.isNull ? "" : (t.toString() ?? "")
            let subtitle = s.isUndefined || s.isNull ? "" : (s.toString() ?? "")
            let message = m.isUndefined || m.isNull ? "" : (m.toString() ?? "")
            notifications.append(QXScriptNotification(title: title, subtitle: subtitle, message: message))
        }
        context.setObject(notifyBlock, forKeyedSubscript: "$notify" as NSString)

        // console.log / warn / error
        let logBlock: @convention(block) (JSValue) -> Void = { msg in
            let text = msg.isUndefined ? "undefined" : (msg.toString() ?? "")
            if consoleLogs.count < 50 {
                consoleLogs.append(String(text.prefix(1000)))
            }
        }
        context.setObject(logBlock, forKeyedSubscript: "__fk_log" as NSString)

        // $task.fetch: recorded, never sent. Answers with the mock response (by default the captured one).
        let fetchBlock: @convention(block) (String) -> String = { optionsJSON in
            let options = (try? JSONSerialization.jsonObject(with: Data(optionsJSON.utf8))) as? [String: Any] ?? [:]
            let headers = options["headers"] as? [String: Any] ?? [:]
            if fetchCalls.count < 20 {
                fetchCalls.append(QXFetchCall(
                    url: options["url"] as? String ?? "",
                    method: (options["method"] as? String ?? "GET").uppercased(),
                    headerNames: headers.keys.sorted(),
                    bodyLength: (options["body"] as? String ?? "").count
                ))
            }
            let response: [String: Any] = ["statusCode": mockFetchStatus, "headers": [String: String](), "body": mockFetchBody]
            guard let data = try? JSONSerialization.data(withJSONObject: response) else { return "{}" }
            return String(data: data, encoding: .utf8) ?? "{}"
        }
        context.setObject(fetchBlock, forKeyedSubscript: "__fk_fetch" as NSString)

        // $done
        let doneBlock: @convention(block) (JSValue) -> Void = { arg in
            doneCalled = true
            guard !arg.isUndefined && !arg.isNull else { return }
            if arg.isString {
                modifiedBody = arg.toString()
                return
            }
            guard let dict = arg.toDictionary() else { return }
            if let bodyValue = dict["body"] {
                if let str = bodyValue as? String {
                    modifiedBody = str
                } else if JSONSerialization.isValidJSONObject(bodyValue),
                          let data = try? JSONSerialization.data(withJSONObject: bodyValue),
                          let str = String(data: data, encoding: .utf8) {
                    modifiedBody = str
                }
            }
            if let headersMap = dict["headers"] as? [String: Any] {
                modifiedHeaders = headersMap.keys.sorted().map { key in
                    Header(name: key, value: "\(headersMap[key] ?? "")")
                }
            }
            if let statusNum = dict["status"] as? Int {
                modifiedStatus = statusNum
            } else if let statusStr = dict["status"] as? String {
                modifiedStatus = parseStatusLine(statusStr)
            } else if let statusCode = dict["statusCode"] as? Int {
                modifiedStatus = statusCode
            }
        }
        context.setObject(doneBlock, forKeyedSubscript: "$done" as NSString)

        let prelude = """
        var $prefs = {
          valueForKey: function(key) { return __fk_prefs_read(String(key)); },
          setValueForKey: function(val, key) { return __fk_prefs_write(String(val), String(key)); },
          removeValueForKey: function(key) { return __fk_prefs_remove(String(key)); }
        };
        var console = {
          log: function() { __fk_log(Array.prototype.slice.call(arguments).map(function(x){ return typeof x === 'object' ? JSON.stringify(x) : String(x); }).join(' ')); },
          info: function() { console.log.apply(console, arguments); },
          warn: function() { console.log.apply(console, arguments); },
          error: function() { console.log.apply(console, arguments); }
        };
        var $environment = { "qx-version": "1.5.2" };
        var $task = {
          fetch: function(opts) {
            opts = opts || {};
            var req = { url: String(opts.url || ""), method: String(opts.method || "GET"), headers: opts.headers || {}, body: opts.body == null ? "" : String(opts.body) };
            return Promise.resolve(JSON.parse(__fk_fetch(JSON.stringify(req))));
          }
        };
        """
        _ = context.evaluateScript(prelude)
        _ = context.evaluateScript(script)

        let elapsed = Date().timeIntervalSince(started) * 1000
        if let jsError {
            return QXScriptRunResult(
                ok: false,
                error: jsError,
                doneCalled: doneCalled,
                modifiedBody: modifiedBody,
                modifiedHeaders: modifiedHeaders,
                modifiedStatus: modifiedStatus,
                consoleLogs: consoleLogs,
                notifications: notifications,
                prefsWrites: prefsWrites,
                fetchCalls: fetchCalls.isEmpty ? nil : fetchCalls,
                durationMs: elapsed
            )
        }
        return QXScriptRunResult(
            ok: true,
            error: nil,
            doneCalled: doneCalled,
            modifiedBody: modifiedBody,
            modifiedHeaders: modifiedHeaders,
            modifiedStatus: modifiedStatus,
            consoleLogs: consoleLogs,
            notifications: notifications,
            prefsWrites: prefsWrites,
            fetchCalls: fetchCalls.isEmpty ? nil : fetchCalls,
            durationMs: elapsed
        )
    }

    private static func headersToDict(_ headers: [Header]) -> [String: String] {
        var dict: [String: String] = [:]
        for h in headers {
            if let existing = dict[h.name] {
                dict[h.name] = "\(existing), \(h.value)"
            } else {
                dict[h.name] = h.value
            }
        }
        return dict
    }

    private static func parseStatusLine(_ line: String) -> Int? {
        if let exact = Int(line.trimmingCharacters(in: .whitespaces)) { return exact }
        let parts = line.split(separator: " ")
        if parts.count >= 2, let code = Int(parts[1]) { return code }
        return nil
    }

    private static func encodeJSString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: [.withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return String(text.dropFirst().dropLast())
    }
}
