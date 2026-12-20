import AVFoundation
import SwiftUI

/// Scans the pairing QR code. The camera is used only while this sheet is open, and no picture is kept.
struct ScannerSheet: View {
    let found: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = AVCaptureDevice.authorizationStatus(for: .video) == .denied
    var body: some View {
        NavigationStack {
            Group {
                if denied {
                    ContentUnavailableView {
                        Label("Camera Is Off", systemImage: "camera.fill")
                    } description: {
                        Text("Allow the camera for LordMouse in Settings. Or click Copy Link under the code on your Mac, then tap Paste here.")
                    } actions: {
                        Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    }
                } else {
                    QRCamera(found: found, denied: { denied = true }).ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .bottom) {
                            Text("Point at the code in LordMouse Settings on your Mac.").font(.subheadline)
                                .padding(12).background(.thinMaterial, in: Capsule()).padding(30)
                        }
                }
            }
            .navigationTitle("Scan the Code").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct QRCamera: UIViewControllerRepresentable {
    let found: (String) -> Void
    let denied: () -> Void
    func makeUIViewController(context: Context) -> Controller { Controller(found: found, denied: denied) }
    func updateUIViewController(_ c: Controller, context: Context) {}

    final class Controller: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        let found: (String) -> Void, denied: () -> Void
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var done = false
        init(found: @escaping (String) -> Void, denied: @escaping () -> Void) { self.found = found; self.denied = denied; super.init(nibName: nil, bundle: nil) }
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { ok ? self.setUp() : self.denied() }
            }
        }
        private func setUp() {
            guard let cam = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { return }
            session.addInput(input)
            let out = AVCaptureMetadataOutput()
            guard session.canAddOutput(out) else { return }
            session.addOutput(out)
            out.setMetadataObjectsDelegate(self, queue: .main)
            out.metadataObjectTypes = [.qr]
            let p = AVCaptureVideoPreviewLayer(session: session)
            p.videoGravity = .resizeAspectFill; p.frame = view.bounds
            view.layer.addSublayer(p); preview = p
            DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
        }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); preview?.frame = view.bounds }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); DispatchQueue.global().async { self.session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !done, let s = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue, s.contains("lordmouse.com/phone/#") else { return }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found(s)
        }
    }
}
