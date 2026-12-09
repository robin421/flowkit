import FlowCore
import SwiftUI

// Building blocks shared by the 证书与设置 page, the 连接手机 page and the onboarding wizard, so the
// same setting looks and reads the same wherever the user meets it.

/// Title row at the top of every feature page (连接手机, 证书与设置, 改包规则 …).
struct PageHeader: View {
    var symbol: String
    var color: Color
    var title: String
    var subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            AppIconSquare(symbol: symbol, color: color, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Red strip that explains a failure right where it happened.
struct InlineErrorStrip: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(FlowColors.red)
                .font(.system(size: 12))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(FlowColors.inkPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(FlowColors.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// HTTPS root certificate: status, one-click trust, and the manual fallback.
struct CertificateStatusCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var showManual = false

    var body: some View {
        let trusted = model.caTrusted == true
        InsetGroupedCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    AppIconSquare(
                        symbol: trusted ? "checkmark.shield.fill" : "lock.open.fill",
                        color: trusted ? FlowColors.green : FlowColors.orange,
                        size: 30
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trusted ? "HTTPS 证书已信任" : "HTTPS 证书还没信任")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text(trusted
                            ? "这台 Mac 的 HTTPS 请求可以看到明文，也能改包。"
                            : "信任后才能看清 HTTPS 请求的内容。点右边按钮，用触控 ID 或密码确认即可。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if trusted {
                        Button("重新检查") { model.refreshTrust() }
                            .controlSize(.small)
                    } else {
                        Button {
                            model.installTrust()
                        } label: {
                            if model.installingTrust {
                                HStack(spacing: 5) {
                                    ProgressView().controlSize(.small)
                                    Text("正在信任…")
                                }
                            } else {
                                Text("一键安装并信任")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.installingTrust)
                    }
                }

                if let trustErr = model.caTrustError, !trusted {
                    InlineErrorStrip(text: trustErr)
                }

                DisclosureGroup("遇到权限问题？手动信任", isExpanded: $showManual) {
                    HStack(spacing: 8) {
                        Text("在「钥匙串访问」里找到 Flowkit CA，双击展开「信任」，设为「始终信任」。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button("打开证书") { model.openCertificate() }
                            .disabled(!model.caExists)
                        Button("在访达中显示") { model.revealCertificate() }
                            .disabled(!model.caExists)
                        Button("重新检查") { model.refreshTrust() }
                    }
                    .controlSize(.small)
                    .padding(.top, 6)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(FlowColors.inkSecondary)
            }
        }
    }
}

/// Capture this Mac: local proxy + macOS system proxy, with one-click start.
struct MacCaptureCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let ready = model.running && model.systemProxy
        InsetGroupedCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    AppIconSquare(
                        symbol: ready ? "antenna.radiowaves.left.and.right" : "desktopcomputer",
                        color: ready ? FlowColors.green : FlowColors.blue,
                        size: 30
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ready ? "正在抓这台 Mac 的请求" : "抓这台 Mac 的请求")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text(ready
                            ? "打开浏览器或任意 App，请求就会出现在「抓包记录」里。停止或退出时自动还原系统代理。"
                            : "启动本地代理并接管 macOS 系统代理；原来的代理设置会先备份，停止或退出时自动还原。")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { await model.toggleQuickCapture() }
                    } label: {
                        Label(model.running ? "停止抓包" : "一键开始抓包", systemImage: model.running ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(model.running ? FlowColors.red : FlowColors.blue)
                }

                HStack(spacing: 12) {
                    ModuleControlTile(
                        symbol: "bolt.horizontal.circle.fill",
                        color: FlowColors.blue,
                        title: "本地代理",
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
            }
        }
    }
}

/// Port, history size and auto-start.
struct CaptureOptionsForm: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("监听端口")
                    .foregroundStyle(FlowColors.inkSecondary)
                TextField("8899", text: $model.portText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.callout, design: .monospaced))
                    .frame(width: 84)
                    .onSubmit { model.save() }
                if model.running {
                    Text("改端口后重新开始抓包生效")
                        .font(.system(size: 11))
                        .foregroundStyle(FlowColors.inkTertiary)
                }
                Spacer()
                Text("最多保留")
                    .foregroundStyle(FlowColors.inkSecondary)
                Picker("最多保留", selection: prefs(\.maxFlows)) {
                    ForEach([1000, 5000, 20000, 50000], id: \.self) { Text("\($0) 条").tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
            Toggle("下次打开 Flowkit 时自动开始抓包并接管系统代理", isOn: autoCaptureBinding)
        }
        .font(.system(size: 12.5))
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
