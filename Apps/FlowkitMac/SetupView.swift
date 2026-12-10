import FlowCore
import SwiftUI

/// Sidebar page 证书与设置: everything that has to be set up once, in the order it is needed.
struct SetupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAdvanced = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(
                    symbol: "gearshape.fill",
                    color: FlowColors.grayTile,
                    title: "证书与设置",
                    subtitle: "只需设置一次。证书和私钥只保存在这台 Mac 上。"
                )

                section("HTTPS 证书") { CertificateStatusCard() }
                section("抓这台 Mac") { MacCaptureCard() }
                section("手机") { phoneCard }
                #if !APP_STORE
                section("AI 工具") { aiToolsCard }
                #endif

                DisclosureGroup("高级选项（端口、保留条数、自动启动）", isExpanded: $showAdvanced) {
                    InsetGroupedCard(padding: 14) {
                        CaptureOptionsForm()
                    }
                    .padding(.top, 6)
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(FlowColors.inkSecondary)
                .padding(.horizontal, 4)

                HStack {
                    Spacer()
                    Button("重新打开新手引导…") { model.openOnboarding(step: 0) }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                }
            }
            .padding(24)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(FlowColors.canvas)
        .onAppear { model.refreshTrust() }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlowColors.inkSecondary)
                .padding(.horizontal, 4)
            content()
        }
    }

    private var phoneCard: some View {
        let link = model.phoneLink
        let capturing: Bool
        let title: String
        switch link {
        case .capturing: capturing = true; title = "正在抓手机流量"
        case .appOnline: capturing = false; title = "手机已连上"
        case .notListening: capturing = false; title = "手机连接已开启，抓包未启动"
        case .remembered, .waitingForScan: capturing = false; title = "手机连接已开启，等待手机连接"
        case .off: capturing = false; title = "手机连接未开启"
        }
        return InsetGroupedCard(padding: 14) {
            HStack(spacing: 12) {
                AppIconSquare(
                    symbol: capturing ? "iphone.radiowaves.left.and.right" : "iphone",
                    color: capturing ? FlowColors.green : link.isLive ? FlowColors.blue : FlowColors.teal,
                    size: 30
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text("在「连接手机」页扫码即可。手机连接开启后，这台 Mac 会在局域网上接受带配对密码的连接。")
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if model.allowLAN && !model.demoMode {
                    Button("关闭手机连接") { Task { await model.setAllowLAN(false) } }
                        .controlSize(.small)
                }
                Button("连接手机") { model.navigate(.phone) }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    #if !APP_STORE
    private var aiToolsCard: some View {
        InsetGroupedCard(padding: 14) {
            HStack(spacing: 12) {
                AppIconSquare(symbol: "cpu", color: FlowColors.indigo, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("连接 AI 工具（MCP）")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text(model.mcpBridgeRunning
                        ? "Antigravity / Claude Code / Codex 可以读取脱敏后的抓包，并把规则包推送到「AI 规则助手」。"
                        : "正在初始化本地桥接…")
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("接入向导") { model.showMCPSetup = true }
            }
        }
    }
    #endif
}
