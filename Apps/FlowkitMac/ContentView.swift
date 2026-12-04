import FlowCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var showFilters = false
    @State private var dropTargeted = false

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
        } detail: {
            HSplitView {
                FlowListView()
                    .frame(minWidth: 440, idealWidth: 720, maxWidth: .infinity)
                    .layoutPriority(1)
                InspectorPane()
                    .frame(minWidth: 380, idealWidth: 520, maxWidth: .infinity)
            }
        }
        .navigationTitle(model.sessionName ?? "Flowkit")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .searchable(text: $model.search, placement: .toolbar, prompt: "搜索 URL、状态码…")
        .searchScopes($model.searchScope) {
            ForEach(SearchScope.allCases) { Text($0.rawValue).tag($0) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar() }
        .sheet(isPresented: $model.showPhone) { PhoneSheet() }
        .sheet(isPresented: $model.showOnboarding) { OnboardingView() }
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
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .overlay(Text("松开打开 .har / .flowkit").font(.title3).padding(10).background(.regularMaterial, in: Capsule()))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var subtitle: String {
        if model.running {
            return "抓包中 · \(model.listenAddress)" + (model.systemProxy ? " · 系统代理" : "")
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
            Button {
                Task { await model.toggleRun() }
            } label: {
                Label(model.running ? "停止" : "开始抓包", systemImage: model.running ? "stop.circle.fill" : "record.circle")
                    .foregroundStyle(model.running ? .red : .primary)
            }
            .help(model.running ? "停止抓包（⌘R）" : "开始抓包（⌘R）")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: systemBinding) {
                Label("系统代理", systemImage: "network")
            }
            .help("把 macOS 的 HTTP/HTTPS 代理指向 Flowkit。关闭或退出时还原。")
            Button {
                model.clear()
            } label: {
                Label("清空", systemImage: "trash")
            }
            .help("清空记录（⌘K）")
            Button {
                showFilters.toggle()
            } label: {
                Label("过滤", systemImage: model.activeFilterCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .popover(isPresented: $showFilters, arrowEdge: .bottom) { FilterPopover() }
            .help("高级过滤")
            Button {
                openWindow(id: "composer")
            } label: {
                Label("调试", systemImage: "paperplane")
            }
            .help("API 调试器（⌘E）")
            Button {
                openWindow(id: "rules")
            } label: {
                Label("规则", systemImage: "slider.horizontal.3")
            }
            .help("重写、Map Local、Map Remote、断点（⇧⌘L）")
            Button {
                model.showPhone = true
            } label: {
                Label("手机", systemImage: "iphone")
            }
            .help("手机抓包和证书")
            Button {
                model.refreshTrust()
                model.showOnboarding = true
            } label: {
                Label("设置向导", systemImage: model.setupIssues == 0 ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(model.setupIssues == 0 ? Color.green : Color.orange)
            }
            .help(model.setupIssues == 0 ? "一切就绪" : "还有 \(model.setupIssues) 步没完成")
        }
    }

    private var systemBinding: Binding<Bool> {
        Binding(get: { model.systemProxy }, set: { model.setSystemProxy($0) })
    }
}

struct FilterPopover: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            TextField("方法", text: $model.methodFilter, prompt: Text("如 POST"))
            TextField("状态码开头", text: $model.statusFilter, prompt: Text("如 4 或 404"))
            Toggle("隐藏 CONNECT 隧道", isOn: $model.hideConnect)
            Toggle("只看改写/Map 过的", isOn: $model.onlyRewritten)
            HStack {
                Spacer()
                Button("全部重置") { model.resetFilters() }
            }
        }
        .padding()
        .frame(width: 300)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        List(selection: $model.sidebar) {
            Section {
                row("全部", "tray.full", .all, count: model.flows.count)
                row("收藏", "star", .pinned, count: model.pinned.count)
                row("已改写 / 重放", "wand.and.stars", .modified, count: model.flows.filter { $0.rewritten || $0.mappedNote != nil || $0.isReplay }.count)
                row("错误", "exclamationmark.octagon", .errors, count: model.flows.filter(\.isError).count)
            }
            Section("域名") {
                if model.domainTree.isEmpty {
                    Text("还没有流量").foregroundStyle(.secondary).font(.callout)
                }
                ForEach(model.domainTree) { node in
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
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 8) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Flowkit").font(.headline)
                    Text(model.running ? "抓包中" : "未在抓包")
                        .font(.caption)
                        .foregroundStyle(model.running ? .green : .secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func row(_ title: String, _ symbol: String, _ tag: SidebarItem, count: Int) -> some View {
        Label {
            HStack {
                Text(title)
                Spacer()
                if count > 0 { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
            }
        } icon: {
            Image(systemName: symbol)
        }
        .tag(tag)
    }

    private func domainRow(_ name: String, count: Int, tag: SidebarItem, host: String?) -> some View {
        HStack {
            Image(systemName: "globe").foregroundStyle(.secondary)
            Text(name).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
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
            Button("Map Remote…") {
                model.addRule(forHost: host ?? "*\(name)", kind: .mapRemote)
                openWindow(id: "rules")
            }
        }
    }
}

// MARK: - Flow list

struct FlowListView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            kindBar
            Divider()
            if model.visible.isEmpty {
                emptyState
            } else {
                table
            }
        }
    }

    private var kindBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("全部", symbol: nil, selected: model.kindFilter == nil) { model.kindFilter = nil }
                ForEach([FlowKind.json, .document, .script, .style, .image, .media, .font, .websocket, .other]) { kind in
                    chip(kind.title, symbol: kind.symbol, selected: model.kindFilter == kind) {
                        model.kindFilter = model.kindFilter == kind ? nil : kind
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private func chip(_ title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).imageScale(.small) }
                Text(title)
            }
            .font(.callout)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08), in: Capsule())
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.flows.isEmpty {
            VStack(spacing: 14) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 72, height: 72)
                Text(model.running ? "等待流量…" : "开始抓包")
                    .font(.title2.weight(.semibold))
                Text(model.running
                     ? (model.systemProxy ? "打开浏览器或 App 发起请求，记录会实时出现在这里。" : "打开「系统代理」，或让 App/手机把代理设成 \(model.listenAddress)。")
                     : "一键启动代理并接管系统代理，浏览器和大多数 App 的请求都会出现在这里。")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 360)
                if !model.running || !model.systemProxy {
                    Button {
                        Task { await model.quickStart() }
                    } label: {
                        Label(model.running ? "打开系统代理" : "开始抓包", systemImage: "record.circle")
                            .padding(.horizontal, 8)
                    }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                }
                if model.caTrusted != true {
                    Button("HTTPS 看不到正文？先信任证书") { model.showOnboarding = true }
                        .buttonStyle(.link)
                }
                Button("打开 .har / .flowkit 会话…") { model.openSession() }
                    .buttonStyle(.link)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("没有符合条件的记录", systemImage: "line.3.horizontal.decrease.circle")
            } actions: {
                Button("清除筛选") { model.resetFilters() }
            }
        }
    }

    private var table: some View {
        Table(model.visible, selection: $model.selection, sortOrder: $model.sortOrder) {
            TableColumn("") { flow in
                HStack(spacing: 3) {
                    StatusMark(flow: flow)
                    if let mark = model.marks[flow.id] {
                        RoundedRectangle(cornerRadius: 2).fill(mark.color).frame(width: 4, height: 12)
                    }
                    if model.pinned.contains(flow.id) {
                        Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(.yellow)
                    }
                }
            }
            .width(min: 22, ideal: 34, max: 44)
            TableColumn("方法", value: \.method) { flow in
                MethodText(method: flow.method)
            }
            .width(min: 50, ideal: 62, max: 80)
            TableColumn("状态", value: \.sortStatus) { flow in
                Text(flow.statusCode.map(String.init) ?? Self.phaseText(flow))
                    .monospacedDigit()
                    .foregroundStyle(StatusMark.color(flow))
            }
            .width(min: 44, ideal: 52, max: 70)
            TableColumn("主机", value: \.host) { flow in
                Text(flow.host).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 100, ideal: 170)
            TableColumn("路径", value: \.path) { flow in
                HStack(spacing: 6) {
                    Text(flow.path.isEmpty ? "/" : flow.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(flow.urlString)
                    FlowBadges(flow: flow)
                }
            }
            .width(min: 140, ideal: 280)
            TableColumn("类型", value: \.kindTitle) { flow in
                Label(flow.kind.title, systemImage: flow.kind.symbol)
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .width(min: 50, ideal: 80, max: 110)
            TableColumn("大小", value: \.responseSize) { flow in
                Text(flow.sizeText).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 50, ideal: 70, max: 90)
            TableColumn("耗时", value: \.sortDuration) { flow in
                Text(flow.durationText)
                    .foregroundStyle((flow.durationMs ?? 0) > 1000 ? .orange : .secondary)
                    .monospacedDigit()
            }
            .width(min: 50, ideal: 70, max: 90)
            TableColumn("时间", value: \.startedAt) { flow in
                Text(flow.startedAt, format: .dateTime.hour().minute().second())
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .width(min: 60, ideal: 72, max: 90)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: UUID.self) { ids in
            FlowActionsMenu(ids: ids)
        } primaryAction: { ids in
            guard let id = ids.first, let flow = model.flow(id) else { return }
            model.loadComposer(from: flow)
            openWindow(id: "composer")
        }
        .onDeleteCommand { model.delete(model.selection) }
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

extension Flow {
    var sortStatus: Int { statusCode ?? -1 }
    var sortDuration: Double { durationMs ?? .greatestFiniteMagnitude }
    var kindTitle: String { kind.title }
}

// MARK: - Status bar

struct StatusBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Circle().fill(model.running ? Color.green : Color.secondary).frame(width: 7, height: 7)
                Text(model.listenAddress).font(.system(.caption, design: .monospaced))
            }
            Button {
                model.showOnboarding = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: model.caTrusted == true ? "lock.fill" : "lock.open")
                    Text(model.caTrusted == true ? "证书已信任" : "证书未信任")
                }
                .foregroundStyle(model.caTrusted == true ? Color.green : Color.orange)
            }
            .buttonStyle(.plain)
            if model.systemProxy {
                Label("系统代理", systemImage: "network").foregroundStyle(.blue)
            }
            let waiting = model.waitingBreakpoints.count
            if waiting > 0 {
                Button {
                    model.selectNextBreakpoint()
                    if let first = model.waitingBreakpoints.first { model.select(first.id) }
                } label: {
                    Label("\(waiting) 个断点等待处理", systemImage: "pause.circle.fill")
                        .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
            }
            Text(model.statusMessage).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
            Text("\(model.visible.count) / \(model.flows.count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
