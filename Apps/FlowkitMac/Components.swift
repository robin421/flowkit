import AppKit
import FlowCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Small marks

struct StatusMark: View {
    let flow: Flow

    var body: some View {
        Circle()
            .fill(Self.color(flow))
            .frame(width: 8, height: 8)
    }

    static func color(_ flow: Flow) -> Color {
        switch flow.phase {
        case .waitingBreakpoint: return FlowColors.orange
        case .failed, .dropped: return FlowColors.red
        case .active: return FlowColors.orange
        case .complete: return statusColor(flow.statusCode)
        }
    }

    static func statusColor(_ code: Int?) -> Color {
        switch code ?? 0 {
        case 200..<300: return FlowColors.green
        case 300..<400: return FlowColors.blue
        case 400..<500: return FlowColors.orange
        case 500..<600: return FlowColors.red
        default: return FlowColors.inkSecondary
        }
    }
}

struct Badge: View {
    var text: String
    var tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(tint.opacity(0.16), in: Capsule())
            .foregroundStyle(tint)
    }
}

struct MethodText: View {
    var method: String

    var body: some View {
        Text(method)
            .font(.system(.callout, design: .monospaced).weight(.semibold))
            .foregroundStyle(Self.color(method))
    }

    static func color(_ method: String) -> Color { MethodBadge.color(method) }
}

struct FlowBadges: View {
    var flow: Flow

    var body: some View {
        HStack(spacing: 4) {
            if flow.phase == .waitingBreakpoint { Badge(text: "断点", tint: FlowColors.orange) }
            if flow.mappedNote?.hasPrefix("Map Local") == true { Badge(text: "本地 Mock", tint: FlowColors.teal) }
            if flow.mappedNote?.hasPrefix("Map Remote") == true { Badge(text: "转发", tint: FlowColors.indigo) }
            if flow.rewritten && flow.mappedNote == nil { Badge(text: "改写", tint: FlowColors.indigo) }
            if flow.isReplay { Badge(text: "重放", tint: FlowColors.blue) }
            if flow.breakpointNote == "旁路，未解密" { Badge(text: "未解密", tint: FlowColors.inkSecondary) }
        }
    }
}

// MARK: - Native text view

/// NSTextView wrapper: fast for large bodies, native find bar (⌘F), optional JSON coloring.
struct CodeTextView: NSViewRepresentable {
    @Binding var text: String
    var editable = false
    var highlightJSON = false
    var onEdit: (() -> Void)?

    init(text: Binding<String>, editable: Bool = false, highlightJSON: Bool = false, onEdit: (() -> Void)? = nil) {
        _text = text
        self.editable = editable
        self.highlightJSON = highlightJSON
        self.onEdit = onEdit
    }

    init(_ value: String, highlightJSON: Bool = false) {
        _text = .constant(value)
        editable = false
        self.highlightJSON = highlightJSON
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        let textView = scroll.documentView as! NSTextView
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        apply(text, to: textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scroll.documentView as? NSTextView else { return }
        textView.isEditable = editable
        textView.isSelectable = true
        if textView.string != text && !context.coordinator.editing {
            apply(text, to: textView)
        }
    }

    private func apply(_ value: String, to textView: NSTextView) {
        textView.isEditable = editable
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .regular)
        let storage = NSMutableAttributedString(string: value, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        if highlightJSON && !editable && value.utf16.count < 400_000 {
            JSONHighlighter.paint(storage)
        }
        textView.textStorage?.setAttributedString(storage)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeTextView
        var editing = false

        init(_ parent: CodeTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView, parent.editable else { return }
            editing = true
            parent.text = textView.string
            parent.onEdit?()
            editing = false
        }
    }
}

enum JSONHighlighter {
    private static let key = try! NSRegularExpression(pattern: "\"(?:[^\"\\\\]|\\\\.)*\"(?=\\s*:)")
    private static let string = try! NSRegularExpression(pattern: "(?<=:\\s{0,4}|\\[\\s{0,4}|,\\s{0,40})\"(?:[^\"\\\\]|\\\\.)*\"")
    private static let number = try! NSRegularExpression(pattern: "(?<=[:\\[,\\s])-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?\\b")
    private static let literal = try! NSRegularExpression(pattern: "\\b(?:true|false|null)\\b")

    static func paint(_ storage: NSMutableAttributedString) {
        let text = storage.string
        let whole = NSRange(location: 0, length: storage.length)
        let first = text.first { !$0.isWhitespace }
        guard first == "{" || first == "[" else { return }
        for match in number.matches(in: text, range: whole) {
            storage.addAttribute(.foregroundColor, value: NSColor.systemBlue, range: match.range)
        }
        for match in literal.matches(in: text, range: whole) {
            storage.addAttribute(.foregroundColor, value: NSColor.systemPurple, range: match.range)
        }
        for match in string.matches(in: text, range: whole) {
            storage.addAttribute(.foregroundColor, value: NSColor.systemRed.blended(withFraction: 0.25, of: .systemOrange) ?? .systemRed, range: match.range)
        }
        for match in key.matches(in: text, range: whole) {
            storage.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: match.range)
        }
    }
}

// MARK: - Tables

struct KeyValueTable: View {
    @EnvironmentObject private var model: AppModel
    var rows: [KeyValue]
    var empty: String = "没有内容"
    var rewriteTitle: String? = nil
    var removeTitle: String? = nil
    var onRewrite: (([KeyValue]) -> Void)? = nil
    var onRemove: (([KeyValue]) -> Void)? = nil

    @State private var picked: Set<Int> = []

    var body: some View {
        if rows.isEmpty {
            ContentUnavailableView(empty, systemImage: "tablecells")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Table(rows, selection: $picked) {
                TableColumn("名称") { row in
                    Text(row.name)
                        .font(.system(.callout, design: .monospaced).weight(.medium))
                        .textSelection(.enabled)
                }
                .width(min: 90, ideal: 170, max: 320)
                TableColumn("值") { row in
                    Text(row.value)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .help(row.value)
                }
            }
            .contextMenu(forSelectionType: Int.self) { ids in
                let chosen = rows.filter { ids.contains($0.id) }
                if !chosen.isEmpty && (onRewrite != nil || onRemove != nil) {
                    if let rewriteTitle, let onRewrite {
                        Button(rewriteTitle) { onRewrite(chosen) }
                    }
                    if let removeTitle, let onRemove {
                        Button(removeTitle) { onRemove(chosen) }
                    }
                    Divider()
                }
                Button("复制值") { model.copy(chosen.map(\.value).joined(separator: "\n")) }
                Button("复制名称") { model.copy(chosen.map(\.name).joined(separator: "\n")) }
                Button("复制为 Name: Value") { model.copy(chosen.map { "\($0.name): \($0.value)" }.joined(separator: "\n")) }
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

/// Editable name/value rows with enable checkboxes and a bulk text mode.
struct RowEditor: View {
    @Binding var rows: [EditableRow]
    var namePlaceholder = "名称"
    var valuePlaceholder = "值"
    var onChange: (() -> Void)?

    @State private var bulk = false
    @State private var bulkText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if bulk {
                TextEditor(text: $bulkText)
                    .font(.system(.callout, design: .monospaced))
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    .onChange(of: bulkText) { _, value in
                        rows = HeaderText.decode(value).map { EditableRow(name: $0.name, value: $0.value) }
                        onChange?()
                    }
            } else {
                ForEach($rows) { $row in
                    HStack(spacing: 6) {
                        Toggle("", isOn: $row.enabled)
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                        TextField(namePlaceholder, text: $row.name)
                            .font(.system(.callout, design: .monospaced))
                            .frame(minWidth: 90, idealWidth: 160, maxWidth: 220)
                        TextField(valuePlaceholder, text: $row.value)
                            .font(.system(.callout, design: .monospaced))
                        Button {
                            rows.removeAll { $0.id == row.id }
                            onChange?()
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .help("删除这一行")
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                    }
                    .textFieldStyle(.roundedBorder)
                    .opacity(row.enabled ? 1 : 0.5)
                }
                .onChange(of: rows) { _, _ in onChange?() }
            }
            HStack {
                if !bulk {
                    Button {
                        rows.append(EditableRow(name: "", value: ""))
                    } label: {
                        Label("添加", systemImage: "plus")
                    }
                }
                Spacer()
                Toggle("批量编辑", isOn: $bulk)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: bulk) { _, on in
                        if on { bulkText = HeaderText.encode(EditableRow.headers(rows)) }
                    }
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
    }
}

// MARK: - Body viewer

enum BodyMode: String, CaseIterable, Identifiable {
    case auto = "自动"
    case tree = "树"
    case text = "文本"
    case hex = "Hex"
    var id: String { rawValue }
}

struct MessageBodyView: View {
    @EnvironmentObject private var model: AppModel
    var message: HTTPMessage?
    var fileName: String = "body"
    @AppStorage("bodyMode") private var mode: BodyMode = .auto

    var body: some View {
        let presentation = BodyPresentation.make(message: message)
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("显示", selection: $mode) {
                    ForEach(BodyMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
                Text(summary(presentation))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    model.copy(Inspect.bodyText(message) ?? presentation.text, note: "已复制正文")
                } label: { Image(systemName: "doc.on.doc") }
                    .help("复制正文")
                Button { save() } label: { Image(systemName: "square.and.arrow.down") }
                    .help("把正文存成文件")
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()
            content(presentation)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ presentation: BodyPresentation) -> some View {
        let decoded = Inspect.decodedBody(message)
        if presentation.kind == .empty && mode != .hex {
            ContentUnavailableView(presentation.text.isEmpty ? "没有正文" : presentation.text, systemImage: "doc")
        } else if mode == .hex {
            CodeTextView(HexDump.make(decoded))
        } else if mode == .tree {
            JSONTreeView(data: decoded)
        } else if presentation.kind == .image {
            ScrollView([.horizontal, .vertical]) {
                if let image = presentation.imageData.flatMap(NSImage.init(data:)) {
                    VStack(spacing: 6) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(maxWidth: min(image.size.width, 640), maxHeight: min(image.size.height, 640))
                        Text("\(Int(image.size.width)) × \(Int(image.size.height))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                }
            }
        } else {
            CodeTextView(presentation.text, highlightJSON: presentation.kind == .json)
        }
    }

    private func summary(_ presentation: BodyPresentation) -> String {
        guard let message else { return "" }
        var parts = [ByteText.format(message.body.count)]
        if let type = message.value("Content-Type") { parts.append(type) }
        if let encoding = message.value("Content-Encoding") { parts.append(encoding) }
        if message.bodyTruncated { parts.append("已截断") }
        return parts.joined(separator: " · ")
    }

    private func save() {
        guard let message else { return }
        let panel = NSSavePanel()
        let type = message.value("Content-Type") ?? ""
        panel.nameFieldStringValue = "\(fileName).\(AppModel.fileExtension(forType: type, path: fileName))"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Inspect.decodedBody(message).write(to: url)
            model.statusMessage = "已保存 \(url.lastPathComponent)"
        } catch {
            model.errorText = "保存失败：\(error.localizedDescription)"
        }
    }
}

enum HexDump {
    static func make(_ data: Data, limit: Int = 64 * 1024) -> String {
        if data.isEmpty { return "" }
        let bytes = [UInt8](data.prefix(limit))
        var lines: [String] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let ascii = chunk.map { $0 >= 32 && $0 < 127 ? String(UnicodeScalar($0)) : "." }.joined()
            lines.append(String(format: "%08x  ", offset) + hex.padding(toLength: 48, withPad: " ", startingAt: 0) + " " + ascii)
            offset = end
        }
        if data.count > limit { lines.append("… 还有 \(data.count - limit) 字节") }
        return lines.joined(separator: "\n")
    }
}

struct JSONTreeView: View {
    @EnvironmentObject private var model: AppModel
    var data: Data

    var body: some View {
        if let root = JSONNode.parse(data) {
            List {
                OutlineGroup(root.children ?? [root], children: \.children) { node in
                    HStack(spacing: 6) {
                        Text(node.key)
                            .font(.system(.callout, design: .monospaced).weight(.medium))
                            .foregroundStyle(.teal)
                        Text(node.summary)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(color(node.kind))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    .contextMenu {
                        Button("复制值") { model.copy(node.kind == .string ? node.value : node.summary) }
                        Button("复制路径") { model.copy(node.id) }
                    }
                }
            }
            .listStyle(.inset)
        } else {
            ContentUnavailableView("不是 JSON", systemImage: "curlybraces", description: Text("换成「文本」查看。"))
        }
    }

    private func color(_ kind: JSONNode.Kind) -> Color {
        switch kind {
        case .string: return .orange
        case .number: return .blue
        case .bool, .null: return .purple
        case .object, .array: return .secondary
        }
    }
}

// MARK: - Flow actions (shared by table and inspector)

struct FlowActionsMenu: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var ids: Set<UUID>

    var body: some View {
        let flows = model.flows.filter { ids.contains($0.id) }
        if let flow = flows.first, flows.count == 1 {
            Button("一键 Mock（Map Local）…") {
                model.addMapLocal(for: flow)
                model.navigate(.rules)
            }
            Menu("添加断点") {
                Button("请求断点") { model.addBreakpoint(for: flow, request: true, response: false) }
                Button("响应断点") { model.addBreakpoint(for: flow, request: false, response: true) }
                Button("请求和响应") { model.addBreakpoint(for: flow, request: true, response: true) }
            }
            Button("添加重写规则…") {
                model.addRewrite(for: flow)
                model.navigate(.rules)
            }
            Button("转发到其他主机（Map Remote）…") {
                model.addMapRemote(for: flow)
                model.navigate(.rules)
            }
            Divider()
            Button("重放请求") { Task { await model.quickReplay(flow) } }
            Button("在 API 调试器中编辑…") {
                model.loadComposer(from: flow)
                openWindow(id: "composer")
            }
            Divider()
            Button("复制 URL") { model.copy(flow.urlString) }
            Menu("复制为代码") {
                ForEach(CodeExport.Language.allCases) { language in
                    Button(language.title) { model.copyCode(language, flow: flow) }
                }
            }
            Button("复制响应正文") {
                model.copy(Inspect.bodyText(flow.responseFinal ?? flow.responseOriginal) ?? "", note: "已复制响应正文")
            }
            Button("不解密 \(flow.host)") { model.addBypass(flow.host) }
            Divider()
        }
        if !flows.isEmpty {
            Button(flows.allSatisfy { model.pinned.contains($0.id) } ? "取消收藏" : "收藏") { model.togglePin(ids) }
            Menu("标记颜色") {
                ForEach(FlowMark.allCases) { mark in
                    Button(mark.title) { model.mark(ids, mark) }
                }
                Divider()
                Button("清除标记") { model.mark(ids, nil) }
            }
            Button("导出所选为 HAR…") { model.exportHAR(ids) }
            Divider()
            Button("删除\(flows.count > 1 ? " \(flows.count) 条" : "")", role: .destructive) { model.requestDelete(ids) }
        }
    }
}
