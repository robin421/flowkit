import SwiftUI

struct IOSOnboardingSheet: View {
    @EnvironmentObject private var model: IOSModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Clean 3-segment step rail
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule()
                            .fill(index < model.onboardingStep ? IOSColors.green : index == model.onboardingStep ? IOSColors.blue : Color(uiColor: .systemFill))
                            .frame(height: 4)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 4)

                TabView(selection: $model.onboardingStep) {
                    stepWelcome.tag(0)
                    stepConnectMac.tag(1)
                    stepCertAndProxy.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.snappy(duration: 0.24), value: model.onboardingStep)

                // Clean single-CTA bottom bar
                VStack(spacing: 10) {
                    Button {
                        if model.onboardingStep < 2 {
                            withAnimation { model.onboardingStep += 1 }
                        } else {
                            model.finishOnboarding()
                            dismiss()
                        }
                    } label: {
                        Text(model.onboardingStep < 2 ? "下一步" : "开始连接 Mac")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 14))

                    if model.onboardingStep > 0 {
                        Button("上一步") {
                            withAnimation { model.onboardingStep -= 1 }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .background(IOSColors.canvas)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("步骤 \(model.onboardingStep + 1) / 3")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("跳过") {
                        model.finishOnboarding()
                        dismiss()
                    }
                }
            }
        }
    }

    // MARK: - Step 1: Welcome & Core Features

    private var stepWelcome: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 10) {
                    Image("AppLogo")
                        .resizable()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    Text("欢迎使用 Flowkit")
                        .font(.title2.bold())
                    Text("Mac 抓包与改包的随身搭档，手机端实时查看每一条网络请求。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                VStack(spacing: 0) {
                    featureRow(symbol: "waveform.path.ecg", color: IOSColors.blue, title: "实时查看网络活动", detail: "自动同步 Mac 抓取的手机与桌面请求，按类型与状态码快速筛选。")
                    Divider().padding(.leading, 56)
                    featureRow(symbol: "curlybraces", color: IOSColors.green, title: "直看格式化 JSON 正文", detail: "点开请求直接展示高亮正文、图片预览、参数、Cookie 与分段耗时。")
                    Divider().padding(.leading, 56)
                    featureRow(symbol: "wand.and.stars", color: IOSColors.indigo, title: "联动 Mac 端改写与 Mock", detail: "在 Mac 配置 Rewrite、本地 Mock 与断点，手机端即时看到改写前后对比。")
                }
                .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(24)
        }
    }

    // MARK: - Step 2: Connect to Mac

    private var stepConnectMac: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    IOSAppIconSquare(symbol: "desktopcomputer", color: IOSColors.blue, size: 54)
                    Text("第一步：连上你的 Mac")
                        .font(.title2.bold())
                    Text("确保 iPhone 与 Mac 连在同一个 Wi-Fi 下。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)

                VStack(spacing: 0) {
                    stepRow(1, color: IOSColors.blue, title: "在 Mac 顶栏点击「手机」", detail: "打开「允许手机连接」并启动抓包，Mac 屏幕会出现配对二维码。")
                    Divider().padding(.leading, 52)
                    stepRow(2, color: IOSColors.teal, title: "在本 App 点「扫描 Mac 二维码连接」", detail: "扫一下立刻完成免密配对并连上 Mac，全程不用手抄密码。")
                    Divider().padding(.leading, 52)
                    stepRow(3, color: IOSColors.green, title: "按顶部 3 步卡片一键打通抓包", detail: "连上后 App 会自动检测 Wi-Fi 代理与 VPN 状态，每步通过自动亮绿勾。")
                }
                .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(24)
        }
    }

    // MARK: - Step 3: CA Certificate & Manual Wi-Fi Proxy

    private var stepCertAndProxy: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    IOSAppIconSquare(symbol: "lock.shield.fill", color: IOSColors.orange, size: 54)
                    Text("第二步：信任证书与设置代理")
                        .font(.title2.bold())
                    Text("完成以下三步，iPhone 的 HTTPS 请求就能在 Mac 上明文查看。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 12)

                VStack(spacing: 0) {
                    stepRow(1, color: IOSColors.orange, title: "下载并安装描述文件", detail: "在扫码打开的网页（或 Safari 打开证书链接）下载 Flowkit CA，到 设置 → 通用 → VPN 与设备管理 安装。")
                    Divider().padding(.leading, 52)
                    stepRow(2, color: IOSColors.green, title: "开启证书完全信任", detail: "前往 设置 → 通用 → 关于本机 → 证书信任设置，打开 Flowkit CA 开关。")
                    Divider().padding(.leading, 52)
                    stepRow(3, color: IOSColors.blue, title: "填入 Wi-Fi 手动代理（免填密码）", detail: "设置 → 无线局域网 → 当前网络 ⓘ → 配置代理选「手动」，粘贴 App 内复制的 IP 与端口；关闭手机自身 VPN 后会自动共享这台 Mac 的 VPN 出海。")
                }
                .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if !model.certURL.isEmpty, let url = URL(string: model.certURL) {
                    Link(destination: url) {
                        HStack {
                            IOSAppIconSquare(symbol: "safari.fill", color: IOSColors.blue, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("在 Safari 打开证书下载页")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(model.certURL)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(IOSColors.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(24)
        }
    }

    private func featureRow(symbol: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IOSAppIconSquare(symbol: symbol, color: color, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    private func stepRow(_ index: Int, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(color, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
    }
}
