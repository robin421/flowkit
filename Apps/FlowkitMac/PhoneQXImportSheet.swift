import AppKit
import CoreImage.CIFilterBuiltins
import FlowCore
import SwiftUI

/// Ultra-simple one-tap sheet to send a QXRuleBundle straight to iPhone Quantumult X
/// via Camera QR code, AirDrop, or copyable mobile link (auto-opens QX with offline caching).
struct PhoneQXImportSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    let bundleID: UUID

    @State private var host: String = LANAddress.primaryIPv4() ?? "127.0.0.1"
    @State private var port: Int = 8899
    @State private var preparing = true
    @State private var notice: String?
    @State private var showAdvanced = false
    @State private var writtenScriptCount = 0
    @State private var usedICloud = false

    private var bundle: QXRuleBundle? {
        model.qxBundles.first(where: { $0.id == bundleID })
    }

    private var mobileImportURL: String {
        QXExporter.buildMobileImportURL(bundleID: bundleID, hostAddress: host, port: port)
    }

    private func addResourceURL(for bundle: QXRuleBundle) -> String? {
        QXExporter.buildAddResourceURL(
            bundle: bundle,
            hostAddress: host,
            port: port,
            policyMapping: model.qxPolicyMapping
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(FlowColors.hairline)

            if let bundle {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        qrHeroCard(bundle)
                        quickActionsRow(bundle)

                        if let notice {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(FlowColors.green)
                                Text(notice)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(FlowColors.green.opacity(0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        secondaryAndAdvancedSection(bundle)
                    }
                    .padding(18)
                }
                .background(FlowColors.canvas)
            } else {
                Text("未找到对应的规则包")
                    .foregroundStyle(FlowColors.inkSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(FlowColors.canvas)
            }
        }
        .frame(width: 500, height: 610)
        .task {
            await prepare()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppIconSquare(symbol: "iphone.and.arrow.forward", color: FlowColors.blue, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("发送到手机 Quantumult X")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(FlowColors.inkPrimary)
                if let bundle {
                    Text(bundle.name)
                        .font(.system(size: 12))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button("完成") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(FlowColors.surface)
    }

    private func qrHeroCard(_ bundle: QXRuleBundle) -> some View {
        InsetGroupedCard(padding: 18) {
            VStack(spacing: 14) {
                // Summary pills so user knows at a glance what will be imported
                HStack(spacing: 8) {
                    if bundle.enabledDirectCount > 0 {
                        miniPill("直连 \(bundle.enabledDirectCount)", color: FlowColors.green)
                    }
                    if bundle.enabledProxyCount > 0 {
                        miniPill("代理 \(bundle.enabledProxyCount)", color: FlowColors.blue)
                    }
                    if bundle.enabledRejectCount > 0 {
                        miniPill("去广告 \(bundle.enabledRejectCount)", color: FlowColors.red)
                    }
                    let rw = bundle.rewrites.filter(\.enabled).count
                    if rw > 0 {
                        miniPill("重写 \(rw)", color: FlowColors.purple)
                    }
                    let tk = bundle.tasks.filter(\.enabled).count
                    if tk > 0 {
                        miniPill("签到 \(tk)", color: FlowColors.orange)
                    }
                }

                if preparing {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("正在准备局域网导入通道…")
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkSecondary)
                    }
                    .frame(width: 196, height: 196)
                } else if let qr = Self.makeQRCode(mobileImportURL) {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 186, height: 186)
                        .padding(10)
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(FlowColors.hairline, lineWidth: 0.7)
                        )
                }

                VStack(spacing: 4) {
                    Text("iPhone 相机扫一下 → 自动跳 Quantumult X 点「确定」")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                        .multilineTextAlignment(.center)
                    Text("已自动设置离线永久缓存（不定时刷新），出门切 5G 也不会报错")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .multilineTextAlignment(.center)
                }

                if writtenScriptCount > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: usedICloud ? "icloud.and.arrow.up.fill" : "folder.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.green)
                        Text(usedICloud
                            ? "配套的 \(writtenScriptCount) 个 JS 脚本已自动同步到 QX iCloud Scripts"
                            : "配套的 \(writtenScriptCount) 个 JS 脚本已保存到本地 Scripts 目录")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.green)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(FlowColors.green.opacity(0.10), in: Capsule())
                }

                if host == "127.0.0.1" {
                    Text("未检测到局域网 Wi-Fi IP，请确认 Mac 和手机连在同一 Wi-Fi 后重试。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.orange)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func quickActionsRow(_ bundle: QXRuleBundle) -> some View {
        HStack(spacing: 10) {
            Button {
                sendViaAirDrop()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "airplayaudio")
                        .symbolRenderingMode(.hierarchical)
                    Text("隔空投送到 iPhone")
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .disabled(preparing)

            Button {
                model.copy(mobileImportURL, note: "已复制手机一键导入链接，去 iPhone Safari 打开即可")
                notice = "已复制手机链接（\(mobileImportURL)），在 iPhone Safari 粘贴打开即可自动跳圈 X。"
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                    Text("复制手机链接")
                        .font(.system(size: 13, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
            .disabled(preparing)
        }
    }

    private func secondaryAndAdvancedSection(_ bundle: QXRuleBundle) -> some View {
        InsetGroupedCard(padding: 13) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if let macURL = addResourceURL(for: bundle) {
                        Button {
                            model.openInQuantumultX(macURL)
                            notice = "已唤起本机 Mac 版 Quantumult X 添加资源。"
                        } label: {
                            Label("顺手导入到本机 Mac 圈 X", systemImage: "laptopcomputer")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                    Text("http://\(host):\(port)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(FlowColors.inkTertiary)
                }

                Divider().overlay(FlowColors.hairline)

                DisclosureGroup(isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("策略组名（默认 proxy / direct / reject，一般不用改；进圈 X 后也能直接点选切换）")
                            .font(.system(size: 11))
                            .foregroundStyle(FlowColors.inkSecondary)

                        HStack(spacing: 10) {
                            compactPolicyField(title: "直连", text: $model.qxPolicyMapping.directPolicy)
                            compactPolicyField(title: "走代理", text: $model.qxPolicyMapping.proxyPolicy)
                            compactPolicyField(title: "去广告", text: $model.qxPolicyMapping.rejectPolicy)
                        }
                        .onChange(of: model.qxPolicyMapping) { _, _ in
                            model.pushRuntime()
                        }

                        let filterText = QXExporter.renderFilterList(bundle, policyMapping: model.qxPolicyMapping)
                        let rewriteText = QXExporter.renderRewriteSnippet(bundle)
                        let taskText = QXExporter.renderTaskLocal(bundle)

                        HStack(spacing: 8) {
                            if !filterText.isEmpty {
                                Button("复制分流纯文本") {
                                    model.copy(filterText, note: "已复制分流规则")
                                    notice = "已复制分流规则纯文本。"
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            if !rewriteText.isEmpty {
                                Button("复制重写（含 hostname）") {
                                    model.copy(rewriteText, note: "已复制重写规则")
                                    notice = "已复制重写规则（含 hostname）。"
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            if !taskText.isEmpty {
                                Button("复制定时任务") {
                                    model.copy(taskText, note: "已复制定时任务")
                                    notice = "已复制定时任务。"
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                    .padding(.top, 8)
                } label: {
                    Text("高级选项（自定义策略组名 / 手动复制纯文本）")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FlowColors.inkSecondary)
                }
            }
        }
    }

    private func prepare() async {
        preparing = true
        let endpoint = await model.ensureLANServingForMobileImport()
        await MainActor.run {
            self.host = endpoint.host
            self.port = endpoint.port
            if let result = try? model.exportQXBundle(id: bundleID, writeScripts: true) {
                self.writtenScriptCount = result.writtenScriptPaths.count
                self.usedICloud = result.usedICloudDirectory
            }
            self.preparing = false
        }
    }

    private func sendViaAirDrop() {
        guard let url = URL(string: mobileImportURL) else { return }
        if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [url]) {
            service.perform(withItems: [url])
            notice = "已呼出隔空投送，在手机点「接受」即可自动打开 Quantumult X。"
        } else {
            model.copy(mobileImportURL, note: "已复制手机链接")
            notice = "当前环境无法直接呼出隔空投送，已自动为你复制手机链接，粘贴到 iPhone Safari 打开即可。"
        }
    }

    private func miniPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.13), in: Capsule())
    }

    private func compactPolicyField(title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(FlowColors.inkSecondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
        }
    }

    private static func makeQRCode(_ string: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }
}
