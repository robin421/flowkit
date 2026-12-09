import CoreImage.CIFilterBuiltins
import FlowCore
import SwiftUI

struct PhoneSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var platform: Platform = .ios
    @State private var showManualDetails = false
    @State private var showQXChainDetails = false

    enum Platform: String, CaseIterable, Identifiable {
        case ios = "iPhone / iPad"
        case android = "Android 手机"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                AppIconSquare(symbol: "iphone.radiowaves.left.and.right", color: FlowColors.teal, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text("手机抓包连接")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text("打开手机版 Flowkit 扫一下二维码，按手机端 3 步自动绿勾指引即可打通")
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkSecondary)
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .background(FlowColors.surface)

            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Live Phone Connection Status Strip
                    livePhoneStatusCard

                    // Mac VPN Sharing & Upstream Proxy Card
                    macVPNSection

                    phoneSection

                    // Compact Mac CA Status Footer Card
                    macSection
                }
                .padding(20)
            }
            .background(FlowColors.canvas)
        }
        .frame(width: 670, height: 660)
        .onAppear {
            model.refreshTrust()
            model.refreshMacVPNEnvironment()
        }
    }

    @ViewBuilder
    private var livePhoneStatusCard: some View {
        let status = model.phoneStatus
        let hasProxyTraffic = !status.activeProxyPhones.isEmpty
        let hasLivePhone = status.liveViewerCount > 0 || !status.pairedAddresses.isEmpty
        let color: Color = hasProxyTraffic ? FlowColors.green : hasLivePhone ? FlowColors.blue : FlowColors.grayTile
        let symbol = hasProxyTraffic ? "checkmark.circle.fill" : hasLivePhone ? "iphone.radiowaves.left.and.right" : "qrcode.viewfinder"
        let title: String = {
            if hasProxyTraffic {
                return "正在实时抓取手机流量（\(status.activeProxyPhones.joined(separator: "、"))）"
            }
            if status.liveViewerCount > 0 {
                return "已连上 \(status.liveViewerCount) 台手机 App，等待手机开启 Wi-Fi 代理…"
            }
            if !status.pairedAddresses.isEmpty {
                return "已配对手机（\(status.pairedAddresses.joined(separator: "、"))），等待手机流量进入…"
            }
            return model.allowLAN && model.running ? "等待手机扫码连接…" : "开启下方按钮后即可扫码连接手机"
        }()
        let subtitle: String = {
            if hasProxyTraffic {
                return model.vpnSharingActive
                    ? "手机的 HTTP/HTTPS 请求已到达这台 Mac，并正通过 \(model.vpnStatusSummary) 出海。"
                    : "手机上的 HTTP/HTTPS 请求已正常到达这台 Mac，可直接关闭此面板看包。"
            }
            if hasLivePhone {
                return "请按手机 App 顶部卡片完成 Wi-Fi 代理；关掉手机自身 VPN 后会自动共享这台 Mac 的 VPN。"
            }
            return "手机与 Mac 需连在同一 Wi-Fi；关掉手机自身 VPN 后，流量会自动共享电脑 VPN 出海。"
        }()

        InsetGroupedCard(padding: 13) {
            HStack(spacing: 12) {
                AppIconSquare(symbol: symbol, color: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var macVPNSection: some View {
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
                        .tint(active ? FlowColors.green : FlowColors.blue)
                        .disabled(!model.running || model.vpnTestState == .testing)
                    }
                    .controlSize(.small)
                }

                // Live Egress Test Result Strip
                switch model.vpnTestState {
                case .idle:
                    EmptyView()
                case .testing:
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text("正在经由 Flowkit 测试 Google 与当前出口 IP…")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(FlowColors.canvas, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                case .reachable(let ip, let latencyMs):
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(FlowColors.green)
                        Text(ip.map { "外网已连通 · 出口 IP \($0) · \(latencyMs) ms（手机抓包共享同一出口）" } ?? "外网已连通 · \(latencyMs) ms（手机抓包共享同一出口）")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(FlowColors.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                case .failed(let message):
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(FlowColors.orange)
                        Text(message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(FlowColors.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // Upstream Proxy Mode Picker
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

                // Manual HTTP / SOCKS5 Fields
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

    @ViewBuilder
    private var phoneSection: some View {
        if !model.allowLAN {
            InsetGroupedCard(padding: 18) {
                HStack(spacing: 14) {
                    AppIconSquare(symbol: "wifi", color: FlowColors.blue, size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前仅监听本机")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text("允许手机连接后，会生成专属配对二维码，手机版 Flowkit 扫一下即可秒连。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    Spacer()
                    Button("允许手机连接") { Task { await model.setAllowLAN(true) } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        } else if let guide = model.phoneLines, let address = guide.lanAddress {
            let token = model.password.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? model.password
            let pairURL = "http://\(address):\(guide.port)/flowkit/pair?token=\(token)"

            InsetGroupedCard(padding: 16) {
                HStack(alignment: .center, spacing: 20) {
                    VStack(spacing: 8) {
                        QRCodeView(text: pairURL)
                            .frame(width: 158, height: 158)
                        Text("用手机版 Flowkit 扫码秒连")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(FlowColors.blue)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Picker("手机系统", selection: $platform) {
                            ForEach(Platform.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 240)

                        if platform == .ios {
                            compactStep(1, FlowColors.blue, "打开 iPhone 版 Flowkit 点「扫描 Mac 二维码连接」")
                            compactStep(2, FlowColors.orange, "在手机顶部点「下载证书」并在设置开启完全信任")
                            compactStep(3, FlowColors.green, "复制 \(address) : \(guide.port) 填入 Wi-Fi 手动代理（关手机 VPN，自动共享电脑 VPN）")
                        } else {
                            compactStep(1, FlowColors.blue, "打开 Android 版 Flowkit 点「扫码一键配对」")
                            compactStep(2, FlowColors.teal, "允许创建本地代理 VPN（只设系统代理，不转发流量）")
                            compactStep(3, FlowColors.green, "按手机提示安装 CA 证书，即可查看 HTTPS 明文")
                        }

                        HStack(spacing: 8) {
                            copyButton("复制 IP：\(address)", value: address)
                            copyButton("端口：\(guide.port)", value: String(guide.port))
                        }
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
            }

            DisclosureGroup("手动连接信息与密码管理", isExpanded: $showManualDetails) {
                InsetGroupedCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 18) {
                            line("服务器", address)
                            line("端口", String(guide.port))
                        }
                        HStack(spacing: 18) {
                            line("用户名", guide.username)
                            line("配对密码", model.password)
                        }
                        HStack(spacing: 8) {
                            TextField("用户名", text: $model.username)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 112)
                                .onSubmit { Task { await model.updateCredentials() } }
                            Button("换密码") { Task { await model.rotatePassword() } }
                            Button("关闭手机连接") { Task { await model.setAllowLAN(false) } }
                            Spacer()
                        }
                        .controlSize(.small)
                        .padding(.top, 2)
                    }
                }
                .padding(.top, 6)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(FlowColors.inkSecondary)
            .padding(.horizontal, 4)

            DisclosureGroup("进阶：不关手机 Quantumult X / 小火箭联动", isExpanded: $showQXChainDetails) {
                let qxLine = "http=\(address):\(guide.port), fast-open=false, udp-relay=false, tag=Flowkit-Mac"
                InsetGroupedCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("若不想关手机上的 Quantumult X（例如要继续走 Telegram 等 UDP 流量），先确保手机已扫码免密配对，再将下方节点粘贴到手机圈 X 的 [server_local] 中，并将要抓包的策略指向 Flowkit-Mac：")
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
                .padding(.top, 6)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(FlowColors.inkSecondary)
            .padding(.horizontal, 4)
        } else if model.running {
            InsetGroupedCard(padding: 16) {
                Label("未发现局域网 IP 地址，请确认 Mac 已连接 Wi-Fi 后重新开始抓包。", systemImage: "wifi.exclamationmark")
                    .foregroundStyle(FlowColors.orange)
            }
        } else {
            InsetGroupedCard(padding: 18) {
                HStack(spacing: 14) {
                    AppIconSquare(symbol: "play.circle.fill", color: FlowColors.green, size: 38)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("已允许手机连接")
                            .font(.system(size: 14, weight: .semibold))
                        Text("启动抓包后，这里会立刻显示配对二维码与局域网地址。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    Spacer()
                    Button("立即开始抓包") { Task { await model.start() } }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
    }

    private func compactStep(_ index: Int, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(index)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 19, height: 19)
                .background(color, in: Circle())
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(FlowColors.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func copyButton(_ title: String, value: String) -> some View {
        Button {
            model.copy(value)
        } label: {
            Label(title, systemImage: "doc.on.doc")
                .font(.system(size: 11.5, design: .monospaced))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private var macSection: some View {
        InsetGroupedCard(padding: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    AppIconSquare(
                        symbol: model.caTrusted == true ? "lock.shield.fill" : "lock.open.fill",
                        color: model.caTrusted == true ? FlowColors.green : FlowColors.orange,
                        size: 26
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text("这台 Mac 证书状态")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(model.caTrustText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        if model.caTrusted != true {
                            Button {
                                model.installTrust()
                            } label: {
                                if model.installingTrust {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("安装并信任")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.installingTrust)
                        }
                        Button("在访达中显示") { model.revealCertificate() }
                        Button("重检") { model.refreshTrust() }
                    }
                    .controlSize(.small)
                }

                if let trustErr = model.caTrustError, model.caTrusted != true {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(FlowColors.red)
                            .font(.system(size: 11))
                            .padding(.top, 1)
                        Text(trustErr)
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(FlowColors.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
            }
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(FlowColors.inkSecondary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .textSelection(.enabled)
            Button {
                model.copy(value)
            } label: {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 11))
                    .foregroundStyle(FlowColors.blue)
            }
            .buttonStyle(.plain)
            .help("复制")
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
