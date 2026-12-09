import AVFoundation
import SwiftUI
import UIKit

struct IOSScanSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var permissionDenied = false
    @State private var torchOn = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if permissionDenied {
                    VStack(spacing: 14) {
                        IOSAppIconSquare(symbol: "camera.fill", color: IOSColors.orange, size: 48)
                        Text("需要相机权限")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text("用于扫描 Mac 版 Flowkit 屏幕上的配对二维码。")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                        Button("打开系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(32)
                } else {
                    QRScannerCameraView(torchOn: $torchOn) { code in
                        let generator = UINotificationFeedbackGenerator()
                        generator.notificationOccurred(.success)
                        onCode(code)
                        dismiss()
                    }
                    .ignoresSafeArea()

                    VStack {
                        Spacer()
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(.white.opacity(0.9), lineWidth: 2.5)
                            .frame(width: 240, height: 240)
                            .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        Text("对准 Mac 版 Flowkit 里的配对二维码")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.top, 20)
                        Spacer()
                    }
                }
            }
            .navigationTitle("扫码配对 Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !permissionDenied {
                        Button {
                            torchOn.toggle()
                        } label: {
                            Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                        }
                        .accessibilityLabel(torchOn ? "关闭手电筒" : "打开手电筒")
                    }
                }
            }
            .task {
                let status = AVCaptureDevice.authorizationStatus(for: .video)
                if status == .notDetermined {
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    permissionDenied = !granted
                } else if status != .authorized {
                    permissionDenied = true
                }
            }
        }
    }
}

private struct QRScannerCameraView: UIViewControllerRepresentable {
    @Binding var torchOn: Bool
    var onDetect: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onDetect = onDetect
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {
        uiViewController.setTorch(torchOn)
    }

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onDetect: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var delivered = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            configureSession()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            delivered = false
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self, !self.session.isRunning else { return }
                self.session.startRunning()
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            setTorch(false)
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self, self.session.isRunning else { return }
                self.session.stopRunning()
            }
        }

        private func configureSession() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)

            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]

            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            preview = layer
        }

        func setTorch(_ on: Bool) {
            guard let device = AVCaptureDevice.default(for: .video), device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !delivered,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue, !value.isEmpty else { return }
            delivered = true
            session.stopRunning()
            onDetect?(value)
        }
    }
}
