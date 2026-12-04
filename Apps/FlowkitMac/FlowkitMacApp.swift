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
            Button(model.running ? "停止抓包" : "开始抓包") { Task { await model.toggleRun() } }
                .keyboardShortcut("r")
            Button(model.systemProxy ? "关闭系统代理" : "打开系统代理") { model.setSystemProxy(!model.systemProxy) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("清空记录") { model.clear() }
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
            Button("设置向导…") { model.showOnboarding = true }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        guard !CommandLine.arguments.contains("-FlowkitDemo") else { return }
        try? SystemProxy.restore()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
