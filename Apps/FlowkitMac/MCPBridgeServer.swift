import FlowCore
import Foundation

/// Loopback-only Control Bridge hosted inside Flowkit.app so `flowkit-mcp`
/// (invoked by Antigravity / Claude Code / Codex) can live-control recordings,
/// read redacted traffic, run JavaScriptCore trials, and sync QX bundles to the Mac UI.
final class MCPBridgeServer: @unchecked Sendable {
    private weak var model: AppModel?
    private var server: LocalControlServer?

    init(model: AppModel) {
        self.model = model
    }

    func start() async throws -> Int {
        let srv = try await LocalControlServer.start { [weak self] path, _, body in
            guard let self else {
                return (503, Self.errorJSON("Flowkit 实例已关闭"))
            }
            return await self.handle(route: path, body: body)
        }
        self.server = srv
        return srv.port
    }

    func stop() async {
        await server?.stop()
        server = nil
    }

    private func handle(route: String, body: Data) async -> (Int, Data) {
        let args = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
        guard let model else {
            return (503, Self.errorJSON("Flowkit 主窗口不可用"))
        }

        switch route {
        case "/api/flowkit_get_status":
            let payload: [String: Any] = await MainActor.run {
                let bundles: [[String: Any]] = model.qxBundles.map { b in
                    [
                        "id": b.id.uuidString,
                        "name": b.name,
                        "category": b.category.rawValue,
                        "ruleCount": b.totalRuleCount,
                        "trialEnabled": b.trialEnabled,
                        "trialHits": model.trialHitCounts[b.id] ?? 0,
                        "exported": b.exportedAt != nil,
                    ]
                }
                var dict: [String: Any] = [
                    "appRunning": true,
                    "proxyRunning": model.running,
                    "listenPort": model.activePort,
                    "allowLAN": model.allowLAN,
                    "lanIP": LANAddress.primaryIPv4() ?? "",
                    "systemProxyEnabled": model.systemProxy,
                    "caTrusted": model.caTrusted ?? false,
                    "caTrustText": model.caTrustText,
                    "vpnSharingActive": model.vpnSharingActive,
                    "vpnStatusSummary": model.vpnStatusSummary,
                    "pairedPhones": model.phoneStatus.pairedAddresses,
                    "activeProxyPhones": model.phoneStatus.activeProxyPhones,
                    "totalFlows": model.flows.count,
                    "activeTrialBundles": model.activeTrialBundleCount,
                    "qxBundles": bundles,
                    "iCloudQXScriptsAvailable": QXExporter.isICloudScriptsAvailable(),
                    "iCloudQXScriptsPath": QXExporter.defaultICloudScriptsURL.path,
                    "policyMapping": [
                        "proxy": model.qxPolicyMapping.proxyPolicy,
                        "direct": model.qxPolicyMapping.directPolicy,
                        "reject": model.qxPolicyMapping.rejectPolicy,
                    ],
                ]
                if let rec = model.activeRecording {
                    dict["activeRecording"] = [
                        "id": rec.id.uuidString,
                        "name": rec.name,
                        "goal": rec.goal.rawValue,
                        "flowCount": rec.flowCount,
                        "domainCount": rec.domainCount,
                        "suspiciousAdCount": rec.suspiciousAdCount,
                    ]
                }
                return dict
            }
            return (200, Self.okJSON(payload))

        case "/api/flowkit_start_recording":
            let name = (args["name"] as? String) ?? "新任务"
            let goalRaw = (args["goal"] as? String) ?? "general"
            let goal = RecordingGoal(rawValue: goalRaw) ?? .general
            let autoStart = (args["auto_start_proxy"] as? Bool) ?? true
            let clearPrev = (args["clear_previous"] as? Bool) ?? false

            let result: [String: Any] = await MainActor.run {
                // Async start handled below
                [:]
            }
            _ = result
            let session = await model.startRecording(
                name: name,
                appName: args["app_name"] as? String,
                goal: goal,
                autoStartProxy: autoStart,
                clearPrevious: clearPrev
            )
            let status: [String: Any] = await MainActor.run {
                [
                    "recording_id": session.id.uuidString,
                    "name": session.name,
                    "goal": session.goal.rawValue,
                    "proxyRunning": model.running,
                    "listenPort": model.activePort,
                    "lanIP": LANAddress.primaryIPv4() ?? "127.0.0.1",
                    "caTrusted": model.caTrusted ?? false,
                    "nextStep": "已开始录制「\(session.name)」。请用户在手机上打开目标 App 完成对应操作，然后告诉我停止录制并开始分析。",
                ]
            }
            return (200, Self.okJSON(status))

        case "/api/flowkit_stop_recording":
            let snapshot: (flows: [Flow], target: RecordingSession?, stoppedActive: Bool) = await MainActor.run {
                if var current = model.activeRecording {
                    current.endedAt = Date()
                    model.activeRecording = nil
                    return (model.flows, current, true)
                }
                return (model.flows, model.recordings.first, false)
            }
            let brief = TrafficAnalyzer.buildBrief(flows: snapshot.flows, recording: snapshot.target)
            if var finished = snapshot.target, snapshot.stoppedActive {
                finished.flowCount = brief.totalFlows
                finished.domainCount = brief.uniqueDomains
                finished.suspiciousAdCount = brief.adDomains.count
                let finishedCopy = finished
                await MainActor.run {
                    model.recordings.insert(finishedCopy, at: 0)
                    if model.recordings.count > 20 {
                        model.recordings = Array(model.recordings.prefix(20))
                    }
                    model.statusMessage = "录制「\(finishedCopy.name)」已完成：\(finishedCopy.domainCount) 个域名，\(finishedCopy.flowCount) 条请求"
                }
            }
            return (200, Self.okEncodable(brief))

        case "/api/flowkit_get_recording_brief":
            let recordingID = args["recording_id"] as? String
            let snapshot: (flows: [Flow], rec: RecordingSession?) = await MainActor.run {
                (model.flows, model.recording(for: recordingID))
            }
            let brief = TrafficAnalyzer.buildBrief(flows: snapshot.flows, recording: snapshot.rec)
            return (200, Self.okEncodable(brief))

        case "/api/flowkit_list_domains":
            let recordingID = args["recording_id"] as? String
            let onlyAds = (args["only_suspicious_ads"] as? Bool) ?? false
            let excludeAds = (args["exclude_ads_and_trackers"] as? Bool) ?? false
            let onlyErrors = (args["only_errors"] as? Bool) ?? false
            let limit = max(1, min(200, (args["limit"] as? Int) ?? 30))

            let snapshot: (flows: [Flow], rec: RecordingSession?) = await MainActor.run {
                (model.flows, model.recording(for: recordingID))
            }
            let scoped: [Flow]
            if let rec = snapshot.rec {
                scoped = snapshot.flows.filter { rec.contains($0) && $0.method != "CONNECT" }
            } else {
                scoped = snapshot.flows.filter { $0.method != "CONNECT" }
            }
            var list = TrafficAnalyzer.summarizeDomains(
                flows: scoped,
                limit: 200,
                excludeAdsAndTrackers: excludeAds && !onlyAds
            )
            if onlyAds {
                list = list.filter { $0.tags.contains("likelyAd") || $0.tags.contains("likelyTracker") }
            }
            if onlyErrors {
                list = list.filter { $0.errorCount > 0 }
            }
            return (200, Self.okEncodable(Array(list.prefix(limit))))

        case "/api/flowkit_probe_domains":
            let domains = (args["domains"] as? [String]) ?? []
            guard !domains.isEmpty else {
                return (400, Self.errorJSON("请提供至少一个待探测域名 domains。"))
            }
            let results = await DomainProbe.probeAll(domains)
            return (200, Self.okEncodable(results))

        case "/api/flowkit_search_flows":
            let recordingID = args["recording_id"] as? String
            let hostNeedle = (args["host"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let pathNeedle = (args["path_contains"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let methodFilter = (args["method"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
            let ctFilter = (args["content_type"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let statusPrefix = (args["status_prefix"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let bodyNeedle = (args["body_contains"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let onlyJSON = (args["only_json"] as? Bool) ?? false
            let limit = max(1, min(100, (args["limit"] as? Int) ?? 20))

            let snapshot: (flows: [Flow], rec: RecordingSession?) = await MainActor.run {
                (model.flows, recordingID != nil ? model.recording(for: recordingID) : nil)
            }
            let rec = snapshot.rec
            let matches = snapshot.flows.filter { flow in
                if flow.method == "CONNECT" { return false }
                if let rec, !rec.contains(flow) { return false }
                if !hostNeedle.isEmpty && !flow.host.lowercased().contains(hostNeedle) { return false }
                if !pathNeedle.isEmpty && !flow.path.lowercased().contains(pathNeedle) { return false }
                if !methodFilter.isEmpty && flow.method.uppercased() != methodFilter { return false }
                if !ctFilter.isEmpty && !flow.contentType.lowercased().contains(ctFilter) { return false }
                if onlyJSON && !(flow.kind == .json || flow.contentType.lowercased().contains("json")) { return false }
                if !statusPrefix.isEmpty {
                    let code = flow.statusCode.map(String.init) ?? ""
                    if !code.hasPrefix(statusPrefix) { return false }
                }
                if !bodyNeedle.isEmpty {
                    let resp = flow.responseFinal ?? flow.responseOriginal
                    let text = resp.flatMap { Inspect.bodyText($0) } ?? ""
                    if !text.localizedCaseInsensitiveContains(bodyNeedle) { return false }
                }
                return true
            }
            let headlines = matches.prefix(limit).map { FlowHeadline(flow: $0, redacted: true) }
            return (200, Self.okEncodable(headlines))

        case "/api/flowkit_inspect_flow":
            guard let idStr = args["flow_id"] as? String, let flowID = UUID(uuidString: idStr) else {
                return (400, Self.errorJSON("请传入有效的 flow_id UUID。"))
            }
            let redacted = (args["redacted"] as? Bool) ?? true
            let requestedChars = args["max_body_chars"] as? Int
            let maxChars = max(500, min(50_000, requestedChars ?? 3000))

            guard let flow = await MainActor.run(body: { model.flow(flowID) }) else {
                return (404, Self.errorJSON("未找到 flow_id 对应的抓包记录（可能已被清空）。"))
            }
            let reqHeaders = redacted ? TrafficRedactor.redactHeaders(flow.requestFinal.headers) : flow.requestFinal.headers
            let reqRawText = Inspect.bodyText(flow.requestFinal) ?? ""
            let reqText = redacted
                ? TrafficRedactor.redactBodyText(reqRawText, contentType: flow.requestFinal.value("Content-Type") ?? "", pretty: false)
                : reqRawText

            let resp = flow.responseFinal ?? flow.responseOriginal
            let respHeaders = resp.map { redacted ? TrafficRedactor.redactHeaders($0.headers) : $0.headers } ?? []
            let respRawText = resp.flatMap { Inspect.bodyText($0) } ?? ""
            let respText = redacted
                ? TrafficRedactor.redactBodyText(respRawText, contentType: flow.contentType, pretty: false)
                : respRawText
            // HTML pages rarely hold what a rule needs; show a taste unless the caller asked for more.
            let isHTML = flow.contentType.lowercased().contains("html")
            let respChars = isHTML && requestedChars == nil ? 500 : maxChars

            let payload: [String: Any] = [
                "id": flow.id.uuidString,
                "redacted": redacted,
                "method": flow.method,
                "url": redacted ? TrafficRedactor.redactURL(flow.urlString) : flow.urlString,
                "host": flow.host,
                "path": redacted ? TrafficRedactor.redactURL(flow.path) : flow.path,
                "status": flow.statusCode as Any,
                "contentType": flow.contentType,
                "durationMs": flow.durationMs.map { Int($0.rounded()) } as Any,
                "rewritten": flow.rewritten,
                "mappedNote": flow.mappedNote as Any,
                "error": flow.error as Any,
                "requestHeaders": reqHeaders.map { ["name": $0.name, "value": $0.value] },
                "requestBody": String(reqText.prefix(maxChars)),
                "requestBodyTruncated": reqText.count > maxChars,
                "responseHeaders": respHeaders.map { ["name": $0.name, "value": $0.value] },
                "responseBody": String(respText.prefix(respChars)),
                "responseBodyTruncated": respText.count > respChars,
            ]
            return (200, Self.okJSON(payload))

        case "/api/flowkit_test_qx_script":
            let script = (args["script_content"] as? String) ?? ""
            let phaseRaw = (args["phase"] as? String) ?? QXScriptPhase.responseBody.rawValue
            let phase = QXScriptPhase(rawValue: phaseRaw) ?? .responseBody
            let flowID = (args["flow_id"] as? String).flatMap(UUID.init(uuidString:))

            let mockFetchBody = args["mock_fetch_body"] as? String
            let (runResult, secretIssues) = await MainActor.run {
                let res = model.testQXScript(script: script, phase: phase, flowID: flowID, mockFetchBody: mockFetchBody)
                let secrets = TrafficRedactor.scanScriptForHardcodedSecrets(script)
                return (res, secrets)
            }
            let dict: [String: Any] = [
                "ok": runResult.ok,
                "error": runResult.error as Any,
                "doneCalled": runResult.doneCalled,
                "modifiedBodyPreview": runResult.modifiedBody.map { String($0.prefix(4000)) } as Any,
                "modifiedBodyLength": runResult.modifiedBody?.count as Any,
                "modifiedHeaders": runResult.modifiedHeaders?.map { ["name": $0.name, "value": $0.value] } as Any,
                "modifiedStatus": runResult.modifiedStatus as Any,
                "consoleLogs": runResult.consoleLogs,
                "notifications": runResult.notifications.map { ["title": $0.title, "subtitle": $0.subtitle, "message": $0.message] },
                "prefsWrites": runResult.prefsWrites,
                "fetchCalls": (runResult.fetchCalls ?? []).map {
                    ["url": $0.url, "method": $0.method, "headerNames": $0.headerNames, "bodyLength": $0.bodyLength]
                },
                "durationMs": Int(runResult.durationMs.rounded()),
                "securityWarnings": secretIssues,
            ]
            return (200, Self.okJSON(dict))

        case "/api/flowkit_save_qx_bundle":
            guard let decoded = try? JSONDecoder().decode(QXRuleBundle.self, from: body) else {
                return (400, Self.errorJSON("规则包参数格式不正确，请确认 name 及 filters/rewrites/scripts/tasks 结构符合 Schema。"))
            }
            let (saved, report) = await MainActor.run { model.saveQXBundle(decoded) }
            if !report.valid {
                return (422, Self.errorJSON("规则包校验未通过：\n" + report.errors.joined(separator: "\n")))
            }
            let payload: [String: Any] = [
                "bundle_id": saved.id.uuidString,
                "name": saved.name,
                "category": saved.category.rawValue,
                "ruleCount": saved.totalRuleCount,
                "resolvedHostnames": report.resolvedHostnames,
                "scriptFilenames": saved.scripts.map(\.filename),
                "warnings": report.warnings,
                "message": "已保存并实时推送到 Flowkit Mac 界面，现在可以调用 flowkit_set_trial_mode 开启本地试跑验证。",
            ]
            return (200, Self.okJSON(payload))

        case "/api/flowkit_set_trial_mode":
            guard let idStr = args["bundle_id"] as? String, let bundleID = UUID(uuidString: idStr) else {
                return (400, Self.errorJSON("请传入有效的 bundle_id UUID。"))
            }
            let enabled = (args["enabled"] as? Bool) ?? true
            let outcome = await MainActor.run { model.setTrialMode(bundleID: bundleID, enabled: enabled) }
            if !outcome.ok {
                return (404, Self.errorJSON(outcome.message))
            }
            return (200, Self.okJSON([
                "bundle_id": bundleID.uuidString,
                "trialEnabled": enabled,
                "compiledRuleCount": outcome.compiledCount,
                "message": outcome.message,
            ]))

        case "/api/flowkit_list_qx_bundles":
            let list: [[String: Any]] = await MainActor.run {
                model.qxBundles.map { b in
                    [
                        "id": b.id.uuidString,
                        "name": b.name,
                        "category": b.category.rawValue,
                        "summary": b.summary,
                        "filterCount": b.filters.count,
                        "rewriteCount": b.rewrites.count,
                        "scriptCount": b.scripts.count,
                        "taskCount": b.tasks.count,
                        "hostnames": b.hostnames,
                        "trialEnabled": b.trialEnabled,
                        "trialHits": model.trialHitCounts[b.id] ?? 0,
                        "exportedAt": b.exportedAt?.ISO8601Format() as Any,
                    ]
                }
            }
            return (200, Self.okJSON(["bundles": list]))

        case "/api/flowkit_export_qx_bundle":
            guard let idStr = args["bundle_id"] as? String, let bundleID = UUID(uuidString: idStr) else {
                return (400, Self.errorJSON("请传入有效的 bundle_id UUID。"))
            }
            let writeScripts = (args["write_icloud_scripts"] as? Bool) ?? true
            let customMapping: QXPolicyMapping? = await MainActor.run {
                let p = args["proxy_policy"] as? String
                let d = args["direct_policy"] as? String
                let r = args["reject_policy"] as? String
                if p == nil && d == nil && r == nil { return nil }
                return QXPolicyMapping(
                    proxyPolicy: p ?? model.qxPolicyMapping.proxyPolicy,
                    directPolicy: d ?? model.qxPolicyMapping.directPolicy,
                    rejectPolicy: r ?? model.qxPolicyMapping.rejectPolicy
                )
            }
            do {
                _ = await model.ensureLANServingForMobileImport()
                let result = try await MainActor.run {
                    try model.exportQXBundle(id: bundleID, writeScripts: writeScripts, customMapping: customMapping)
                }
                return (200, Self.okEncodable(result))
            } catch {
                return (422, Self.errorJSON(error.localizedDescription))
            }

        case "/api/flowkit_list_rewrite_rules":
            let list: [[String: Any]] = await MainActor.run {
                model.rules.filter { $0.bundleID == nil }.map { r in
                    [
                        "id": r.id.uuidString,
                        "name": r.name,
                        "kind": r.kind.rawValue,
                        "enabled": r.enabled,
                        "method": r.method as Any,
                        "hostPattern": r.hostPattern,
                        "pathPattern": r.pathPattern,
                        "useRegex": r.useRegex,
                        "statusMatch": r.statusMatch,
                        "statusOverride": r.statusOverride as Any,
                        "requestHeaderSet": r.requestHeaderSet.map { ["name": $0.name, "value": $0.value] },
                        "requestHeaderRemove": r.requestHeaderRemove,
                        "queryParamSet": r.queryParamSet.map { ["name": $0.name, "value": $0.value] },
                        "queryParamRemove": r.queryParamRemove,
                        "responseHeaderSet": r.responseHeaderSet.map { ["name": $0.name, "value": $0.value] },
                        "responseHeaderRemove": r.responseHeaderRemove,
                        "hasRequestBodyOverride": r.requestBody != nil,
                        "requestBodyReplacementCount": r.requestBodyReplacements.count,
                        "hasResponseBodyOverride": r.responseBody != nil,
                        "responseBodyReplacementCount": r.responseBodyReplacements.count,
                        "localFilePath": r.localFilePath as Any,
                        "remoteHost": r.remoteHost,
                        "remotePort": r.remotePort as Any,
                        "summary": r.naturalLanguageSummary,
                    ]
                }
            }
            return (200, Self.okJSON(["rules": list]))

        case "/api/flowkit_save_rewrite_rule":
            let existingID = (args["id"] as? String).flatMap(UUID.init(uuidString:))
            let rawKind = (args["kind"] as? String) ?? RuleKind.rewrite.rawValue
            guard let kind = RuleKind(rawValue: rawKind) else {
                return (400, Self.errorJSON("不支持的规则类型 kind：\(rawKind)，可选 rewrite / mapLocal / mapRemote / breakpoint。"))
            }
            let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else {
                return (400, Self.errorJSON("规则名称 name 不能为空。"))
            }
            let enabled = (args["enabled"] as? Bool) ?? true
            let method = (args["method"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let hostPattern = (args["hostPattern"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let pathPattern = (args["pathPattern"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let useRegex = (args["useRegex"] as? Bool) ?? false
            let statusMatch = (args["statusMatch"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let statusOverride = args["statusOverride"] as? Int
            let reqHeaderSet = Self.parseHeaders(args["requestHeaderSet"])
            let reqHeaderRemove = Self.parseStringArray(args["requestHeaderRemove"])
            let querySet = Self.parseHeaders(args["queryParamSet"])
            let queryRemove = Self.parseStringArray(args["queryParamRemove"])
            let requestBody = args["requestBody"] as? String
            let requestContentType = args["requestContentType"] as? String
            let reqReps = Self.parseReplacements(args["requestBodyReplacements"])
            let respHeaderSet = Self.parseHeaders(args["responseHeaderSet"])
            let respHeaderRemove = Self.parseStringArray(args["responseHeaderRemove"])
            let responseBody = args["responseBody"] as? String
            let responseContentType = args["responseContentType"] as? String
            let respReps = Self.parseReplacements(args["responseBodyReplacements"])
            let remoteScheme = (args["remoteScheme"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let remoteHost = (args["remoteHost"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let remotePort = args["remotePort"] as? Int
            let remotePath = (args["remotePath"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let breakOnRequest = (args["breakOnRequest"] as? Bool) ?? false
            let breakOnResponse = (args["breakOnResponse"] as? Bool) ?? false

            if useRegex {
                if !hostPattern.isEmpty, (try? NSRegularExpression(pattern: hostPattern)) == nil {
                    return (422, Self.errorJSON("hostPattern 正则表达式无效：\(hostPattern)"))
                }
                if !pathPattern.isEmpty, (try? NSRegularExpression(pattern: pathPattern)) == nil {
                    return (422, Self.errorJSON("pathPattern 正则表达式无效：\(pathPattern)"))
                }
            }

            let savedRule = RewriteRule(
                id: existingID ?? UUID(),
                enabled: enabled,
                kind: kind,
                name: name,
                method: (method?.isEmpty == false) ? method : nil,
                hostPattern: hostPattern,
                pathPattern: pathPattern,
                useRegex: useRegex,
                statusMatch: statusMatch,
                requestHeaderSet: reqHeaderSet,
                requestHeaderRemove: reqHeaderRemove,
                queryParamSet: querySet,
                queryParamRemove: queryRemove,
                requestBody: requestBody,
                requestContentType: requestContentType,
                requestBodyReplacements: reqReps,
                responseHeaderSet: respHeaderSet,
                responseHeaderRemove: respHeaderRemove,
                responseBody: responseBody,
                responseContentType: responseContentType,
                responseBodyReplacements: respReps,
                statusOverride: statusOverride,
                breakOnRequest: breakOnRequest,
                breakOnResponse: breakOnResponse,
                remoteScheme: remoteScheme,
                remoteHost: remoteHost,
                remotePort: remotePort,
                remotePath: remotePath
            )

            let proxyRunning: Bool = await MainActor.run {
                if let idx = model.rules.firstIndex(where: { $0.id == savedRule.id && $0.bundleID == nil }) {
                    model.rules[idx] = savedRule
                } else {
                    model.rules.append(savedRule)
                }
                model.selectedRuleID = savedRule.id
                model.rulesCategory = .kind(savedRule.kind)
                model.pushRuntime()
                model.statusMessage = "已通过 MCP 保存本地改包规则「\(savedRule.name)」"
                return model.running
            }

            return (200, Self.okJSON([
                "rule_id": savedRule.id.uuidString,
                "name": savedRule.name,
                "kind": savedRule.kind.rawValue,
                "enabled": savedRule.enabled,
                "summary": savedRule.naturalLanguageSummary,
                "proxyRunning": proxyRunning,
                "message": proxyRunning
                    ? "已保存并在 Flowkit 本机代理实时生效（可在「改包规则」页可视化微调或一键转为 Quantumult X 规则包）。"
                    : "已保存到 Flowkit「改包规则」页，开启抓包代理后即刻生效。",
            ]))

        case "/api/flowkit_delete_rewrite_rule":
            guard let idStr = args["rule_id"] as? String, let ruleID = UUID(uuidString: idStr) else {
                return (400, Self.errorJSON("请传入有效的 rule_id UUID。"))
            }
            let deleted: Bool = await MainActor.run {
                guard model.rules.contains(where: { $0.id == ruleID && $0.bundleID == nil }) else {
                    return false
                }
                model.deleteRule(ruleID)
                return true
            }
            if !deleted {
                return (404, Self.errorJSON("未找到对应的本地改包规则。"))
            }
            return (200, Self.okJSON(["rule_id": ruleID.uuidString, "deleted": true]))

        default:
            return (404, Self.errorJSON("未知 MCP 控制路由：\(route)"))
        }
    }

    private static func parseHeaders(_ raw: Any?) -> [Header] {
        if let list = raw as? [[String: Any]] {
            return list.compactMap { item in
                guard let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { return nil }
                let value = (item["value"] as? String) ?? "\(item["value"] ?? "")"
                return Header(name: name, value: value)
            }
        }
        if let map = raw as? [String: Any] {
            return map.keys.sorted().compactMap { key in
                let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let value = (map[key] as? String) ?? "\(map[key] ?? "")"
                return Header(name: trimmed, value: value)
            }
        }
        return []
    }

    private static func parseStringArray(_ raw: Any?) -> [String] {
        guard let list = raw as? [String] else { return [] }
        return list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static func parseReplacements(_ raw: Any?) -> [BodyReplacement] {
        guard let list = raw as? [[String: Any]] else { return [] }
        return list.compactMap { item in
            guard let find = item["find"] as? String, !find.isEmpty else { return nil }
            let replace = (item["replace"] as? String) ?? ""
            let regex = (item["regex"] as? Bool) ?? false
            return BodyReplacement(find: find, replace: replace, regex: regex)
        }
    }

    private static func okJSON(_ dataObject: Any) -> Data {
        let envelope: [String: Any] = ["ok": true, "data": CompactJSON.prune(dataObject)]
        return (try? JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(#"{"ok":true}"#.utf8)
    }

    private static func okEncodable<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let raw = try? encoder.encode(value),
              let jsonObj = try? JSONSerialization.jsonObject(with: raw) else {
            return Data(#"{"ok":true}"#.utf8)
        }
        return okJSON(jsonObj)
    }

    private static func errorJSON(_ message: String) -> Data {
        let envelope: [String: Any] = ["ok": false, "error": message]
        return (try? JSONSerialization.data(withJSONObject: envelope, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data(#"{"ok":false,"error":"内部错误"}"#.utf8)
    }
}
