import FlowCore
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var phonePlatform: PhonePlatform = .android
    @State private var showManualCert = false
    @State private var showAdvancedProxy = false

    private let stepLabels = ["1. 功能介绍", "2. HTTPS 证书", "3. 本机抓包", "4. 手机连接"]

    enum PhonePlatform: String, CaseIterable, Identifiable {
        case android = "Android 手机"
        case ios = "iPhone / iPad"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header + Progress Rail
            VStack(spacing: 12) {
                HStack {
                    HStack(spacing: 8) {
                        Image("AppLogo")
                            .resizable()
                            .frame(width: 22, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        Text("Flowkit 新手引导与配置")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                    }
                    Spacer()
                    Text("步骤 \(model.onboardingStep + 1) / 4")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(FlowColors.inkSecondary)
                }

                StepProgressBar(total: 4, current: model.onboardingStep, labels: stepLabels) { idx in
                    withAnimation(.snappy(duration: 0.22)) {
                        model.onboardingStep = idx
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 14)
            .background(FlowColors.surface)

            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)

            // Main Single-Focus Stage
            ScrollView {
                Group {
                    switch model.onboardingStep {
                    case 0: welcomeStep
                    case 1: certificateStep
                    case 2: proxyStep
                    default: phoneStep
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 20)
                .frame(maxWidth: .infinity)
            }
            .background(FlowColors.canvas)

            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)

            // Bottom Action Bar
            HStack {
                if model.onboardingStep > 0 {
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            model.onboardingStep -= 1
                        }
                    } label: {
                        Label("上一步", systemImage: "chevron.left")
                    }
                    .controlSize(.large)
                } else {
                    Button("稍后配置") {
                        model.finishOnboarding()
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(FlowColors.inkSecondary)
                }

                Spacer()

                if model.onboardingStep < 3 {
                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            model.onboardingStep += 1
                        }
                    } label: {
                        Text(nextButtonTitle)
                            .padding(.horizontal, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("暂不连手机") {
                        model.finishOnboarding()
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(FlowColors.inkSecondary)
                    .padding(.trailing, 8)

                    Button {
                        model.finishOnboarding()
                        dismiss()
                    } label: {
                        Text("完成并开始使用")
                            .padding(.horizontal, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            .background(FlowColors.surface)
        }
        .frame(width: 680, height: 600)
        .onAppear { model.refreshTrust() }
    }

    private var nextButtonTitle: String {
        switch model.onboardingStep {
        case 0: return "开始配置"
        case 1: return model.caTrusted == true ? "下一步：启动抓包" : "跳过，下一步"
        case 2: return "下一步：手机怎么连"
        default: return "下一步"
        }
    }

    // MARK: - Step 1: Apple Welcome Feature Overview

    private var welcomeStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .shadow(color: Color.black.opacity(0.14), radius: 10, y: 4)

                Text("欢迎使用 Flowkit")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)

                Text("原生、清爽的 HTTP(S) 抓包与改包工具，两分钟即可上手。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)
            }

            InsetGroupedCard(padding: 0) {
                VStack(spacing: 0) {
                    featureRow(
                        symbol: "lock.shield.fill",
                        color: FlowColors.green,
                        title: "HTTPS 实时抓包与解密",
                        detail: "一键信任本机根证书并接管系统代理，明文查看格式化 JSON、图片与耗时分段。"
                    )
                    insetDivider
                    featureRow(
                        symbol: "wand.and.stars",
                        color: FlowColors.indigo,
                        title: "Rewrite 改写与本地 Mock",
                        detail: "按规则替换请求头、状态码或正文；选中接口一键 Map Local 返回本地假数据。"
                    )
                    insetDivider
                    featureRow(
                        symbol: "arrow.triangle.branch",
                        color: FlowColors.orange,
                        title: "环境转发与请求断点",
                        detail: "Map Remote 将线上域名透明切到 localhost；断点暂停手动修改数据后再放行。"
                    )
                    insetDivider
                    featureRow(
                        symbol: "iphone.radiowaves.left.and.right",
                        color: FlowColors.teal,
                        title: "iPhone 与 Android 手机抓包",
                        detail: "局域网扫码免密配对，手机流量实时同步到 Mac 端分析、改写与重放。"
                    )
                }
            }
        }
    }

    private func featureRow(symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            AppIconSquare(symbol: symbol, color: color, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    // MARK: - Step 2: HTTPS Certificate Trust

    private var certificateStep: some View {
        let trusted = model.caTrusted == true
        return VStack(spacing: 18) {
            VStack(spacing: 8) {
                AppIconSquare(
                    symbol: trusted ? "checkmark.shield.fill" : "lock.shield.fill",
                    color: trusted ? FlowColors.green : FlowColors.blue,
                    size: 46
                )
                Text("开启 HTTPS 解密")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("根证书和私钥仅保存在你这台 Mac 本地，随时可在「钥匙串访问」中删除。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)
            }

            HStack(spacing: 12) {
                compareCard(
                    badge: "未信任证书",
                    badgeColor: FlowColors.orange,
                    title: "HTTPS 只能看到域名",
                    snippet: "CONNECT api.shop.dev:443\n(加密隧道，无法查看正文与 Mock)",
                    highlighted: false
                )
                compareCard(
                    badge: "已信任证书（推荐）",
                    badgeColor: FlowColors.green,
                    title: "查看明文 JSON 并支持改包",
                    snippet: "GET /v1/user/profile → 200\n{\"name\":\"Lin\",\"vip\":true}",
                    highlighted: trusted
                )
            }

            InsetGroupedCard(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: trusted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(trusted ? FlowColors.green : FlowColors.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(trusted ? "Flowkit CA 证书已信任" : "当前尚未信任 Flowkit CA")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(FlowColors.inkPrimary)
                            Text(trusted ? "本机 HTTPS 流量已可正常解密，可继续下一步。" : "点击右侧按钮后，使用触控 ID 或管理员密码确认，立刻生效。")
                                .font(.system(size: 12))
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                        Spacer()
                        if trusted {
                            Button("重新检查") { model.refreshTrust() }
                        } else {
                            Button {
                                model.installTrust()
                            } label: {
                                if model.installingTrust {
                                    ProgressView().controlSize(.small).frame(width: 96)
                                } else {
                                    Text("一键安装并信任")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.installingTrust)
                        }
                    }

                    if let trustErr = model.caTrustError, !trusted {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(FlowColors.red)
                                .font(.system(size: 12))
                                .padding(.top, 1)
                            Text(trustErr)
                                .font(.system(size: 11.5))
                                .foregroundStyle(FlowColors.inkPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(FlowColors.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            DisclosureGroup("遇到权限问题？查看手动信任方式", isExpanded: $showManualCert) {
                HStack(spacing: 10) {
                    Text("在「钥匙串访问」中找到 Flowkit CA，双击展开「信任」并设为「始终信任」。")
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkSecondary)
                    Spacer()
                    Button("打开证书") { model.openCertificate() }
                        .disabled(!model.caExists)
                    Button("重新检查") { model.refreshTrust() }
                }
                .padding(.top, 8)
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(FlowColors.inkSecondary)
            .padding(.horizontal, 4)
        }
    }

    private func compareCard(badge: String, badgeColor: Color, title: String, snippet: String, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(badge)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(badgeColor.opacity(0.13), in: Capsule())
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(FlowColors.inkPrimary)
            Text(snippet)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(FlowColors.inkSecondary)
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FlowColors.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                .strokeBorder(highlighted ? FlowColors.green.opacity(0.45) : FlowColors.hairline, lineWidth: highlighted ? 1.2 : 0.5)
        )
    }

    // MARK: - Step 3: Unified Proxy & System Capture

    private var proxyStep: some View {
        let ready = model.running && model.systemProxy
        return VStack(spacing: 20) {
            VStack(spacing: 8) {
                AppIconSquare(
                    symbol: ready ? "antenna.radiowaves.left.and.right" : "network",
                    color: ready ? FlowColors.green : FlowColors.blue,
                    size: 46
                )
                Text("启动代理并接管本机流量")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("Flowkit 会先备份你现有的系统代理设置，停止抓包或退出 App 时自动还原。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)
            }

            HStack(spacing: 12) {
                ModuleControlTile(
                    symbol: "bolt.horizontal.circle.fill",
                    color: FlowColors.blue,
                    title: "本地代理监听",
                    subtitle: model.running ? "运行中 · \(model.listenAddress)" : "未启动 · 端口 \(model.portText)",
                    active: model.running
                ) {
                    Task { await model.toggleRun() }
                }

                ModuleControlTile(
                    symbol: "network",
                    color: FlowColors.green,
                    title: "macOS 系统代理",
                    subtitle: model.systemProxy ? "已接管浏览器与 App 流量" : "未接管（点此开启）",
                    active: model.systemProxy
                ) {
                    Task {
                        if !model.running { await model.quickStart() }
                        else { model.setSystemProxy(!model.systemProxy) }
                    }
                }
            }

            InsetGroupedCard(padding: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ready ? "本机抓包已就绪" : "一键完成启动与系统接管")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text(ready ? "现在打开浏览器或桌面 App，请求就会实时进入 Flowkit。" : "同时启动本地代理并自动接管 macOS 系统代理。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    Spacer()
                    Button {
                        Task { await model.quickStart() }
                    } label: {
                        Label(ready ? "已就绪" : "一键启动抓包", systemImage: ready ? "checkmark.circle.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ready ? FlowColors.green : FlowColors.blue)
                    .disabled(ready)
                }
            }

            DisclosureGroup("高级选项（端口与自动启动）", isExpanded: $showAdvancedProxy) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("监听端口")
                            .foregroundStyle(FlowColors.inkSecondary)
                        TextField("8899", text: $model.portText)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.callout, design: .monospaced))
                            .frame(width: 84)
                        Spacer()
                        Text("最多保留")
                            .foregroundStyle(FlowColors.inkSecondary)
                        Picker("", selection: prefs(\.maxFlows)) {
                            ForEach([1000, 5000, 20000, 50000], id: \.self) { Text("\($0) 条").tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Toggle("下次打开 Flowkit 时自动启动抓包并接管系统代理", isOn: autoCaptureBinding)
                }
                .font(.system(size: 12.5))
                .padding(.top, 8)
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(FlowColors.inkSecondary)
            .padding(.horizontal, 4)
        }
    }

    // MARK: - Step 4: Phone Pairing Guide (Apple Pairing Sheet Style)

    private var phoneStep: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text("连接手机，同步抓取 App 流量")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("手机与这台 Mac 连在同一个 Wi-Fi，扫码即可配对查看与改包。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)

                Picker("手机系统", selection: $phonePlatform) {
                    ForEach(PhonePlatform.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 280)
                .padding(.top, 4)
            }

            if !model.allowLAN || !model.running {
                InsetGroupedCard(padding: 20) {
                    HStack(spacing: 16) {
                        AppIconSquare(symbol: "qrcode.viewfinder", color: FlowColors.teal, size: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("开启局域网手机连接")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(FlowColors.inkPrimary)
                            Text("开启后 Flowkit 会生成专属配对密码与二维码，让 iPhone / Android 安全连入这台 Mac。")
                                .font(.system(size: 12.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                        Spacer()
                        Button("开启并生成二维码") {
                            Task {
                                if !model.allowLAN {
                                    await model.setAllowLAN(true)
                                }
                                if !model.running {
                                    await model.start()
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            HStack(alignment: .top, spacing: 16) {
                // Left: Clean QR Card
                if let guide = model.phoneLines, let address = guide.lanAddress {
                    let token = model.password.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? model.password
                    let pairURL = "http://\(address):\(guide.port)/flowkit/pair?token=\(token)"
                    InsetGroupedCard(padding: 14) {
                        VStack(spacing: 10) {
                            QRCodeView(text: pairURL)
                                .frame(width: 148, height: 148)
                            HStack(spacing: 6) {
                                Text("\(address):\(guide.port)")
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                Button {
                                    model.copy("\(address):\(guide.port)")
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(FlowColors.blue)
                                .help("复制地址与端口")
                            }
                            Label("局域网已就绪", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(FlowColors.green)
                        }
                    }
                    .frame(width: 196)
                }

                // Right: Clean 3-step Apple Guide List
                InsetGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        if phonePlatform == .android {
                            phoneStepRow(1, color: FlowColors.blue, title: "打开 Android 版 Flowkit 扫码", detail: "点「扫码一键配对」扫左侧二维码，自动连接这台 Mac。")
                            insetDivider
                            phoneStepRow(2, color: FlowColors.teal, title: "允许创建本地代理 VPN", detail: "该 VPN 不转发数据，仅把系统代理自动指向 Mac，无需手改 Wi-Fi。")
                            insetDivider
                            phoneStepRow(3, color: FlowColors.green, title: "按提示安装 Flowkit CA 证书", detail: "装完证书即可在 Mac 上明文查看与改写手机 HTTPS 请求。")
                        } else {
                            phoneStepRow(1, color: FlowColors.blue, title: "打开手机版 Flowkit 扫左侧二维码", detail: "点「扫描 Mac 二维码连接」，1 秒自动免密配对并连上这台 Mac。")
                            insetDivider
                            phoneStepRow(2, color: FlowColors.orange, title: "按手机提示一键下载并信任证书", detail: "点手机上的「下载证书」装描述文件，再在 关于本机 → 证书信任设置 打开完全信任。")
                            insetDivider
                            phoneStepRow(3, color: FlowColors.green, title: "复制 IP / 端口填入 Wi-Fi 代理", detail: "认证保持关闭；关掉手机自身 VPN 后会自动共享这台 Mac 的 VPN，切回 App 自动检测亮绿勾。")
                        }
                    }
                }
            }
        }
    }

    private func phoneStepRow(_ index: Int, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var insetDivider: some View {
        Rectangle()
            .fill(FlowColors.hairline)
            .frame(height: 0.5)
            .padding(.leading, 56)
    }

    private var autoCaptureBinding: Binding<Bool> {
        Binding(
            get: { model.autoStart && model.autoSystemProxy },
            set: { on in
                model.autoStart = on
                model.autoSystemProxy = on
                model.save()
            }
        )
    }

    private func prefs<T>(_ keyPath: ReferenceWritableKeyPath<AppModel, T>) -> Binding<T> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: {
                model[keyPath: keyPath] = $0
                model.save()
            }
        )
    }
}
