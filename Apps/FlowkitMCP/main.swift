import FlowCore
import Foundation

// MARK: - Flowkit Native Stdio MCP Server (Compatible with Antigravity, Claude Code, Codex)

final class FlowkitMCPServer {
    private let serverName = "flowkit"
    private let serverVersion = "1.0.0"

    private lazy var bridgeSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:] // Never loop back through system proxy!
        return URLSession(configuration: config)
    }()

    private let serverInstructions = """
    Flowkit is a local macOS/iOS/Android HTTP(S) debugging proxy & Quantumult X rule workbench (comparable to Charles, Proxyman, and Chrome DevTools Local Overrides) for inspecting and debugging network traffic on devices authorized by the user.
    Preferred workflow when helping a user with HTTP header/request/response debugging (such as CORS headers, Cache-Control, CSP, custom debug headers, error status simulation, API mocking), ad/tracker filtering, domain routing, or user-owned check-in automation:
    1. If the user names a recording (or just finished one), call `flowkit_get_recording_brief` FIRST: one call returns ranked candidate endpoints with request/response headers, parameter names, redacted values, cookie key names, and hints. Do not list every domain or search every flow before that.
    2. Only when there is no recording yet: call `flowkit_get_status`, then `flowkit_start_recording` and ask the user to reproduce the actions; `flowkit_stop_recording` returns the same brief.
    3. Call `flowkit_inspect_flow` for at most the 1-2 most likely flows (keep `redacted: true`). Use `flowkit_list_domains` / `flowkit_search_flows` / `flowkit_probe_domains` only when the brief is not enough.
    4. For local Mac/phone HTTP debugging (modifying request/response headers like Access-Control-Allow-Origin, Cache-Control, X-Debug-*, URL query params, HTTP status codes, or local mock responses), prefer `flowkit_save_rewrite_rule` directly (no JS script needed; takes effect immediately in Flowkit's proxy and stays visually editable in Flowkit's Rules workspace).
    5. When the user wants a Quantumult X rule bundle (filters, header/body rewrites, or JS scripts), use `request-header` / `response-header` / `script-response-header` / `script-request-header` / `response-body` / `script-response-body`. Test any JS script once with `flowkit_test_qx_script` (sandbox globals: $request, $response, $prefs, $notify, $task.fetch, $done, console.log), then save via `flowkit_save_qx_bundle`, enable live trial via `flowkit_set_trial_mode`, and export via `flowkit_export_qx_bundle` when confirmed.
    6. Security & ethics: NEVER hardcode personal Cookies, Authorization headers, or tokens in scripts (always use `$prefs.setValueForKey` / `$prefs.valueForKey`), NEVER modify Quantumult X `.conf` files directly, and NEVER generate rules or scripts designed to forge credentials or bypass authentication, paywalls, or cryptographic signatures. If an endpoint carries a signature parameter whose algorithm cannot be derived from captured traffic, stop and inform the user. If the user asks for routing-only without ad-blocking, pass `exclude_ads_and_trackers: true` to `flowkit_list_domains` and omit `reject` rules.
    """

    func run() {
        while let rawLine = readLine(strippingNewline: true) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                writeResponse([
                    "jsonrpc": "2.0",
                    "id": NSNull(),
                    "error": ["code": -32700, "message": "Parse error: invalid JSON"],
                ])
                continue
            }

            let method = object["method"] as? String ?? ""
            let id = object["id"]
            let params = object["params"] as? [String: Any] ?? [:]

            // Notifications (no id) must not receive a JSON-RPC response
            if id == nil {
                if method == "notifications/cancelled" || method == "notifications/initialized" {
                    continue
                }
                continue
            }

            let response = handleRequest(id: id!, method: method, params: params)
            writeResponse(response)
        }
    }

    private func handleRequest(id: Any, method: String, params: [String: Any]) -> [String: Any] {
        switch method {
        case "initialize":
            let requestedVersion = (params["protocolVersion"] as? String) ?? "2024-11-05"
            let supported = ["2025-03-26", "2024-11-05"]
            let negotiated = supported.contains(requestedVersion) ? requestedVersion : "2024-11-05"
            return ok(id: id, result: [
                "protocolVersion": negotiated,
                "capabilities": [
                    "tools": ["listChanged": false],
                    "prompts": ["listChanged": false],
                ],
                "serverInfo": [
                    "name": serverName,
                    "version": serverVersion,
                ],
                "instructions": serverInstructions,
            ])

        case "ping":
            return ok(id: id, result: [:])

        case "tools/list":
            return ok(id: id, result: ["tools": toolDefinitions()])

        case "tools/call":
            guard let name = params["name"] as? String else {
                return err(id: id, code: -32602, message: "Missing tool name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            return ok(id: id, result: callTool(name: name, arguments: args))

        case "prompts/list":
            return ok(id: id, result: ["prompts": promptDefinitions()])

        case "prompts/get":
            guard let name = params["name"] as? String else {
                return err(id: id, code: -32602, message: "Missing prompt name")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            if let promptResult = getPrompt(name: name, arguments: args) {
                return ok(id: id, result: promptResult)
            }
            return err(id: id, code: -32602, message: "Unknown prompt: \(name)")

        case "resources/list":
            return ok(id: id, result: ["resources": []])

        default:
            return err(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    // MARK: - Tool Dispatch

    private func callTool(name: String, arguments: [String: Any]) -> [String: Any] {
        // Offline-capable quick check for script testing without requiring a captured flow
        if name == "flowkit_test_qx_script", (arguments["flow_id"] as? String)?.isEmpty ?? true {
            return runOfflineScriptTest(arguments: arguments)
        }

        guard let bridge = MCPBridgeInfo.load() else {
            if name == "flowkit_get_status" {
                let offline: [String: Any] = [
                    "appRunning": false,
                    "iCloudQXScriptsAvailable": QXExporter.isICloudScriptsAvailable(),
                    "iCloudQXScriptsPath": QXExporter.defaultICloudScriptsURL.path,
                    "hint": "Flowkit.app 尚未运行。请先在 Mac 上打开 /Applications/Flowkit.app，然后重试。",
                ]
                return toolTextResult(jsonObject: offline, isError: false)
            }
            return toolTextResult(
                text: "Flowkit.app 当前未运行，无法执行 \(name)。请先在 Mac 上打开 /Applications/Flowkit.app 后重试。",
                isError: true
            )
        }

        let response = callBridge(bridge: bridge, route: "/api/\(name)", payload: arguments)
        switch response {
        case .success(let data):
            if let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let isOk = parsed["ok"] as? Bool {
                if !isOk {
                    let message = (parsed["error"] as? String) ?? "Flowkit 返回错误"
                    return toolTextResult(text: message, isError: true)
                }
                if let payload = parsed["data"] {
                    return toolTextResult(jsonObject: payload, isError: false)
                }
                return toolTextResult(jsonObject: parsed, isError: false)
            }
            let text = String(data: data, encoding: .utf8) ?? "{}"
            return toolTextResult(text: text, isError: false)
        case .failure(let error):
            if name == "flowkit_get_status" {
                let offline: [String: Any] = [
                    "appRunning": false,
                    "error": error.localizedDescription,
                    "iCloudQXScriptsAvailable": QXExporter.isICloudScriptsAvailable(),
                    "hint": "无法连接到运行中的 Flowkit.app（可能已关闭）。请重新打开 /Applications/Flowkit.app。",
                ]
                return toolTextResult(jsonObject: offline, isError: false)
            }
            return toolTextResult(
                text: "无法连接到运行中的 Flowkit.app：\(error.localizedDescription)。请确认 /Applications/Flowkit.app 已打开。",
                isError: true
            )
        }
    }

    private func runOfflineScriptTest(arguments: [String: Any]) -> [String: Any] {
        let script = (arguments["script_content"] as? String) ?? ""
        let phaseRaw = (arguments["phase"] as? String) ?? QXScriptPhase.responseBody.rawValue
        let phase = QXScriptPhase(rawValue: phaseRaw) ?? .responseBody
        let url = (arguments["sample_url"] as? String) ?? "https://api.example.com/v1/demo"
        let method = (arguments["sample_method"] as? String) ?? "GET"
        let respBody = (arguments["sample_response_body"] as? String) ?? "{}"
        let reqBody = (arguments["sample_request_body"] as? String) ?? ""
        let respStatus = (arguments["sample_response_status"] as? Int) ?? 200
        let reqHeaders = parseSampleHeaders(arguments["sample_request_headers"])
        let parsedRespHeaders = parseSampleHeaders(arguments["sample_response_headers"])
        let respHeaders = parsedRespHeaders.isEmpty
            ? [Header(name: "Content-Type", value: "application/json")]
            : parsedRespHeaders

        let result = QXScriptEngine.run(
            script: script,
            phase: phase,
            url: url,
            method: method,
            requestHeaders: reqHeaders,
            requestBody: reqBody,
            responseStatus: respStatus,
            responseHeaders: respHeaders,
            responseBody: respBody,
            mockFetchBody: (arguments["mock_fetch_body"] as? String) ?? respBody
        )
        let secretIssues = TrafficRedactor.scanScriptForHardcodedSecrets(script)
        let dict: [String: Any] = [
            "ok": result.ok,
            "error": result.error as Any,
            "doneCalled": result.doneCalled,
            "modifiedBody": result.modifiedBody as Any,
            "modifiedHeaders": result.modifiedHeaders?.map { ["name": $0.name, "value": $0.value] } as Any,
            "modifiedStatus": result.modifiedStatus as Any,
            "consoleLogs": result.consoleLogs,
            "notifications": result.notifications.map { ["title": $0.title, "subtitle": $0.subtitle, "message": $0.message] },
            "prefsWrites": result.prefsWrites,
            "fetchCalls": (result.fetchCalls ?? []).map { ["url": $0.url, "method": $0.method, "headerNames": $0.headerNames, "bodyLength": $0.bodyLength] },
            "durationMs": Int(result.durationMs.rounded()),
            "securityWarnings": secretIssues,
        ]
        return toolTextResult(jsonObject: dict, isError: !result.ok)
    }

    private func parseSampleHeaders(_ raw: Any?) -> [Header] {
        if let map = raw as? [String: String] {
            return map.keys.sorted().map { Header(name: $0, value: map[$0] ?? "") }
        }
        if let list = raw as? [[String: Any]] {
            return list.compactMap { item in
                guard let name = item["name"] as? String, !name.isEmpty else { return nil }
                let value = (item["value"] as? String) ?? "\(item["value"] ?? "")"
                return Header(name: name, value: value)
            }
        }
        return []
    }

    private func callBridge(bridge: MCPBridgeInfo, route: String, payload: [String: Any]) -> Result<Data, Error> {
        guard let url = URL(string: "http://\(bridge.host):\(bridge.port)\(route)") else {
            return .failure(NSError(domain: "FlowkitMCP", code: 1, userInfo: [NSLocalizedDescriptionKey: "无效控制地址"]))
        }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("Bearer \(bridge.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)

        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<Data, Error> = .failure(NSError(domain: "FlowkitMCP", code: 2, userInfo: [NSLocalizedDescriptionKey: "请求超时"]))

        bridgeSession.dataTask(with: request) { data, response, error in
            if let error {
                outcome = .failure(error)
            } else if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                outcome = .failure(NSError(domain: "FlowkitMCP", code: 401, userInfo: [NSLocalizedDescriptionKey: "本地安全令牌已失效，请重启 Flowkit.app 后重试"]))
            } else {
                outcome = .success(data ?? Data())
            }
            semaphore.signal()
        }.resume()

        _ = semaphore.wait(timeout: .now() + 26)
        return outcome
    }

    // MARK: - MCP JSON-RPC Helpers

    private func ok(id: Any, result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private func err(id: Any, code: Int, message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    private func toolTextResult(text: String, isError: Bool) -> [String: Any] {
        [
            "content": [["type": "text", "text": text]],
            "isError": isError,
        ]
    }

    private func toolTextResult(jsonObject: Any, isError: Bool) -> [String: Any] {
        let text: String
        if JSONSerialization.isValidJSONObject(jsonObject),
           let data = try? JSONSerialization.data(withJSONObject: CompactJSON.prune(jsonObject), options: [.sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: data, encoding: .utf8) {
            text = s
        } else {
            text = "\(jsonObject)"
        }
        return toolTextResult(text: text, isError: isError)
    }

    private func writeResponse(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]),
              var text = String(data: data, encoding: .utf8) else { return }
        text.append("\n")
        FileHandle.standardOutput.write(Data(text.utf8))
        fflush(stdout)
    }

    // MARK: - Tool Schemas (15 Tools)

    private func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "flowkit_get_status",
                "description": "获取 Flowkit 当前运行状态：代理端口、是否允许手机连、已配对与活跃手机、电脑 VPN 共享状态、HTTPS 证书信任状态、当前录制任务、已保存 QX 规则包与 iCloud Scripts 目录状态。",
                "inputSchema": [
                    "type": "object",
                    "properties": [:] as [String: Any],
                ],
            ],
            [
                "name": "flowkit_get_recording_brief",
                "description": "【先调用这个】一次拿到某次录制的分析要点：按目标（签到/去广告/分流/改包）排好序的候选接口（方法、路径、出现次数、参数名与脱敏示例值、Cookie 键名、单行响应预览、flow_id），以及签名参数、时间戳等线索。不用再列全部域名或搜索全部请求。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "recording_id": ["type": "string", "description": "录制批次 UUID；不传则用最近一次录制"],
                    ],
                ],
            ],
            [
                "name": "flowkit_start_recording",
                "description": "开始一个新的场景录制批次（用于隔离某一个 App 的去广告/分流/改包/签到操作流量）。若代理未启动可自动启动且不破坏电脑 Quantumult X。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string", "description": "任务名称，如“小红书去广告”或“B站自动签到”"],
                        "app_name": ["type": "string", "description": "可选：目标 App 名称，如“什么值得买”"],
                        "goal": ["type": "string", "enum": ["adblock", "routing", "rewrite", "checkin", "general"], "description": "录制目标"],
                        "auto_start_proxy": ["type": "boolean", "description": "若代理未开启是否自动开启（默认 true，不接管 Mac 系统代理，专供手机连接）"],
                        "clear_previous": ["type": "boolean", "description": "是否清空之前的历史抓包（默认 false，推荐用录制时间窗隔离）"],
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "name": "flowkit_stop_recording",
                "description": "停止当前场景录制，并返回和 flowkit_get_recording_brief 相同的分析要点（候选接口、参数、签名线索）。",
                "inputSchema": [
                    "type": "object",
                    "properties": [:] as [String: Any],
                ],
            ],
            [
                "name": "flowkit_list_domains",
                "description": "按域名聚合查看抓包画像（请求数、主域名、状态码、错误率、平均耗时、Top 路径及自动标签 likelyAd/likelyTracker/likelyDirectCN/likelyProxy/likelyCheckin）。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "recording_id": ["type": "string", "description": "可选：只看指定录制批次的 UUID"],
                        "only_suspicious_ads": ["type": "boolean", "description": "可选：仅看疑似广告/埋点域名"],
                        "exclude_ads_and_trackers": ["type": "boolean", "description": "可选：排除疑似广告与统计埋点域名（默认 false；用户明确说不要广告时传 true）"],
                        "only_errors": ["type": "boolean", "description": "可选：仅看出现失败或 4xx/5xx 的域名"],
                        "limit": ["type": "integer", "description": "返回最大域名数（默认 30）"],
                    ],
                ],
            ],
            [
                "name": "flowkit_probe_domains",
                "description": "并发实测最多 20 个域名的 DNS 解析（含 Fake-IP 检测）与 TCP 443 连通性及延迟（内置异步超时保护与结果缓存）。优先采纳 flowkit_get_recording_brief 中的 suggestedPolicy，仅对归属不明的陌生域名调用此工具补测。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "domains": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "待探测的域名列表（最多 20 个）",
                        ],
                    ],
                    "required": ["domains"],
                ],
            ],
            [
                "name": "flowkit_search_flows",
                "description": "按条件搜索抓包记录，返回轻量摘要列表（不含大正文），用于快速定位具体的广告/签到/目标 JSON 接口 flow_id。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "recording_id": ["type": "string", "description": "可选：限定录制批次 UUID"],
                        "host": ["type": "string", "description": "可选：域名包含关键字"],
                        "path_contains": ["type": "string", "description": "可选：路径包含关键字"],
                        "method": ["type": "string", "description": "可选：HTTP 方法，如 GET / POST"],
                        "content_type": ["type": "string", "description": "可选：响应类型包含，如 json"],
                        "status_prefix": ["type": "string", "description": "可选：状态码开头，如 200 / 4 / 5"],
                        "body_contains": ["type": "string", "description": "可选：响应正文包含关键字"],
                        "only_json": ["type": "boolean", "description": "可选：仅返回 JSON 接口"],
                        "limit": ["type": "integer", "description": "返回最大条数（默认 20）"],
                    ],
                ],
            ],
            [
                "name": "flowkit_inspect_flow",
                "description": "查看单条抓包的请求头、Query、请求体与响应正文。默认开启自动脱敏（隐藏 Cookie/Authorization/Token/手机号，但保留键名和 JSON 结构）。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "flow_id": ["type": "string", "description": "目标流量的 UUID"],
                        "redacted": ["type": "boolean", "description": "是否自动脱敏敏感凭证（默认 true，强烈建议保持 true）"],
                        "max_body_chars": ["type": "integer", "description": "请求/响应正文最大返回字符数（默认 3000；HTML 页面默认只给前 500 字，需要更多时显式调大）"],
                    ],
                    "required": ["flow_id"],
                ],
            ],
            [
                "name": "flowkit_test_qx_script",
                "description": "使用 Flowkit 内置 JavaScriptCore 沙盒试跑 Quantumult X JS 脚本（支持 script-response-header / script-response-body / script-request-header / script-request-body），校验语法、modifiedHeaders/modifiedBody/modifiedStatus 输出与是否存在硬编码凭证。沙盒提供 $request、$response、$prefs、$notify、$task.fetch、$done、console.log。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "script_content": ["type": "string", "description": "完整的 Quantumult X JS 脚本代码"],
                        "phase": ["type": "string", "enum": ["script-response-body", "script-response-header", "script-request-header", "script-request-body"], "description": "脚本执行阶段"],
                        "flow_id": ["type": "string", "description": "可选：用指定真实抓包记录试跑（推荐）"],
                        "sample_url": ["type": "string", "description": "无 flow_id 时的测试 URL"],
                        "sample_method": ["type": "string", "description": "无 flow_id 时的 HTTP 方法（默认 GET）"],
                        "sample_request_headers": ["type": "object", "description": "无 flow_id 时的模拟请求头键值对"],
                        "sample_request_body": ["type": "string", "description": "无 flow_id 时的模拟请求正文"],
                        "sample_response_status": ["type": "integer", "description": "无 flow_id 时的模拟响应状态码（默认 200）"],
                        "sample_response_headers": ["type": "object", "description": "无 flow_id 时的模拟响应头键值对"],
                        "sample_response_body": ["type": "string", "description": "无 flow_id 时的模拟响应正文"],
                        "mock_fetch_body": ["type": "string", "description": "可选：$task.fetch 返回的响应正文（默认用 flow_id 那条抓包的响应）"],
                    ],
                    "required": ["script_content", "phase"],
                ],
            ],
            [
                "name": "flowkit_save_qx_bundle",
                "description": "保存或更新一套 Quantumult X 规则包（分流 filters / 重写 rewrites 含 request-header、response-header、script-response-header 等 / hostname / JS scripts / 定时签到 tasks），自动校验正则、JS 语法与安全护栏，并实时同步展示在 Flowkit Mac 界面。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "可选：更新已有规则包时传入 UUID"],
                        "name": ["type": "string", "description": "规则包名称，如“本地接口 CORS 调试”或“去广告规则”"],
                        "category": ["type": "string", "enum": ["adblock", "routing", "rewrite", "checkin", "mixed"]],
                        "summary": ["type": "string", "description": "简明中文说明"],
                        "filters": [
                            "type": "array",
                            "description": "Quantumult X 分流规则列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "matchType": ["type": "string", "enum": ["host", "host-suffix", "host-keyword", "ip-cidr"]],
                                    "pattern": ["type": "string"],
                                    "policy": ["type": "string", "enum": ["reject", "proxy", "direct"]],
                                    "customPolicy": ["type": "string"],
                                    "reason": ["type": "string", "description": "大白话理由"],
                                    "enabled": ["type": "boolean"],
                                ],
                                "required": ["matchType", "pattern", "policy"],
                            ],
                        ],
                        "rewrites": [
                            "type": "array",
                            "description": "Quantumult X 重写规则列表（支持正则改头 request-header/response-header 与 JS 改头 script-request-header/script-response-header）",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "urlRegex": ["type": "string"],
                                    "action": ["type": "string", "enum": ["reject", "reject-200", "reject-img", "reject-dict", "reject-array", "request-header", "response-header", "response-body", "script-request-header", "script-request-body", "script-response-header", "script-response-body", "302"]],
                                    "scriptFilename": ["type": "string"],
                                    "replacementRegex": ["type": "string"],
                                    "replacementValue": ["type": "string"],
                                    "reason": ["type": "string"],
                                    "enabled": ["type": "boolean"],
                                ],
                                "required": ["urlRegex", "action"],
                            ],
                        ],
                        "hostnames": ["type": "array", "items": ["type": "string"], "description": "需要 MITM 解密的 hostname（系统也会自动从 urlRegex 提取补充）"],
                        "scripts": [
                            "type": "array",
                            "description": "配套 JS 脚本文件（自动规范为 flowkit_*.js，严禁硬编码 Cookie/Token）",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "filename": ["type": "string"],
                                    "kind": ["type": "string", "enum": ["responseRewrite", "responseHeaderRewrite", "requestRewrite", "requestHeaderCapture", "checkinTask"]],
                                    "content": ["type": "string"],
                                    "description": ["type": "string"],
                                ],
                                "required": ["filename", "content"],
                            ],
                        ],
                        "tasks": [
                            "type": "array",
                            "description": "Quantumult X 定时签到任务 ([task_local])",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "cron": ["type": "string", "description": "5 段标准 Cron，如 0 8 * * *"],
                                    "scriptFilename": ["type": "string"],
                                    "tag": ["type": "string"],
                                    "imgURL": ["type": "string"],
                                    "enabled": ["type": "boolean"],
                                ],
                                "required": ["cron", "scriptFilename", "tag"],
                            ],
                        ],
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "name": "flowkit_set_trial_mode",
                "description": "在 Flowkit 本地代理上立即开启或关闭某套规则包的「本地试跑」模式（实时拦截/改包），让用户无需先改 Quantumult X 就能在手机上刷新验证效果。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "bundle_id": ["type": "string", "description": "规则包 UUID"],
                        "enabled": ["type": "boolean", "description": "true 开启实时试跑，false 关闭并撤回"],
                    ],
                    "required": ["bundle_id", "enabled"],
                ],
            ],
            [
                "name": "flowkit_list_qx_bundles",
                "description": "列出 Flowkit 中已保存的所有 Quantumult X 规则包（含试跑状态、实时命中次数与导出状态）。",
                "inputSchema": [
                    "type": "object",
                    "properties": [:] as [String: Any],
                ],
            ],
            [
                "name": "flowkit_export_qx_bundle",
                "description": "将规则包导出到 Quantumult X：安全写入 flowkit_*.js 到 QX iCloud Scripts（不碰 .conf 主配置），按策略拆分生成带离线缓存（update-interval=-1）的一键 quantumult-x:// 链接与手机直开链接 mobileImportURL（iPhone 扫码/打开即自动跳转圈 X 添加）。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "bundle_id": ["type": "string", "description": "规则包 UUID"],
                        "write_icloud_scripts": ["type": "boolean", "description": "是否自动写入 QX iCloud Scripts 目录（默认 true）"],
                        "proxy_policy": ["type": "string", "description": "可选：自定义代理策略组名（默认读取 Flowkit 设定）"],
                        "direct_policy": ["type": "string", "description": "可选：自定义直连策略名"],
                        "reject_policy": ["type": "string", "description": "可选：自定义拦截策略名"],
                    ],
                    "required": ["bundle_id"],
                ],
            ],
            [
                "name": "flowkit_list_rewrite_rules",
                "description": "列出 Flowkit 本机调试代理中的原生改包规则（重写请求/响应头、URL 参数、状态码、正文替换、Map Local、Map Remote、断点），用于查看当前已生效的本地 HTTP 调试配置。",
                "inputSchema": [
                    "type": "object",
                    "properties": [:] as [String: Any],
                ],
            ],
            [
                "name": "flowkit_save_rewrite_rule",
                "description": "直接在本机 Flowkit 调试代理中新建或更新一条原生改包规则（无需写 JS 脚本）：支持修改/删除请求头、响应头（如 CORS、Cache-Control、自定义调试头）、URL 参数、HTTP 状态码、请求/响应正文替换、Map Local 本地 Mock 或 Map Remote 转发，并同步到「改包规则」界面。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "可选：更新已有规则时传入 UUID"],
                        "name": ["type": "string", "description": "规则名称，如“本地接口加 CORS 响应头”"],
                        "kind": ["type": "string", "enum": ["rewrite", "mapLocal", "mapRemote", "breakpoint"], "description": "规则类型（默认 rewrite）"],
                        "enabled": ["type": "boolean", "description": "是否启用（默认 true）"],
                        "method": ["type": "string", "description": "可选：限定 HTTP 方法，如 GET / POST"],
                        "hostPattern": ["type": "string", "description": "主机匹配（支持通配符 *.example.com，useRegex=true 时为正则）"],
                        "pathPattern": ["type": "string", "description": "路径匹配（支持通配符 /api/*，useRegex=true 时为正则）"],
                        "useRegex": ["type": "boolean", "description": "是否使用正则表达式匹配（默认 false）"],
                        "statusMatch": ["type": "string", "description": "可选：仅处理匹配状态码的响应，如 200 或 4xx"],
                        "statusOverride": ["type": "integer", "description": "可选：覆盖响应状态码，如 200 / 500"],
                        "requestHeaderSet": [
                            "type": "array",
                            "description": "要新增或覆盖的请求头列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "name": ["type": "string"],
                                    "value": ["type": "string"],
                                ],
                                "required": ["name", "value"],
                            ],
                        ],
                        "requestHeaderRemove": ["type": "array", "items": ["type": "string"], "description": "要删除的请求头名称列表"],
                        "queryParamSet": [
                            "type": "array",
                            "description": "要新增或覆盖的 URL 查询参数列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "name": ["type": "string"],
                                    "value": ["type": "string"],
                                ],
                                "required": ["name", "value"],
                            ],
                        ],
                        "queryParamRemove": ["type": "array", "items": ["type": "string"], "description": "要删除的 URL 查询参数名列表"],
                        "requestBody": ["type": "string", "description": "可选：整段替换请求正文"],
                        "requestContentType": ["type": "string", "description": "可选：替换请求正文时的 Content-Type"],
                        "requestBodyReplacements": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "find": ["type": "string"],
                                    "replace": ["type": "string"],
                                    "regex": ["type": "boolean"],
                                ],
                                "required": ["find", "replace"],
                            ],
                        ],
                        "responseHeaderSet": [
                            "type": "array",
                            "description": "要新增或覆盖的响应头列表（如 Access-Control-Allow-Origin、Cache-Control）",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "name": ["type": "string"],
                                    "value": ["type": "string"],
                                ],
                                "required": ["name", "value"],
                            ],
                        ],
                        "responseHeaderRemove": ["type": "array", "items": ["type": "string"], "description": "要删除的响应头名称列表（如 ETag、X-Frame-Options）"],
                        "responseBody": ["type": "string", "description": "可选：整段替换响应正文（或作为 mapLocal 响应内容）"],
                        "responseContentType": ["type": "string", "description": "可选：响应 Content-Type"],
                        "responseBodyReplacements": [
                            "type": "array",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "find": ["type": "string"],
                                    "replace": ["type": "string"],
                                    "regex": ["type": "boolean"],
                                ],
                                "required": ["find", "replace"],
                            ],
                        ],
                        "remoteScheme": ["type": "string", "description": "mapRemote 目标协议，如 http / https"],
                        "remoteHost": ["type": "string", "description": "mapRemote 目标主机，如 127.0.0.1"],
                        "remotePort": ["type": "integer", "description": "mapRemote 目标端口，如 3000"],
                        "remotePath": ["type": "string", "description": "mapRemote 目标路径前缀"],
                        "breakOnRequest": ["type": "boolean", "description": "是否在请求处断点暂停"],
                        "breakOnResponse": ["type": "boolean", "description": "是否在响应处断点暂停"],
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "name": "flowkit_delete_rewrite_rule",
                "description": "按 rule_id 删除一条 Flowkit 本机原生改包规则。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "rule_id": ["type": "string", "description": "待删除规则的 UUID"],
                    ],
                    "required": ["rule_id"],
                ],
            ],
        ]
    }

    // MARK: - MCP Prompts (4 Built-in Non-Technical SOPs)

    private func promptDefinitions() -> [[String: Any]] {
        [
            [
                "name": "adblock_workflow",
                "description": "帮不懂技术的用户自动给指定 App 去广告（录制 → 揪出广告域名和接口 → 本地试跑验证 → 一键导入 Quantumult X）",
                "arguments": [
                    ["name": "app_name", "description": "目标 App 名称，如“小红书”", "required": false],
                ],
            ],
            [
                "name": "routing_workflow",
                "description": "自动识别刚抓到的域名哪些该走代理、哪些直连、哪些拦截，生成带白话理由的 Quantumult X 分流规则",
                "arguments": [
                    ["name": "app_name", "description": "目标 App 或场景名", "required": false],
                ],
            ],
            [
                "name": "rewrite_workflow",
                "description": "在本机调试代理修改目标接口的请求头、响应头（如 CORS/Cache-Control/自定义 Header）、参数、状态码或正文，也可按需试跑并导出为 Quantumult X 重写规则",
                "arguments": [
                    ["name": "goal", "description": "想实现的调试或改写目标", "required": false],
                ],
            ],
            [
                "name": "checkin_workflow",
                "description": "从一次手动签到抓包中自动生成 Quantumult X 配套脚本（$prefs 自动捕获 Cookie + 定时签到任务），绝不硬编码明文凭证",
                "arguments": [
                    ["name": "app_name", "description": "签到 App 名称", "required": false],
                ],
            ],
        ]
    }

    private func getPrompt(name: String, arguments: [String: Any]) -> [String: Any]? {
        let app = arguments["app_name"] as? String
        let goalText = arguments["goal"] as? String
        let text: String
        switch name {
        case "adblock_workflow":
            text = AssistantPrompt.workflow(goal: .adblock, appName: app, recordingID: nil)
        case "routing_workflow":
            text = AssistantPrompt.workflow(goal: .routing, appName: app, recordingID: nil)
        case "rewrite_workflow":
            text = AssistantPrompt.workflow(goal: .rewrite, appName: app, recordingID: nil, extraGoal: goalText)
        case "checkin_workflow":
            text = AssistantPrompt.workflow(goal: .checkin, appName: app, recordingID: nil)
        default:
            return nil
        }

        return [
            "description": name,
            "messages": [
                [
                    "role": "user",
                    "content": [
                        "type": "text",
                        "text": text,
                    ],
                ],
            ],
        ]
    }
}

FlowkitMCPServer().run()
