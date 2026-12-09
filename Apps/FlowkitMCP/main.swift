import FlowCore
import Foundation

// MARK: - Flowkit Native Stdio MCP Server (Compatible with Antigravity, Claude Code, Codex)

final class FlowkitMCPServer {
    private let serverName = "flowkit"
    private let serverVersion = "1.0.0"

    private let serverInstructions = """
    Flowkit is a macOS/iPhone HTTP(S) capture proxy & Quantumult X rule workshop designed for non-technical users.
    Preferred workflow when helping a user with ad-blocking, domain routing, request/response rewriting, or auto check-in scripts:
    1. Call `flowkit_get_status` first to verify whether Flowkit proxy, phone connection, and HTTPS CA trust are ready.
    2. Use `flowkit_start_recording` (or ask the user to reproduce actions in their phone app) and then `flowkit_stop_recording` to get a compact domain & JSON digest.
    3. Use `flowkit_list_domains` / `flowkit_probe_domains` / `flowkit_search_flows` before calling `flowkit_inspect_flow` (keep `redacted: true` by default so cookies/tokens are never exposed).
    4. Before saving any Quantumult X JS script, always test it against a captured flow using `flowkit_test_qx_script` and fix any syntax/runtime issues.
    5. Save rules via `flowkit_save_qx_bundle` with clear plain-Chinese `summary` and per-rule `reason`, then enable live sandbox trial via `flowkit_set_trial_mode` so the user can refresh their phone app to verify immediately.
    6. Once verified (or requested), call `flowkit_export_qx_bundle` to safely sync `flowkit_*.js` scripts into Quantumult X iCloud Scripts and produce standard Quantumult X snippets (auto-including `hostname = ...`), a one-tap `quantumult-x://` link (per-policy `force-policy` + `update-interval=-1` offline cache), AND `mobileImportURL` (`http://<MacIP>:<Port>/qx/import/<UUID>`) that the user can open on iPhone Safari/Camera to auto-add directly into Quantumult X.
    7. Security & ethics: NEVER hardcode real Cookies, Authorization headers, or tokens in scripts (always use `$prefs.setValueForKey` / `$prefs.valueForKey`), and NEVER modify Quantumult X `.conf` files directly. If the user explicitly asks for routing-only without ad-blocking, pass `exclude_ads_and_trackers: true` to `flowkit_list_domains` and omit `reject` rules.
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
        let reqHeadersMap = (arguments["sample_request_headers"] as? [String: String]) ?? [:]
        let reqHeaders = reqHeadersMap.map { Header(name: $0.key, value: $0.value) }

        let result = QXScriptEngine.run(
            script: script,
            phase: phase,
            url: url,
            method: method,
            requestHeaders: reqHeaders,
            requestBody: reqBody,
            responseStatus: 200,
            responseHeaders: [Header(name: "Content-Type", value: "application/json")],
            responseBody: respBody
        )
        let secretIssues = TrafficRedactor.scanScriptForHardcodedSecrets(script)
        let dict: [String: Any] = [
            "ok": result.ok,
            "error": result.error as Any,
            "doneCalled": result.doneCalled,
            "modifiedBody": result.modifiedBody as Any,
            "modifiedStatus": result.modifiedStatus as Any,
            "consoleLogs": result.consoleLogs,
            "notifications": result.notifications.map { ["title": $0.title, "subtitle": $0.subtitle, "message": $0.message] },
            "prefsWrites": result.prefsWrites,
            "durationMs": Int(result.durationMs.rounded()),
            "securityWarnings": secretIssues,
        ]
        return toolTextResult(jsonObject: dict, isError: !result.ok)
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

        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:] // Never loop back through system proxy!
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let semaphore = DispatchSemaphore(value: 0)
        var outcome: Result<Data, Error> = .failure(NSError(domain: "FlowkitMCP", code: 2, userInfo: [NSLocalizedDescriptionKey: "请求超时"]))

        session.dataTask(with: request) { data, response, error in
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
           let data = try? JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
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

    // MARK: - Tool Schemas (12 Tools)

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
                "name": "flowkit_start_recording",
                "description": "开始一个新的场景录制批次（用于隔离某一个 App 的去广告/分流/改包/签到操作流量）。若代理未启动可自动启动且不破坏电脑 Quantumult X。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "name": ["type": "string", "description": "任务名称，如“小红书去广告”或“B站自动签到”"],
                        "goal": ["type": "string", "enum": ["adblock", "routing", "rewrite", "checkin", "general"], "description": "录制目标"],
                        "auto_start_proxy": ["type": "boolean", "description": "若代理未开启是否自动开启（默认 true，不接管 Mac 系统代理，专供手机连接）"],
                        "clear_previous": ["type": "boolean", "description": "是否清空之前的历史抓包（默认 false，推荐用录制时间窗隔离）"],
                    ],
                    "required": ["name"],
                ],
            ],
            [
                "name": "flowkit_stop_recording",
                "description": "停止当前场景录制，并立刻返回压缩去噪后的域名画像、疑似广告域名、失败/高延迟域名、疑似签到接口与 Top JSON 接口摘要。",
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
                        "limit": ["type": "integer", "description": "返回最大域名数（默认 60）"],
                    ],
                ],
            ],
            [
                "name": "flowkit_probe_domains",
                "description": "并发实测最多 20 个域名的 DNS 解析（含 Fake-IP 检测）与 TCP 443 连通性及延迟，辅助准确判断该域名应走代理还是直连。",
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
                        "limit": ["type": "integer", "description": "返回最大条数（默认 30）"],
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
                        "max_body_chars": ["type": "integer", "description": "请求/响应正文最大返回字符数（默认 8000）"],
                    ],
                    "required": ["flow_id"],
                ],
            ],
            [
                "name": "flowkit_test_qx_script",
                "description": "使用 Flowkit 内置 JavaScriptCore 沙盒试跑 Quantumult X JS 脚本（支持 $request/$response/$prefs/$notify/console.log/$done），校验语法、运行结果与是否存在硬编码凭证。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "script_content": ["type": "string", "description": "完整的 Quantumult X JS 脚本代码"],
                        "phase": ["type": "string", "enum": ["script-response-body", "script-request-header", "script-request-body"], "description": "脚本执行阶段"],
                        "flow_id": ["type": "string", "description": "可选：用指定真实抓包记录试跑（推荐）"],
                        "sample_url": ["type": "string", "description": "无 flow_id 时的测试 URL"],
                        "sample_response_body": ["type": "string", "description": "无 flow_id 时的模拟响应正文"],
                    ],
                    "required": ["script_content", "phase"],
                ],
            ],
            [
                "name": "flowkit_save_qx_bundle",
                "description": "保存或更新一套 Quantumult X 规则包（分流 filters / 重写 rewrites / hostname / JS scripts / 定时签到 tasks），自动校验正则、JS 语法与安全护栏，并实时同步展示在 Flowkit Mac 界面。",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "id": ["type": "string", "description": "可选：更新已有规则包时传入 UUID"],
                        "name": ["type": "string", "description": "规则包名称，如“小红书去广告”"],
                        "category": ["type": "string", "enum": ["adblock", "routing", "rewrite", "checkin", "mixed"]],
                        "summary": ["type": "string", "description": "给非技术用户看的通俗大白话说明"],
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
                            "description": "Quantumult X 重写规则列表",
                            "items": [
                                "type": "object",
                                "properties": [
                                    "urlRegex": ["type": "string"],
                                    "action": ["type": "string", "enum": ["reject", "reject-200", "reject-img", "reject-dict", "reject-array", "response-body", "script-response-body", "script-request-header", "script-request-body", "302"]],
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
                                    "kind": ["type": "string", "enum": ["responseRewrite", "requestHeaderCapture", "checkinTask"]],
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
                "description": "用大白话修改目标接口的请求或响应（去弹窗/改字段），先在 Flowkit 本地沙盒和代理试跑验证再导出 Quantumult X",
                "arguments": [
                    ["name": "goal", "description": "想实现的改包目标", "required": false],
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
        let app = (arguments["app_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "当前 App"
        let goal = (arguments["goal"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "改写接口响应"
        let text: String
        switch name {
        case "adblock_workflow":
            text = """
            请帮我给「\(app)」去广告。请按以下流程使用 flowkit MCP，并全程用通俗中文跟我沟通（不要甩给我难懂的底层术语）：
            1. 先调用 `flowkit_get_status` 确认代理和证书就绪；如果还没录包，调用 `flowkit_start_recording(name: "\(app)去广告", goal: "adblock")` 并告诉我现在去手机打开 App 触发广告。
            2. 我操作完后，调用 `flowkit_stop_recording` / `flowkit_list_domains` 找出广告 SDK 域名和广告 JSON 接口（如开屏/信息流广告），按需用 `flowkit_inspect_flow`（保持脱敏）确认 JSON 字段。
            3. 如需写 JS 清理 JSON 广告字段，必须先用 `flowkit_test_qx_script` 对真实抓包试跑通过。
            4. 调用 `flowkit_save_qx_bundle` 保存方案，并立刻调用 `flowkit_set_trial_mode(enabled: true)` 开启本地试跑，让我直接在手机上刷新验证效果。
            5. 我确认广告消失后，调用 `flowkit_export_qx_bundle` 导出到 Quantumult X。
            """
        case "routing_workflow":
            text = """
            请帮我分析「\(app)」的域名分流（判断哪些走代理、哪些直连、哪些广告拦截），全程用大白话解释：
            1. 调用 `flowkit_list_domains` 获取域名画像；
            2. 对不确定是否需要代理的域名调用 `flowkit_probe_domains` 实测连通性与延迟；
            3. 用 `flowkit_save_qx_bundle(category: "routing", ...)` 保存分流方案，每条规则写明通俗理由；
            4. 展示分类汇总表，我确认后调用 `flowkit_export_qx_bundle` 导入 Quantumult X。
            """
        case "rewrite_workflow":
            text = """
            请帮我实现「\(goal)」的接口重写，并在导入 Quantumult X 前先在 Flowkit 本地验证生效：
            1. 用 `flowkit_search_flows(only_json: true)` 找到目标接口并用 `flowkit_inspect_flow(redacted: true)` 查看 JSON 结构；
            2. 编写标准 Quantumult X 重写规则与 JS 脚本（使用 `$response.body` 和 `$done`），并先调用 `flowkit_test_qx_script` 验证运行无报错；
            3. 调用 `flowkit_save_qx_bundle` + `flowkit_set_trial_mode(enabled: true)` 开启实时试跑，让我立刻在手机验证效果；
            4. 确认满意后调用 `flowkit_export_qx_bundle` 自动同步脚本并给出 Quantumult X 导入方式。
            """
        case "checkin_workflow":
            text = """
            请帮我为「\(app)」生成 Quantumult X 自动签到方案：
            1. 先调用 `flowkit_search_flows` 找出签到请求，并用 `flowkit_inspect_flow(redacted: true)` 查看 URL、方法和需要的 Header/Cookie 键名（严禁要求或硬编码明文凭证！）；
            2. 生成两份标准 Quantumult X 脚本：
               - `flowkit_<app>_cookie.js`（`script-request-header`）：监听请求头，用 `$prefs.setValueForKey` 保存所需 Cookie/Token 并 `$notify` 提示获取成功；
               - `flowkit_<app>_checkin.js`（`checkinTask`）：用 `$prefs.valueForKey` 读取凭证，通过 `$task.fetch` 发起签到请求并用 `$notify` 播报结果；
            3. 先用 `flowkit_test_qx_script` 验证脚本语法和 `$prefs` 捕获逻辑通过；
            4. 调用 `flowkit_save_qx_bundle(category: "checkin", ...)` 保存（含 `tasks` 定时计划如 `0 8 * * *`），再调用 `flowkit_export_qx_bundle` 写入 QX iCloud Scripts 并用简单步骤告诉我怎么完成首次抓 Cookie 与测试运行。
            """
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
