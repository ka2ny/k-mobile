import SwiftUI
import AVFoundation

/// The camera, reading one QR code (the computer's pairing code, or a k-chain's setup code) and handing back its text.
struct QRScannerView: UIViewControllerRepresentable {
    var found: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let c = ScannerController(); c.found = found; return c
    }
    func updateUIViewController(_ c: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var found: ((String) -> Void)?
        private let session = AVCaptureSession()
        /// The session starts and stops here, off the main thread (Apple: both block).
        private let sessionQueue = DispatchQueue(label: "os.khole.scanner")
        private var preview: AVCaptureVideoPreviewLayer?
        private let frameLayer = CAShapeLayer()
        private var configured = false
        private var done = false

        /// What the sheet does for the camera's permission: scan, ask first, or say why it can't.
        enum Plan: Equatable { case scan, ask, refused, noCamera }
        nonisolated static func plan(_ status: AVAuthorizationStatus, hasCamera: Bool) -> Plan {
            guard hasCamera else { return .noCamera }
            switch status {
            case .authorized: return .scan
            case .notDetermined: return .ask
            default: return .refused
            }
        }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            switch Self.plan(AVCaptureDevice.authorizationStatus(for: .video), hasCamera: AVCaptureDevice.default(for: .video) != nil) {
            case .scan: configure()
            case .noCamera: noCamera()
            case .ask:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        if granted { self.configure(); self.start() } else { self.refused() }
                    }
                }
            case .refused: refused()
            }
        }

        /// The camera into the session; anything missing says so on the sheet instead of a black screen.
        private func configure() {
            guard let camera = AVCaptureDevice.default(for: .video) else { return noCamera() }
            guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return refused() }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return refused() }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            view.layer.addSublayer(preview)
            self.preview = preview
            // a frame where the code goes
            frameLayer.strokeColor = UIColor(white: 1, alpha: 0.85).cgColor
            frameLayer.fillColor = UIColor.clear.cgColor
            frameLayer.lineWidth = 2
            view.layer.addSublayer(frameLayer)
            configured = true
            view.setNeedsLayout()
        }

        private func noCamera() { explain("this device has no camera to scan with.", settings: false) }

        private func refused() {
            explain("k-hole may not use the camera. allow it in settings, then scan again.", settings: true)
        }

        private func explain(_ words: String, settings: Bool) {
            let label = UILabel()
            label.text = words
            label.textColor = UIColor(red: 0.933, green: 0.945, blue: 0.925, alpha: 1)
            label.font = .systemFont(ofSize: 17)
            label.numberOfLines = 0
            label.textAlignment = .center
            let stack = UIStackView(arrangedSubviews: [label])
            stack.axis = .vertical
            stack.spacing = 18
            stack.alignment = .center
            if settings {
                var look = UIButton.Configuration.filled()
                look.title = "open settings"
                look.baseBackgroundColor = UIColor(red: 0.718, green: 0.843, blue: 0.761, alpha: 1)
                look.baseForegroundColor = UIColor(red: 0.07, green: 0.12, blue: 0.09, alpha: 1)
                look.cornerStyle = .large
                let button = UIButton(configuration: look, primaryAction: UIAction { _ in
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                })
                stack.addArrangedSubview(button)
            }
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
                stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 12),
                stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -12),
            ])
        }

        // the preview and the frame follow the sheet's size (it settles after viewDidLoad) and rotation
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            guard configured else { return }
            let b = view.bounds
            preview?.frame = b
            let side = min(b.width, b.height) * 0.62
            frameLayer.path = UIBezierPath(roundedRect: CGRect(x: (b.width - side) / 2, y: (b.height - side) / 2, width: side, height: side), cornerRadius: 28).cgPath
        }
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            start()
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            sessionQueue.async { [session] in session.stopRunning() }
        }
        private func start() {
            guard configured else { return }
            sessionQueue.async { [session] in if !session.isRunning { session.startRunning() } }
        }
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !done, let code = objects.first as? AVMetadataMachineReadableCodeObject, let text = code.stringValue else { return }
            done = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            found?(text)
        }
    }
}
