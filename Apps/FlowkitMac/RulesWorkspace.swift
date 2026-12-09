import FlowCore
import SwiftUI

/// Sidebar page 改包规则, inside the main window: a row of rule kinds on top, then the rule list
/// and the editor. (It used to be a separate window, which was one more place to get lost.)
struct RulesWorkspace: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            categoryBar
            Rectangle().fill(FlowColors.hairline).frame(height: 0.5)
            HSplitView {
                Group {
                    switch model.rulesCategory ?? .kind(.rewrite) {
                    case .kind(let kind):
                        RuleList(kind: kind)
                    case .bypass:
                        BypassEditor()
                    }
                }
                .frame(minWidth: 240, idealWidth: 290, maxWidth: 420)

                Group {
                    if case .kind(let kind) = model.rulesCategory ?? .kind(.rewrite),
                       let id = model.selectedRuleID,
                       let rule = model.rules.first(where: { $0.id == id }), rule.kind == kind {
                        RuleEditor(rule: binding(id))
                            .id(id)
                    } else if case .bypass = model.rulesCategory {
                        ContentUnavailableView("不解密的主机", systemImage: "lock.shield", description: Text("证书固定（Pinning）的 App、银行和系统服务放在这里，Flowkit 只转发不解密，避免它们报错。"))
                    } else if case .kind(let kind) = model.rulesCategory ?? .kind(.rewrite) {
                        RuleTemplateGallery(kind: kind)
                    } else {
                        ContentUnavailableView {
                            Label(Self.title(model.rulesCategory), systemImage: "slider.horizontal.3")
                        } description: {
                            Text(Self.explain(model.rulesCategory))
                        }
                    }
                }
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(FlowColors.canvas)
    }

    private var categoryBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RuleKind.allCases, id: \.self) { kind in
                        let rules = model.rules.filter { $0.kind == kind }
                        categoryTile(
                            symbol: Self.symbol(kind),
                            color: Self.tint(kind),
                            title: kind.title,
                            hint: Self.shortHint(kind),
                            count: rules.isEmpty ? nil : "\(rules.filter(\.enabled).count)/\(rules.count)",
                            category: .kind(kind)
                        )
                    }
                    categoryTile(
                        symbol: "lock.shield.fill",
                        color: FlowColors.grayTile,
                        title: "不解密",
                        hint: "跳过证书固定 App",
                        count: model.bypassHosts.isEmpty ? nil : "\(model.bypassHosts.count)",
                        category: .bypass
                    )
                }
                .padding(.vertical, 10)
            }
            Button { model.importRules() } label: { Label("导入", systemImage: "square.and.arrow.down") }
                .help("从文件导入规则")
            Button { model.exportRules() } label: { Label("导出", systemImage: "square.and.arrow.up") }
                .help("把规则导出为文件")
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .background(FlowColors.surface)
    }

    private func categoryTile(symbol: String, color: Color, title: String, hint: String, count: String?, category: RulesCategory) -> some View {
        let selected = (model.rulesCategory ?? .kind(.rewrite)) == category
        return Button {
            model.rulesCategory = category
        } label: {
            HStack(spacing: 8) {
                AppIconSquare(symbol: symbol, color: color, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        if let count {
                            Text(count)
                                .font(.system(size: 10.5, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(FlowColors.inkSecondary)
                        }
                    }
                    Text(hint)
                        .font(.system(size: 10.5))
                        .foregroundStyle(FlowColors.inkSecondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? FlowColors.rowHighlight : FlowColors.surfaceSubtle.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? FlowColors.blue.opacity(0.55) : .clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func binding(_ id: UUID) -> Binding<RewriteRule> {
        Binding(
            get: { model.rules.first { $0.id == id } ?? RewriteRule(id: id) },
            set: { model.updateRule($0) }
        )
    }

    static func symbol(_ kind: RuleKind) -> String {
        switch kind {
        case .rewrite: return "wand.and.stars"
        case .mapLocal: return "doc.badge.arrow.up"
        case .mapRemote: return "arrow.triangle.branch"
        case .breakpoint: return "pause.circle"
        }
    }

    static func tint(_ kind: RuleKind) -> Color {
        switch kind {
        case .rewrite: return FlowColors.indigo
        case .mapLocal: return FlowColors.teal
        case .mapRemote: return FlowColors.blue
        case .breakpoint: return FlowColors.orange
        }
    }

    static func shortHint(_ kind: RuleKind) -> String {
        switch kind {
        case .rewrite: return "改头、替换正文、状态码"
        case .mapLocal: return "本地假数据 Mock"
        case .mapRemote: return "切测试服 / localhost"
        case .breakpoint: return "命中暂停手动修改"
        }
    }

    static func title(_ category: RulesCategory?) -> String {
        if case .kind(let kind) = category ?? .kind(.rewrite) { return kind.title }
        return "不解密"
    }

    static func explain(_ category: RulesCategory?) -> String {
        switch category ?? .kind(.rewrite) {
        case .kind(.rewrite): return "改请求/响应的头、URL 参数、状态码，替换正文或按文本/正则查找替换。"
        case .kind(.mapLocal): return "命中的请求不连服务器，直接用本地文件或你写的内容当响应。适合 Mock 接口。"
        case .kind(.mapRemote): return "把请求转发到另一个主机、端口或路径，比如把线上接口切到测试环境。"
        case .kind(.breakpoint): return "命中时暂停，在 Flowkit 里改完再放行。也可以在主列表右键某条请求直接加断点。"
        case .bypass: return ""
        }
    }
}

private struct RuleList: View {
    @EnvironmentObject private var model: AppModel
    var kind: RuleKind
    /// Rules are user-made, so deleting one always asks first.
    @State private var ruleToDelete: RewriteRule?

    var body: some View {
        let rules = model.rules.filter { $0.kind == kind }
        VStack(spacing: 0) {
            List(selection: $model.selectedRuleID) {
                ForEach(rules) { rule in
                    HStack(spacing: 8) {
                        Toggle("", isOn: enabled(rule.id))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name.isEmpty ? "未命名" : rule.name).lineLimit(1)
                            Text(rule.matchSummary)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .tag(rule.id)
                    .opacity(rule.enabled ? 1 : 0.55)
                    .contextMenu {
                        Button("复制一份") { model.duplicateRule(rule.id) }
                        Button("上移") { model.moveRule(rule.id, delta: -1) }
                        Button("下移") { model.moveRule(rule.id, delta: 1) }
                        Divider()
                        Button("删除", role: .destructive) { ruleToDelete = rule }
                    }
                }
            }
            .overlay {
                if rules.isEmpty {
                    Text("还没有\(kind.title)规则").foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Menu {
                    Button("空白\(kind.title)规则") { model.addRule(kind: kind) }
                    let templates = RuleTemplate.templates(for: kind)
                    if !templates.isEmpty {
                        Divider()
                        ForEach(templates) { tpl in
                            Button("模板：\(tpl.title)") { model.addRule(from: tpl) }
                        }
                    }
                } label: { Image(systemName: "plus") }
                    .menuIndicator(.hidden)
                    .help("新建空白规则或使用场景模板")
                Button {
                    ruleToDelete = model.rules.first { $0.id == model.selectedRuleID }
                } label: { Image(systemName: "minus") }
                    .disabled(model.selectedRuleID == nil)
                    .help("删除所选规则")
                Button {
                    if let id = model.selectedRuleID { model.moveRule(id, delta: -1) }
                } label: { Image(systemName: "chevron.up") }
                    .help("上移：同类规则按顺序生效")
                Button {
                    if let id = model.selectedRuleID { model.moveRule(id, delta: 1) }
                } label: { Image(systemName: "chevron.down") }
                    .help("下移")
                Spacer()
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
        .confirmationDialog(
            "删除规则「\(ruleToDelete.map { $0.name.isEmpty ? "未命名" : $0.name } ?? "")」？",
            isPresented: Binding(get: { ruleToDelete != nil }, set: { if !$0 { ruleToDelete = nil } }),
            presenting: ruleToDelete
        ) { rule in
            Button("删除", role: .destructive) {
                model.deleteRule(rule.id)
                ruleToDelete = nil
            }
            Button("取消", role: .cancel) { ruleToDelete = nil }
        } message: { _ in
            Text("删除后无法恢复。")
        }
    }

    private func enabled(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { model.rules.first { $0.id == id }?.enabled ?? false },
            set: { value in
                guard var rule = model.rules.first(where: { $0.id == id }) else { return }
                rule.enabled = value
                model.updateRule(rule)
            }
        )
    }
}

private struct BypassEditor: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("一行一个主机，支持 *，比如 *.apple.com")
                .font(.callout)
                .foregroundStyle(.secondary)
            CodeTextView(text: $model.bypassText, editable: true)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .onChange(of: model.bypassText) { _, _ in model.pushRuntime() }
            Menu("添加常用") {
                Button("Apple 系统服务 *.apple.com") { model.addBypass("*.apple.com") }
                Button("iCloud *.icloud.com") { model.addBypass("*.icloud.com") }
                Button("App Store *.mzstatic.com") { model.addBypass("*.mzstatic.com") }
            }
            .fixedSize()
        }
        .padding(12)
    }
}

private struct RuleEditor: View {
    @EnvironmentObject private var model: AppModel
    @Binding var rule: RewriteRule
    @State private var testURL = ""

    var body: some View {
        Form {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    AppIconSquare(symbol: RulesWorkspace.symbol(rule.kind), color: RulesWorkspace.tint(rule.kind), size: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("规则效果预览")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(FlowColors.inkSecondary)
                        Text(rule.naturalLanguageSummary)
                            .font(.system(size: 13))
                            .foregroundStyle(FlowColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)
            }
            Section {
                HStack {
                    TextField("名称", text: $rule.name)
                    Toggle("启用", isOn: $rule.enabled).toggleStyle(.switch)
                }
            }
            Section {
                Picker("方法", selection: method) {
                    Text("任意").tag("")
                    ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "HEAD"], id: \.self) { Text($0).tag($0) }
                }
                TextField("主机", text: $rule.hostPattern, prompt: Text(rule.useRegex ? "如 ^api\\.(dev|prod)\\.com$" : "如 *.example.com，留空表示全部"))
                    .font(.system(.body, design: .monospaced))
                TextField("路径", text: $rule.pathPattern, prompt: Text(rule.useRegex ? "如 ^/v\\d+/user" : "如 /api/*，留空表示全部"))
                    .font(.system(.body, design: .monospaced))
                Toggle("使用正则表达式", isOn: $rule.useRegex)
                HStack {
                    TextField("测试", text: $testURL, prompt: Text("粘贴一个 URL 看是否命中"))
                        .font(.system(.body, design: .monospaced))
                    if !testURL.isEmpty {
                        let hit = testHit
                        Label(hit ? "命中" : "不命中", systemImage: hit ? "checkmark.circle.fill" : "xmark.circle")
                            .foregroundStyle(hit ? .green : .secondary)
                    }
                }
            } header: {
                Text("匹配")
            } footer: {
                Text("同类规则从上到下依次生效。正则模式下路径包含查询参数。")
                    .foregroundStyle(.secondary)
            }

            switch rule.kind {
            case .rewrite: rewriteSections
            case .mapLocal: mapLocalSections
            case .mapRemote: mapRemoteSections
            case .breakpoint: breakpointSection
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Rewrite

    @ViewBuilder
    private var rewriteSections: some View {
        Section("请求") {
            LabeledContent("设置头") { HeaderRowsField(headers: $rule.requestHeaderSet) }
            NamesField(title: "删除头", names: $rule.requestHeaderRemove, prompt: "逗号分隔，如 Cookie, Authorization")
            LabeledContent("设置 URL 参数") { HeaderRowsField(headers: $rule.queryParamSet, namePlaceholder: "参数名") }
            NamesField(title: "删除 URL 参数", names: $rule.queryParamRemove, prompt: "逗号分隔，如 token, sign")
            Toggle("整体替换正文", isOn: bodyOn(\.requestBody))
            if rule.requestBody != nil {
                TextField("Content-Type", text: optional(\.requestContentType), prompt: Text("可空"))
                CodeTextView(text: bodyText(\.requestBody), editable: true)
                    .frame(minHeight: 90)
            } else {
                ReplacementList(items: $rule.requestBodyReplacements)
            }
            Toggle("同时在请求处断点", isOn: $rule.breakOnRequest)
        }
        Section("响应") {
            TextField("只处理状态码", text: $rule.statusMatch, prompt: Text("如 200、4xx，留空表示全部"))
            TextField("改状态码为", text: status, prompt: Text("留空表示不改"))
            LabeledContent("设置头") { HeaderRowsField(headers: $rule.responseHeaderSet) }
            NamesField(title: "删除头", names: $rule.responseHeaderRemove, prompt: "逗号分隔，如 Cache-Control")
            Toggle("整体替换正文", isOn: bodyOn(\.responseBody))
            if rule.responseBody != nil {
                TextField("Content-Type", text: optional(\.responseContentType), prompt: Text("可空"))
                CodeTextView(text: bodyText(\.responseBody), editable: true)
                    .frame(minHeight: 110)
            } else {
                ReplacementList(items: $rule.responseBodyReplacements)
            }
            Toggle("同时在响应处断点", isOn: $rule.breakOnResponse)
        }
    }

    // MARK: Map Local

    @ViewBuilder
    private var mapLocalSections: some View {
        Section {
            Picker("来源", selection: localSource) {
                Text("本地文件").tag(true)
                Text("直接填写").tag(false)
            }
            .pickerStyle(.segmented)
            if rule.localFilePath != nil {
                HStack {
                    TextField("文件", text: optional(\.localFilePath), prompt: Text("/path/to/mock.json"))
                        .font(.system(.body, design: .monospaced))
                    Button("选择…") { model.chooseLocalFile(for: rule.id) }
                    if let path = rule.localFilePath, !path.isEmpty {
                        Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
                        Button("打开") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                    }
                }
                Text("每次请求都会重新读文件，改完保存就生效。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                CodeTextView(text: bodyText(\.responseBody), editable: true)
                    .frame(minHeight: 140)
            }
        } header: {
            Text("响应内容")
        }
        Section("响应头") {
            TextField("状态码", text: status, prompt: Text("默认 200"))
            TextField("Content-Type", text: optional(\.responseContentType), prompt: Text("留空按文件扩展名判断"))
            LabeledContent("额外的头") { HeaderRowsField(headers: $rule.responseHeaderSet) }
        }
    }

    // MARK: Map Remote

    @ViewBuilder
    private var mapRemoteSections: some View {
        Section {
            Picker("协议", selection: $rule.remoteScheme) {
                Text("保持不变").tag("")
                Text("http").tag("http")
                Text("https").tag("https")
            }
            TextField("主机", text: $rule.remoteHost, prompt: Text("如 staging.example.com，留空不变"))
                .font(.system(.body, design: .monospaced))
            TextField("端口", text: remotePort, prompt: Text("留空用协议默认端口"))
            TextField("路径", text: $rule.remotePath, prompt: Text("如 /v2/user，留空不变；原查询参数会保留"))
                .font(.system(.body, design: .monospaced))
            LabeledContent("转发到", value: rule.remoteSummary)
                .font(.system(.body, design: .monospaced))
        } header: {
            Text("目标")
        } footer: {
            Text("Host 头会改成新主机。列表里这类请求带 Remote 标记。")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Breakpoint

    private var breakpointSection: some View {
        Section {
            Toggle("请求发出前暂停", isOn: $rule.breakOnRequest)
            Toggle("响应返回前暂停", isOn: $rule.breakOnResponse)
            TextField("只在这些状态码时暂停响应", text: $rule.statusMatch, prompt: Text("如 5xx，留空表示全部"))
        } header: {
            Text("断点")
        } footer: {
            Text("暂停时主窗口会自动选中这条请求，你可以改头部、正文、状态码后放行（⌘↩），或丢弃（⌘⌫）。120 秒不处理会自动放行。")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Bindings

    private var testHit: Bool {
        let raw = testURL.trimmingCharacters(in: .whitespaces)
        let text = raw.contains("://") ? raw : "https://" + raw
        guard let components = URLComponents(string: text), let host = components.host else { return false }
        var path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        if let query = components.percentEncodedQuery { path += "?" + query }
        var probe = rule
        probe.enabled = true
        let verb = rule.method.flatMap { $0.isEmpty ? nil : $0 } ?? "GET"
        return RuleEngine.matches(probe, method: verb, host: host, path: path)
    }

    private var method: Binding<String> {
        Binding(get: { rule.method ?? "" }, set: { rule.method = $0.isEmpty ? nil : $0 })
    }

    private func bodyOn(_ keyPath: WritableKeyPath<RewriteRule, String?>) -> Binding<Bool> {
        Binding(get: { rule[keyPath: keyPath] != nil }, set: { rule[keyPath: keyPath] = $0 ? (rule[keyPath: keyPath] ?? "") : nil })
    }

    private func bodyText(_ keyPath: WritableKeyPath<RewriteRule, String?>) -> Binding<String> {
        Binding(get: { rule[keyPath: keyPath] ?? "" }, set: { rule[keyPath: keyPath] = $0 })
    }

    private func optional(_ keyPath: WritableKeyPath<RewriteRule, String?>) -> Binding<String> {
        Binding(get: { rule[keyPath: keyPath] ?? "" }, set: { rule[keyPath: keyPath] = $0.isEmpty ? nil : $0 })
    }

    private var localSource: Binding<Bool> {
        Binding(
            get: { rule.localFilePath != nil },
            set: { useFile in
                if useFile {
                    rule.localFilePath = rule.localFilePath ?? ""
                } else {
                    rule.localFilePath = nil
                    rule.responseBody = rule.responseBody ?? ""
                }
            }
        )
    }

    private var status: Binding<String> {
        Binding(
            get: { rule.statusOverride.map(String.init) ?? "" },
            set: { rule.statusOverride = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }

    private var remotePort: Binding<String> {
        Binding(
            get: { rule.remotePort.map(String.init) ?? "" },
            set: { rule.remotePort = Int($0.trimmingCharacters(in: .whitespaces)) }
        )
    }
}

private struct ReplacementList: View {
    @Binding var items: [BodyReplacement]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("正文查找替换（自动处理 gzip/br 压缩）")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach($items) { $item in
                HStack(spacing: 6) {
                    TextField("查找", text: $item.find)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                    TextField("替换为", text: $item.replace)
                    Toggle("正则", isOn: $item.regex).toggleStyle(.checkbox)
                    Button {
                        items.removeAll { $0.id == item.id }
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                }
                .font(.system(.callout, design: .monospaced))
                .textFieldStyle(.roundedBorder)
            }
            Button {
                items.append(BodyReplacement())
            } label: { Label("添加替换", systemImage: "plus") }
                .buttonStyle(.borderless)
        }
    }
}

/// Keeps its own rows while editing so focus and empty/disabled rows survive; writes back clean headers.
private struct HeaderRowsField: View {
    @Binding var headers: [Header]
    var namePlaceholder = "名称"
    @State private var rows: [EditableRow] = []
    @State private var loaded = false

    var body: some View {
        RowEditor(rows: $rows, namePlaceholder: namePlaceholder) {
            headers = EditableRow.headers(rows)
        }
        .onAppear {
            guard !loaded else { return }
            rows = EditableRow.rows(headers)
            loaded = true
        }
    }
}

/// Comma separated names edited as free text.
private struct NamesField: View {
    var title: String
    @Binding var names: [String]
    var prompt: String
    @State private var text = ""
    @State private var loaded = false

    var body: some View {
        TextField(title, text: $text, prompt: Text(prompt))
            .onAppear {
                guard !loaded else { return }
                text = names.joined(separator: ", ")
                loaded = true
            }
            .onChange(of: text) { _, value in
                names = value.split(whereSeparator: { $0 == "," || $0 == "，" || $0.isNewline })
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
    }
}

// MARK: - Rule Template Gallery & Natural Language Summary

private struct RuleTemplateGallery: View {
    @EnvironmentObject private var model: AppModel
    var kind: RuleKind

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    AppIconSquare(symbol: RulesWorkspace.symbol(kind), color: RulesWorkspace.tint(kind), size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(kind.title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(FlowColors.inkPrimary)
                        Text(RulesWorkspace.explain(.kind(kind)))
                            .font(.system(size: 13))
                            .foregroundStyle(FlowColors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        model.addRule(kind: kind)
                    } label: {
                        Label("新建空白规则", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }

                let templates = RuleTemplate.templates(for: kind)
                if !templates.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("常用场景模板（点一下立即生成可编辑规则）")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FlowColors.inkSecondary)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                            ForEach(templates) { tpl in
                                Button {
                                    model.addRule(from: tpl)
                                } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        AppIconSquare(symbol: tpl.symbol, color: RulesWorkspace.tint(kind), size: 32)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(tpl.title)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(FlowColors.inkPrimary)
                                            Text(tpl.subtitle)
                                                .font(.system(size: 12))
                                                .foregroundStyle(FlowColors.inkSecondary)
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(FlowColors.surface, in: RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: FlowRadius.card, style: .continuous)
                                            .strokeBorder(FlowColors.hairline, lineWidth: 0.5)
                                    )
                                    .shadow(color: Color.black.opacity(0.04), radius: 3, y: 1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(FlowColors.canvas)
    }
}

extension RewriteRule {
    var naturalLanguageSummary: String {
        let methodText = (method?.isEmpty == false) ? method! : "任意方法"
        let hostText = hostPattern.isEmpty ? "任意域名" : hostPattern
        let pathText = pathPattern.isEmpty ? "任意路径" : pathPattern
        let target = "当 \(methodText) 请求匹配 \(hostText)\(pathPattern.isEmpty ? "" : " · \(pathText)") 时，"

        switch kind {
        case .rewrite:
            var actions: [String] = []
            if !requestHeaderSet.isEmpty { actions.append("设置 \(requestHeaderSet.count) 个请求头") }
            if !requestHeaderRemove.isEmpty { actions.append("删除请求头") }
            if !queryParamSet.isEmpty { actions.append("设置 URL 参数") }
            if requestBody != nil { actions.append("整段替换请求正文") }
            else if !requestBodyReplacements.isEmpty { actions.append("按规则替换请求正文") }
            if let code = statusOverride { actions.append("将状态码改为 \(code)") }
            if !responseHeaderSet.isEmpty { actions.append("设置 \(responseHeaderSet.count) 个响应头") }
            if responseBody != nil { actions.append("整段替换响应正文") }
            else if !responseBodyReplacements.isEmpty {
                let first = responseBodyReplacements[0]
                if !first.find.isEmpty {
                    actions.append("将响应正文中的「\(first.find)」替换为「\(first.replace)」")
                } else {
                    actions.append("按规则替换响应正文")
                }
            }
            if breakOnRequest || breakOnResponse { actions.append("并触发断点暂停") }
            return target + (actions.isEmpty ? "尚未配置改写动作，请在下方添加修改项。" : "自动" + actions.joined(separator: "、") + "。")

        case .mapLocal:
            let code = statusOverride ?? 200
            if let path = localFilePath, !path.isEmpty {
                let name = (path as NSString).lastPathComponent
                return target + "不连真实服务器，直接返回本地文件 \(name)（状态码 \(code)）。"
            }
            return target + "不连真实服务器，直接返回下方填写的本地正文（状态码 \(code)）。"

        case .mapRemote:
            if remoteHost.isEmpty {
                return target + "请在下方填写目标主机（如 127.0.0.1），即可将流量转发过去。"
            }
            let scheme = remoteScheme.isEmpty ? "原协议" : remoteScheme
            let port = remotePort.map { ":\($0)" } ?? ""
            let path = remotePath.isEmpty ? "" : remotePath
            return target + "透明转发到 \(scheme)://\(remoteHost)\(port)\(path)。"

        case .breakpoint:
            let phases: [String] = [breakOnRequest ? "请求发出前" : nil, breakOnResponse ? "响应返回前" : nil].compactMap { $0 }
            if phases.isEmpty {
                return target + "请勾选至少一个断点阶段（请求或响应）。"
            }
            return target + "在\(phases.joined(separator: "和"))暂停等待，让你手动编辑头部、正文或状态码后再放行。"
        }
    }
}
