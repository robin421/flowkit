import CoreImage.CIFilterBuiltins
import FlowCore
import SwiftUI

enum PhonePlatform: String, CaseIterable, Identifiable {
    case ios = "iPhone / iPad"
    case android = "Android 手机"
    var id: String { rawValue }
}

/// Sidebar page 连接手机. The QR code is the first thing on the page: opening the page turns on LAN
/// access and starts the proxy (`AppModel.ensurePhonePairing()`), so there is nothing to click first.
struct PhoneConnectView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showManual = false
    @State private var showVPN = false
    @State private var showQXChain = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    symbol: "iphone.radiowaves.left.and.right",
                    color: FlowColors.teal,
                    title: "连接手机",
                    subtitle: "手机和这台 Mac 连同一个 Wi‑Fi，打开手机版 Flowkit 扫下面的二维码。"
                )

                PhonePairingPanel(qrSize: 216)

                PhoneLiveStatusCard()

                if let pairing = model.phonePairing {
                    VStack(alignment: .leading, spacing: 10) {
                        DisclosureGroup("扫不了码？手动填写代理", isExpanded: $showManual) {
                            manualDetails(pairing)
                                .padding(.top, 6)
                        }
                        DisclosureGroup("高级：电脑 VPN 与上游出口", isExpanded: $showVPN) {
                            PhoneVPNCard()
                                .padding(.top, 6)
                        }
                        DisclosureGroup("高级：不关手机 Quantumult X / 小火箭联动", isExpanded: $showQXChain) {
                            qxChainDetails(pairing)
                                .padding(.top, 6)
                        }
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .padding(.horizontal, 4)
                }
            }
            .padding(24)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(FlowColors.canvas)
        .onAppear {
            model.ensurePhonePairing()
            model.refreshMacVPNEnvironment()
        }
    }

    private func manualDetails(_ pairing: PhonePairing) -> some View {
        InsetGroupedCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("在手机的 Wi‑Fi 代理里手动填写下面的值（iPhone：设置 → 无线局域网 → 当前 Wi‑Fi ⓘ → 配置代理 → 手动）。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 18) {
                    CopyableValue(title: "服务器", value: pairing.address)
                    CopyableValue(title: "端口", value: String(pairing.port))
                }
                HStack(spacing: 18) {
                    CopyableValue(title: "用户名", value: pairing.username)
                    CopyableValue(title: "配对密码", value: pairing.password)
                }
                HStack(spacing: 8) {
                    TextField("用户名", text: $model.username)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 112)
                        .onSubmit { Task { await model.updateCredentials() } }
                    Button("换密码") { Task { await model.rotatePassword() } }
                        .help("换一个新的配对密码，已配对的手机需要重新扫码")
                    Spacer()
                }
                .controlSize(.small)
                .disabled(pairing.isDemo)
                .padding(.top, 2)
            }
        }
    }

    private func qxChainDetails(_ pairing: PhonePairing) -> some View {
        let qxLine = "http=\(pairing.hostPort), fast-open=false, udp-relay=false, tag=Flowkit-Mac"
        return InsetGroupedCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("不想关手机上的 Quantumult X（例如还要走 Telegram 等 UDP 流量）时：先扫码配对，再把下面这行粘贴到手机 QX 的 [server_local]，把要抓包的策略指向 Flowkit-Mac。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(qxLine)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(FlowColors.inkPrimary)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowColors.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Button {
                        model.copy(qxLine, note: "已复制 Quantumult X 节点行")
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
    }
}

// MARK: - QR code + steps (also used by onboarding step 4)

struct PhonePairingPanel: View {
    @EnvironmentObject private var model: AppModel
    var qrSize: CGFloat = 200
    @State private var platform: PhonePlatform = .ios

    var body: some View {
        InsetGroupedCard(padding: 18) {
            HStack(alignment: .top, spacing: 24) {
                qrColumn
                    .frame(width: qrSize)

                VStack(alignment: .leading, spacing: 12) {
                    Picker("手机系统", selection: $platform) {
                        ForEach(PhonePlatform.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)

                    VStack(alignment: .leading, spacing: 12) {
                        if platform == .ios {
                            PhoneStepRow(index: 1, color: FlowColors.blue, title: "打开 iPhone 版 Flowkit，点「扫描 Mac 二维码连接」", detail: "扫左边的二维码，自动免密配对这台 Mac。")
                            PhoneStepRow(index: 2, color: FlowColors.orange, title: "按手机提示下载并信任证书", detail: "装好描述文件后，到 设置 → 通用 → 关于本机 → 证书信任设置，打开完全信任。")
                            PhoneStepRow(index: 3, color: FlowColors.green, title: "在 Wi‑Fi 里填代理", detail: "设置 → 无线局域网 → 当前 Wi‑Fi ⓘ → 配置代理 → 手动，填下面的服务器和端口，认证保持关闭。关掉手机自己的 VPN 后会自动共享这台 Mac 的网络。")
                            if let pairing = model.phonePairing {
                                HStack(spacing: 8) {
                                    copyChip("服务器 \(pairing.address)", value: pairing.address)
                                    copyChip("端口 \(pairing.port)", value: String(pairing.port))
                                }
                                .padding(.leading, 30)
                            }
                        } else {
                            PhoneStepRow(index: 1, color: FlowColors.blue, title: "打开 Android 版 Flowkit，点「扫描 Mac 二维码连接」", detail: "扫左边的二维码，自动连接这台 Mac。")
                            PhoneStepRow(index: 2, color: FlowColors.teal, title: "允许创建本地代理 VPN", detail: "这个 VPN 不转发数据，只把系统代理指向 Mac，不用手改 Wi‑Fi。")
                            PhoneStepRow(index: 3, color: FlowColors.green, title: "按提示安装 Flowkit CA 证书", detail: "装好后就能在 Mac 上看清手机 HTTPS 请求的内容。")
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var qrColumn: some View {
        if let pairing = model.phonePairing {
            VStack(spacing: 8) {
                QRCodeView(text: pairing.url)
                    .frame(width: qrSize, height: qrSize)
                    .accessibilityLabel("配对二维码，地址 \(pairing.hostPort)")
                HStack(spacing: 6) {
                    Text(pairing.hostPort)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(FlowColors.inkPrimary)
                        .textSelection(.enabled)
                    Button {
                        model.copy(pairing.hostPort)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(FlowColors.blue)
                    .help("复制地址和端口")
                    .accessibilityLabel("复制地址和端口")
                }
                if pairing.isDemo {
                    Text("演示二维码 · 未启动代理")
                        .font(.system(size: 11))
                        .foregroundStyle(FlowColors.inkTertiary)
                }
            }
        } else if let error = model.phonePairingError {
            placeholder {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(FlowColors.orange)
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Button("重试") { model.ensurePhonePairing() }
                        .buttonStyle(.borderedProminent)
                    Button("改端口") { model.navigate(.setup) }
                }
                .controlSize(.small)
            }
        } else if model.preparingPhonePairing || (model.allowLAN && !model.running) {
            placeholder {
                ProgressView()
                Text("正在生成配对二维码…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
        } else if model.allowLAN && model.running {
            placeholder {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 26))
                    .foregroundStyle(FlowColors.orange)
                Text("没找到局域网地址。请确认这台 Mac 已连上 Wi‑Fi。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkPrimary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("重新检测") { Task { await model.restartIfRunning() } }
                    .controlSize(.small)
            }
        } else {
            placeholder {
                Image(systemName: "qrcode")
                    .font(.system(size: 30))
                    .foregroundStyle(FlowColors.inkTertiary)
                Text("手机连接已关闭")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FlowColors.inkSecondary)
                Button("开启手机连接") { model.ensurePhonePairing() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }

    private func placeholder<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 10, content: content)
            .padding(14)
            .frame(width: qrSize, height: qrSize)
            .background(FlowColors.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(FlowColors.hairline, style: StrokeStyle(lineWidth: 1, dash: [5]))
            )
    }

    private func copyChip(_ title: String, value: String) -> some View {
        Button {
            model.copy(value)
        } label: {
            Label(title, systemImage: "doc.on.doc")
                .font(.system(size: 11.5, design: .monospaced))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}

struct PhoneStepRow: View {
    var index: Int
    var color: Color
    var title: String
    var detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(index)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Label + monospaced value + copy button.
struct CopyableValue: View {
    @EnvironmentObject private var model: AppModel
    var title: String
    var value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(FlowColors.inkSecondary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(FlowColors.inkPrimary)
                .textSelection(.enabled)
            Button {
                model.copy(value)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(FlowColors.blue)
            }
            .buttonStyle(.plain)
            .help("复制\(title)")
            .accessibilityLabel("复制\(title)")
        }
    }
}

// MARK: - Live connection status

struct PhoneLiveStatusCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let link = model.phoneLink
        let color: Color
        let symbol: String
        switch link {
        case .capturing:
            color = FlowColors.green
            symbol = "checkmark.circle.fill"
        case .appOnline:
            color = FlowColors.blue
            symbol = "iphone.radiowaves.left.and.right"
        default:
            color = FlowColors.grayTile
            symbol = "qrcode.viewfinder"
        }

        return InsetGroupedCard(padding: 13) {
            HStack(spacing: 12) {
                AppIconSquare(symbol: symbol, color: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(link))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(subtitle(link))
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if case .capturing = link {
                    Button("查看手机请求") { model.navigate(.all) }
                        .buttonStyle(.borderedProminent)
                        .tint(FlowColors.green)
                        .controlSize(.small)
                }
                if model.allowLAN && !model.demoMode {
                    Button("关闭手机连接") { Task { await model.setAllowLAN(false) } }
                        .controlSize(.small)
                        .help("停止在局域网上监听，手机将无法再连到这台 Mac")
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func title(_ link: PhoneLink) -> String {
        if model.demoMode { return "演示模式不会真的连接手机" }
        switch link {
        case .capturing(let phones):
            return "正在抓手机流量（\(phones.joined(separator: "、"))）"
        case .appOnline(let count):
            return "已连上 \(count) 台手机，等手机打开 Wi‑Fi 代理…"
        case .remembered, .waitingForScan:
            return model.phonePairing != nil ? "等待手机扫码…" : "正在准备…"
        case .notListening:
            return model.preparingPhonePairing ? "正在准备…" : "抓包没有启动，手机连不上"
        case .off:
            return model.preparingPhonePairing ? "正在准备…" : "手机连接已关闭"
        }
    }

    private func subtitle(_ link: PhoneLink) -> String {
        switch link {
        case .capturing:
            return model.vpnSharingActive
                ? "手机的请求已经到达这台 Mac，并通过 \(model.vpnStatusSummary) 出去。"
                : "手机的请求已经到达这台 Mac，可以去「抓包记录」里看了。"
        case .appOnline:
            return "按手机 App 顶部的提示打开 Wi‑Fi 代理；关掉手机自己的 VPN 后会自动共享这台 Mac 的网络。"
        case .remembered(let phones):
            return "以前配对过的手机（\(phones.joined(separator: "、"))）打开 Flowkit 会自动连上；连不上或换了手机就扫上面的二维码。"
        default:
            return "手机和 Mac 要连同一个 Wi‑Fi。扫码成功后这里会变成绿色。"
        }
    }
}

// MARK: - Mac VPN sharing & upstream proxy (advanced)

struct PhoneVPNCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let active = model.vpnSharingActive
        let accent: Color = active ? FlowColors.green : FlowColors.blue
        InsetGroupedCard(padding: 14) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 11) {
                    AppIconSquare(symbol: "globe", color: accent, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text("手机共享电脑 VPN")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(FlowColors.inkPrimary)
                            Text(model.vpnStatusSummary)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(accent.opacity(0.13), in: Capsule())
                        }
                        Text(vpnModeExplanation)
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    HStack(spacing: 6) {
                        Button {
                            model.refreshMacVPNEnvironment()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("重新识别电脑 VPN 环境")
                        .accessibilityLabel("重新识别电脑 VPN 环境")

                        Button {
                            Task { await model.testVPNConnectivity() }
                        } label: {
                            if model.vpnTestState == .testing {
                                HStack(spacing: 5) {
                                    ProgressView().controlSize(.small)
                                    Text("测通中…")
                                }
                            } else {
                                Text("测试外网")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .disabled(!model.running || model.vpnTestState == .testing)
                    }
                    .controlSize(.small)
                }

                switch model.vpnTestState {
                case .idle:
                    EmptyView()
                case .testing:
                    resultStrip(tint: FlowColors.inkSecondary, background: FlowColors.canvas) {
                        ProgressView().controlSize(.small)
                        Text("正在经由 Flowkit 测试 Google 与当前出口 IP…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                case .reachable(let ip, let latencyMs):
                    resultStrip(tint: FlowColors.green, background: FlowColors.green.opacity(0.10)) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(FlowColors.green)
                        Text(ip.map { "外网已连通 · 出口 IP \($0) · \(latencyMs) ms（手机抓包共享同一出口）" } ?? "外网已连通 · \(latencyMs) ms（手机抓包共享同一出口）")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .textSelection(.enabled)
                    }
                case .failed(let message):
                    resultStrip(tint: FlowColors.orange, background: FlowColors.orange.opacity(0.10)) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(FlowColors.orange)
                        Text(message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    Text("上游出口")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FlowColors.inkSecondary)
                    Picker("上游出口", selection: $model.upstreamMode) {
                        ForEach(UpstreamMode.allCases) { mode in
                            Text(mode.shortTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 260)
                    .onChange(of: model.upstreamMode) { _, _ in
                        model.applyUpstreamSettings()
                    }
                    Spacer(minLength: 0)
                }

                if model.upstreamMode == .http || model.upstreamMode == .socks5 {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("地址")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                            TextField("127.0.0.1", text: $model.upstreamHost)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 140)
                            Text("端口")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                            TextField("7890", text: $model.upstreamPortText)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 72)
                            Toggle("跳过局域网", isOn: $model.upstreamBypassLocal)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 11.5))
                            Spacer(minLength: 0)
                            Button("应用") { model.applyUpstreamSettings() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        HStack(spacing: 8) {
                            Text("认证（可选）")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                            TextField("用户名", text: $model.upstreamUsername)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                            SecureField("密码", text: $model.upstreamPassword)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 110)
                            Spacer(minLength: 0)
                        }
                        .controlSize(.small)
                    }
                    .padding(10)
                    .background(FlowColors.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
        }
    }

    private func resultStrip<Content: View>(tint: Color, background: Color, @ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 7) {
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(background, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var vpnModeExplanation: String {
        switch model.upstreamMode {
        case .auto:
            if let proxy = model.detectedSystemUpstream {
                return "已自动继承电脑代理 VPN（\(proxy.displayAddress)），不改动原配置；手机抓包与本机均共享此出口。"
            }
            if let tun = model.detectedTUNInterfaces.first {
                return "已检测到电脑 TUN VPN（\(tun)，如 Quantumult X），不会影响其运行；手机关掉自身 VPN 后，HTTP/HTTPS 自动共享电脑 VPN。"
            }
            return "未检测到电脑 VPN 时默认跟随电脑网络；若电脑 VPN 仅开了本地代理端口（如 Clash 7890），可切换到 HTTP / SOCKS5 指定。"
        case .http, .socks5:
            return "Flowkit 会将手机与本机的外网请求转发到下方指定的上游代理端口，不影响原 VPN 软件运行。"
        case .direct:
            return "已关闭上游代理链，所有出站请求直接按系统路由发送。"
        }
    }
}

struct QRCodeView: View {
    var text: String

    var body: some View {
        if let image = Self.make(text) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(8)
                .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(0.06), radius: 4, y: 1)
        }
    }

    static func make(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
