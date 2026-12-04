import FlowCore
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image("AppLogo")
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("三步开始抓包").font(.title2.weight(.semibold))
                    Text("完成后浏览器和大多数 App 的 HTTP/HTTPS 请求都会出现在 Flowkit 里。")
                        .foregroundStyle(.secondary)
                }
            }

            step(
                1,
                title: "安装并信任根证书",
                detail: model.caTrusted == true
                    ? "已信任。Flowkit 可以解密 HTTPS。"
                    : "Flowkit 用自己的根证书解密 HTTPS。点下面的按钮，macOS 会要求输入管理员密码。证书只保存在这台 Mac 上。",
                done: model.caTrusted == true
            ) {
                if model.caTrusted != true {
                    HStack {
                        Button {
                            model.installTrust()
                        } label: {
                            if model.installingTrust {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("安装并信任")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.installingTrust)
                        Button("手动：在钥匙串中打开") { model.openCertificate() }
                            .disabled(!model.caExists)
                        Button("重新检查") { model.refreshTrust() }
                    }
                }
            }

            step(
                2,
                title: "开始抓包",
                detail: model.running ? "正在监听 \(model.listenAddress)。" : "在本机 \(model.portText) 端口启动代理。",
                done: model.running
            ) {
                if !model.running {
                    HStack {
                        Button("开始抓包") { Task { await model.start() } }
                            .buttonStyle(.borderedProminent)
                        TextField("端口", text: $model.portText)
                            .frame(width: 70)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }

            step(
                3,
                title: "接管系统代理",
                detail: model.systemProxy
                    ? "系统代理已指向 Flowkit。停止抓包或退出时会还原你原来的设置。"
                    : "让 Safari、Chrome 和大多数 App 走 Flowkit。会先记住你现在的代理，关闭时还原。",
                done: model.systemProxy
            ) {
                if !model.systemProxy {
                    Button("打开系统代理") { model.setSystemProxy(true) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.running)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Toggle("启动 Flowkit 时自动开始抓包", isOn: prefs(\.autoStart))
                Toggle("自动开始时也打开系统代理", isOn: prefs(\.autoSystemProxy))
                    .disabled(!model.autoStart)
                HStack {
                    Text("最多保留")
                    Picker("", selection: prefs(\.maxFlows)) {
                        ForEach([1000, 5000, 20000, 50000], id: \.self) { Text("\($0) 条").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .font(.callout)

            HStack {
                Button("手机抓包…") {
                    dismiss()
                    model.showPhone = true
                }
                .buttonStyle(.link)
                Spacer()
                Button("稍后") { model.finishOnboarding() }
                Button(model.setupIssues == 0 ? "完成" : "好的") { model.finishOnboarding() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear { model.refreshTrust() }
    }

    private func prefs<T>(_ keyPath: ReferenceWritableKeyPath<AppModel, T>) -> Binding<T> {
        Binding(
            get: { model[keyPath: keyPath] },
            set: {
                model[keyPath: keyPath] = $0
                model.save()
            }
        )
    }

    private func step<Actions: View>(_ index: Int, title: String, detail: String, done: Bool, @ViewBuilder actions: () -> Actions) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(done ? Color.green : Color.accentColor.opacity(0.15))
                    .frame(width: 28, height: 28)
                if done {
                    Image(systemName: "checkmark").font(.callout.weight(.bold)).foregroundStyle(.white)
                } else {
                    Text("\(index)").font(.callout.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                actions()
            }
            Spacer(minLength: 0)
        }
    }
}
