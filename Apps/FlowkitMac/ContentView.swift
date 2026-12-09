import FlowCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var showFilters = false
    @State private var dropTargeted = false

    var body: some View {
        Group {
            if model.uiMode == .assistant {
                AssistantWorkspaceView()
            } else {
                NavigationSplitView {
                    SidebarView()
                        .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
                } detail: {
                    HSplitView {
                        FlowListView()
                            .frame(minWidth: 420, idealWidth: 660, maxWidth: .infinity)
                            .layoutPriority(1)
                        InspectorPane()
                            .frame(minWidth: 400, idealWidth: 560, maxWidth: .infinity)
                    }
                    .background(FlowColors.canvas)
                }
                .searchable(text: $model.search, placement: .toolbar, prompt: "搜索域名、路径、状态码…")
                .searchScopes($model.searchScope) {
                    ForEach(SearchScope.allCases) { Text($0.rawValue).tag($0) }
                }
            }
        }
        .navigationTitle(model.uiMode == .assistant ? "Flowkit · AI 规则管家" : (model.sessionName ?? "Flowkit"))
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        .sheet(isPresented: $model.showPhone) { PhoneSheet() }
        .sheet(isPresented: $model.showOnboarding) { OnboardingView() }
        .sheet(isPresented: $model.showMCPSetup) {
            #if !APP_STORE
            MCPSetupSheet()
            #endif
        }
        .sheet(isPresented: $model.showManualProxy) { ManualProxySheet() }
        .confirmationDialog(
            model.pendingDeletion?.title ?? "",
            isPresented: Binding(
                get: { model.pendingDeletion != nil },
                set: { if !$0 { model.pendingDeletion = nil } }
            ),
            presenting: model.pendingDeletion
        ) { deletion in
            Button(deletion.actionTitle, role: .destructive) { model.confirmPendingDeletion() }
            Button("取消", role: .cancel) { model.pendingDeletion = nil }
        } message: { deletion in
            Text(deletion.message)
        }
        .alert("需要处理", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorText ?? "")
        }
        .onChange(of: model.selection) { _, _ in
            if let flow = model.selected { model.syncEditor(flow) }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in model.openSession(at: url) }
                }
            }
            return true
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(FlowColors.blue, style: StrokeStyle(lineWidth: 2.5, dash: [8]))
                    .overlay(
                        Label("松开打开 .har / .flowkit 会话", systemImage: "arrow.down.doc.fill")
                            .font(.title3.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.regularMaterial, in: Capsule())
                    )
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
    }

    private var subtitle: String {
        if model.uiMode == .assistant {
            var parts: [String] = []
            if let active = model.activeRecording {
                parts.append("正在录制「\(active.name)」")
            } else if model.running {
                parts.append("代理运行中 · :\(model.activePort)")
            } else {
                parts.append("就绪")
            }
            if model.activeTrialBundleCount > 0 {
                parts.append("试跑中 \(model.activeTrialBundleCount) 套")
            }
            if model.mcpBridgeRunning {
                parts.append("MCP 已就绪")
            }
            return parts.joined(separator: " · ")
        }
        if model.running {
            var parts = ["抓包中 · \(model.listenAddress)"]
            if model.systemProxy { parts.append("系统代理") }
            if model.allowLAN { parts.append("手机可连") }
            return parts.joined(separator: " · ")
        }
        return model.demoMode ? "演示数据" : "未在抓包"
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.errorText != nil },
            set: { if !$0 { model.errorText = nil } }
        )
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            if model.uiMode == .developer {
                // Quantumult X inspired unified capture pill + mode menu
                HStack(spacing: 4) {
                    Button {
                        Task { await model.toggleQuickCapture() }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(model.running ? FlowColors.green : FlowColors.inkTertiary)
                                .frame(width: 8, height: 8)
                            Text(model.running ? "停止抓包" : "开始抓包")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            (model.running ? FlowColors.green.opacity(0.14) : FlowColors.blue.opacity(0.13)),
                            in: Capsule()
                        )
                        .foregroundStyle(model.running ? FlowColors.green : FlowColors.blue)
                    }
                    .buttonStyle(.plain)
                    .help(model.running ? "停止抓包并还原系统代理（⌘R）" : "一键启动本地代理并接管 macOS 系统代理（⌘R）")

                    Menu {
                        Text("监听地址：\(model.listenAddress)")
                        Divider()
                        Button {
                            Task {
                                if !model.running { await model.start() }
                                if model.running { model.setSystemProxy(!model.systemProxy) }
                            }
                        } label: {
                            Label(Distribution.isAppStore ? "设置 macOS 系统代理…" : (model.systemProxy ? "关闭 macOS 系统代理（仅保留端口监听）" : "接管 macOS 系统代理"), systemImage: "network")
                        }
                        Button {
                            Task { await model.setAllowLAN(!model.allowLAN) }
                        } label: {
                            Label(model.allowLAN ? "关闭手机局域网连接" : "允许手机局域网连接", systemImage: "iphone.radiowaves.left.and.right")
                        }
                        Divider()
                        Button("配置监听端口与选项…") { model.openOnboarding(step: 2) }
                    } label: {
                        Image(systemName: "chevron.down.circle")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    .menuIndicator(.hidden)
                    .help("代理模式与端口选项")
                }

                Button {
                    model.requestClear()
                } label: {
                    Label("清空", systemImage: "trash")
                }
                .disabled(model.flows.isEmpty)
                .help("清空记录（⌘K）")
            } else if !Distribution.isAppStore {
                Picker("视图模式", selection: $model.uiMode) {
                    ForEach(AppUIMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 168)
                .help("在极简「AI 助手」与完整「高级抓包」界面之间一键切换")
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if model.uiMode == .developer {
                // The AI assistant needs the MCP helper, which the App Store (sandboxed) build cannot host.
                if !Distribution.isAppStore {
                    Picker("视图模式", selection: $model.uiMode) {
                        ForEach(AppUIMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 168)
                    .help("切回极简「AI 助手」模式")
                }

                Button {
                    showFilters.toggle()
                } label: {
                    Label(
                        model.activeFilterCount > 0 ? "过滤 (\(model.activeFilterCount))" : "过滤",
                        systemImage: model.activeFilterCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
                    )
                }
                .popover(isPresented: $showFilters, arrowEdge: .bottom) { FilterPopover() }
                .help("高级过滤条件")

                Button {
                    openWindow(id: "rules")
                } label: {
                    Label(
                        model.activeRuleCount > 0 ? "规则 (\(model.activeRuleCount))" : "规则",
                        systemImage: "wand.and.stars"
                    )
                }
                .help("重写、本地 Mock、环境转发与断点（⇧⌘L）")

                Button {
                    openWindow(id: "composer")
                } label: {
                    Label("调试", systemImage: "paperplane")
                }
                .help("API 调试器（⌘E）")
            }

            if !Distribution.isAppStore {
                Button {
                    model.showMCPSetup = true
                } label: {
                    Label("AI MCP", systemImage: "cpu")
                        .foregroundStyle(model.mcpBridgeRunning ? FlowColors.indigo : .primary)
                }
                .help("连接 Antigravity / Claude Code / Codex（MCP 接入向导）")
            }

            Button {
                model.showPhone = true
            } label: {
                Label("手机", systemImage: model.allowLAN ? "iphone.radiowaves.left.and.right" : "iphone")
                    .foregroundStyle(model.allowLAN ? FlowColors.teal : .primary)
            }
            .help("手机扫码抓包与证书指引")

            Menu {
                if !Distribution.isAppStore {
                    Button {
                        model.showMCPSetup = true
                    } label: {
                        Label("连接 AI 工具（MCP 接入）", systemImage: "cpu")
                    }
                    Divider()
                }
                Button {
                    model.openOnboarding(step: 0)
                } label: {
                    Label("核心功能介绍", systemImage: "sparkles")
                }
                Button {
                    model.openOnboarding(step: 1)
                } label: {
                    Label(model.caTrusted == true ? "HTTPS 证书（已信任）" : "安装与信任 HTTPS 证书", systemImage: "lock.shield")
                }
                Button {
                    model.openOnboarding(step: 2)
                } label: {
                    Label("本机代理与端口设置", systemImage: "network")
                }
                Button {
                    model.openOnboarding(step: 3)
                } label: {
                    Label("手机怎么连上去", systemImage: "qrcode")
                }
            } label: {
                if model.setupIssues > 0 {
                    Label("待配置", systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(FlowColors.orange)
                } else {
                    Label("指南", systemImage: "book.closed")
                }
            }
            .help(model.setupIssues > 0 ? "还有 \(model.setupIssues) 项配置未完成，点击打开引导" : "新手引导、手机连接与功能介绍")
        }
    }
}

struct FilterPopover: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            TextField("HTTP 方法", text: $model.methodFilter, prompt: Text("如 POST"))
            TextField("状态码开头", text: $model.statusFilter, prompt: Text("如 4 或 404"))
            Toggle("隐藏 CONNECT 隧道", isOn: $model.hideConnect)
            Toggle("只看已改写 / Mock 的请求", isOn: $model.onlyRewritten)
            HStack {
                Spacer()
                Button("全部重置") { model.resetFilters() }
            }
        }
        .padding()
        .frame(width: 300)
    }
}

// MARK: - Sidebar (Apple Native Translucent + Colored App Icon Squares)

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var domainQuery = ""

    private var filteredDomains: [DomainNode] {
        let q = domainQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return model.domainTree }
        return model.domainTree.filter { node in
            if node.name.localizedCaseInsensitiveContains(q) { return true }
            return node.hosts?.contains(where: { $0.name.localizedCaseInsensitiveContains(q) }) == true
        }
    }

    var body: some View {
        List(selection: $model.sidebar) {
            Section("网络活动") {
                sidebarRow("全部请求", symbol: "tray.full.fill", color: FlowColors.blue, tag: .all, count: model.flows.count)
                sidebarRow("收藏", symbol: "star.fill", color: FlowColors.orange, tag: .pinned, count: model.pinned.count)
                sidebarRow(
                    "已改写 / Mock",
                    symbol: "wand.and.stars",
                    color: FlowColors.indigo,
                    tag: .modified,
                    count: model.flows.filter { $0.rewritten || $0.mappedNote != nil || $0.isReplay }.count
                )
                sidebarRow("错误", symbol: "exclamationmark.triangle.fill", color: FlowColors.red, tag: .errors, count: model.flows.filter(\.isError).count)
            }

            Section("域名") {
                if model.domainTree.count > 8 {
                    TextField("筛选域名…", text: $domainQuery)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                }
                if model.domainTree.isEmpty {
                    Text("等待抓取流量")
                        .foregroundStyle(FlowColors.inkSecondary)
                        .font(.callout)
                } else {
                    ForEach(filteredDomains) { node in
                        if let hosts = node.hosts {
                            DisclosureGroup {
                                ForEach(hosts) { host in
                                    domainRow(host.name, count: host.count, tag: .host(host.name), host: host.name)
                                }
                            } label: {
                                domainRow(node.name, count: node.count, tag: .domain(node.name), host: nil)
                            }
                        } else {
                            domainRow(node.name, count: node.count, tag: .host(node.name), host: node.name)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func sidebarRow(_ title: String, symbol: String, color: Color, tag: SidebarItem, count: Int) -> some View {
        HStack(spacing: 9) {
            AppIconSquare(symbol: symbol, color: color, size: 20)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(FlowColors.inkSecondary)
            }
        }
        .padding(.vertical, 1)
        .tag(tag)
    }

    private func domainRow(_ name: String, count: Int, tag: SidebarItem, host: String?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "globe")
                .font(.system(size: 12))
                .foregroundStyle(FlowColors.inkSecondary)
            Text(name)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text("\(count)")
                .font(.system(size: 11, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(FlowColors.inkSecondary)
        }
        .tag(tag)
        .contextMenu {
            Button("复制域名") { model.copy(name) }
            Button("不解密 \(name)") { model.addBypass(host ?? "*.\(name)") }
            Divider()
            Button("对它加断点…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .breakpoint)
                openWindow(id: "rules")
            }
            Button("对它加重写规则…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .rewrite)
                openWindow(id: "rules")
            }
            Button("转发到其他主机（Map Remote）…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .mapRemote)
                openWindow(id: "rules")
            }
        }
    }
}

// MARK: - Airy Network Activity Stream (Quantumult X Inspired)

struct FlowListView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var sortPreset: SortPreset = .newest

    enum SortPreset: String, CaseIterable, Identifiable {
        case newest = "最新优先"
        case slowest = "耗时最长"
        case largest = "体积最大"
        case status = "状态码"
        var id: String { rawValue }

        var comparator: KeyPathComparator<Flow> {
            switch self {
            case .newest: return KeyPathComparator(\Flow.startedAt, order: .reverse)
            case .slowest: return KeyPathComparator(\Flow.sortDuration, order: .reverse)
            case .largest: return KeyPathComparator(\Flow.responseSize, order: .reverse)
            case .status: return KeyPathComparator(\Flow.sortStatus, order: .reverse)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            diagnosticBanner
            filterBar
            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)
            if model.visible.isEmpty {
                emptyState
            } else {
                activityList
            }
        }
        .background(FlowColors.surface)
    }

    @ViewBuilder
    private var diagnosticBanner: some View {
        if model.running && !model.systemProxy && !model.allowLAN && model.dismissedBannerKey != "proxy" {
            bannerRow(
                key: "proxy",
                symbol: "network.slash",
                tint: FlowColors.orange,
                text: "代理正在监听 \(model.listenAddress)，但未接管系统代理，浏览器流量暂不会进入",
                actionTitle: "一键接管系统代理"
            ) {
                model.setSystemProxy(true)
            }
        } else if model.running && model.caTrusted != true && model.dismissedBannerKey != "ca" {
            bannerRow(
                key: "ca",
                symbol: "lock.open.fill",
                tint: FlowColors.orange,
                text: "尚未信任 HTTPS 根证书，加密请求暂无法查看明文正文",
                actionTitle: "一键信任证书"
            ) {
                model.openOnboarding(step: 1)
            }
        }
    }

    private func bannerRow(key: String, symbol: String, tint: Color, text: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(FlowColors.inkPrimary)
                .lineLimit(1)
            Spacer()
            Button(actionTitle, action: action)
                .buttonStyle(.borderedProminent)
                .tint(tint)
                .controlSize(.small)
            Button {
                model.dismissedBannerKey = key
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            .buttonStyle(.plain)
            .help("暂时隐藏提示")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.10))
        .overlay(alignment: .bottom) {
            Rectangle().fill(tint.opacity(0.22)).frame(height: 0.5)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    chip("全部", symbol: nil, selected: model.kindFilter == nil) { model.kindFilter = nil }
                    ForEach([FlowKind.json, .document, .image, .script, .style, .websocket, .media, .other]) { kind in
                        chip(Self.kindLabel(kind), symbol: kind.symbol, selected: model.kindFilter == kind) {
                            model.kindFilter = model.kindFilter == kind ? nil : kind
                        }
                    }
                }
                .padding(.vertical, 8)
            }

            Menu {
                ForEach(SortPreset.allCases) { preset in
                    Button {
                        sortPreset = preset
                        model.sortOrder = [preset.comparator]
                    } label: {
                        HStack {
                            Text(preset.rawValue)
                            if sortPreset == preset { Image(systemName: "checkmark") }
                        }
                    }
                }
            } label: {
                Label(sortPreset.rawValue, systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .background(FlowColors.surface)
    }

    private static func kindLabel(_ kind: FlowKind) -> String {
        switch kind {
        case .json: return "接口 JSON"
        case .document: return "网页"
        default: return kind.title
        }
    }

    private func chip(_ title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5))
                }
                Text(title)
            }
            .font(.system(size: 12, weight: selected ? .semibold : .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                selected ? FlowColors.blue.opacity(0.14) : FlowColors.surfaceSubtle.opacity(0.75),
                in: Capsule()
            )
            .foregroundStyle(selected ? FlowColors.blue : FlowColors.inkPrimary)
        }
        .buttonStyle(.plain)
    }

    private var activityList: some View {
        List(model.visible, selection: $model.selection) { flow in
            ActivityFlowRow(
                flow: flow,
                pinned: model.pinned.contains(flow.id),
                mark: model.marks[flow.id]
            )
            .tag(flow.id)
            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            .listRowSeparator(.visible, edges: .bottom)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(FlowColors.surface)
        .contextMenu(forSelectionType: UUID.self) { ids in
            FlowActionsMenu(ids: ids)
        } primaryAction: { ids in
            guard let id = ids.first, let flow = model.flow(id) else { return }
            model.loadComposer(from: flow)
            openWindow(id: "composer")
        }
        .onDeleteCommand { model.requestDelete(model.selection) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.flows.isEmpty {
            VStack(spacing: 20) {
                VStack(spacing: 10) {
                    Image("AppLogo")
                        .resizable()
                        .frame(width: 60, height: 60)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)

                    Text(model.running ? "等待网络请求进入…" : "开始抓包")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(FlowColors.inkPrimary)

                    Text(
                        model.running
                            ? (model.systemProxy
                                ? "打开浏览器或任意桌面 App 发起访问，流量会实时出现在这里。"
                                : "已监听 \(model.listenAddress)。开启「系统代理」抓本机，或让手机扫码连接。")
                            : "一键启动代理并自动接管系统流量，停止或退出时自动还原。"
                    )
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(FlowColors.inkSecondary)
                    .frame(maxWidth: 380)
                }

                if !model.running || !model.systemProxy {
                    Button {
                        Task { await model.quickStart() }
                    } label: {
                        Label(model.running ? "接管 macOS 系统代理" : "一键开始抓包", systemImage: "play.fill")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 14)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                }

                // Pure real-workflow onboarding shortcuts (no demo buttons)
                HStack(spacing: 12) {
                    emptyGuideCard(
                        symbol: "iphone.radiowaves.left.and.right",
                        color: FlowColors.teal,
                        title: "手机怎么连上去？",
                        subtitle: "扫码配对 Android / iPhone 抓包"
                    ) {
                        model.openOnboarding(step: 3)
                    }
                    emptyGuideCard(
                        symbol: "book.closed.fill",
                        color: FlowColors.indigo,
                        title: "功能介绍与证书配置",
                        subtitle: "了解改写、Mock、断点与 HTTPS 解密"
                    ) {
                        model.openOnboarding(step: model.caTrusted == true ? 0 : 1)
                    }
                }
                .frame(maxWidth: 440)

                Button {
                    model.openSession()
                } label: {
                    Label("打开本地 .har / .flowkit 会话文件…", systemImage: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.link)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FlowColors.canvas)
        } else {
            ContentUnavailableView {
                Label("没有符合条件的请求", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("调整搜索关键词、域名分类或类型筛选条件。")
            } actions: {
                Button("重置全部筛选") { model.resetFilters() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FlowColors.canvas)
        }
    }

    private func emptyGuideCard(symbol: String, color: Color, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                AppIconSquare(symbol: symbol, color: color, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .strokeBorder(FlowColors.hairline, lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    static func phaseText(_ flow: Flow) -> String {
        switch flow.phase {
        case .active: return "…"
        case .waitingBreakpoint: return "断点"
        case .complete: return "—"
        case .failed: return "失败"
        case .dropped: return "丢弃"
        }
    }
}

private struct ActivityFlowRow: View {
    var flow: Flow
    var pinned: Bool
    var mark: FlowMark?

    var body: some View {
        HStack(spacing: 10) {
            // Optional color tag bar
            if let mark {
                RoundedRectangle(cornerRadius: 2)
                    .fill(mark.color)
                    .frame(width: 3.5, height: 32)
            }

            VStack(alignment: .leading, spacing: 4) {
                // Row 1: Method + Path + Semantic Tags + Status
                HStack(spacing: 7) {
                    MethodBadge(method: flow.method)
                    Text(flow.path.isEmpty ? "/" : flow.path)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(FlowColors.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(flow.urlString)
                    FlowBadges(flow: flow)
                    if pinned {
                        Image(systemName: "star.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(FlowColors.orange)
                    }
                    Spacer(minLength: 6)
                    StatusPill(flow: flow)
                }

                // Row 2: Host + Kind + Tabular Metrics
                HStack(spacing: 10) {
                    Text(flow.host)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Label(flow.kind.title, systemImage: flow.kind.symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(FlowColors.inkTertiary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(flow.durationText)
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle((flow.durationMs ?? 0) > 1000 ? FlowColors.orange : FlowColors.inkSecondary)
                    Text(flow.sizeText)
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(FlowColors.inkTertiary)
                        .frame(minWidth: 46, alignment: .trailing)
                    Text(flow.startedAt, format: .dateTime.hour().minute().second())
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(FlowColors.inkTertiary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

extension Flow {
    var sortStatus: Int { statusCode ?? -1 }
    var sortDuration: Double { durationMs ?? .greatestFiniteMagnitude }
    var kindTitle: String { kind.title }
}

// MARK: - Status Bar

struct StatusBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle()
                    .fill(model.running ? FlowColors.green : FlowColors.inkTertiary)
                    .frame(width: 7, height: 7)
                Text(model.listenAddress)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(FlowColors.inkPrimary)
            }

            Button {
                model.openOnboarding(step: 1)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: model.caTrusted == true ? "lock.shield.fill" : "lock.open.fill")
                    Text(model.caTrusted == true ? "HTTPS 证书已信任" : "证书未信任")
                }
                .foregroundStyle(model.caTrusted == true ? FlowColors.green : FlowColors.orange)
            }
            .buttonStyle(.plain)

            if model.systemProxy {
                Label("系统代理已接管", systemImage: "network")
                    .foregroundStyle(FlowColors.blue)
            }
            if model.allowLAN {
                let hasTraffic = !model.phoneStatus.activeProxyPhones.isEmpty
                let hasApp = model.phoneStatus.liveViewerCount > 0 || !model.phoneStatus.pairedAddresses.isEmpty
                Button { model.showPhone = true } label: {
                    Label(
                        hasTraffic ? "手机抓包中" : hasApp ? "手机已配对" : "等待手机扫码",
                        systemImage: hasTraffic ? "iphone.radiowaves.left.and.right" : "iphone"
                    )
                    .foregroundStyle(hasTraffic ? FlowColors.green : hasApp ? FlowColors.blue : FlowColors.teal)
                }
                .buttonStyle(.plain)
            }

            if model.running {
                Button { model.showPhone = true } label: {
                    Label(model.vpnCompactLabel, systemImage: "globe")
                        .foregroundStyle(model.vpnSharingActive ? FlowColors.green : FlowColors.inkSecondary)
                }
                .buttonStyle(.plain)
                .help("当前出站出口：\(model.vpnStatusSummary)（点击配置或测试外网）")
            }

            let waiting = model.waitingBreakpoints.count
            if waiting > 0 {
                Button {
                    model.selectNextBreakpoint()
                    if let first = model.waitingBreakpoints.first { model.select(first.id) }
                } label: {
                    Label("\(waiting) 个断点等待放行", systemImage: "pause.circle.fill")
                        .foregroundStyle(FlowColors.orange)
                }
                .buttonStyle(.plain)
            }

            Text(model.statusMessage)
                .foregroundStyle(FlowColors.inkSecondary)
                .lineLimit(1)

            Spacer()

            Text("显示 \(model.visible.count) / 共 \(model.flows.count) 条")
                .font(.system(.caption, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(FlowColors.inkSecondary)
        }
        .font(.caption)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .top) {
            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)
        }
    }
}
