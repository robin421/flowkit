import CoreImage.CIFilterBuiltins
import SwiftUI

struct PhoneSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("手机抓包", systemImage: "iphone").font(.title2.weight(.semibold))
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            phoneSection
            Divider()
            macSection
        }
        .padding(20)
        .frame(width: 620)
        .onAppear { model.refreshTrust() }
    }

    private var macSection: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: model.caTrusted == true ? "lock.fill" : "lock.open")
                .foregroundStyle(model.caTrusted == true ? .green : .orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("这台 Mac").font(.headline)
                Text(model.caTrustText).font(.callout)
                HStack {
                    if model.caTrusted != true {
                        Button("安装并信任") { model.installTrust() }
                    }
                    Button("打开证书") { model.openCertificate() }
                    Button("在访达中显示") { model.revealCertificate() }
                    Button("重新检查") { model.refreshTrust() }
                }
                .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var phoneSection: some View {
        if !model.allowLAN {
            VStack(alignment: .leading, spacing: 8) {
                Text("现在代理只监听本机。允许手机连接后，Flowkit 会生成访问密码、监听局域网，并让 iOS / Android 版 Flowkit 能自动发现这台 Mac。")
                    .foregroundStyle(.secondary)
                Button("允许手机连接") { Task { await model.setAllowLAN(true) } }
                    .buttonStyle(.borderedProminent)
            }
        } else if let guide = model.phoneLines, let address = guide.lanAddress {
            let certURL = "http://\(address):\(guide.port)\(guide.certPath)"
            let token = model.password.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? model.password
            let pairURL = "http://\(address):\(guide.port)/flowkit/pair?token=\(token)"
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    line("服务器", address)
                    line("端口", String(guide.port))
                    line("用户名", guide.username)
                    line("密码", model.password)
                    HStack {
                        TextField("用户名", text: $model.username)
                            .frame(width: 120)
                            .onSubmit { Task { await model.updateCredentials() } }
                        Button("换密码") { Task { await model.rotatePassword() } }
                        Button("关闭手机连接") { Task { await model.setAllowLAN(false) } }
                    }
                    .controlSize(.small)
                }
                Spacer()
                VStack(spacing: 6) {
                    QRCodeView(text: pairURL)
                        .frame(width: 160, height: 160)
                    Text("手机扫码配对\nAndroid 用 Flowkit App 扫")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Android").font(.headline)
                guideStep(1, "手机和 Mac 连同一个 Wi-Fi，打开 Flowkit App 点「扫码配对」扫右边的二维码（用系统相机扫也行，网页里点「在 Flowkit App 中打开」）。")
                guideStep(2, "允许 App 创建 VPN：它只把系统代理指向这台 Mac，不用手动改 Wi-Fi 设置。")
                guideStep(3, "按 App 提示安装 Flowkit CA 证书，HTTPS 才能解密。")
                Text("iPhone / iPad").font(.headline).padding(.top, 4)
                guideStep(1, "手机和 Mac 连同一个 Wi-Fi，先关掉 VPN 和 iCloud 专用代理。用相机扫右边的二维码完成配对，配对后的手机不用再填代理用户名和密码。")
                guideStep(2, "在打开的网页里下载证书（或 Safari 打开 \(certURL)），到 设置 → 通用 → VPN 与设备管理 安装，再到 关于本机 → 证书信任设置 打开完全信任。")
                guideStep(3, "设置 → 无线局域网 → 当前网络 ⓘ → 配置代理 → 手动，填上面的服务器和端口。")
                Text("手机上的请求会出现在 Mac 的列表里，断点、改写、重放都在 Mac 上操作。换密码后需要重新扫码。")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
        } else if model.running {
            Label("没有发现局域网地址。确认 Mac 连着 Wi-Fi 后重新开始抓包。", systemImage: "wifi.exclamationmark")
                .foregroundStyle(.orange)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("已允许手机连接。开始抓包后这里会显示地址、密码和配对二维码。")
                    .foregroundStyle(.secondary)
                Button("开始抓包") { Task { await model.start() } }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func guideStep(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(index)")
                .font(.caption.weight(.bold))
                .frame(width: 18, height: 18)
                .background(Color.accentColor.opacity(0.15), in: Circle())
            Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).frame(width: 56, alignment: .leading).foregroundStyle(.secondary)
            Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled)
            Button {
                model.copy(value)
            } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless)
                .help("复制")
        }
    }
}

struct QRCodeView: View {
    var text: String

    var body: some View {
        if let image = Self.make(text) {
            Image(nsImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .padding(6)
                .background(.white, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    static func make(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: output)
        let image = NSImage(size: rep.size)
        image.addRepresentation(rep)
        return image
    }
}
