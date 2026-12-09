import AppKit
import SwiftUI

/// App Store build only: the sandbox cannot change the system proxy, so this sheet walks the user
/// through doing it in System Settings and shows the live, detected result (never an assumed one).
struct ManualProxySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pointsHere = false
    @State private var pointsElsewhereLocal = false
    @State private var copiedTitle: String?

    private var host: String { "127.0.0.1" }
    private var port: String { String(model.activePort) }
    /// Capture is on, so the proxy should point here; otherwise the user is turning it off.
    private var settingUp: Bool { model.running }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            statusCard

            if settingUp {
                InsetGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        valueRow(title: "服务器", value: host)
                        Divider().padding(.leading, 14)
                        valueRow(title: "端口", value: port)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(settingUp ? "设置步骤" : "关闭步骤")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FlowColors.inkSecondary)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                            .foregroundStyle(FlowColors.inkSecondary)
                        Text(step)
                            .font(.system(size: 12.5))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            HStack {
                Button {
                    NSWorkspace.shared.open(Distribution.networkSettingsURL)
                } label: {
                    Label("打开网络设置", systemImage: "gearshape")
                }
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(FlowColors.canvas)
        .task {
            // Re-read the real system setting while the sheet is open.
            while !Task.isCancelled {
                refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }

    private var steps: [String] {
        if settingUp {
            return [
                "点「打开网络设置」，选中正在使用的网络（Wi‑Fi 或以太网），点「详细信息…」。",
                "打开左侧「代理」，开启「网页代理 (HTTP)」和「安全网页代理 (HTTPS)」。",
                "两项都填上面的服务器和端口，点「好」。回到这里会自动检测。",
            ]
        }
        return [
            "点「打开网络设置」，选中正在使用的网络，点「详细信息…」→「代理」。",
            "关闭「网页代理 (HTTP)」和「安全网页代理 (HTTPS)」，点「好」。",
        ]
    }

    private var statusCard: some View {
        let (symbol, color, title, detail): (String, Color, String, String) = {
            if settingUp {
                if pointsHere {
                    return ("checkmark.circle.fill", FlowColors.green, "系统代理已指向 Flowkit",
                            "浏览器和大多数 App 的流量会经过 Flowkit。停止抓包或退出前，记得在系统设置里关掉代理。")
                }
                return ("network", FlowColors.blue, "在系统设置里把代理指向 Flowkit",
                        "App Store 版运行在沙盒里，不能替你修改系统代理，需要手动设置一次。")
            }
            if pointsHere || pointsElsewhereLocal {
                return ("exclamationmark.triangle.fill", FlowColors.orange, "Flowkit 已停止，但系统代理还指向它",
                        "不关掉的话这台 Mac 会无法上网。")
            }
            return ("checkmark.circle.fill", FlowColors.green, "系统代理已关闭", "网络已恢复正常。")
        }()
        return HStack(alignment: .top, spacing: 12) {
            AppIconSquare(symbol: symbol, color: color, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(FlowColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func valueRow(title: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(FlowColors.inkSecondary)
                .frame(width: 48, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundStyle(FlowColors.inkPrimary)
                .textSelection(.enabled)
            Spacer()
            Button {
                model.copy(value, note: "已复制\(title) \(value)")
                copiedTitle = title
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    if copiedTitle == title { copiedTitle = nil }
                }
            } label: {
                Label(copiedTitle == title ? "已复制" : "复制", systemImage: copiedTitle == title ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(copiedTitle == title ? FlowColors.green : FlowColors.blue)
            }
            .buttonStyle(.borderless)
            .help("复制\(title)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func refresh() {
        pointsHere = SystemProxy.pointsToLocal(port: model.activePort)
        pointsElsewhereLocal = SystemProxy.pointsToAnyLocal()
        model.refreshManualProxyState()
    }
}
