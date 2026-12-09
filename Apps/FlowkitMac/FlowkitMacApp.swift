import AppKit
import FlowCore
import SwiftUI

@main
struct FlowkitMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Flowkit", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 1080, minHeight: 640)
        }
        .defaultSize(width: 1480, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {}
            FlowkitCommands(model: model)
        }

        Window("API 调试", id: "composer") {
            ComposerView()
                .environmentObject(model)
        }
        .defaultSize(width: 980, height: 720)

        Window("规则", id: "rules") {
            RulesWindow()
                .environmentObject(model)
        }
        .defaultSize(width: 1040, height: 680)
    }
}

struct FlowkitCommands: Commands {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("打开会话或 HAR…") { model.openSession() }
                .keyboardShortcut("o")
            Button("保存会话…") { model.saveSession() }
                .keyboardShortcut("s")
            Button("导出为 HAR…") { model.exportHAR() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
        }
        CommandMenu("抓包") {
            Button(model.running ? "停止抓包" : "开始抓包（接管系统代理）") { Task { await model.toggleQuickCapture() } }
                .keyboardShortcut("r")
            Button(Distribution.isAppStore ? "设置系统代理…" : (model.systemProxy ? "关闭系统代理" : "打开系统代理")) { model.setSystemProxy(!model.systemProxy) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("清空记录") { model.requestClear() }
                .keyboardShortcut("k")
            Divider()
            Button("复制为 cURL") {
                if let flow = model.selected { model.copyCode(.curl, flow: flow) }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(model.selected == nil)
            Button("重放所选") {
                if let flow = model.selected { Task { await model.quickReplay(flow) } }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .disabled(model.selected == nil)
            Button("收藏所选") { model.togglePin(model.selection) }
                .keyboardShortcut("d")
                .disabled(model.selection.isEmpty)
            Divider()
            Button("下一个断点") { model.selectNextBreakpoint() }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(model.waitingBreakpoints.isEmpty)
            Divider()
            Button("API 调试器") {
                if let flow = model.selected { model.loadComposer(from: flow) }
                openWindow(id: "composer")
            }
            .keyboardShortcut("e")
            Button("规则…") { openWindow(id: "rules") }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("手机抓包…") { model.showPhone = true }
            Button("新手引导与配置…") { model.openOnboarding(step: 0) }
            Button("核心功能介绍…") { model.openOnboarding(step: 0) }
            Button("手机怎么连上去…") { model.openOnboarding(step: 3) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        guard !CommandLine.arguments.contains("-FlowkitDemo") else { return }
        try? SystemProxy.restore()
    }

    /// App Store build: the sandbox cannot restore the system proxy, so warn before quitting while
    /// macOS still sends traffic to Flowkit (otherwise browsing breaks after Flowkit exits).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard Distribution.isAppStore,
              !CommandLine.arguments.contains("-FlowkitDemo"),
              SystemProxy.pointsToAnyLocal() else { return .terminateNow }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "系统代理仍指向 Flowkit"
        alert.informativeText = "退出后这台 Mac 会无法上网。请先在 系统设置 → 网络 → 当前网络 → 详细信息 → 代理 里关闭「网页代理」和「安全网页代理」。"
        alert.addButton(withTitle: "打开网络设置")
        alert.addButton(withTitle: "仍然退出")
        alert.addButton(withTitle: "取消")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(Distribution.networkSettingsURL)
            return .terminateCancel
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
