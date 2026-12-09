import FlowCore
import SwiftUI

struct ComposerView: View {
    @EnvironmentObject private var model: AppModel
    @State private var tab = 0
    @State private var responseTab = 1

    var body: some View {
        NavigationSplitView {
            List {
                Section("快速开始") {
                    Button {
                        model.newComposer()
                    } label: {
                        Label("新建空白请求", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    if let selected = model.selected {
                        Button {
                            model.loadComposer(from: selected)
                        } label: {
                            Label("导入主窗口选中请求", systemImage: "arrow.down.doc")
                        }
                        .buttonStyle(.borderless)
                    }
                    ForEach(ComposerTemplate.allCases) { tpl in
                        Button {
                            model.loadComposerTemplate(tpl)
                        } label: {
                            Label(tpl.title, systemImage: "sparkles")
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                Section("历史") {
                    if model.composerHistory.isEmpty {
                        Text("发送后会记在这里").font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(model.composerHistory) { item in
                        Button {
                            var copy = item
                            copy.id = UUID()
                            model.composer = copy
                            model.composerResult = nil
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    MethodText(method: item.method)
                                    Text(URLComponents(string: item.url)?.host ?? "").lineLimit(1)
                                }
                                Text(URLComponents(string: item.url)?.path ?? item.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
        } detail: {
            VSplitView {
                requestEditor
                    .frame(minHeight: 240)
                responseView
                    .frame(minHeight: 200)
            }
        }
        .navigationTitle("API 调试")
        .frame(minWidth: 860, minHeight: 600)
    }

    private var requestEditor: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $model.composer.method) {
                    ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 100)
                TextField("https://api.example.com/v1/items", text: $model.composer.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { Task { await model.sendComposer() } }
                Button {
                    Task { await model.sendComposer() }
                } label: {
                    if model.composerSending {
                        ProgressView().controlSize(.small).frame(width: 46)
                    } else {
                        Label("发送", systemImage: "paperplane.fill").frame(minWidth: 46)
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.composerSending)
                .help("⌘↩")
            }
            .padding(10)
            HStack {
                Picker("", selection: $tab) {
                    Text(label("参数", model.composer.query.count)).tag(0)
                    Text(label("头部", model.composer.headers.count)).tag(1)
                    Text("正文").tag(2)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
                Spacer()
                Toggle("经过 Flowkit（规则生效、记录到列表）", isOn: $model.composer.viaProxy)
                    .toggleStyle(.checkbox)
                    .font(.callout)
                if model.composer.viaProxy && !model.running {
                    Button("未在抓包 · 启动") {
                        Task { await model.start() }
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                    .tint(FlowColors.orange)
                }
            }
            .padding(.horizontal, 10)
            Divider().padding(.top, 6)
            Group {
                switch tab {
                case 0:
                    ScrollView {
                        RowEditor(rows: $model.composer.query, namePlaceholder: "参数名", valuePlaceholder: "值")
                            .padding(10)
                    }
                case 1:
                    ScrollView {
                        RowEditor(rows: $model.composer.headers)
                            .padding(10)
                    }
                default:
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("类型", selection: $model.composer.bodyMode) {
                            ForEach(ComposerBodyMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 280)
                        if model.composer.bodyMode != .none {
                            if model.composer.originalBody != nil && model.composer.body.isEmpty {
                                Text("原始正文是二进制（\(ByteText.format(model.composer.originalBody?.count ?? 0))）。不输入会按原字节发送。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            CodeTextView(text: $model.composer.body, editable: true)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                            if model.composer.bodyMode == .json {
                                Button("格式化 JSON") { formatJSON() }
                                    .controlSize(.small)
                            }
                        } else {
                            Spacer()
                        }
                    }
                    .padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var responseView: some View {
        if let result = model.composerResult {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let error = result.error {
                        Label(error, systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    } else {
                        Text("\(result.status) \(HTTPStatusText.reason(result.status))")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(StatusMark.statusColor(result.status))
                        Label("\(Int(result.milliseconds.rounded())) ms", systemImage: "clock")
                        Label(ByteText.format(result.body.count), systemImage: "arrow.down.circle")
                    }
                    Spacer()
                    if result.error == nil {
                        Picker("", selection: $responseTab) {
                            Text("头部 \(result.headers.count)").tag(0)
                            Text("正文").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 160)
                    }
                }
                .font(.callout)
                .padding(10)
                .background(.bar)
                Divider()
                if result.error == nil {
                    if responseTab == 0 {
                        KeyValueTable(rows: Inspect.headers(result.message))
                    } else {
                        MessageBodyView(message: result.message, fileName: "response")
                    }
                } else {
                    Spacer()
                }
            }
        } else {
            ContentUnavailableView("还没有响应", systemImage: "paperplane", description: Text("填写 URL 后点「发送」或按 ⌘↩。在主窗口双击任一记录可以直接带入这里编辑。"))
        }
    }

    private func label(_ title: String, _ count: Int) -> String {
        count > 0 ? "\(title) \(count)" : title
    }

    private func formatJSON() {
        guard let data = model.composer.body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let text = String(data: pretty, encoding: .utf8) else {
            model.statusMessage = "正文不是有效的 JSON"
            return
        }
        model.composer.body = text
    }
}
