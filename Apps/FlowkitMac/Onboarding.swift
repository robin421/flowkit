import FlowCore
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showAdvancedProxy = false

    private let stepLabels = ["1. 功能介绍", "2. HTTPS 证书", "3. 本机抓包", "4. 手机连接"]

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

            CertificateStatusCard()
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

            MacCaptureCard()

            DisclosureGroup("高级选项（端口与自动启动）", isExpanded: $showAdvancedProxy) {
                CaptureOptionsForm()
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
                Text("连接手机，抓手机 App 的请求")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("手机和这台 Mac 连同一个 Wi‑Fi，打开手机版 Flowkit 扫码即可。以后也可以在左侧「连接手机」里找到。")
                    .font(.system(size: 13))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .multilineTextAlignment(.center)
            }

            PhonePairingPanel(qrSize: 168)
        }
        .onAppear { model.ensurePhonePairing() }
    }

    private var insetDivider: some View {
        Rectangle()
            .fill(FlowColors.hairline)
            .frame(height: 0.5)
            .padding(.leading, 56)
    }
}
