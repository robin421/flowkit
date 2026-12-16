import AppKit
import FlowCore
import SwiftUI

struct InspectorPane: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("inspectorVertical") private var vertical = true

    var body: some View {
        if let flow = model.selected {
            VStack(spacing: 0) {
                if model.editorToken != nil, model.editorFlowID == flow.id {
                    BreakpointPanel(flow: flow)
                } else {
                    OverviewHeader(flow: flow, vertical: $vertical)
                    Divider()
                    if vertical {
                        VSplitView {
                            MessagePanel(flow: flow, response: false)
                                .frame(minHeight: 160)
                            MessagePanel(flow: flow, response: true)
                                .frame(minHeight: 160)
                        }
                    } else {
                        HSplitView {
                            MessagePanel(flow: flow, response: false)
                                .frame(minWidth: 240)
                            MessagePanel(flow: flow, response: true)
                                .frame(minWidth: 240)
                        }
                    }
                }
            }
        } else if model.selection.count > 1 {
            ContentUnavailableView {
                Label("已选 \(model.selection.count) 条", systemImage: "square.stack.3d.up")
            } description: {
                Text("右键可以批量收藏、标记、导出 HAR 或删除。")
            } actions: {
                Button("导出所选为 HAR…") { model.exportHAR(model.selection) }
            }
        } else {
            VStack(spacing: 18) {
                AppIconSquare(symbol: "doc.text.magnifyingglass", color: FlowColors.blue, size: 42)
                VStack(spacing: 4) {
                    Text("选择一条请求查看详情")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FlowColors.inkPrimary)
                    Text("自动定位响应正文、URL 参数、Cookie 与分段耗时")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                }
                InsetGroupedCard(padding: 0) {
                    VStack(spacing: 0) {
                        tipRow(symbol: "curlybraces", color: FlowColors.green, title: "直看格式化 JSON", detail: "点选接口自动展示高亮 JSON 正文，⌘F 支持正文内搜索")
                        Rectangle().fill(FlowColors.hairline).frame(height: 0.5).padding(.leading, 46)
                        tipRow(symbol: "wand.and.stars", color: FlowColors.teal, title: "一键 Mock 与断点", detail: "详情顶栏点「一键 Mock」或右键任意请求，立刻改写接口返回")
                        Rectangle().fill(FlowColors.hairline).frame(height: 0.5).padding(.leading, 46)
                        tipRow(symbol: "paperplane.fill", color: FlowColors.indigo, title: "编辑重放与导出", detail: "双击请求或按 ⌘E 进入 API 调试器，⇧⌘C 一键复制 cURL")
                    }
                }
                .frame(maxWidth: 360)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FlowColors.canvas)
        }
    }

    private func tipRow(symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 11) {
            AppIconSquare(symbol: symbol, color: color, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowColors.inkPrimary)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FlowColors.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct OverviewHeader: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var flow: Flow
    @Binding var vertical: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                MethodBadge(method: flow.method)
                Text(flow.urlString)
                    .font(.system(size: 12.5, design: .monospaced))
                    .foregroundStyle(FlowColors.inkPrimary)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                Spacer(minLength: 4)
                Button {
                    model.copy(flow.urlString, note: "已复制完整 URL")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                }
                .buttonStyle(.plain)
                .help("复制完整 URL")
            }

            HStack(spacing: 10) {
                StatusPill(flow: flow, showReason: true)
                Label(flow.durationText, systemImage: "clock")
                    .monospacedDigit()
                Label(flow.sizeText, systemImage: "arrow.down.circle")
                    .monospacedDigit()
                if flow.requestSize > 0 {
                    Label(ByteText.format(flow.requestSize), systemImage: "arrow.up.circle")
                        .monospacedDigit()
                }
                FlowBadges(flow: flow)
                Spacer()
            }
            .font(.system(size: 11.5))
            .foregroundStyle(FlowColors.inkSecondary)

            if let timing = flow.timing, let total = flow.durationMs, total > 0 {
                TimingBar(timing: timing, total: total)
            }
            if let note = flow.mappedNote { notice(note, symbol: "arrow.triangle.branch", tint: FlowColors.indigo) }
            if let note = flow.breakpointNote, !note.isEmpty { notice(note, symbol: "pause.circle", tint: FlowColors.orange) }
            if let error = flow.error, !error.isEmpty {
                let isTLSFailure = flow.method == "CONNECT" || error.contains("TLS")
                if isTLSFailure {
                    let alreadyBypassed = model.bypassHosts.contains(flow.host)
                    HStack(spacing: 8) {
                        Label(error, systemImage: "xmark.octagon")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FlowColors.red)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(alreadyBypassed ? "已跳过解密 ✓" : "跳过解密（直通电脑 VPN）") {
                            model.addBypass(flow.host)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(alreadyBypassed ? FlowColors.green : FlowColors.orange)
                        .controlSize(.small)
                        .disabled(alreadyBypassed)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(FlowColors.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    notice(error, symbol: "xmark.octagon", tint: FlowColors.red)
                }
            }
            let matched = model.matchingRules(for: flow)
            if !matched.isEmpty {
                notice("命中规则：" + matched.map(\.name).joined(separator: "、"), symbol: "wand.and.stars", tint: FlowColors.teal)
            }

            ViewThatFits(in: .horizontal) {
                actionRow(compact: false)
                actionRow(compact: true)
            }
        }
        .padding(14)
        .background(FlowColors.surface)
    }

    private func actionRow(compact: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                model.addMapLocal(for: flow)
                model.navigate(.rules)
            } label: { Label("一键 Mock", systemImage: "doc.badge.gearshape") }
                .buttonStyle(.borderedProminent)
                .tint(FlowColors.teal)
                .help("用当前响应生成本地 Map Local Mock 规则，修改文件即可生效")
            Button {
                model.addRewrite(for: flow)
                model.navigate(.rules)
            } label: { Label("改头/重写", systemImage: "slider.horizontal.3") }
                .buttonStyle(.bordered)
                .help("基于此请求新建改请求头、响应头、参数或正文的重写规则（无需 AI）")
            Button {
                Task { await model.quickReplay(flow) }
            } label: { Label("重放", systemImage: "arrow.clockwise") }
                .buttonStyle(.bordered)
                .help("重放：原样再发一次，规则会再次生效（⇧⌘R）")
            Button {
                model.loadComposer(from: flow)
                openWindow(id: "composer")
            } label: { Label("编辑发送", systemImage: "paperplane") }
                .buttonStyle(.bordered)
                .help("在 API 调试器里修改后发送（⌘E）")
            Menu {
                Button("请求断点") { model.addBreakpoint(for: flow, request: true, response: false) }
                Button("响应断点") { model.addBreakpoint(for: flow, request: false, response: true) }
                Button("请求和响应") { model.addBreakpoint(for: flow, request: true, response: true) }
            } label: { Label("断点", systemImage: "pause.circle") }
                .buttonStyle(.bordered)
                .fixedSize()
            Menu {
                FlowActionsMenu(ids: [flow.id])
            } label: { Label("更多", systemImage: "ellipsis.circle") }
                .buttonStyle(.bordered)
                .fixedSize()
            Spacer()
            Button {
                model.copyCode(.curl, flow: flow)
            } label: { Label("cURL", systemImage: "terminal") }
                .buttonStyle(.bordered)
                .help("复制为 cURL（⇧⌘C）")
            Button {
                vertical.toggle()
            } label: {
                Image(systemName: vertical ? "rectangle.split.1x2" : "rectangle.split.2x1")
            }
            .buttonStyle(.bordered)
            .help("切换上下/左右布局")
        }
        .controlSize(.small)
        .labelStyle(CompactLabelStyle(compact: compact))
    }

    private func notice(_ text: String, symbol: String, tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(tint)
            .lineLimit(2)
            .textSelection(.enabled)
    }
}

struct TimingBar: View {
    var timing: FlowTiming
    var total: Double

    var body: some View {
        let other = max(0, total - timing.connectMs - timing.waitMs - timing.receiveMs)
        let parts: [(String, Double, Color)] = [
            ("排队/处理", other, .gray),
            ("连接", timing.connectMs, .orange),
            ("等待", timing.waitMs, .green),
            ("下载", timing.receiveMs, .blue),
        ]
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(parts.indices, id: \.self) { index in
                        let part = parts[index]
                        if part.1 > 0 {
                            Rectangle()
                                .fill(part.2.gradient)
                                .frame(width: max(2, geo.size.width * part.1 / max(total, 1)))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .frame(height: 6)
            HStack(spacing: 10) {
                ForEach(parts.indices, id: \.self) { index in
                    let part = parts[index]
                    if part.1 >= 1 {
                        HStack(spacing: 3) {
                            Circle().fill(part.2).frame(width: 6, height: 6)
                            Text("\(part.0) \(Int(part.1.rounded())) ms")
                        }
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
    }
}

enum MessageTab: String, CaseIterable, Identifiable {
    case headers = "头部"
    case query = "参数"
    case cookies = "Cookie"
    case form = "表单"
    case body = "正文"
    case raw = "原始"
    var id: String { rawValue }
}

struct MessagePanel: View {
    @EnvironmentObject private var model: AppModel
    var flow: Flow
    var response: Bool
    @State private var tab: MessageTab = .headers
    @State private var showOriginal = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(response ? "响应" : "请求")
                    .font(.headline)
                Picker("", selection: $tab) {
                    ForEach(tabs) { item in
                        Text(title(item)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Spacer(minLength: 0)
                if changed {
                    Picker("", selection: $showOriginal) {
                        Text("最终").tag(false)
                        Text("原始").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 96)
                    .help("规则或断点改过这一侧。切换查看改动前后。")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.bar)
            Divider()
            Group {
                if response && message == nil {
                    ContentUnavailableView(flow.phase == .active || flow.phase == .waitingBreakpoint ? "等待响应…" : "没有响应", systemImage: "arrow.down.doc")
                } else {
                    switch effectiveTab {
                    case .headers:
                        KeyValueTable(
                            rows: Inspect.headers(message),
                            empty: "没有头部",
                            rewriteTitle: response ? "改写此响应头…" : "改写此请求头…",
                            removeTitle: response ? "删除此响应头…" : "删除此请求头…",
                            onRewrite: { chosen in
                                model.addOrUpdateHeaderRewrite(
                                    for: flow,
                                    response: response,
                                    setHeaders: chosen.map { Header(name: $0.name, value: $0.value) }
                                )
                            },
                            onRemove: { chosen in
                                model.addOrUpdateHeaderRewrite(
                                    for: flow,
                                    response: response,
                                    removeNames: chosen.map(\.name)
                                )
                            }
                        )
                    case .query:
                        KeyValueTable(
                            rows: Inspect.query(path),
                            empty: "URL 没有参数",
                            rewriteTitle: "改写此 URL 参数…",
                            removeTitle: "删除此 URL 参数…",
                            onRewrite: { chosen in
                                model.addOrUpdateQueryRewrite(
                                    for: flow,
                                    setParams: chosen.map { Header(name: $0.name, value: $0.value) }
                                )
                            },
                            onRemove: { chosen in
                                model.addOrUpdateQueryRewrite(
                                    for: flow,
                                    removeNames: chosen.map(\.name)
                                )
                            }
                        )
                    case .cookies: KeyValueTable(rows: cookies, empty: "没有 Cookie")
                    case .form: KeyValueTable(rows: Inspect.form(message), empty: "不是表单")
                    case .body: MessageBodyView(message: message, fileName: fileStem)
                    case .raw: CodeTextView(raw)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            tab = preferredTab()
        }
        .onChange(of: flow.id) { _, _ in
            showOriginal = false
            tab = preferredTab()
        }
    }

    private func preferredTab() -> MessageTab {
        if response {
            return (message?.body.isEmpty == false) ? .body : .headers
        }
        if message?.body.isEmpty == false { return .body }
        if !Inspect.query(path).isEmpty { return .query }
        if !Inspect.form(message).isEmpty { return .form }
        return .headers
    }

    private var tabs: [MessageTab] {
        response ? [.headers, .cookies, .body, .raw] : [.headers, .query, .cookies, .form, .body, .raw]
    }

    private var effectiveTab: MessageTab {
        tabs.contains(tab) ? tab : .headers
    }

    private func title(_ item: MessageTab) -> String {
        let count: Int
        switch item {
        case .headers: count = message?.headers.count ?? 0
        case .query: count = Inspect.query(path).count
        case .cookies: count = cookies.count
        case .form: count = Inspect.form(message).count
        default: count = 0
        }
        return count > 0 ? "\(item.rawValue) \(count)" : item.rawValue
    }

    private var changed: Bool {
        if response {
            guard let original = flow.responseOriginal, let final = flow.responseFinal else { return false }
            return original != final
        }
        return flow.requestOriginal.body != flow.requestFinal.body
            || Self.normalized(flow.requestOriginal.headers) != Self.normalized(flow.requestFinal.headers)
    }

    /// Header set without hop-by-hop fields the proxy always rewrites.
    private static func normalized(_ headers: [Header]) -> Set<String> {
        let hop: Set<String> = ["host", "connection", "proxy-connection", "keep-alive", "proxy-authorization", "te", "trailer", "upgrade", "transfer-encoding"]
        return Set(headers.filter { !hop.contains($0.name.lowercased()) }.map { "\($0.name.lowercased()):\($0.value)" })
    }

    private var message: HTTPMessage? {
        if response {
            return showOriginal ? flow.responseOriginal : (flow.responseFinal ?? flow.responseOriginal)
        }
        return showOriginal ? flow.requestOriginal : flow.requestFinal
    }

    private var path: String { flow.path }

    private var cookies: [KeyValue] {
        response ? Inspect.responseCookies(message) : Inspect.requestCookies(message)
    }

    private var fileStem: String {
        let name = (flow.pathOnly as NSString).lastPathComponent
        return (name.isEmpty || name == "/") ? flow.host : (name as NSString).deletingPathExtension
    }

    private var raw: String {
        guard let message else { return "" }
        var lines: [String]
        if response {
            let status = message.status ?? 0
            lines = ["HTTP/1.1 \(status) \(HTTPStatusText.reason(status))"]
        } else {
            lines = ["\(flow.method) \(flow.path.isEmpty ? "/" : flow.path) HTTP/1.1"]
        }
        lines.append(contentsOf: message.headers.map { "\($0.name): \($0.value)" })
        let body: String
        if message.body.isEmpty {
            body = ""
        } else if let text = String(data: message.body, encoding: .utf8) {
            body = text.count > 300_000 ? String(text.prefix(300_000)) + "\n… 已截断显示" : text
        } else {
            body = "(二进制 \(ByteText.format(message.body.count))，在「正文」里用 Hex 查看)"
        }
        return lines.joined(separator: "\n") + "\n\n" + body
    }
}

enum HTTPStatusText {
    private static let table: [Int: String] = [
        100: "Continue", 101: "Switching Protocols", 200: "OK", 201: "Created", 202: "Accepted", 204: "No Content",
        206: "Partial Content", 301: "Moved Permanently", 302: "Found", 303: "See Other", 304: "Not Modified",
        307: "Temporary Redirect", 308: "Permanent Redirect", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
        404: "Not Found", 405: "Method Not Allowed", 408: "Request Timeout", 409: "Conflict", 413: "Payload Too Large",
        415: "Unsupported Media Type", 422: "Unprocessable Entity", 429: "Too Many Requests", 500: "Internal Server Error",
        501: "Not Implemented", 502: "Bad Gateway", 503: "Service Unavailable", 504: "Gateway Timeout",
    ]

    static func reason(_ code: Int) -> String {
        table[code] ?? HTTPURLResponse.localizedString(forStatusCode: code).capitalized
    }
}

// MARK: - Breakpoint

struct BreakpointPanel: View {
    @EnvironmentObject private var model: AppModel
    var flow: Flow
    @State private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "pause.circle.fill").font(.title2).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.editorPhase == .request ? "请求停在断点" : "响应停在断点")
                            .font(.headline)
                        Text("\(flow.method) \(flow.urlString)")
                            .font(.system(.caption, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let left = max(0, 120 - Int(context.date.timeIntervalSince(model.editorStartedAt)))
                        Text("\(left)s 后自动放行")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(left < 20 ? .red : .secondary)
                    }
                }
                let waiting = model.waitingBreakpoints.count
                if waiting > 1 {
                    Text("还有 \(waiting - 1) 个断点在排队，放行后自动跳到下一个。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        model.continueBreakpoint()
                    } label: { Label("放行", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("⌘↩")
                    Button(role: .destructive) {
                        model.dropBreakpoint()
                    } label: { Label("丢弃", systemImage: "xmark") }
                        .keyboardShortcut(.delete, modifiers: .command)
                        .help("⌘⌫，客户端收到 503")
                    Spacer()
                    if model.editorPhase == .response {
                        Text("状态码")
                        TextField("状态码", text: $model.editorStatus)
                            .frame(width: 64)
                            .textFieldStyle(.roundedBorder)
                        Menu("常用") {
                            ForEach([200, 201, 204, 301, 302, 304, 400, 401, 403, 404, 429, 500, 502, 503], id: \.self) { code in
                                Button("\(code) \(HTTPStatusText.reason(code))") { model.editorStatus = String(code) }
                            }
                        }
                        .fixedSize()
                    }
                }
            }
            .padding(12)
            .background(Color.orange.opacity(0.1))
            Divider()
            Picker("", selection: $tab) {
                Text("头部 \(model.editorHeaders.count)").tag(0)
                Text("正文").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)
            if tab == 0 {
                ScrollView {
                    RowEditor(rows: $model.editorHeaders)
                        .padding(10)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if !model.editorNote.isEmpty {
                        Text(model.editorNote).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("格式化 JSON") { model.formatEditorJSON() }
                        Button("清空正文") { model.clearEditorBody() }
                        Spacer()
                        if model.editorBodyTouched {
                            Text("已修改").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .controlSize(.small)
                    CodeTextView(text: $model.editorBody, editable: true) { model.markBodyTouched() }
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                }
                .padding(10)
            }
        }
    }
}

/// Icon + title when there is room, icon only when the inspector is narrow.
struct CompactLabelStyle: LabelStyle {
    var compact: Bool
    func makeBody(configuration: Configuration) -> some View {
        if compact {
            configuration.icon
        } else {
            HStack(spacing: 4) {
                configuration.icon
                configuration.title
            }
        }
    }
}
