import FlowCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var dropTargeted = false

    var body: some View {
        // One window frame for every feature: the sidebar, toolbar and status bar never change;
        // only the detail area follows the sidebar selection.
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
        } detail: {
            detail
                .background(FlowColors.canvas)
        }
        .searchable(text: $model.search, placement: .toolbar, prompt: "搜索域名、路径、状态码…")
        .searchScopes($model.searchScope) {
            ForEach(SearchScope.allCases) { Text($0.rawValue).tag($0) }
        }
        .onChange(of: model.search) { _, text in
            // Searching always means "find a request": jump to the list from any page.
            if !text.isEmpty, !(model.sidebar?.isTraffic ?? true) { model.navigate(.all) }
        }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        .task {
            // Let the sidebar list load its rows first, then select the restored page.
            try? await Task.sleep(for: .milliseconds(150))
            model.applyLaunchPage()
        }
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

    @ViewBuilder
    private var detail: some View {
        switch model.sidebar ?? .all {
        case .phone:
            PhoneConnectView()
        case .assistant:
            AssistantWorkspaceView()
        case .rules:
            RulesWorkspace()
        case .setup:
            SetupView()
        default:
            HSplitView {
                FlowListView()
                    .frame(minWidth: 420, idealWidth: 660, maxWidth: .infinity)
                    .layoutPriority(1)
                InspectorPane()
                    .frame(minWidth: 400, idealWidth: 560, maxWidth: .infinity)
            }
        }
    }

    private var title: String {
        let page = model.sidebar ?? .all
        if page.isTraffic, let session = model.sessionName { return session }
        return page.pageTitle
    }

    /// The same global status on every page.
    private var subtitle: String {
        var parts: [String] = []
        if let active = model.activeRecording {
            parts.append("正在录制「\(active.name)」")
        }
        if model.running {
            parts.append("抓包中 · \(model.listenAddress)")
            if model.systemProxy { parts.append("系统代理") }
            if model.allowLAN { parts.append("手机可连") }
        } else {
            parts.append(model.demoMode ? "演示数据" : "未在抓包")
        }
        if model.activeTrialBundleCount > 0 {
            parts.append("试跑中 \(model.activeTrialBundleCount) 套")
        }
        return parts.joined(separator: " · ")
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.errorText != nil },
            set: { if !$0 { model.errorText = nil } }
        )
    }

    /// Identical on every page: capture control on the left, help on the right (search sits after it).
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            CaptureControl()
        }

        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button {
                    model.openOnboarding(step: 0)
                } label: {
                    Label("新手引导与配置…", systemImage: "sparkles")
                }
                Button {
                    model.navigate(.phone)
                } label: {
                    Label("手机怎么连？", systemImage: "qrcode")
                }
                Button {
                    model.navigate(.setup)
                } label: {
                    Label(model.caTrusted == true ? "HTTPS 证书（已信任）" : "安装与信任 HTTPS 证书", systemImage: "lock.shield")
                }
                #if !APP_STORE
                Divider()
                Button {
                    model.showMCPSetup = true
                } label: {
                    Label("连接 AI 工具（MCP）…", systemImage: "cpu")
                }
                #endif
            } label: {
                Label("帮助", systemImage: "questionmark.circle")
            }
            .help("新手引导、手机连接与证书")
            .accessibilityLabel("帮助")
        }
    }
}

/// Start / stop capture pill plus the proxy options menu. Lives at the same toolbar spot on every page.
struct CaptureControl: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            if model.running {
                Button {
                    Task { await model.toggleQuickCapture() }
                } label: {
                    captureLabel("停止抓包", tint: FlowColors.green, showsMenu: false)
                }
                .buttonStyle(.plain)
                .help("停止抓包并还原系统代理（⌘R）")
            } else {
                // Not capturing yet: the first question is which device, the same choice as the empty list.
                Menu {
                    Button {
                        Task { await model.quickStart() }
                    } label: {
                        Label("抓这台 Mac（⌘R）", systemImage: "desktopcomputer")
                    }
                    Button {
                        model.navigate(.phone)
                    } label: {
                        Label("抓手机或平板", systemImage: "iphone.radiowaves.left.and.right")
                    }
                } label: {
                    captureLabel("开始抓包", tint: FlowColors.blue, showsMenu: true)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("选择抓这台 Mac 还是手机、平板")
                .accessibilityLabel("开始抓包，选择设备")
            }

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
                Button("端口与选项…") { model.navigate(.setup) }
            } label: {
                Image(systemName: "chevron.down.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            .menuIndicator(.hidden)
            .help("代理模式与端口选项")
            .accessibilityLabel("代理模式与端口选项")
        }
    }

    private func captureLabel(_ title: String, tint: Color, showsMenu: Bool) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.running ? FlowColors.green : FlowColors.inkTertiary)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            if showsMenu {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(tint.opacity(0.14), in: Capsule())
        .foregroundStyle(tint)
        .contentShape(Capsule())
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

// MARK: - Sidebar: traffic filters + feature pages (one navigation for the whole window)

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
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
            Section("抓包记录") {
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

            Section("功能") {
                featureRow("连接手机", symbol: "iphone.radiowaves.left.and.right", color: FlowColors.teal, tag: .phone, help: "扫码抓手机 App 的请求（⌘2）") {
                    phoneIndicator
                }
                // The App Store build cannot host the MCP helper the assistant needs, so it has no such page.
                if !Distribution.isAppStore {
                    featureRow("AI 规则助手", symbol: "sparkles", color: FlowColors.purple, tag: .assistant, help: "录制 App 操作，让 AI 写去广告、分流、签到规则（⌘3）") {
                        if model.activeRecording != nil {
                            statusDot(FlowColors.red, label: "正在录制")
                        } else if !model.qxBundles.isEmpty {
                            countText(model.qxBundles.count)
                        }
                    }
                }
                featureRow("改包规则", symbol: "slider.horizontal.3", color: FlowColors.orange, tag: .rules, help: "改写、本地 Mock、转发和断点（⌘4）") {
                    if model.activeRuleCount > 0 { countText(model.activeRuleCount) }
                }
                featureRow("证书与设置", symbol: "gearshape.fill", color: FlowColors.grayTile, tag: .setup, help: "HTTPS 证书、本机代理和端口（⌘5）") {
                    if model.setupWarningCount > 0 {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.orange)
                            .accessibilityLabel("证书还没信任")
                    }
                }
            }

            if !model.domainTree.isEmpty {
                Section("域名") {
                    if model.domainTree.count > 8 {
                        TextField("筛选域名…", text: $domainQuery)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                    }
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

    private func featureRow<Trailing: View>(
        _ title: String,
        symbol: String,
        color: Color,
        tag: SidebarItem,
        help: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 9) {
            AppIconSquare(symbol: symbol, color: color, size: 20)
            Text(title)
                .font(.system(size: 13, weight: .medium))
            Spacer()
            trailing()
        }
        .padding(.vertical, 1)
        .help(help)
        .tag(tag)
    }

    @ViewBuilder
    private var phoneIndicator: some View {
        switch model.phoneLink {
        case .capturing:
            statusDot(FlowColors.green, label: "正在抓手机流量")
        case .appOnline:
            statusDot(FlowColors.blue, label: "手机已连上")
        default:
            EmptyView()
        }
    }

    private func statusDot(_ color: Color, label: String) -> some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .accessibilityLabel(label)
            .help(label)
    }

    private func countText(_ count: Int) -> some View {
        Text("\(count)")
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(FlowColors.inkSecondary)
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
                model.navigate(.rules)
            }
            Button("对它加重写规则…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .rewrite)
                model.navigate(.rules)
            }
            Button("转发到其他主机（Map Remote）…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .mapRemote)
                model.navigate(.rules)
            }
        }
    }
}

// MARK: - Airy Network Activity Stream (Quantumult X Inspired)

struct FlowListView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var sortPreset: SortPreset = .newest
    @State private var showFilters = false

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
                actionTitle: "去信任证书"
            ) {
                model.navigate(.setup)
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

            Button {
                showFilters.toggle()
            } label: {
                Image(systemName: model.activeFilterCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(model.activeFilterCount > 0 ? FlowColors.blue : FlowColors.inkSecondary)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showFilters, arrowEdge: .bottom) { FilterPopover() }
            .help(model.activeFilterCount > 0 ? "过滤条件（已启用 \(model.activeFilterCount) 项）" : "更多过滤条件")
            .accessibilityLabel(model.activeFilterCount > 0 ? "过滤条件，已启用 \(model.activeFilterCount) 项" : "更多过滤条件")

            Rectangle().fill(FlowColors.hairline).frame(width: 0.5, height: 16)
                .padding(.horizontal, 2)

            Button {
                model.requestClear()
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 12))
                    .foregroundStyle(model.flows.isEmpty ? FlowColors.inkTertiary : FlowColors.inkSecondary)
            }
            .buttonStyle(.plain)
            .disabled(model.flows.isEmpty)
            .help("清空记录（⌘K）")
            .accessibilityLabel("清空记录")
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
            VStack(spacing: 22) {
                if capturingMac || model.phoneLink.isLive {
                    waitingForRequests
                } else {
                    deviceChooser
                }

                // Each card opens the sidebar page for that goal, so it leads to the same place the sidebar does.
                HStack(spacing: 12) {
                    if !Distribution.isAppStore {
                        emptyGuideCard(
                            symbol: "sparkles",
                            color: FlowColors.purple,
                            title: "去广告 / 分流",
                            subtitle: "录制 App，让 AI 写规则"
                        ) {
                            model.navigate(.assistant)
                        }
                    }
                    emptyGuideCard(
                        symbol: model.caTrusted == true ? "checkmark.shield.fill" : "lock.shield.fill",
                        color: model.caTrusted == true ? FlowColors.green : FlowColors.orange,
                        title: model.caTrusted == true ? "证书已信任" : "信任 HTTPS 证书",
                        subtitle: model.caTrusted == true ? "可以看清 HTTPS 内容" : "看清 HTTPS 请求的内容"
                    ) {
                        model.navigate(.setup)
                    }
                }
                .frame(maxWidth: Distribution.isAppStore ? 270 : 540)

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

    private var capturingMac: Bool { model.running && model.systemProxy }

    /// Nothing is being captured: ask which device first, so nobody starts the wrong one.
    private var deviceChooser: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
                Text("想抓哪台设备的流量？")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("先选一个开始，之后随时可以再加上另一台。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            HStack(alignment: .top, spacing: 14) {
                deviceCard(
                    symbol: "desktopcomputer",
                    color: FlowColors.blue,
                    title: "这台 Mac",
                    subtitle: "浏览器和桌面 App 的请求",
                    note: Distribution.isAppStore ? "按提示在系统设置里填一次代理" : "自动接管系统代理，停止或退出时还原"
                ) {
                    Task { await model.quickStart() }
                }
                deviceCard(
                    symbol: "iphone.radiowaves.left.and.right",
                    color: FlowColors.teal,
                    title: "手机 / 平板",
                    subtitle: "iPhone、iPad、Android 扫码连接",
                    note: phoneCardNote
                ) {
                    model.navigate(.phone)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 540)
        }
    }

    private var phoneCardNote: String {
        switch model.phoneLink {
        case .waitingForScan, .remembered: return "已开启，等待手机连接"
        default: return "打开后自动显示二维码"
        }
    }

    /// A device is being captured but nothing has arrived yet.
    private var waitingForRequests: some View {
        let phoneLive = model.phoneLink.isLive
        return VStack(spacing: 10) {
            Image("AppLogo")
                .resizable()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: Color.black.opacity(0.12), radius: 8, y: 3)
            Text("等待网络请求进入…")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(FlowColors.inkPrimary)
            Text(
                capturingMac && phoneLive ? "这台 Mac 和手机的请求都会实时出现在这里。"
                    : phoneLive ? "在手机上打开网页或 App，请求会实时出现在这里。"
                    : "打开浏览器或任意桌面 App 发起访问，请求会实时出现在这里。"
            )
            .font(.system(size: 13))
            .multilineTextAlignment(.center)
            .foregroundStyle(FlowColors.inkSecondary)
            .frame(maxWidth: 380)
            if !phoneLive {
                Button("也要抓手机？连接手机") { model.navigate(.phone) }
                    .buttonStyle(.link)
            } else if !capturingMac {
                Button("也要抓这台 Mac？") { Task { await model.quickStart() } }
                    .buttonStyle(.link)
            }
        }
    }

    private func deviceCard(symbol: String, color: Color, title: String, subtitle: String, note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                AppIconSquare(symbol: symbol, color: color, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(color)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                    .strokeBorder(color.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.05), radius: 4, y: 1)
            .contentShape(RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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
                model.navigate(.setup)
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
                let link = model.phoneLink
                Button { model.navigate(.phone) } label: {
                    switch link {
                    case .capturing:
                        Label("手机抓包中", systemImage: "iphone.radiowaves.left.and.right")
                            .foregroundStyle(FlowColors.green)
                    case .appOnline:
                        Label("手机已连上", systemImage: "iphone")
                            .foregroundStyle(FlowColors.blue)
                    case .notListening:
                        Label("手机连不上（抓包未启动）", systemImage: "iphone.slash")
                            .foregroundStyle(FlowColors.orange)
                    default:
                        Label("等待手机连接", systemImage: "iphone")
                            .foregroundStyle(FlowColors.teal)
                    }
                }
                .buttonStyle(.plain)
            }

            if model.running {
                Button { model.navigate(.phone) } label: {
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

            Text(model.sidebar?.isTraffic ?? true ? "显示 \(model.visible.count) / 共 \(model.flows.count) 条" : "共 \(model.flows.count) 条")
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
