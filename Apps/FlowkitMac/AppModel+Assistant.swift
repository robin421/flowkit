import AppKit
import FlowCore
import Foundation

extension AppModel {
    // MARK: - MCP Bridge & Binary Path

    var mcpBinaryPath: String {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/flowkit-mcp").path
        if FileManager.default.isExecutableFile(atPath: bundled) {
            return bundled
        }
        return "/Applications/Flowkit.app/Contents/Helpers/flowkit-mcp"
    }

    var isMCPBinaryInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: mcpBinaryPath)
    }

    func startMCPBridge() {
        let bridge = MCPBridgeServer(model: self)
        self.mcpBridge = bridge
        Task {
            do {
                let port = try await bridge.start()
                await MainActor.run {
                    self.mcpBridgeRunning = true
                    self.mcpBridgePort = port
                }
            } catch {
                await MainActor.run {
                    self.mcpBridgeRunning = false
                    self.statusMessage = "MCP 桥接启动失败：\(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - Combined Rules (Manual Rules + Active Trial QX Bundles)

    func combinedProxyRules() -> [RewriteRule] {
        var combined = rules
        for bundle in qxBundles where bundle.trialEnabled {
            combined.append(contentsOf: QXExporter.compileTrialRules(for: bundle))
        }
        return combined
    }

    var activeTrialBundleCount: Int {
        qxBundles.filter(\.trialEnabled).count
    }

    var selectedBundle: QXRuleBundle? {
        guard let id = selectedBundleID else { return qxBundles.first }
        return qxBundles.first(where: { $0.id == id }) ?? qxBundles.first
    }

    func refreshAssistantMetrics() {
        // Real-time trial hit counts per QXRuleBundle
        var hits: [UUID: Int] = [:]
        for flow in flows {
            if let ids = flow.matchedBundleIDs {
                for id in ids {
                    hits[id, default: 0] += 1
                }
            }
        }
        if hits != trialHitCounts {
            trialHitCounts = hits
        }

        // Real-time stats for active recording window
        if var current = activeRecording {
            let scoped = flows.filter { current.contains($0) && $0.method != "CONNECT" }
            let domains = TrafficAnalyzer.summarizeDomains(flows: scoped, limit: 200)
            let suspicious = domains.filter { $0.tags.contains("likelyAd") || $0.tags.contains("likelyTracker") }.count
            if current.flowCount != scoped.count || current.domainCount != domains.count || current.suspiciousAdCount != suspicious {
                current.flowCount = scoped.count
                current.domainCount = domains.count
                current.suspiciousAdCount = suspicious
                activeRecording = current
            }
        }

        // Cached preview of recent domains for the empty assistant welcome card (avoids recomputing inside SwiftUI body)
        if flows.isEmpty {
            if !recentAssistantDomains.isEmpty {
                recentAssistantDomains = []
            }
        } else if selectedBundle == nil {
            let sample = Array(flows.prefix(400))
            let top = TrafficAnalyzer.summarizeDomains(flows: sample, limit: 8)
            if top != recentAssistantDomains {
                recentAssistantDomains = top
            }
        }
    }

    // MARK: - Task Recordings

    @discardableResult
    func startRecording(
        name: String,
        appName: String? = nil,
        goal: RecordingGoal = .general,
        autoStartProxy: Bool = true,
        clearPrevious: Bool = false
    ) async -> RecordingSession {
        if clearPrevious {
            clear()
        }
        if autoStartProxy && !running && !demoMode {
            allowLAN = true
            if password.isEmpty {
                await updateCredentials()
            }
            await start()
        }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleaned.isEmpty ? "\(goal.title)任务 \(Self.shortTime())" : cleaned
        let app = appName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = RecordingSession(name: title, appName: app?.isEmpty == false ? app : nil, goal: goal, startedAt: Date())
        activeRecording = session
        statusMessage = "正在录制「\(title)」…"
        return session
    }

    @discardableResult
    func stopRecording() -> RecordingDigest {
        if var current = activeRecording {
            current.endedAt = Date()
            let digest = TrafficAnalyzer.buildDigest(flows: flows, recording: current)
            current.flowCount = digest.totalFlows
            current.domainCount = digest.uniqueDomains
            current.suspiciousAdCount = digest.suspiciousAdDomains.count
            activeRecording = nil
            recordings.insert(current, at: 0)
            if recordings.count > 20 {
                recordings = Array(recordings.prefix(20))
            }
            statusMessage = "录制「\(current.name)」已完成：\(digest.uniqueDomains) 个域名，\(digest.totalFlows) 条请求"
            return digest
        }
        return TrafficAnalyzer.buildDigest(flows: flows, recording: recordings.first)
    }

    func recording(for idString: String?) -> RecordingSession? {
        if let idString, let uuid = UUID(uuidString: idString) {
            if let active = activeRecording, active.id == uuid { return active }
            if let found = recordings.first(where: { $0.id == uuid }) { return found }
        }
        return activeRecording ?? recordings.first
    }

    /// The analysis points an AI needs for one recording (the latest when `idString` is nil).
    func recordingBrief(for idString: String?) -> RecordingBrief {
        TrafficAnalyzer.buildBrief(flows: flows, recording: recording(for: idString))
    }

    /// What 复制一句话指令 copies: which app and recording, and the short route through the MCP tools.
    func aiPrompt(for recording: RecordingSession?) -> String {
        AssistantPrompt.workflow(
            goal: recording?.goal ?? .general,
            appName: recording?.appName,
            recordingID: recording?.id,
            recordingName: recording?.name
        )
    }

    func setAppName(_ name: String, forRecording id: UUID) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = cleaned.isEmpty ? nil : cleaned
        if activeRecording?.id == id {
            activeRecording?.appName = value
        } else if let index = recordings.firstIndex(where: { $0.id == id }) {
            recordings[index].appName = value
        }
    }

    // MARK: - QX Rule Bundles

    func loadQXBundles() {
        guard let data = try? Data(contentsOf: AppPaths.qxBundles),
              let loaded = try? JSONDecoder().decode([QXRuleBundle].self, from: data) else {
            return
        }
        qxBundles = loaded
        selectedBundleID = loaded.first?.id
    }

    func saveQXBundlesToDisk() {
        guard !demoMode else { return }
        guard let data = try? JSONEncoder.pretty.encode(qxBundles) else { return }
        try? FileManager.default.createDirectory(at: AppPaths.root, withIntermediateDirectories: true)
        try? data.write(to: AppPaths.qxBundles, options: .atomic)
    }

    func saveQXBundle(_ rawBundle: QXRuleBundle) -> (bundle: QXRuleBundle, report: QXValidationReport) {
        var normalized = QXValidator.normalize(rawBundle)
        let report = QXValidator.validate(normalized)
        guard report.valid else {
            return (normalized, report)
        }
        normalized.updatedAt = Date()
        if let idx = qxBundles.firstIndex(where: { $0.id == normalized.id }) {
            normalized.createdAt = qxBundles[idx].createdAt
            normalized.trialEnabled = rawBundle.trialEnabled || qxBundles[idx].trialEnabled
            normalized.exportedAt = qxBundles[idx].exportedAt
            qxBundles[idx] = normalized
        } else {
            qxBundles.insert(normalized, at: 0)
        }
        selectedBundleID = normalized.id
        saveQXBundlesToDisk()
        pushRuntime()
        statusMessage = "已保存 Quantumult X 规则包「\(normalized.name)」"
        return (normalized, report)
    }

    /// Deterministically converts a local `RewriteRule` into a `QXRuleBundle` (zero AI dependency),
    /// saves it to the QX rule box, and navigates to the assistant page for trial or phone QR import.
    func convertRuleToQXBundle(_ rule: RewriteRule) {
        guard let bundle = QXExporter.bundleFromRewriteRule(rule) else {
            errorText = "请先在规则中至少配置一项修改（如设置/删除请求头、响应头、URL 参数、状态码或正文），再转为 Quantumult X 规则包。"
            return
        }
        let (saved, report) = saveQXBundle(bundle)
        guard report.valid else {
            errorText = "无法生成 Quantumult X 规则包：\n" + report.errors.joined(separator: "\n")
            return
        }
        selectedBundleID = saved.id
        navigate(.assistant)
        statusMessage = "已将「\(saved.name)」转为 Quantumult X 规则包（无需 AI，可直接试跑或扫码导入手机）"
    }

    func updateQXBundle(_ bundle: QXRuleBundle) {
        var copy = QXValidator.normalize(bundle)
        copy.updatedAt = Date()
        if let idx = qxBundles.firstIndex(where: { $0.id == copy.id }) {
            qxBundles[idx] = copy
            saveQXBundlesToDisk()
            pushRuntime()
        }
    }

    func setTrialMode(bundleID: UUID, enabled: Bool) -> (ok: Bool, compiledCount: Int, message: String) {
        guard let idx = qxBundles.firstIndex(where: { $0.id == bundleID }) else {
            return (false, 0, "未找到对应的规则包。")
        }
        qxBundles[idx].trialEnabled = enabled
        qxBundles[idx].updatedAt = Date()
        let name = qxBundles[idx].name
        let compiled = QXExporter.compileTrialRules(for: qxBundles[idx])
        saveQXBundlesToDisk()
        pushRuntime()

        if enabled {
            if running {
                statusMessage = "本地试跑已开启：「\(name)」(\(compiled.count) 条实时生效)"
                return (true, compiled.count, "本地试跑已实时生效（\(compiled.count) 条拦截/改包规则），请去手机刷新 App 验证效果。")
            } else {
                statusMessage = "已标记「\(name)」为试跑，请先启动代理"
                return (true, compiled.count, "已启用试跑开关（\(compiled.count) 条规则），启动代理后即刻生效。")
            }
        } else {
            statusMessage = "已关闭本地试跑：「\(name)」"
            return (true, 0, "已关闭「\(name)」的本地试跑并恢复原样放行。")
        }
    }

    func deleteQXBundle(_ id: UUID) {
        qxBundles.removeAll { $0.id == id }
        if selectedBundleID == id {
            selectedBundleID = qxBundles.first?.id
        }
        if lastExportResult?.bundleID == id {
            lastExportResult = nil
        }
        saveQXBundlesToDisk()
        pushRuntime()
        statusMessage = "已删除规则包"
    }

    func setFilterGroupEnabled(bundleID: UUID, role: QXPolicyRole, enabled: Bool) {
        guard var copy = qxBundles.first(where: { $0.id == bundleID }) else { return }
        var changed = false
        for i in copy.filters.indices where copy.filters[i].policy == role {
            if copy.filters[i].enabled != enabled {
                copy.filters[i].enabled = enabled
                changed = true
            }
        }
        guard changed else { return }
        updateQXBundle(copy)
        statusMessage = enabled ? "已开启「\(role.title)」整组规则" : "已关闭「\(role.title)」整组规则"
    }

    func setFilterPolicy(bundleID: UUID, ruleID: UUID, policy: QXPolicyRole) {
        guard var copy = qxBundles.first(where: { $0.id == bundleID }),
              let idx = copy.filters.firstIndex(where: { $0.id == ruleID }) else { return }
        copy.filters[idx].policy = policy
        copy.filters[idx].customPolicy = nil
        updateQXBundle(copy)
    }

    func deleteFilterRule(bundleID: UUID, ruleID: UUID) {
        guard var copy = qxBundles.first(where: { $0.id == bundleID }) else { return }
        copy.filters.removeAll { $0.id == ruleID }
        updateQXBundle(copy)
    }

    /// Ensures Flowkit is listening on LAN (without touching Mac system proxy or Mac Quantumult X)
    /// and serving the latest QX rule bundles so iPhone Safari/QX can fetch them immediately.
    @discardableResult
    func ensureLANServingForMobileImport() async -> (host: String, port: Int) {
        if !demoMode {
            // setAllowLAN restarts a running proxy and keeps the Mac system proxy pointed at it.
            if !allowLAN { await setAllowLAN(true) }
            if !running { await start() }
            pushRuntime()
        }
        let host = LANAddress.primaryIPv4() ?? "127.0.0.1"
        let port = running ? activePort : (Int(portText) ?? 8899)
        return (host, port)
    }

    func exportQXBundle(
        id: UUID,
        writeScripts: Bool = true,
        customMapping: QXPolicyMapping? = nil
    ) throws -> QXExportResult {
        guard let idx = qxBundles.firstIndex(where: { $0.id == id }) else {
            throw NSError(domain: "Flowkit", code: 404, userInfo: [NSLocalizedDescriptionKey: "未找到对应的规则包。"])
        }
        let mapping = customMapping ?? qxPolicyMapping
        let host = LANAddress.primaryIPv4() ?? "127.0.0.1"
        let port = running ? activePort : (Int(portText) ?? 8899)
        let result = try QXExporter.export(
            bundle: qxBundles[idx],
            policyMapping: mapping,
            writeScripts: writeScripts,
            resourceHost: host,
            resourcePort: port
        )
        qxBundles[idx].exportedAt = Date()
        qxBundles[idx].updatedAt = Date()
        lastExportResult = result
        saveQXBundlesToDisk()
        pushRuntime()
        statusMessage = "已生成「\(result.bundleName)」的手机导入链接与 QX 配置"
        return result
    }

    func openInQuantumultX(_ urlString: String) {
        guard let url = URL(string: urlString) else {
            errorText = "无法生成 Quantumult X 导入链接。"
            return
        }
        Task {
            _ = await ensureLANServingForMobileImport()
            await MainActor.run {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// `$task.fetch` in the script answers with `mockFetchBody`, or the captured response of `flowID`.
    func testQXScript(
        script: String,
        phase: QXScriptPhase,
        flowID: UUID?,
        mockFetchBody: String? = nil
    ) -> QXScriptRunResult {
        if let flowID, let flow = flow(flowID) {
            let reqDecoded = BodyCodec.decodeForDisplay(body: flow.requestFinal.body, headers: flow.requestFinal.headers)
            let reqBody = String(data: reqDecoded.data, encoding: .utf8) ?? ""
            let resp = flow.responseOriginal ?? flow.responseFinal
            let respDecoded = resp.map { BodyCodec.decodeForDisplay(body: $0.body, headers: $0.headers) }
            let respBody = respDecoded.flatMap { String(data: $0.data, encoding: .utf8) } ?? ""
            return QXScriptEngine.run(
                script: script,
                phase: phase,
                url: flow.urlString,
                method: flow.method,
                requestHeaders: flow.requestFinal.headers,
                requestBody: reqBody,
                responseStatus: resp?.status ?? 200,
                responseHeaders: resp?.headers ?? [],
                responseBody: respBody,
                mockFetchStatus: resp?.status ?? 200,
                mockFetchBody: mockFetchBody ?? respBody
            )
        }
        return QXScriptEngine.run(
            script: script,
            phase: phase,
            url: "https://api.example.com/v1/demo",
            method: "GET",
            requestHeaders: [],
            requestBody: "",
            responseStatus: 200,
            responseHeaders: [Header(name: "Content-Type", value: "application/json")],
            responseBody: "{}",
            mockFetchBody: mockFetchBody ?? "{}"
        )
    }

    private static func shortTime() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }
}
