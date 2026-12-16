import AppKit
import FlowCore
import SwiftUI

/// Default streamlined "AI Rule Workshop" interface for non-technical users:
/// Record app actions -> Hand off via MCP to Antigravity / Claude Code / Codex ->
/// Live trial in Flowkit on iPhone -> One-tap safe export to Quantumult X.
struct AssistantWorkspaceView: View {
    @EnvironmentObject private var model: AppModel
    @State private var taskNameInput = ""
    /// App name typed on the 刚录完 card when the recording was started without one.
    @State private var appNameInput = ""
    @State private var selectedGoal: RecordingGoal = .adblock
    @State private var detailTab: BundleDetailTab = .rules
    @State private var scriptTestResults: [UUID: QXScriptRunResult] = [:]
    @State private var expandedScripts: Set<UUID> = []
    @State private var collapsedPolicyGroups: Set<QXPolicyRole> = []
    @State private var importSheetBundleID: UUID?
    @State private var confirmDeleteID: UUID?

    private enum BundleDetailTab: String, CaseIterable, Identifiable {
        case rules = "规则分组"
        case scripts = "脚本与签到"
        var id: String { rawValue }
    }

    var body: some View {
        HSplitView {
            leftControlColumn
                .frame(minWidth: 340, idealWidth: 375, maxWidth: 440)
            rightWorkbenchColumn
                .frame(minWidth: 540, maxWidth: .infinity)
        }
        .background(FlowColors.canvas)
        .sheet(item: Binding(
            get: { importSheetBundleID.map(SheetBundleIdent.init) },
            set: { importSheetBundleID = $0?.id }
        )) { item in
            PhoneQXImportSheet(bundleID: item.id)
                .environmentObject(model)
        }
        .confirmationDialog(
            "删除这个规则包？",
            isPresented: Binding(
                get: { confirmDeleteID != nil },
                set: { if !$0 { confirmDeleteID = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除规则包", role: .destructive) {
                if let id = confirmDeleteID {
                    model.deleteQXBundle(id)
                }
                confirmDeleteID = nil
            }
            Button("取消", role: .cancel) { confirmDeleteID = nil }
        } message: {
            Text("仅从 Flowkit 列表移除并停用本地试跑，不会修改你 Quantumult X 里的已有配置。")
        }
    }

    // MARK: - Left Column: Health, Recording & QX Rule Box

    private var leftControlColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                environmentHealthCard
                recordingCard
                bundlesListCard
            }
            .padding(16)
        }
        .background(FlowColors.canvas)
    }

    private var environmentHealthCard: some View {
        InsetGroupedCard(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                Text("准备工作")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowColors.inkSecondary)

                // Phone & VPN status row
                HStack(spacing: 10) {
                    AppIconSquare(
                        symbol: model.phoneStatus.activeProxyPhones.isEmpty ? "iphone" : "iphone.radiowaves.left.and.right",
                        color: model.phoneStatus.activeProxyPhones.isEmpty ? FlowColors.blue : FlowColors.green,
                        size: 28
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(phoneStatusTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .lineLimit(1)
                        Text(model.vpnStatusSummary)
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(model.phoneStatus.activeProxyPhones.isEmpty ? "连接手机" : "查看") {
                        model.navigate(.phone)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Inline CA trust reminder if not yet trusted
                if model.caTrusted != true {
                    Divider().overlay(FlowColors.hairline)
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(FlowColors.orange)
                            .font(.system(size: 13))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("HTTPS 证书尚未信任")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlowColors.inkPrimary)
                            Text("信任后才能看清广告 JSON 和签到接口")
                                .font(.system(size: 11))
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                        Spacer()
                        Button(model.installingTrust ? "信任中…" : "一键信任") {
                            model.installTrust()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(model.installingTrust)
                    }
                    if let trustErr = model.caTrustError, !trustErr.isEmpty {
                        Text(trustErr)
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.red)
                            .textSelection(.enabled)
                    }
                }

                Divider().overlay(FlowColors.hairline)

                // MCP Ready Row
                HStack(spacing: 10) {
                    AppIconSquare(symbol: "cpu", color: FlowColors.indigo, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AI 接管接口（MCP）")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text(model.mcpBridgeRunning ? "Antigravity / Claude Code / Codex 可随时连接" : "正在初始化本地桥接…")
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("接入向导") {
                        model.showMCPSetup = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    private var phoneStatusTitle: String {
        switch model.phoneLink {
        case .capturing(let phones):
            return "手机已接入 (\(phones.first ?? ""))"
        case .appOnline:
            return "手机 App 已连上，等手机打开 Wi‑Fi 代理"
        default:
            return "手机还没连上"
        }
    }

    private var recordingCard: some View {
        InsetGroupedCard(padding: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    AppIconSquare(symbol: "record.circle.fill", color: model.activeRecording != nil ? FlowColors.red : FlowColors.blue, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("第 1 步 · 录制你要处理的 App")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text("把这几秒的流量单独打包给 AI，自动过滤无关噪声")
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                }

                if let active = model.activeRecording {
                    // Recording active panel
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(FlowColors.red)
                                .frame(width: 8, height: 8)
                            Text("正在录制：\(active.name)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowColors.inkPrimary)
                            Spacer()
                            Text(active.goal.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(FlowColors.blue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(FlowColors.blue.opacity(0.12), in: Capsule())
                        }

                        HStack(spacing: 12) {
                            metricPill(title: "请求", value: "\(active.flowCount)", color: FlowColors.blue)
                            metricPill(title: "域名", value: "\(active.domainCount)", color: FlowColors.teal)
                            metricPill(title: "疑似广告", value: "\(active.suspiciousAdCount)", color: FlowColors.orange)
                        }

                        Text("现在去手机打开目标 App 操作（看广告 / 点签到 / 刷页面），完成后点下面停止。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)

                        Button {
                            _ = model.stopRecording()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "stop.fill")
                                Text("停止录制并准备好交给 AI")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(FlowColors.red)
                    }
                    .padding(11)
                    .background(FlowColors.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                } else {
                    TextField("App 或场景名（如：小红书、B站，可留空）", text: $taskNameInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))

                    // 4 Goal Chips
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach([RecordingGoal.adblock, .routing, .rewrite, .checkin]) { goal in
                            let selected = selectedGoal == goal
                            Button {
                                selectedGoal = goal
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: goal.symbol)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(selected ? .white : goalColor(goal))
                                    Text(goal.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(selected ? .white : FlowColors.inkPrimary)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? goalColor(goal) : FlowColors.surfaceSubtle.opacity(0.75),
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        let name = taskNameInput
                        let goal = selectedGoal
                        Task {
                            _ = await model.startRecording(name: name, appName: name, goal: goal, autoStartProxy: true, clearPrevious: false)
                            taskNameInput = ""
                            appNameInput = ""
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "record.circle")
                            Text("开始录制（自动开启代理，不影响电脑 VPN）")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                    }
                    .buttonStyle(.borderedProminent)

                    if let latest = model.recordings.first {
                        Divider().overlay(FlowColors.hairline)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("刚录完：\(latest.name)\(latest.appName.map { $0 == latest.name ? "" : " · \($0)" } ?? "")")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text("\(latest.domainCount) 域名 · \(latest.flowCount) 请求")
                                    .font(.system(size: 11))
                                    .foregroundStyle(FlowColors.inkSecondary)
                            }
                            if latest.appName == nil {
                                TextField("这是哪个 App？如：什么值得买（会写进指令）", text: $appNameInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12.5))
                                    .onSubmit { model.setAppName(appNameInput, forRecording: latest.id) }
                            }
                            Button {
                                if latest.appName == nil && !appNameInput.trimmingCharacters(in: .whitespaces).isEmpty {
                                    model.setAppName(appNameInput, forRecording: latest.id)
                                }
                                model.copy(model.aiPrompt(for: model.recording(for: latest.id.uuidString)), note: "已复制 AI 分析指令，直接发给 Antigravity / Claude Code / Codex")
                            } label: {
                                Label("复制一句话指令发给 AI 分析", systemImage: "doc.on.doc")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }

    private var bundlesListCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quantumult X 规则箱")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowColors.inkSecondary)
                Spacer()
                Text("\(model.qxBundles.count) 套")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkTertiary)
            }
            .padding(.horizontal, 4)

            if model.qxBundles.isEmpty {
                InsetGroupedCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("还没有生成的规则包")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text("通过 Antigravity / Claude Code / Codex 调用 flowkit MCP 分析流量后，规则包会实时出现在这里。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(model.qxBundles) { bundle in
                    let isSelected = model.selectedBundle?.id == bundle.id
                    let hits = model.trialHitCounts[bundle.id] ?? 0
                    Button {
                        model.selectedBundleID = bundle.id
                        detailTab = .rules
                    } label: {
                        HStack(spacing: 10) {
                            AppIconSquare(symbol: bundle.category.symbol, color: categoryColor(bundle.category), size: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(bundle.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                        .lineLimit(1)
                                    if bundle.trialEnabled && bundle.hasTrialEligibleRules {
                                        Text(hits > 0 ? "试跑中 · 命中 \(hits)" : "试跑中")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(FlowColors.green)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(FlowColors.green.opacity(0.14), in: Capsule())
                                    } else if bundle.exportedAt != nil {
                                        Text("已同步")
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(FlowColors.blue)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(FlowColors.blue.opacity(0.12), in: Capsule())
                                    }
                                }
                                Text(bundleSubtitle(bundle))
                                    .font(.system(size: 11))
                                    .foregroundStyle(FlowColors.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(FlowColors.inkTertiary)
                        }
                        .padding(11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(isSelected ? FlowColors.rowHighlight : FlowColors.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(isSelected ? FlowColors.blue.opacity(0.55) : FlowColors.hairline, lineWidth: isSelected ? 1.2 : 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Right Column: Empty Guide or Bundle Workbench

    @ViewBuilder
    private var rightWorkbenchColumn: some View {
        if let bundle = model.selectedBundle {
            bundleWorkbench(bundle)
        } else {
            emptyWelcomeWorkbench
        }
    }

    private var emptyWelcomeWorkbench: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                InsetGroupedCard(padding: 22) {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            AppIconSquare(symbol: "sparkles", color: FlowColors.indigo, size: 42)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("让 AI 替你搞定去广告、分流、重写与自动签到")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                Text("不用看复杂报文，也不用背 Quantumult X 语法——只管用手机点几下，剩下的交给你的 AI 助手。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(FlowColors.inkSecondary)
                            }
                        }

                        VStack(spacing: 10) {
                            guideStep(num: "1", color: FlowColors.indigo, title: "把 Flowkit 接入你的 AI（只需一次）", desc: "支持 Antigravity (agy)、Claude Code、Codex，通过标准 MCP 脱敏读取抓包，绝不泄漏 Cookie/Token。")
                            guideStep(num: "2", color: FlowColors.blue, title: "录制 App 操作，用大白话告诉 AI 要干嘛", desc: "在左侧点「开始录制」，或者直接对 AI 说“帮我开始录制去广告”，去手机点开目标 App 即可。")
                            guideStep(num: "3", color: FlowColors.green, title: "先本地试跑验收，满意后一键导入 Quantumult X", desc: "AI 会把规则推送到这里，先开「本地试跑」在手机上刷一下验效果，确认有效再同步到 QX iCloud Scripts。")
                        }

                        HStack(spacing: 10) {
                            Button {
                                model.showMCPSetup = true
                            } label: {
                                Label("接入 Antigravity / Claude Code / Codex", systemImage: "cpu")
                                    .font(.system(size: 13, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.borderedProminent)

                            Button {
                                model.navigate(.phone)
                            } label: {
                                Label("连接手机", systemImage: "qrcode")
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                ChangeableExplainerCard()

                // Quick overview of recent captured domains even before AI creates a bundle
                if !model.recentAssistantDomains.isEmpty {
                    InsetGroupedCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("最近捕获到的主要域名（已自动预标注）")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                Spacer()
                                Button("复制指令让 AI 分析") {
                                    model.copy(model.aiPrompt(for: model.recordings.first), note: "已复制分析指令")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            ForEach(model.recentAssistantDomains) { item in
                                HStack(spacing: 8) {
                                    Text(item.host)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    ForEach(item.tags.prefix(2), id: \.self) { tag in
                                        tagBadge(tag)
                                    }
                                    Text("\(item.requestCount) 次")
                                        .font(.system(size: 11))
                                        .foregroundStyle(FlowColors.inkTertiary)
                                        .frame(width: 46, alignment: .trailing)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func bundleWorkbench(_ bundle: QXRuleBundle) -> some View {
        let hits = model.trialHitCounts[bundle.id] ?? 0
        let hasScriptsOrTasks = !bundle.scripts.isEmpty || !bundle.tasks.isEmpty
        return VStack(spacing: 0) {
            // Sticky Header Card
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    AppIconSquare(symbol: bundle.category.symbol, color: categoryColor(bundle.category), size: 38)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(bundle.name)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        if !bundle.summary.isEmpty {
                            Text(bundle.summary)
                                .font(.system(size: 12.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                        HStack(spacing: 6) {
                            if bundle.enabledDirectCount > 0 {
                                summaryPill("直连 \(bundle.enabledDirectCount)", color: FlowColors.green)
                            }
                            if bundle.enabledProxyCount > 0 {
                                summaryPill("代理 \(bundle.enabledProxyCount)", color: FlowColors.blue)
                            }
                            if bundle.enabledRejectCount > 0 {
                                summaryPill("去广告拦截 \(bundle.enabledRejectCount)", color: FlowColors.red)
                            }
                            let rw = bundle.rewrites.filter(\.enabled).count
                            if rw > 0 {
                                summaryPill("重写 \(rw)", color: FlowColors.purple)
                            }
                            let tk = bundle.tasks.filter(\.enabled).count
                            if tk > 0 {
                                summaryPill("定时签到 \(tk)", color: FlowColors.orange)
                            }
                        }
                        .padding(.top, 2)
                    }
                    Spacer()
                    Button(role: .destructive) {
                        confirmDeleteID = bundle.id
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .help("删除这个规则包")
                }

                // Primary Hero CTA: Send straight to iPhone QX + optional Trial switch when applicable
                HStack(spacing: 12) {
                    Button {
                        importSheetBundleID = bundle.id
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 14, weight: .semibold))
                            Text("发到手机 QX（扫码 / 隔空投送一键加）")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)

                    if bundle.hasTrialEligibleRules {
                        HStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { bundle.trialEnabled },
                                set: { enabled in
                                    _ = model.setTrialMode(bundleID: bundle.id, enabled: enabled)
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(bundle.trialEnabled ? "本地试跑中" : "先本地试跑")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(bundle.trialEnabled ? FlowColors.green : FlowColors.inkPrimary)
                                    Text(bundle.trialEnabled
                                        ? (hits > 0 ? "已实时拦/改 \(hits) 条" : "去手机刷新验效果")
                                        : "先在代理试跑去广告/重写")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(FlowColors.inkSecondary)
                                }
                            }
                            .toggleStyle(.switch)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            (bundle.trialEnabled ? FlowColors.green.opacity(0.11) : FlowColors.surfaceSubtle.opacity(0.65)),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                    } else {
                        Spacer()
                        Label("已就绪，扫码即自动导入手机圈 X", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FlowColors.green)
                    }
                }

                if hasScriptsOrTasks {
                    Picker("", selection: $detailTab) {
                        ForEach(BundleDetailTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                }
            }
            .padding(16)
            .background(FlowColors.surface)

            Divider().overlay(FlowColors.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if hasScriptsOrTasks && detailTab == .scripts {
                        scriptsAndTasksSection(bundle)
                    } else {
                        groupedFiltersSection(bundle)
                        if !bundle.rewrites.isEmpty {
                            rewritesSection(bundle)
                        }
                    }
                }
                .padding(16)
            }
            .background(FlowColors.canvas)
        }
    }

    // MARK: - Bundle Detail Sections (Grouped & Crystal Clear)

    @ViewBuilder
    private func groupedFiltersSection(_ bundle: QXRuleBundle) -> some View {
        let groups: [(role: QXPolicyRole, title: String, subtitle: String, symbol: String, color: Color, rules: [QXFilterRule])] = [
            (
                .direct,
                "国内直连",
                "直连不走代理，保证国内 IP 属地准确与高速加载",
                "arrow.turn.down.right",
                FlowColors.green,
                bundle.directFilters
            ),
            (
                .proxy,
                "走代理",
                "海外服务或国内直连超时域名，自动走代理节点",
                "globe",
                FlowColors.blue,
                bundle.proxyFilters
            ),
            (
                .reject,
                "去广告与防追踪拦截",
                "顺手拦掉开屏/信息流广告 SDK 与埋点；不想拦截可一键关闭整组",
                "hand.raised.slash.fill",
                FlowColors.red,
                bundle.rejectFilters
            ),
        ].filter { !$0.rules.isEmpty }

        if groups.isEmpty && bundle.rewrites.isEmpty {
            InsetGroupedCard {
                Text("这套规则包暂时还没有域名规则。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FlowColors.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            ForEach(groups, id: \.role) { group in
                let enabledCount = group.rules.filter(\.enabled).count
                let allEnabled = enabledCount > 0
                let isCollapsed = collapsedPolicyGroups.contains(group.role)

                InsetGroupedCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            AppIconSquare(symbol: group.symbol, color: group.color, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(group.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                    Text("\(enabledCount) / \(group.rules.count) 条")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(group.color)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(group.color.opacity(0.13), in: Capsule())
                                }
                                Text(group.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(FlowColors.inkSecondary)
                            }
                            Spacer()

                            Toggle(isOn: Binding(
                                get: { allEnabled },
                                set: { next in
                                    model.setFilterGroupEnabled(bundleID: bundle.id, role: group.role, enabled: next)
                                }
                            )) {
                                Text(allEnabled ? "已启用" : "已关闭")
                                    .font(.system(size: 11))
                                    .foregroundStyle(FlowColors.inkSecondary)
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Button {
                                if isCollapsed {
                                    collapsedPolicyGroups.remove(group.role)
                                } else {
                                    collapsedPolicyGroups.insert(group.role)
                                }
                            } label: {
                                Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(FlowColors.inkSecondary)
                                    .frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain)
                            .help(isCollapsed ? "展开列表" : "收起列表")
                        }

                        if !isCollapsed {
                            Divider().overlay(FlowColors.hairline)
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(group.rules) { rule in
                                    HStack(alignment: .top, spacing: 10) {
                                        Toggle("", isOn: Binding(
                                            get: { rule.enabled },
                                            set: { next in toggleFilter(bundle: bundle, ruleID: rule.id, enabled: next) }
                                        ))
                                        .labelsHidden()
                                        .toggleStyle(.checkbox)
                                        .padding(.top, 2)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(rule.pattern)
                                                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(rule.enabled ? FlowColors.inkPrimary : FlowColors.inkTertiary)
                                                    .strikethrough(!rule.enabled)
                                                    .textSelection(.enabled)
                                                Text(rule.matchType.title)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(FlowColors.inkTertiary)
                                            }
                                            if !rule.reason.isEmpty {
                                                Text(rule.reason)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(rule.enabled ? FlowColors.inkSecondary : FlowColors.inkTertiary)
                                            }
                                        }
                                        Spacer()

                                        Menu {
                                            Button("改为「国内直连」") {
                                                model.setFilterPolicy(bundleID: bundle.id, ruleID: rule.id, policy: .direct)
                                            }
                                            Button("改为「走代理」") {
                                                model.setFilterPolicy(bundleID: bundle.id, ruleID: rule.id, policy: .proxy)
                                            }
                                            Button("改为「去广告拦截」") {
                                                model.setFilterPolicy(bundleID: bundle.id, ruleID: rule.id, policy: .reject)
                                            }
                                            Divider()
                                            Button("删除此条", role: .destructive) {
                                                model.deleteFilterRule(bundleID: bundle.id, ruleID: rule.id)
                                            }
                                        } label: {
                                            policyBadge(rule.policy, custom: rule.customPolicy)
                                        }
                                        .menuStyle(.borderlessButton)
                                        .fixedSize()
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func rewritesSection(_ bundle: QXRuleBundle) -> some View {
        let hosts = QXValidator.resolvedHostnames(for: bundle)
        return InsetGroupedCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("重写与去广告规则（\(bundle.rewrites.count) 条）", systemImage: "wand.and.stars")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Spacer()
                    if !bundle.rewrites.isEmpty {
                        Button("复制重写片段（含 hostname）") {
                            let text = QXExporter.renderRewriteSnippet(bundle)
                            model.copy(text, note: "已复制重写规则（已自动附带 hostname）")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if !hosts.isEmpty {
                    HStack(spacing: 6) {
                        Text("自动附带 MITM hostname：")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FlowColors.inkSecondary)
                        Text(hosts.joined(separator: ", "))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(FlowColors.teal)
                            .textSelection(.enabled)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(FlowColors.teal.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if bundle.rewrites.isEmpty {
                    Text("这套方案没有接口重写规则。")
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkTertiary)
                } else {
                    ForEach(bundle.rewrites) { rule in
                        HStack(alignment: .top, spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { rule.enabled },
                                set: { next in toggleRewrite(bundle: bundle, ruleID: rule.id, enabled: next) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .padding(.top, 2)

                            Text(rule.action.title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(rule.action.isReject ? FlowColors.red : FlowColors.purple)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    (rule.action.isReject ? FlowColors.red : FlowColors.purple).opacity(0.13),
                                    in: Capsule()
                                )

                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.urlRegex)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                    .textSelection(.enabled)
                                if let script = rule.scriptFilename, !script.isEmpty {
                                    Text("关联脚本：\(script)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(FlowColors.indigo)
                                }
                                if !rule.reason.isEmpty {
                                    Text(rule.reason)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(FlowColors.inkSecondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
    }

    private func scriptsAndTasksSection(_ bundle: QXRuleBundle) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            InsetGroupedCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("定时签到任务（\(bundle.tasks.count) 个）", systemImage: "calendar.badge.checkmark")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)

                    if bundle.tasks.isEmpty {
                        Text("这套方案不含定时签到任务。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkTertiary)
                    } else {
                        ForEach(bundle.tasks) { task in
                            HStack(spacing: 10) {
                                Text(task.cron)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(FlowColors.green)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(FlowColors.green.opacity(0.13), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.tag)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                    Text(task.scriptFilename)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(FlowColors.inkSecondary)
                                }
                                Spacer()
                            }
                        }
                    }
                }
            }

            InsetGroupedCard {
                VStack(alignment: .leading, spacing: 12) {
                    Label("配套 JS 脚本（\(bundle.scripts.count) 个）", systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)

                    if bundle.scripts.isEmpty {
                        Text("这套方案无需额外 JS 脚本。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkTertiary)
                    } else {
                        ForEach(bundle.scripts) { script in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Text(script.filename)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                    Text(script.kind.title)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(FlowColors.indigo)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(FlowColors.indigo.opacity(0.12), in: Capsule())
                                    Spacer()
                                    Button("沙盒自测") {
                                        let linkedPhase = bundle.rewrites.first(where: { $0.scriptFilename == script.filename })?.action.scriptPhase
                                        let fallbackPhase: QXScriptPhase = {
                                            switch script.kind {
                                            case .requestHeaderCapture, .requestRewrite: return .requestHeader
                                            case .responseHeaderRewrite: return .responseHeader
                                            case .responseRewrite, .checkinTask: return .responseBody
                                            }
                                        }()
                                        let phase = linkedPhase ?? fallbackPhase
                                        let res = model.testQXScript(script: script.content, phase: phase, flowID: model.flows.first?.id)
                                        scriptTestResults[script.id] = res
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button(expandedScripts.contains(script.id) ? "收起代码" : "查看代码") {
                                        if expandedScripts.contains(script.id) {
                                            expandedScripts.remove(script.id)
                                        } else {
                                            expandedScripts.insert(script.id)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                if !script.description.isEmpty {
                                    Text(script.description)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(FlowColors.inkSecondary)
                                }

                                if let test = scriptTestResults[script.id] {
                                    let hdrNote = (test.modifiedHeaders.map { $0.isEmpty ? "" : "，已改写 \($0.count) 个头部" }) ?? ""
                                    HStack(spacing: 6) {
                                        Image(systemName: test.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                            .foregroundStyle(test.ok ? FlowColors.green : FlowColors.red)
                                        Text(test.ok
                                            ? "语法与沙盒运行正常（耗时 \(Int(test.durationMs.rounded()))ms，\(test.doneCalled ? "已调用 $done" : "未触发 $done")\(hdrNote)）"
                                            : "运行报错：\(test.error ?? "未知错误")")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(test.ok ? FlowColors.green : FlowColors.red)
                                    }
                                }

                                if expandedScripts.contains(script.id) {
                                    ScrollView(.horizontal) {
                                        Text(script.content)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(FlowColors.inkPrimary)
                                            .textSelection(.enabled)
                                            .padding(10)
                                    }
                                    .frame(maxHeight: 220)
                                    .background(FlowColors.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func bundleSubtitle(_ bundle: QXRuleBundle) -> String {
        var parts: [String] = []
        if bundle.enabledDirectCount > 0 { parts.append("直连 \(bundle.enabledDirectCount)") }
        if bundle.enabledProxyCount > 0 { parts.append("代理 \(bundle.enabledProxyCount)") }
        if bundle.enabledRejectCount > 0 { parts.append("去广告 \(bundle.enabledRejectCount)") }
        let rw = bundle.rewrites.filter(\.enabled).count
        if rw > 0 { parts.append("重写 \(rw)") }
        let tk = bundle.tasks.filter(\.enabled).count
        if tk > 0 { parts.append("签到 \(tk)") }
        return parts.isEmpty ? "\(bundle.category.title) · 暂无启用规则" : parts.joined(separator: " · ")
    }

    private func summaryPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func toggleFilter(bundle: QXRuleBundle, ruleID: UUID, enabled: Bool) {
        var copy = bundle
        if let idx = copy.filters.firstIndex(where: { $0.id == ruleID }) {
            copy.filters[idx].enabled = enabled
            model.updateQXBundle(copy)
        }
    }

    private func toggleRewrite(bundle: QXRuleBundle, ruleID: UUID, enabled: Bool) {
        var copy = bundle
        if let idx = copy.rewrites.firstIndex(where: { $0.id == ruleID }) {
            copy.rewrites[idx].enabled = enabled
            model.updateQXBundle(copy)
        }
    }

    private func guideStep(num: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(desc)
                    .font(.system(size: 12))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
        }
    }

    private func metricPill(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(FlowColors.inkSecondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func policyBadge(_ role: QXPolicyRole, custom: String?) -> some View {
        let color: Color = {
            switch role {
            case .reject: return FlowColors.red
            case .proxy: return FlowColors.blue
            case .direct: return FlowColors.green
            }
        }()
        let label = custom.flatMap { $0.isEmpty ? nil : $0 } ?? role.title
        return Text(label)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .frame(minWidth: 46)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func tagBadge(_ tag: String) -> some View {
        let info: (text: String, color: Color) = {
            switch tag {
            case "likelyAd": return ("疑似广告", FlowColors.red)
            case "likelyTracker": return ("埋点", FlowColors.orange)
            case "likelyProxy": return ("海外/代理", FlowColors.blue)
            case "likelyDirectCN": return ("国内直连", FlowColors.green)
            case "likelyCheckin": return ("疑似签到", FlowColors.purple)
            case "hasErrors": return ("异常", FlowColors.red)
            default: return (tag, FlowColors.grayTile)
            }
        }()
        return Text(info.text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(info.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(info.color.opacity(0.13), in: Capsule())
    }

    private func goalColor(_ goal: RecordingGoal) -> Color {
        switch goal {
        case .adblock: return FlowColors.red
        case .routing: return FlowColors.blue
        case .rewrite: return FlowColors.purple
        case .checkin: return FlowColors.green
        case .general: return FlowColors.indigo
        }
    }

    private func categoryColor(_ category: QXBundleCategory) -> Color {
        switch category {
        case .adblock: return FlowColors.red
        case .routing: return FlowColors.blue
        case .rewrite: return FlowColors.purple
        case .checkin: return FlowColors.green
        case .mixed: return FlowColors.indigo
        }
    }
}

private struct SheetBundleIdent: Identifiable {
    let id: UUID
}
