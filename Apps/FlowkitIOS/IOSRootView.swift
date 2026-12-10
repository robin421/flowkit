import FlowCore
import SwiftUI
import UIKit

struct IOSRootView: View {
    @EnvironmentObject private var model: IOSModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if model.connected {
                SessionView()
            } else {
                ConnectView()
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    .padding(.bottom, 24)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.25), value: model.toast)
        .onChange(of: scenePhase) { _, phase in
            model.handleScenePhase(phase)
        }
        .sheet(item: $model.vpnPrompt) { prompt in
            VPNPromptSheet(prompt: prompt)
        }
    }
}

// MARK: - Phone VPN prompt

/// Asks to turn off the phone's own VPN before connecting. It closes and continues by itself when the VPN is off.
struct VPNPromptSheet: View {
    @EnvironmentObject private var model: IOSModel
    @Environment(\.dismiss) private var dismiss
    var prompt: VPNPrompt
    @State private var checked = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    IOSAppIconSquare(symbol: "network.badge.shield.half.filled", color: IOSColors.orange, size: 56)
                        .padding(.top, 8)
                    VStack(spacing: 8) {
                        Text("先关掉手机上的 VPN")
                            .font(.title3.bold())
                        Text("检测到 VPN（如 Quantumult X、小火箭）正在运行，它会让 Wi‑Fi 代理失效，Mac 收不到手机流量。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        step(1, "从屏幕右上角下滑打开控制中心，点亮着的 VPN 图标关掉它；也可以在 VPN App 里点断开。")
                        step(2, "或者打开 设置 → VPN，把开关关掉。")
                        step(3, prompt.step == nil ? "回到这里，会自动重新检测。" : "回到这里，会自动继续刚才的操作。")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if checked {
                        Label("还检测到 VPN 在运行，关掉后会自动继续。", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(IOSColors.orange)
                    }

                    VStack(spacing: 10) {
                        Button {
                            checked = true
                            model.refreshVPN()
                        } label: {
                            Text("我已关掉，重新检测")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.roundedRectangle(radius: 14))

                        Button("我在用 Quantumult X 联动，继续") { model.continueWithVPN() }
                            .font(.subheadline)
                            .padding(.vertical, 6)
                    }
                }
                .padding(20)
            }
            .background(IOSColors.canvas)
            .navigationTitle("手机 VPN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(IOSColors.blue, in: Circle())
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Connect

struct ConnectView: View {
    @EnvironmentObject private var model: IOSModel
    @State private var showManualForm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // First thing on the page: with a VPN on, nothing below can work.
                    if model.showsVPNWarning {
                        Button {
                            model.showVPNHelp()
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "network.badge.shield.half.filled")
                                    .foregroundStyle(IOSColors.orange)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("手机 VPN 正在运行，请先关掉")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("VPN（如 Quantumult X、小火箭）会让 Wi‑Fi 代理失效，Mac 收不到手机流量。")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                Text("怎么关")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(IOSColors.orange)
                            }
                            .multilineTextAlignment(.leading)
                            .padding(14)
                            .background(IOSColors.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    // Single Ultra-Clear Hero Action Card: Scan Mac QR Code
                    VStack(spacing: 16) {
                        IOSAppIconSquare(symbol: "qrcode.viewfinder", color: IOSColors.teal, size: 54)
                        VStack(spacing: 6) {
                            Text("扫一下，秒连 Mac 抓包")
                                .font(.title3.bold())
                            Text("在 Mac 版 Flowkit 侧栏点「连接手机」，对准二维码扫一下即可自动配对连接，不用手动抄密码。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }

                        Button {
                            model.request(.scan)
                        } label: {
                            HStack(spacing: 8) {
                                if model.pairing || model.connecting {
                                    ProgressView().tint(.white)
                                    Text(model.pairing ? "正在配对 Mac…" : "正在连接…")
                                } else {
                                    Image(systemName: "qrcode.viewfinder")
                                    Text("扫描 Mac 二维码连接")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.roundedRectangle(radius: 14))
                        .disabled(model.pairing || model.connecting)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    // Clear inline error banner when connection fails (hidden while actively connecting)
                    if let error = model.connectError, !model.connecting && !model.pairing {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(IOSColors.orange)
                                .padding(.top, 2)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .background(IOSColors.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // Nearby Macs Auto-Discovery
                    VStack(alignment: .leading, spacing: 8) {
                        Text("附近的 Mac")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)

                        VStack(spacing: 0) {
                            if model.discovered.isEmpty {
                                HStack(spacing: 12) {
                                    IOSAppIconSquare(symbol: "desktopcomputer", color: IOSColors.gray, size: 30)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model.status)
                                            .font(.subheadline.weight(.medium))
                                        Text("确认手机与 Mac 连在同一 Wi-Fi，且 Mac 已打开「允许手机连接」")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    ProgressView().controlSize(.small)
                                }
                                .padding(14)
                            } else {
                                ForEach(Array(model.discovered.enumerated()), id: \.element.id) { idx, item in
                                    if idx > 0 { Divider().padding(.leading, 56) }
                                    Button {
                                        if !model.password.isEmpty {
                                            model.request(.useMac(item))
                                        } else {
                                            model.use(item)
                                            withAnimation { showManualForm = true }
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            IOSAppIconSquare(symbol: "desktopcomputer", color: IOSColors.green, size: 30)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.name)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(.primary)
                                                Text("\(item.host):\(item.port)")
                                                    .font(.caption.monospaced())
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Text(model.password.isEmpty ? "填密码" : "直连")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(IOSColors.blue)
                                            Image(systemName: "chevron.right")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(.tertiary)
                                        }
                                        .padding(14)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    // Quiet Collapsible Manual Input
                    VStack(spacing: 0) {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) { showManualForm.toggle() }
                        } label: {
                            HStack(spacing: 12) {
                                IOSAppIconSquare(symbol: "keyboard", color: IOSColors.gray, size: 26)
                                Text("手动输入 IP、端口与密码")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: showManualForm ? "chevron.up" : "chevron.down")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)
                        }
                        .buttonStyle(.plain)

                        if showManualForm {
                            Divider().padding(.leading, 52)
                            VStack(spacing: 12) {
                                HStack {
                                    Text("IP 地址").font(.subheadline).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                    TextField("192.168.1.10", text: $model.host)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .keyboardType(.numbersAndPunctuation)
                                        .font(.subheadline.monospaced())
                                }
                                Divider()
                                HStack {
                                    Text("端口").font(.subheadline).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                    TextField("8899", text: $model.portText)
                                        .keyboardType(.numberPad)
                                        .font(.subheadline.monospaced())
                                }
                                Divider()
                                HStack {
                                    Text("配对密码").font(.subheadline).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                                    SecureField("Mac 上显示的密码", text: $model.password)
                                        .font(.subheadline)
                                }
                                Button {
                                    model.request(.connect)
                                } label: {
                                    Text("连接 Mac")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                }
                                .buttonStyle(.borderedProminent)
                                .buttonBorderShape(.roundedRectangle(radius: 12))
                                .padding(.top, 4)
                            }
                            .padding(14)
                        }
                    }
                    .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(16)
            }
            .background(IOSColors.canvas)
            .navigationTitle("Flowkit")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        model.openOnboarding(step: 0)
                    } label: {
                        Label("配置向导", systemImage: "questionmark.circle")
                    }
                }
            }
            .sheet(isPresented: $model.showOnboarding) {
                IOSOnboardingSheet()
            }
            .sheet(isPresented: $model.scanning) {
                IOSScanSheet { code in
                    model.handleScannedCode(code)
                }
            }
        }
    }
}

// MARK: - Session list

struct SessionView: View {
    @EnvironmentObject private var model: IOSModel
    /// Clearing would also drop favorites, so it asks first.
    @State private var confirmClear = false

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                if !model.demoMode {
                    ProxyStatusStrip()
                }
                List(selection: $model.selectedID) {
                    Section {
                        ForEach(model.filtered) { flow in
                            FlowRow(flow: flow, pinned: model.pinned.contains(flow.id))
                                // iPad keeps the row selected on a solid accent fill: tinted badges turn white there.
                                .environment(\.flowRowSelected, model.selectedID == flow.id)
                                .tag(flow.id)
                                .swipeActions(edge: .leading) {
                                    Button {
                                        model.togglePin(flow.id)
                                    } label: {
                                        Label("收藏", systemImage: model.pinned.contains(flow.id) ? "star.slash" : "star")
                                    }
                                    .tint(IOSColors.orange)
                                }
                                .contextMenu {
                                    Button("复制 URL") { model.copy(flow.urlString) }
                                    Button("复制为 cURL") { model.copy(CodeExport.render(.curl, flow: flow), note: "已复制为 cURL") }
                                    Button(model.pinned.contains(flow.id) ? "取消收藏" : "收藏") { model.togglePin(flow.id) }
                                }
                        }
                    } header: {
                        KindChips()
                            .textCase(nil)
                            .listRowInsets(EdgeInsets())
                    }
                }
                .listStyle(.plain)
                .overlay {
                    if model.filtered.isEmpty {
                        ContentUnavailableView(
                            model.flows.isEmpty ? "等待流量…" : "没有符合条件的记录",
                            systemImage: model.flows.isEmpty ? "antenna.radiowaves.left.and.right" : "magnifyingglass",
                            description: Text(model.flows.isEmpty ? "在手机上打开网页或 App，经过 Mac 的请求会实时出现在这里。" : "换个分类或清除搜索。")
                        )
                    }
                }
            }
            .navigationTitle("网络活动")
            .searchable(text: $model.search, prompt: "搜索 URL、状态码")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("只看收藏", isOn: $model.onlyPinned)
                        Toggle("只看错误", isOn: $model.onlyErrors)
                        Divider()
                        Button("清空本机列表", role: .destructive) {
                            if model.pinned.isEmpty { model.clearLocal() } else { confirmClear = true }
                        }
                        if let data = try? HAR.export(flows: model.filtered), !model.filtered.isEmpty {
                            ShareLink(item: HARFile(data: data), preview: SharePreview("flowkit.har"))
                        }
                    } label: {
                        Image(systemName: model.onlyPinned || model.onlyErrors ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("筛选")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            model.showQXBundlesSheet = true
                            Task { await model.refreshRemoteQXBundles() }
                        } label: {
                            Label("QX 规则", systemImage: "square.and.arrow.down.on.square")
                        }
                        Button("断开") { model.disconnect() }
                    }
                }
            }
            .confirmationDialog("清空本机列表？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("清空", role: .destructive) { model.clearLocal() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("其中 \(model.pinned.count) 条收藏也会一起清除。只清空手机上的列表，Mac 上的记录不受影响。")
            }
            .sheet(isPresented: $model.showSetupSheet) {
                PhoneSetupSheet()
            }
            .sheet(isPresented: $model.showQXBundlesSheet) {
                IOSQXImportSheet()
            }
        } detail: {
            if let flow = model.selected {
                IOSInspector(flow: flow)
            } else {
                ContentUnavailableView("选择一条记录", systemImage: "doc.text.magnifyingglass")
            }
        }
    }
}

private struct IOSQXImportSheet: View {
    @EnvironmentObject private var model: IOSModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if model.loadingQXBundles && model.remoteQXBundles.isEmpty {
                        ProgressView("正在同步 Mac 规则箱…")
                            .padding(.top, 40)
                    } else if model.remoteQXBundles.isEmpty {
                        ContentUnavailableView(
                            "Mac 上还没有可导入的 QX 规则包",
                            systemImage: "shippingbox",
                            description: Text("在 Mac 上通过 AI 助手生成规则包后，点右上角刷新即可一键添加到本机 Quantumult X。")
                        )
                    } else {
                        ForEach(model.remoteQXBundles) { bundle in
                            bundleCard(bundle)
                        }
                    }
                }
                .padding(16)
            }
            .background(IOSColors.canvas)
            .navigationTitle("导入 Quantumult X")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await model.refreshRemoteQXBundles() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func bundleCard(_ bundle: RemoteQXBundleSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(bundle.name)
                .font(.headline)
            if !bundle.summary.isEmpty {
                Text(bundle.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                if bundle.directCount > 0 { pill("直连 \(bundle.directCount)", color: IOSColors.green) }
                if bundle.proxyCount > 0 { pill("代理 \(bundle.proxyCount)", color: IOSColors.blue) }
                if bundle.rejectCount > 0 { pill("去广告 \(bundle.rejectCount)", color: IOSColors.red) }
                if bundle.rewriteCount > 0 { pill("重写 \(bundle.rewriteCount)", color: IOSColors.indigo) }
            }
            if let raw = bundle.addResourceURL, let url = URL(string: raw) {
                Button {
                    openURL(url)
                } label: {
                    Label("一键添加到 Quantumult X", systemImage: "arrow.up.forward.app.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 12))
            }
            if let routingRaw = bundle.routingOnlyURL, let routingURL = URL(string: routingRaw) {
                Button {
                    openURL(routingURL)
                } label: {
                    Text("仅导入直连 / 代理分流（不含去广告）")
                        .font(.footnote.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 10))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }
}

private struct ProxyStatusStrip: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        Button {
            if vpnBlocking {
                model.showVPNHelp()
            } else {
                model.showSetupSheet = true
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(statusColor)

                Text(statusTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if model.reconnecting || model.proxyProbe == .checking {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 4) {
                        Text(actionLabel)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(actionColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(actionColor.opacity(0.14), in: Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(IOSColors.canvas)
    }

    /// The phone's VPN is the reason nothing arrives; say so instead of pointing at the Wi‑Fi proxy.
    private var vpnBlocking: Bool { model.showsVPNWarning && !model.proxyProbe.isReady && !model.reconnecting }

    private var statusSymbol: String {
        if model.reconnecting { return "arrow.triangle.2.circlepath" }
        if vpnBlocking { return "exclamationmark.triangle.fill" }
        switch model.proxyProbe {
        case .ready: return "checkmark.circle.fill"
        case .blocked: return "exclamationmark.triangle.fill"
        case .checking, .idle: return "antenna.radiowaves.left.and.right"
        case .proxyNotSet: return "wifi.exclamationmark"
        }
    }

    private var statusColor: Color {
        if model.reconnecting { return IOSColors.blue }
        if vpnBlocking { return IOSColors.red }
        switch model.proxyProbe {
        case .ready: return IOSColors.green
        case .blocked: return IOSColors.red
        case .checking, .idle: return IOSColors.blue
        case .proxyNotSet: return IOSColors.orange
        }
    }

    private var statusTitle: String {
        if model.reconnecting { return "正在重连 Mac…" }
        if vpnBlocking { return "手机 VPN 已打开，抓不到流量" }
        switch model.proxyProbe {
        case .ready(let vpnSummary):
            if let vpnSummary, vpnSummary.contains("VPN") || vpnSummary.contains("上游代理") {
                return "抓包已打通 · 已共享电脑 VPN"
            }
            return "本机抓包已打通"
        case .checking, .idle: return "正在检测 Wi-Fi 代理…"
        case .proxyNotSet: return "还差一步：开启 Wi-Fi 代理"
        case .blocked: return "代理被 VPN / 圈 X 拦截"
        }
    }

    private var actionLabel: String {
        if vpnBlocking { return "怎么关" }
        switch model.proxyProbe {
        case .ready: return "状态"
        case .blocked: return "去排查"
        default: return "去配置"
        }
    }

    private var actionColor: Color {
        if vpnBlocking { return IOSColors.red }
        switch model.proxyProbe {
        case .ready: return IOSColors.green
        case .blocked: return IOSColors.red
        default: return IOSColors.blue
        }
    }
}

private struct PhoneSetupSheet: View {
    @EnvironmentObject private var model: IOSModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var copiedKey: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 1. Hero Diagnostic Summary Card
                    diagnosticCard

                    // 2. Wi-Fi Proxy Card (Dedicated full-width rows + explicit Copy buttons)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Wi-Fi 手动代理")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)

                        VStack(spacing: 0) {
                            copyValueRow(title: "服务器", value: model.host, copyId: "host")
                            Divider().padding(.leading, 16)
                            copyValueRow(title: "端口", value: model.portText, copyId: "port")
                            Divider().padding(.leading, 16)
                            HStack {
                                Text("认证")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("保持关闭（已免密配对）")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                        VStack(alignment: .leading, spacing: 6) {
                            Text("路径：设置 → 无线局域网 → 当前 Wi-Fi ⓘ → 最底部「配置代理」→ 手动，粘贴上面的服务器与端口。")
                            Text("说明：关闭手机自身 VPN / Quantumult X 后，手机的 HTTP/HTTPS 流量会自动共享这台 Mac 的 VPN 出海；若个别海外 App 因证书校验打不开，可在 Mac 端对报错域名点「跳过解密直通」。")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8)
                        .padding(.top, 2)

                        // Action Buttons Row
                        HStack(spacing: 10) {
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Label("打开系统设置", systemImage: "gearshape")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.roundedRectangle(radius: 13))

                            Button {
                                if model.proxyProbe.isReady {
                                    dismiss()
                                } else {
                                    Task { await model.verifyProxyPath() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if model.proxyProbe == .checking {
                                        ProgressView().tint(.white).controlSize(.small)
                                        Text("检测中…")
                                    } else if model.proxyProbe.isReady {
                                        Image(systemName: "checkmark.circle.fill")
                                        Text("开始看包")
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                        Text("重新检测")
                                    }
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(model.proxyProbe.isReady ? IOSColors.green : IOSColors.blue)
                            .buttonBorderShape(.roundedRectangle(radius: 13))
                            .disabled(model.proxyProbe == .checking)
                        }
                        .padding(.top, 4)
                    }

                    // 3. HTTPS Root Certificate Card (Dedicated header + full instructions + full-width buttons)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("HTTPS 根证书")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)

                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                IOSAppIconSquare(
                                    symbol: model.certTrusted ? "checkmark.shield.fill" : "lock.shield.fill",
                                    color: model.certTrusted ? IOSColors.green : IOSColors.orange,
                                    size: 32
                                )
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("信任 Flowkit CA 证书")
                                        .font(.subheadline.weight(.semibold))
                                    Text("解密查看 HTTPS 明文正文必需")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(model.certTrusted ? "已信任" : "待确认")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(model.certTrusted ? IOSColors.green : IOSColors.orange)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(
                                        (model.certTrusted ? IOSColors.green : IOSColors.orange).opacity(0.14),
                                        in: Capsule()
                                    )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("1. 点下方「下载证书」，前往 设置 → 通用 → VPN 与设备管理 安装描述文件。")
                                Text("2. 前往 设置 → 通用 → 关于本机 → 证书信任设置，打开 Flowkit CA 开关。")
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 10) {
                                if let url = URL(string: model.certDirectURL), !model.certDirectURL.isEmpty {
                                    Link(destination: url) {
                                        Label("下载证书", systemImage: "arrow.down.circle.fill")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .buttonBorderShape(.roundedRectangle(radius: 12))
                                }

                                Button {
                                    model.setCertTrusted(!model.certTrusted)
                                } label: {
                                    Label(
                                        model.certTrusted ? "已信任" : "我已信任",
                                        systemImage: model.certTrusted ? "checkmark.circle.fill" : "checkmark.circle"
                                    )
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                }
                                .buttonStyle(.bordered)
                                .tint(model.certTrusted ? IOSColors.green : IOSColors.blue)
                                .buttonBorderShape(.roundedRectangle(radius: 12))
                            }
                        }
                        .padding(16)
                        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    // 4. Connected Mac Summary Card
                    VStack(alignment: .leading, spacing: 8) {
                        Text("已连接的 Mac")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)

                        HStack(spacing: 12) {
                            IOSAppIconSquare(symbol: "desktopcomputer", color: IOSColors.green, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.macName ?? "Mac")
                                    .font(.subheadline.weight(.semibold))
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("\(model.host):\(model.portText)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(IOSColors.green)
                        }
                        .padding(14)
                        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(IOSColors.canvas)
            .navigationTitle("手机抓包配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await model.verifyProxyPath() }
                }
            }
        }
    }

    private var diagnosticCard: some View {
        let (symbol, color, title, detail): (String, Color, String, String) = {
            switch model.proxyProbe {
            case .ready(let vpnSummary):
                if let vpnSummary, vpnSummary.contains("VPN") || vpnSummary.contains("上游代理") {
                    return ("checkmark.seal.fill", IOSColors.green, "抓包已打通 · 已共享电脑 VPN", "当前出口：\(vpnSummary)。切去 Safari 或其他 App 即可边抓包边走电脑 VPN 出海。")
                }
                return ("checkmark.seal.fill", IOSColors.green, "手机抓包已打通", "实测本机流量正经过 Mac，现在切去任意 App 都能实时看到请求。")
            case .checking, .idle:
                return ("antenna.radiowaves.left.and.right", IOSColors.blue, "正在检测手机代理…", "正在验证 iPhone 网络流量是否已到达 Mac。")
            case .proxyNotSet(let current):
                let extra = current.map { "当前指向 \($0)，与 Mac 不一致。" } ?? "当前尚未开启 Wi-Fi 手动代理。"
                return ("wifi.exclamationmark", IOSColors.orange, "还差一步：填写 Wi-Fi 代理", "\(extra)复制下方服务器与端口填入系统 Wi-Fi 代理即可，切回本页会自动检测。")
            case .blocked(let msg):
                return ("exclamationmark.triangle.fill", IOSColors.red, "检测到代理流量被拦截", msg)
            }
        }()

        return HStack(alignment: .top, spacing: 14) {
            IOSAppIconSquare(symbol: symbol, color: color, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func copyValueRow(title: String, value: String, copyId: String) -> some View {
        let isCopied = copiedKey == copyId
        return HStack(spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)

            Text(value)
                .font(.body.weight(.semibold).monospaced())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .textSelection(.enabled)

            Spacer(minLength: 8)

            Button {
                model.copy(value, showToast: false)
                copiedKey = copyId
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    if copiedKey == copyId { copiedKey = nil }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.semibold))
                    Text(isCopied ? "已复制" : "复制")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(isCopied ? IOSColors.green : IOSColors.blue)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    (isCopied ? IOSColors.green : IOSColors.blue).opacity(0.14),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

struct KindChips: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("全部", nil)
                ForEach([FlowKind.json, .document, .image, .script, .style, .websocket, .media, .other]) { kind in
                    chip(Self.label(for: kind), kind)
                }
            }
            .padding(.horizontal, 16)
        }
        .background(.bar)
    }

    private static func label(for kind: FlowKind) -> String {
        switch kind {
        case .json: return "接口 JSON"
        case .document: return "网页"
        default: return kind.title
        }
    }

    private func chip(_ title: String, _ kind: FlowKind?) -> some View {
        let selected = model.kindFilter == kind
        return Button {
            model.kindFilter = selected ? nil : kind
        } label: {
            Text(title)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(selected ? Color.white : Color.primary)
                // Visual chip stays compact; the tappable area reaches 44pt.
                .padding(.vertical, 9)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct FlowRow: View {
    var flow: Flow
    var pinned: Bool
    @Environment(\.flowRowSelected) private var rowSelected

    var body: some View {
        let status = IOSStatus.color(flow)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                IOSMethodBadge(method: flow.method)
                Text(flow.statusCode.map(String.init) ?? IOSStatus.phaseText(flow))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(rowSelected ? Color.white : status)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((rowSelected ? Color.white : status).opacity(rowSelected ? 0.22 : 0.13), in: Capsule())
                if pinned {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(rowSelected ? Color.white : IOSColors.orange)
                        .accessibilityLabel("已收藏")
                }
                Spacer()
                Text(flow.durationText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(flow.host).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(flow.path.isEmpty ? "/" : flow.path)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 4) {
                Label(flow.kind.title, systemImage: flow.kind.symbol)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                IOSFlowBadges(flow: flow)
                Spacer()
                Text(flow.sizeText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

struct HARFile: Transferable {
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("flowkit.har")
    }
}

// MARK: - Inspector

struct IOSInspector: View {
    @EnvironmentObject private var model: IOSModel
    var flow: Flow
    @State private var section = 0
    @State private var showOriginal = false

    var body: some View {
        List {
            if flow.phase == .waitingBreakpoint {
                Section {
                    Label("在 Mac 上等待断点。Mac 放行、丢弃或 120 秒后才会继续。", systemImage: "pause.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }
            Section {
                Picker("", selection: $section) {
                    Text("概览").tag(0)
                    Text("请求").tag(1)
                    Text("响应").tag(2)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if section != 0 && changed {
                    Toggle("查看改动前的原始内容", isOn: $showOriginal)
                }
            }
            switch section {
            case 0: overview
            case 1: messageSections(response: false)
            default: messageSections(response: true)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(flow.host)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("复制 URL") { copy(flow.urlString) }
                Menu("复制为代码") {
                    ForEach(CodeExport.Language.allCases) { language in
                        Button(language.title) { copy(CodeExport.render(language, flow: flow)) }
                    }
                }
                Button("复制响应正文") { copy(Inspect.bodyText(flow.responseFinal ?? flow.responseOriginal) ?? "") }
                if let data = try? HAR.export(flows: [flow]) {
                    ShareLink(item: HARFile(data: data), preview: SharePreview("flowkit.har"))
                }
                Button(model.pinned.contains(flow.id) ? "取消收藏" : "收藏") { model.togglePin(flow.id) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("更多")
        }
        .onAppear {
            section = hasResponseBody ? 2 : 0
        }
        .onChange(of: flow.id) { _, _ in
            showOriginal = false
            section = hasResponseBody ? 2 : 0
        }
    }

    private var hasResponseBody: Bool {
        let msg = flow.responseFinal ?? flow.responseOriginal
        return msg?.body.isEmpty == false
    }

    private var overview: some View {
        Group {
            Section {
                Text(flow.urlString)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                LabeledContent("方法", value: flow.method)
                LabeledContent("状态", value: flow.statusCode.map(String.init) ?? "—")
                LabeledContent("类型", value: flow.contentType.isEmpty ? flow.kind.title : flow.contentType)
                LabeledContent("耗时", value: flow.durationText)
                LabeledContent("响应大小", value: flow.sizeText)
                if flow.requestSize > 0 { LabeledContent("请求大小", value: ByteText.format(flow.requestSize)) }
                LabeledContent("时间", value: flow.startedAt.formatted(date: .omitted, time: .standard))
            }
            if let timing = flow.timing {
                Section("耗时分段") {
                    LabeledContent("连接", value: "\(Int(timing.connectMs.rounded())) ms")
                    LabeledContent("等待首字节", value: "\(Int(timing.waitMs.rounded())) ms")
                    LabeledContent("下载", value: "\(Int(timing.receiveMs.rounded())) ms")
                }
            }
            if flow.rewritten || flow.mappedNote != nil || flow.breakpointNote != nil || flow.error != nil {
                Section("备注") {
                    if let note = flow.mappedNote { Label(note, systemImage: "arrow.triangle.branch") }
                    if flow.rewritten { Label("规则或断点改过这条请求", systemImage: "wand.and.stars") }
                    if let note = flow.breakpointNote, !note.isEmpty { Label(note, systemImage: "pause.circle") }
                    if let error = flow.error, !error.isEmpty {
                        Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func messageSections(response: Bool) -> some View {
        let message = response
            ? (showOriginal ? flow.responseOriginal : (flow.responseFinal ?? flow.responseOriginal))
            : (showOriginal ? flow.requestOriginal : flow.requestFinal)
        if response && message == nil {
            Section { Text("还没有响应").foregroundStyle(.secondary) }
        } else {
            // Put body first so users immediately see formatted JSON/image without scrolling past headers
            bodySection(message)
            if !response { table("URL 参数", Inspect.query(flow.path)) }
            if !response { table("表单", Inspect.form(message)) }
            table("头部", Inspect.headers(message))
            table("Cookie", response ? Inspect.responseCookies(message) : Inspect.requestCookies(message))
        }
    }

    @ViewBuilder
    private func table(_ title: String, _ rows: [KeyValue]) -> some View {
        if !rows.isEmpty {
            Section("\(title) \(rows.count)") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(row.value).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                    .contextMenu {
                        Button("复制值") { copy(row.value) }
                        Button("复制 Name: Value") { copy("\(row.name): \(row.value)") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bodySection(_ message: HTTPMessage?) -> some View {
        let presentation = BodyPresentation.make(message: message)
        if presentation.kind != .empty || !presentation.text.isEmpty {
            Section("正文 · \(ByteText.format(message?.body.count ?? 0))") {
                if presentation.kind == .image, let data = presentation.imageData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                }
                if !presentation.text.isEmpty {
                    ScrollView(.horizontal) {
                        Text(String(presentation.text.prefix(60_000)))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 300, alignment: .leading)
                    }
                }
            }
        }
    }

    private var changed: Bool {
        if section == 2 {
            guard let original = flow.responseOriginal, let final = flow.responseFinal else { return false }
            return original != final
        }
        return flow.rewritten && flow.requestOriginal.body != flow.requestFinal.body
    }

    private func copy(_ text: String) {
        model.copy(text)
    }
}
