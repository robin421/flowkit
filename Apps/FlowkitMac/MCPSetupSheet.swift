// The MCP helper is not shipped in the App Store (sandboxed) build.
#if !APP_STORE
import AppKit
import FlowCore
import SwiftUI

struct MCPSetupSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var probeResult: String?
    @State private var probeSuccess: Bool?
    @State private var probing = false
    @State private var installFeedback: [String: (ok: Bool, message: String)] = [:]
    @State private var installingClient: String?

    private struct MCPClientInfo: Identifiable {
        let id: String
        let name: String
        let subtitle: String
        let symbol: String
        let color: Color
        let executableCandidates: [String]
        let command: (String) -> String
        let args: (String) -> [String]
    }

    private var clients: [MCPClientInfo] {
        [
            MCPClientInfo(
                id: "agy",
                name: "Antigravity (agy)",
                subtitle: "推荐 · 直接在 Antigravity 对话里接管抓包与生成 QX 规则",
                symbol: "sparkles",
                color: FlowColors.indigo,
                executableCandidates: ["/opt/homebrew/bin/agy", "/usr/local/bin/agy", "\(NSHomeDirectory())/.local/bin/agy"],
                command: { bin in "agy mcp add flowkit \"\(bin)\"" },
                args: { bin in ["mcp", "add", "flowkit", bin] }
            ),
            MCPClientInfo(
                id: "claude",
                name: "Claude Code",
                subtitle: "全局用户级接入，任意项目里都能呼唤 Flowkit",
                symbol: "terminal.fill",
                color: FlowColors.orange,
                executableCandidates: ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(NSHomeDirectory())/.local/bin/claude"],
                command: { bin in "claude mcp add -s user flowkit -- \"\(bin)\"" },
                args: { bin in ["mcp", "add", "-s", "user", "flowkit", "--", bin] }
            ),
            MCPClientInfo(
                id: "codex",
                name: "Codex CLI",
                subtitle: "写入 ~/.codex/config.toml，Codex 对话自动调用",
                symbol: "cpu.fill",
                color: FlowColors.teal,
                executableCandidates: ["\(NSHomeDirectory())/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"],
                command: { bin in "codex mcp add flowkit -- \"\(bin)\"" },
                args: { bin in ["mcp", "add", "flowkit", "--", bin] }
            ),
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(FlowColors.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusCard
                    clientsSection
                    examplePromptsSection
                }
                .padding(20)
            }
            .background(FlowColors.canvas)
        }
        .frame(width: 720, height: 680)
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppIconSquare(symbol: "cpu", color: FlowColors.indigo, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("连接 AI 工具（通用 MCP 服务）")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text("一次接入，Antigravity / Claude Code / Codex 都能直接替你分析流量、试跑改包、导入 Quantumult X")
                    .font(.system(size: 12))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            Spacer()
            Button("完成") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(FlowColors.surface)
    }

    private var statusCard: some View {
        InsetGroupedCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(model.mcpBridgeRunning && model.isMCPBinaryInstalled ? FlowColors.green : FlowColors.orange)
                        .frame(width: 9, height: 9)
                    Text(model.mcpBridgeRunning ? "本地 MCP 桥接运行中（仅限本机 127.0.0.1:\(model.mcpBridgePort)）" : "本地 MCP 桥接未就绪")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Spacer()
                    Button {
                        runSelfCheck()
                    } label: {
                        HStack(spacing: 5) {
                            if probing {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.shield")
                            }
                            Text(probing ? "自检中…" : "测试 MCP 握手")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(probing || !model.isMCPBinaryInstalled)
                }

                HStack(spacing: 8) {
                    Text("MCP 程序路径：")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                    Text(model.mcpBinaryPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(FlowColors.inkPrimary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("复制路径") {
                        model.copy(model.mcpBinaryPath, note: "已复制 flowkit-mcp 路径")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                if let probeResult {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: probeSuccess == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(probeSuccess == true ? FlowColors.green : FlowColors.red)
                        Text(probeResult)
                            .font(.system(size: 12))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .textSelection(.enabled)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        (probeSuccess == true ? FlowColors.green : FlowColors.red).opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
            }
        }
    }

    private var clientsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("一键接入你常用的 AI 工具")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlowColors.inkSecondary)

            ForEach(clients) { client in
                let cliPath = resolveExecutable(client.executableCandidates)
                let cmd = client.command(model.mcpBinaryPath)
                InsetGroupedCard(padding: 13) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            AppIconSquare(symbol: client.symbol, color: client.color, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(client.name)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(FlowColors.inkPrimary)
                                    Text(cliPath != nil ? "已检测到本机 CLI" : "未检测到 CLI")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(cliPath != nil ? FlowColors.green : FlowColors.inkTertiary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(
                                            (cliPath != nil ? FlowColors.green : FlowColors.grayTile).opacity(0.13),
                                            in: Capsule()
                                        )
                                }
                                Text(client.subtitle)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(FlowColors.inkSecondary)
                            }
                            Spacer()
                            Button("复制命令") {
                                model.copy(cmd, note: "已复制 \(client.name) 接入命令")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if let cliPath {
                                Button {
                                    registerClient(client, cliPath: cliPath)
                                } label: {
                                    if installingClient == client.id {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Text("一键注册")
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(installingClient != nil || !model.isMCPBinaryInstalled)
                            }
                        }

                        Text(cmd)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .textSelection(.enabled)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(FlowColors.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                        if let fb = installFeedback[client.id] {
                            HStack(spacing: 6) {
                                Image(systemName: fb.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                                    .foregroundStyle(fb.ok ? FlowColors.green : FlowColors.red)
                                Text(fb.message)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(fb.ok ? FlowColors.green : FlowColors.red)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
            }
        }
    }

    private var examplePromptsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("接好后，直接这样跟 AI 说话（点一下就能复制）")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(FlowColors.inkSecondary)

            let examples: [(title: String, icon: String, color: Color, prompt: String)] = [
                ("去广告", "hand.raised.slash.fill", FlowColors.red, "用 flowkit 帮我开始录制，我去打开一下小红书触发开屏广告，之后帮我找出广告域名和接口，先开本地试跑让我手机验证，有效再导入 Quantumult X。"),
                ("域名分流", "globe.asia.australia.fill", FlowColors.blue, "用 flowkit 获取刚录制的分析要点，结合实测耗时与预判分类判断哪些域名走代理、哪些直连、哪些拦截（仅对归属不明的陌生域名补测连通性），生成带大白话解释的 Quantumult X 分流规则。"),
                ("改响应头 / 去弹窗", "wand.and.stars", FlowColors.purple, "用 flowkit 查刚才录制的接口请求头和响应头，帮我用原生规则给测试接口加上 CORS 和 Cache-Control: no-store 响应头（或导出 Quantumult X 重写规则）。"),
                ("自动签到脚本", "calendar.badge.checkmark", FlowColors.green, "用 flowkit 找出刚才我点签到的那个请求，用脱敏方式分析所需请求头，帮我生成 Quantumult X 自动抓 Cookie 脚本 + 每天早 8 点定时签到任务并同步到 iCloud Scripts。"),
            ]

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(examples, id: \.title) { item in
                    Button {
                        model.copy(item.prompt, note: "已复制「\(item.title)」示例指令")
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                AppIconSquare(symbol: item.icon, color: item.color, size: 22)
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(FlowColors.inkPrimary)
                                Spacer()
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 11))
                                    .foregroundStyle(FlowColors.inkTertiary)
                            }
                            Text(item.prompt)
                                .font(.system(size: 11.5))
                                .foregroundStyle(FlowColors.inkSecondary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(3)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(FlowColors.hairline, lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func resolveExecutable(_ candidates: [String]) -> String? {
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    private func registerClient(_ client: MCPClientInfo, cliPath: String) {
        installingClient = client.id
        let args = client.args(model.mcpBinaryPath)
        Task.detached {
            let result = Shell.run(cliPath, args)
            await MainActor.run {
                installingClient = nil
                if result.status == 0 {
                    installFeedback[client.id] = (true, "注册成功！重启或新开一个 \(client.name) 会话即可直接使用 flowkit。")
                } else {
                    let msg = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    installFeedback[client.id] = (false, msg.isEmpty ? "命令退出码 \(result.status)" : msg)
                }
            }
        }
    }

    private func runSelfCheck() {
        probing = true
        probeResult = nil
        let binary = model.mcpBinaryPath
        Task.detached {
            let outcome = Self.executeHandshake(binaryPath: binary)
            await MainActor.run {
                probing = false
                probeSuccess = outcome.ok
                probeResult = outcome.message
            }
        }
    }

    private static func executeHandshake(binaryPath: String) -> (ok: Bool, message: String) {
        guard FileManager.default.isExecutableFile(atPath: binaryPath) else {
            return (false, "未找到可执行文件：\(binaryPath)")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binaryPath)
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return (false, "启动 flowkit-mcp 失败：\(error.localizedDescription)")
        }

        let payload = """
        {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"flowkit-selfcheck","version":"1.0"}}}
        {"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
        {"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"flowkit_get_status","arguments":{}}}

        """
        inPipe.fileHandleForWriting.write(Data(payload.utf8))
        try? inPipe.fileHandleForWriting.close()

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let text = String(data: outData, encoding: .utf8) ?? ""
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.count >= 3 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            return (false, "握手响应不完整（收到 \(lines.count) 行）。\(errText)")
        }

        var toolCount = 0
        if let d2 = lines[1].data(using: .utf8),
           let obj2 = try? JSONSerialization.jsonObject(with: d2) as? [String: Any],
           let res2 = obj2["result"] as? [String: Any],
           let tools = res2["tools"] as? [[String: Any]] {
            toolCount = tools.count
        }
        let connected = lines[2].contains("\"appRunning\" : true") || lines[2].contains("\"appRunning\":true")
        if toolCount >= 12 && connected {
            return (true, "握手通过：flowkit-mcp 已就绪，暴露 \(toolCount) 个工具、4 套专家工作流，且已实时连通当前 Flowkit 实例。")
        }
        return (false, "MCP 返回 \(toolCount) 个工具，应用连通状态：\(connected ? "已连" : "未连")。")
    }
}
#endif
