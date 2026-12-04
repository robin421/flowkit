import FlowCore
import SwiftUI
import UIKit

struct IOSRootView: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        if model.connected {
            SessionView()
        } else {
            ConnectView()
        }
    }
}

// MARK: - Connect

struct ConnectView: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image("AppLogo")
                            .resizable()
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text("连接 Mac 上的 Flowkit").font(.headline)
                            Text(model.status).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if !model.discovered.isEmpty {
                    Section("附近的 Mac") {
                        ForEach(model.discovered) { item in
                            Button {
                                model.use(item)
                                if !model.password.isEmpty { model.connect() }
                            } label: {
                                HStack {
                                    Image(systemName: "desktopcomputer")
                                        .foregroundStyle(.tint)
                                    VStack(alignment: .leading) {
                                        Text(item.name).foregroundStyle(.primary)
                                        Text("\(item.host):\(item.port)")
                                            .font(.caption.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if model.host == item.host {
                                        Image(systemName: "checkmark").foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    LabeledContent("IP") {
                        TextField("192.168.1.10", text: $model.host)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.numbersAndPunctuation)
                    }
                    LabeledContent("端口") {
                        TextField("8899", text: $model.portText)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.numberPad)
                    }
                    LabeledContent("密码") {
                        SecureField("Mac 上显示的密码", text: $model.password)
                            .multilineTextAlignment(.trailing)
                    }
                    Button {
                        model.connect()
                    } label: {
                        Text("连接").frame(maxWidth: .infinity).fontWeight(.semibold)
                    }
                } header: {
                    Text("连接信息")
                } footer: {
                    Text("在 Mac 的 Flowkit 里点「手机」，打开「允许手机连接」后能看到这些信息。")
                }
                Section("第一次使用") {
                    step(1, "手机和 Mac 连同一个 Wi-Fi，在 无线局域网 → 当前网络 ⓘ → 配置代理 里填 Mac 的地址、端口、用户名和密码。")
                    step(2, "用相机扫 Mac 上的二维码，或在 Safari 打开下面的证书页，安装描述文件。")
                    step(3, "设置 → 通用 → 关于本机 → 证书信任设置，打开 Flowkit CA。")
                    if !model.certURL.isEmpty, let url = URL(string: model.certURL) {
                        Link(destination: url) {
                            Label(model.certURL, systemImage: "lock.shield")
                                .font(.footnote.monospaced())
                        }
                    }
                }
            }
            .navigationTitle("Flowkit")
        }
    }

    private func step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(index)")
                .font(.caption.weight(.bold))
                .frame(width: 20, height: 20)
                .background(Color.accentColor.opacity(0.15), in: Circle())
            Text(text).font(.footnote)
        }
    }
}

// MARK: - Session list

struct SessionView: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        NavigationSplitView {
            List(selection: $model.selectedID) {
                Section {
                    ForEach(model.filtered) { flow in
                        FlowRow(flow: flow, pinned: model.pinned.contains(flow.id))
                            .tag(flow.id)
                            .swipeActions(edge: .leading) {
                                Button {
                                    model.togglePin(flow.id)
                                } label: {
                                    Label("收藏", systemImage: model.pinned.contains(flow.id) ? "star.slash" : "star")
                                }
                                .tint(.yellow)
                            }
                            .contextMenu {
                                Button("复制 URL") { UIPasteboard.general.string = flow.urlString }
                                Button("复制为 cURL") { UIPasteboard.general.string = CodeExport.render(.curl, flow: flow) }
                                Button(model.pinned.contains(flow.id) ? "取消收藏" : "收藏") { model.togglePin(flow.id) }
                            }
                    }
                } header: {
                    KindChips()
                        .textCase(nil)
                        .listRowInsets(EdgeInsets())
                }
            }
            .listStyle(.plain)
            .navigationTitle("会话")
            .searchable(text: $model.search, prompt: "搜索 URL、状态码")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Toggle("只看收藏", isOn: $model.onlyPinned)
                        Toggle("只看错误", isOn: $model.onlyErrors)
                        Divider()
                        Button("清空本机列表", role: .destructive) { model.clearLocal() }
                        if let data = try? HAR.export(flows: model.filtered), !model.filtered.isEmpty {
                            ShareLink(item: HARFile(data: data), preview: SharePreview("flowkit.har"))
                        }
                    } label: {
                        Image(systemName: model.onlyPinned || model.onlyErrors ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("断开") { model.disconnect() }
                }
            }
            .overlay {
                if model.filtered.isEmpty {
                    ContentUnavailableView(
                        model.flows.isEmpty ? "等待流量…" : "没有符合条件的记录",
                        systemImage: "antenna.radiowaves.left.and.right",
                        description: Text(model.flows.isEmpty ? "在手机上打开网页或 App，经过 Mac 的请求会实时出现在这里。" : "换个分类或清除搜索。")
                    )
                }
            }
        } detail: {
            if let flow = model.selected {
                IOSInspector(flow: flow)
            } else {
                ContentUnavailableView("选择一条记录", systemImage: "doc.text.magnifyingglass")
            }
        }
    }
}

struct KindChips: View {
    @EnvironmentObject private var model: IOSModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("全部", nil)
                ForEach([FlowKind.json, .document, .script, .style, .image, .media, .other]) { kind in
                    chip(kind.title, kind)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func chip(_ title: String, _ kind: FlowKind?) -> some View {
        let selected = model.kindFilter == kind
        return Button {
            model.kindFilter = selected ? nil : kind
        } label: {
            Text(title)
                .font(.footnote.weight(.medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(selected ? Color.accentColor : Color.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

struct FlowRow: View {
    var flow: Flow
    var pinned: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(flow.method)
                    .font(.system(.caption, design: .monospaced).weight(.bold))
                    .foregroundStyle(methodColor)
                Text(flow.statusCode.map(String.init) ?? phase)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(statusColor)
                if pinned { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                Spacer()
                Text(flow.durationText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(flow.host).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(flow.path.isEmpty ? "/" : flow.path)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 4) {
                Label(flow.kind.title, systemImage: flow.kind.symbol)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if flow.rewritten { tag("改写", .teal) }
                if flow.mappedNote != nil { tag("Map", .purple) }
                if flow.isReplay { tag("重放", .indigo) }
                if flow.phase == .waitingBreakpoint { tag("在 Mac 上等待断点", .orange) }
                Spacer()
                Text(flow.sizeText).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func tag(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var phase: String {
        switch flow.phase {
        case .waitingBreakpoint: return "断点"
        case .failed: return "失败"
        case .dropped: return "丢弃"
        case .active: return "…"
        case .complete: return "—"
        }
    }

    private var statusColor: Color {
        switch flow.phase {
        case .failed, .dropped: return .red
        case .waitingBreakpoint: return .orange
        case .active: return .yellow
        case .complete:
            switch flow.statusCode ?? 0 {
            case 200..<300: return .green
            case 300..<400: return .blue
            case 400..<500: return .orange
            case 500..<600: return .red
            default: return .secondary
            }
        }
    }

    private var methodColor: Color {
        switch flow.method {
        case "GET": return .blue
        case "POST": return .green
        case "PUT", "PATCH": return .orange
        case "DELETE": return .red
        default: return .purple
        }
    }
}

struct HARFile: Transferable {
    var data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("flowkit.har")
    }
}

// MARK: - Inspector

struct IOSInspector: View {
    @EnvironmentObject private var model: IOSModel
    var flow: Flow
    @State private var section = 0
    @State private var showOriginal = false
    @State private var copied = false

    var body: some View {
        List {
            if flow.phase == .waitingBreakpoint {
                Section {
                    Label("在 Mac 上等待断点。Mac 放行、丢弃或 120 秒后才会继续。", systemImage: "pause.circle.fill")
                        .foregroundStyle(.orange)
                        .font(.footnote)
                }
            }
            Section {
                Picker("", selection: $section) {
                    Text("概览").tag(0)
                    Text("请求").tag(1)
                    Text("响应").tag(2)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                if section != 0 && changed {
                    Toggle("查看改动前的原始内容", isOn: $showOriginal)
                }
            }
            switch section {
            case 0: overview
            case 1: messageSections(response: false)
            default: messageSections(response: true)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(flow.host)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("复制 URL") { copy(flow.urlString) }
                Menu("复制为代码") {
                    ForEach(CodeExport.Language.allCases) { language in
                        Button(language.title) { copy(CodeExport.render(language, flow: flow)) }
                    }
                }
                Button("复制响应正文") { copy(Inspect.bodyText(flow.responseFinal ?? flow.responseOriginal) ?? "") }
                if let data = try? HAR.export(flows: [flow]) {
                    ShareLink(item: HARFile(data: data), preview: SharePreview("flowkit.har"))
                }
                Button(model.pinned.contains(flow.id) ? "取消收藏" : "收藏") { model.togglePin(flow.id) }
            } label: {
                Image(systemName: copied ? "checkmark.circle.fill" : "square.and.arrow.up")
            }
        }
        .onChange(of: flow.id) { _, _ in showOriginal = false }
    }

    private var overview: some View {
        Group {
            Section {
                Text(flow.urlString)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                LabeledContent("方法", value: flow.method)
                LabeledContent("状态", value: flow.statusCode.map(String.init) ?? "—")
                LabeledContent("类型", value: flow.contentType.isEmpty ? flow.kind.title : flow.contentType)
                LabeledContent("耗时", value: flow.durationText)
                LabeledContent("响应大小", value: flow.sizeText)
                if flow.requestSize > 0 { LabeledContent("请求大小", value: ByteText.format(flow.requestSize)) }
                LabeledContent("时间", value: flow.startedAt.formatted(date: .omitted, time: .standard))
            }
            if let timing = flow.timing {
                Section("耗时分段") {
                    LabeledContent("连接", value: "\(Int(timing.connectMs.rounded())) ms")
                    LabeledContent("等待首字节", value: "\(Int(timing.waitMs.rounded())) ms")
                    LabeledContent("下载", value: "\(Int(timing.receiveMs.rounded())) ms")
                }
            }
            if flow.rewritten || flow.mappedNote != nil || flow.breakpointNote != nil || flow.error != nil {
                Section("备注") {
                    if let note = flow.mappedNote { Label(note, systemImage: "arrow.triangle.branch") }
                    if flow.rewritten { Label("规则或断点改过这条请求", systemImage: "wand.and.stars") }
                    if let note = flow.breakpointNote, !note.isEmpty { Label(note, systemImage: "pause.circle") }
                    if let error = flow.error, !error.isEmpty {
                        Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func messageSections(response: Bool) -> some View {
        let message = response
            ? (showOriginal ? flow.responseOriginal : (flow.responseFinal ?? flow.responseOriginal))
            : (showOriginal ? flow.requestOriginal : flow.requestFinal)
        if response && message == nil {
            Section { Text("还没有响应").foregroundStyle(.secondary) }
        } else {
            table("头部", Inspect.headers(message))
            if !response { table("URL 参数", Inspect.query(flow.path)) }
            table("Cookie", response ? Inspect.responseCookies(message) : Inspect.requestCookies(message))
            if !response { table("表单", Inspect.form(message)) }
            bodySection(message)
        }
    }

    @ViewBuilder
    private func table(_ title: String, _ rows: [KeyValue]) -> some View {
        if !rows.isEmpty {
            Section("\(title) \(rows.count)") {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(row.value).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                    .contextMenu {
                        Button("复制值") { copy(row.value) }
                        Button("复制 Name: Value") { copy("\(row.name): \(row.value)") }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bodySection(_ message: HTTPMessage?) -> some View {
        let presentation = BodyPresentation.make(message: message)
        if presentation.kind != .empty || !presentation.text.isEmpty {
            Section("正文 · \(ByteText.format(message?.body.count ?? 0))") {
                if presentation.kind == .image, let data = presentation.imageData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 260)
                }
                if !presentation.text.isEmpty {
                    ScrollView(.horizontal) {
                        Text(String(presentation.text.prefix(60_000)))
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minWidth: 300, alignment: .leading)
                    }
                }
            }
        }
    }

    private var changed: Bool {
        if section == 2 {
            guard let original = flow.responseOriginal, let final = flow.responseFinal else { return false }
            return original != final
        }
        return flow.rewritten && flow.requestOriginal.body != flow.requestFinal.body
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
    }
}
