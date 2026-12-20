import AVFoundation
import SwiftUI

/// Scans the pairing QR code. The camera is used only while this sheet is open, and no picture is kept.
struct ScannerSheet: View {
    /// Called when it's over, with what went wrong, if anything.
    let done: (String?) -> Void
    @EnvironmentObject var link: MacLink
    @Environment(\.dismiss) private var dismiss
    @State private var trouble: Trouble? = [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) ? .denied : nil
    @State private var wrong = false
    enum Trouble { case denied, noCamera }

    var body: some View {
        NavigationStack {
            Group {
                if let trouble {
                    ScrollView {
                        VStack(spacing: 16) {
                            Image(systemName: "camera.fill").font(.system(size: 44)).foregroundStyle(.quiet).accessibilityHidden(true)
                            Text(trouble == .denied ? "The camera is off for LordMouse" : "No camera found").font(.title2.bold()).multilineTextAlignment(.center)
                            Text("You can pair without it. Click Copy Link next to the code on your Mac, get the link to this device, then tap Paste.")
                                .foregroundStyle(.quiet).multilineTextAlignment(.center)
                            PasteLink { done($0 ? nil : "That isn’t a LordMouse pairing link.") }
                            if trouble == .denied { Button("Allow the Camera in Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } }
                        }
                        .padding(24).padding(.top, 40).column()
                    }
                } else {
                    QRCamera(found: { code in done(link.pair(code) ? nil : "That code isn’t complete. Click Make a New Code on your Mac, then scan it.") },
                             other: { wrong = true }, trouble: { trouble = $0 })
                        .ignoresSafeArea(edges: .bottom)
                        .accessibilityLabel("Camera")
                        .overlay(alignment: .bottom) {
                            Text(wrong ? "That code isn’t from LordMouse. Scan the one in LordMouse Settings, under Connections." : "Point at the code in LordMouse Settings on your Mac.")
                                .font(.subheadline).multilineTextAlignment(.center)
                                .padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20)).padding(30)
                        }
                }
            }
            .navigationTitle("Scan the Code").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct QRCamera: UIViewControllerRepresentable {
    let found: (String) -> Void, other: () -> Void, trouble: (ScannerSheet.Trouble) -> Void
    func makeUIViewController(context: Context) -> Controller { Controller(found: found, other: other, trouble: trouble) }
    func updateUIViewController(_ c: Controller, context: Context) {}

    final class Controller: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        let found: (String) -> Void, other: () -> Void, trouble: (ScannerSheet.Trouble) -> Void
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var done = false
        init(found: @escaping (String) -> Void, other: @escaping () -> Void, trouble: @escaping (ScannerSheet.Trouble) -> Void) {
            self.found = found; self.other = other; self.trouble = trouble; super.init(nibName: nil, bundle: nil)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async { ok ? self.setUp() : self.trouble(.denied) }
            }
        }
        private func setUp() {
            guard let cam = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: cam), session.canAddInput(input) else { trouble(.noCamera); return }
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
            guard !done, let s = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            guard s.contains("lordmouse.com/phone/#") else { other(); return }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found(s)
        }
    }
}
