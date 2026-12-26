import SwiftUI
import UIKit
import AVFoundation

/// SwiftUI wrapper around a native `AVCaptureSession`-based QR scanner.
/// Recognizes Relay Bridge pairing payloads of the shape
/// `{"ws":"ws://192.168.43.1:8080/ws","pin":"123456"}`
/// and reports them through `onScanSuccess`.
struct QRScannerView: UIViewControllerRepresentable {

    typealias UIViewControllerType = ScannerViewController

    let onScanSuccess: (String, String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        ScannerViewController(onScanSuccess: onScanSuccess)
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {
        // No dynamic updates required — the camera controller is self-contained.
    }

    /// Decodes a scanned string into a Relay Bridge pairing payload.
    /// Returns nil when the QR code is not a valid Relay Bridge pairing code.
    static func decodePairingPayload(_ text: String) -> (ws: String, pin: String)? {
        struct PairingPayload: Decodable {
            let ws: String
            let pin: String
        }

        guard let data = text.data(using: .utf8),
              let payload = try? JSONDecoder().decode(PairingPayload.self, from: data),
              !payload.ws.isEmpty,
              payload.pin.count == 6,
              payload.pin.allSatisfy({ $0.isNumber })
        else { return nil }

        return (payload.ws, payload.pin)
    }
}

// MARK: - Camera controller

final class ScannerViewController: UIViewController {

    private let onScanSuccess: (String, String) -> Void

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.relay.bridge.qrscanner")

    private var previewLayer: AVCaptureVideoPreviewLayer?
    private let reticleView = ReticleView()
    private let messageLabel = UILabel()
    private let hintLabel = UILabel()
    private var invalidFeedbackLabel: UILabel?
    private var lastInvalidFeedbackAt: Date?

    private var isScanHandled = false
    private var didConfigureSession = false

    init(onScanSuccess: @escaping (String, String) -> Void) {
        self.onScanSuccess = onScanSuccess
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        self.previewLayer = previewLayer
        view.layer.addSublayer(previewLayer)

        reticleView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(reticleView)
        NSLayoutConstraint.activate([
            reticleView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            reticleView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            reticleView.topAnchor.constraint(equalTo: view.topAnchor),
            reticleView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        configureMessageLabel()
        configureHintLabel()
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionQueue.async {
            if self.didConfigureSession && !self.session.isRunning && !self.isScanHandled {
                self.session.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    // MARK: - UI helpers

    private func configureMessageLabel() {
        messageLabel.textColor = .white
        messageLabel.font = .systemFont(ofSize: 15, weight: .medium)
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        messageLabel.isHidden = true
        view.addSubview(messageLabel)
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32)
        ])
    }

    private func configureHintLabel() {
        hintLabel.text = "Align the QR code shown on your Android device"
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        hintLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        view.addSubview(hintLabel)
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hintLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -28),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])
    }

    private func showMessage(_ text: String) {
        DispatchQueue.main.async {
            self.messageLabel.text = text
            self.messageLabel.isHidden = false
            self.reticleView.isHidden = true
            self.hintLabel.isHidden = true
        }
    }

    // MARK: - Session configuration

    private func configureSession() {
        #if targetEnvironment(simulator)
        showMessage(
            "Camera preview is not available in the iOS Simulator.\n"
            + "Build and run on a physical device to scan the pairing QR code."
        )
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupCaptureSession()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted {
                    self.setupCaptureSession()
                } else {
                    self.showMessage(
                        "Camera access was denied.\n"
                        + "Enable it in Settings › Privacy & Security › Camera to scan pairing QR codes."
                    )
                }
            }

        default:
            showMessage(
                "Camera access is denied.\n"
                + "Enable it in Settings › Privacy & Security › Camera to scan pairing QR codes."
            )
        }
        #endif
    }

    private func setupCaptureSession() {
        sessionQueue.async {
            guard !self.didConfigureSession else { return }

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                    ?? AVCaptureDevice.default(for: .video) else {
                self.showMessage("No camera is available on this device.")
                return
            }

            do {
                let input = try AVCaptureDeviceInput(device: device)
                guard self.session.canAddInput(input) else {
                    self.showMessage("Unable to configure the camera input.")
                    return
                }

                let output = AVCaptureMetadataOutput()
                guard self.session.canAddOutput(output) else {
                    self.showMessage("Unable to configure the metadata scanner.")
                    return
                }

                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                self.session.addInput(input)
                self.session.addOutput(output)

                guard output.availableMetadataObjectTypes.contains(.qr) else {
                    self.session.commitConfiguration()
                    self.showMessage("QR code scanning is not supported on this device.")
                    return
                }

                output.setMetadataObjectsDelegate(self, queue: .main)
                output.metadataObjectTypes = [.qr]
                self.session.commitConfiguration()
                self.didConfigureSession = true

                self.session.startRunning()
            } catch {
                self.showMessage("Camera error: \(error.localizedDescription)")
            }
        }
    }
}

// MARK: - AVCaptureMetadataOutputObjectsDelegate

extension ScannerViewController: AVCaptureMetadataOutputObjectsDelegate {

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !isScanHandled else { return }

        guard let codeObject = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first,
              let payloadString = codeObject.stringValue else { return }

        guard let payload = QRScannerView.decodePairingPayload(payloadString) else {
            showInvalidCodeFeedback()
            return
        }

        isScanHandled = true

        UINotificationFeedbackGenerator().notificationOccurred(.success)

        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }

        onScanSuccess(payload.ws, payload.pin)
    }

    private func showInvalidCodeFeedback() {
        // Debounce: ignore repeated invalid scans for 1.5 seconds.
        if let lastAt = lastInvalidFeedbackAt, Date().timeIntervalSince(lastAt) < 1.5 {
            return
        }
        lastInvalidFeedbackAt = Date()

        UINotificationFeedbackGenerator().notificationOccurred(.warning)

        DispatchQueue.main.async {
            let label: UILabel
            if let existing = self.invalidFeedbackLabel {
                label = existing
            } else {
                let newLabel = UILabel()
                newLabel.textColor = .white
                newLabel.font = .systemFont(ofSize: 13, weight: .semibold)
                newLabel.textAlignment = .center
                newLabel.numberOfLines = 0
                newLabel.backgroundColor = UIColor.black.withAlphaComponent(0.7)
                newLabel.layer.cornerRadius = 10
                newLabel.clipsToBounds = true
                self.view.addSubview(newLabel)
                newLabel.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    newLabel.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
                    newLabel.bottomAnchor.constraint(equalTo: self.hintLabel.topAnchor, constant: -20),
                    newLabel.leadingAnchor.constraint(greaterThanOrEqualTo: self.view.leadingAnchor, constant: 24),
                    newLabel.trailingAnchor.constraint(lessThanOrEqualTo: self.view.trailingAnchor, constant: -24),
                    newLabel.heightAnchor.constraint(greaterThanOrEqualToConstant: 36)
                ])
                self.invalidFeedbackLabel = newLabel
                label = newLabel
            }

            label.text = "  Not a Relay Bridge pairing QR code  "
            label.alpha = 1
            label.isHidden = false

            UIView.animate(
                withDuration: 0.4,
                delay: 1.6,
                options: [],
                animations: { label.alpha = 0 }
            ) { _ in
                label.isHidden = true
            }
        }
    }
}

// MARK: - Scanner reticle overlay

final class ReticleView: UIView {

    private let cornerLength: CGFloat = 28
    private let boxCornerRadius: CGFloat = 22
    private let scanLine = UIView()
    private let scanLineAnimationKey = "com.relay.bridge.scanline"
    private var boxRect: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        scanLine.backgroundColor = UIColor.white.withAlphaComponent(0.85)
        scanLine.layer.cornerRadius = 1.5
        scanLine.layer.masksToBounds = true
        scanLine.isHidden = true
        addSubview(scanLine)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let side = min(bounds.width, bounds.height) * 0.66
        boxRect = CGRect(
            x: bounds.midX - side / 2,
            y: bounds.midY - side / 2,
            width: side,
            height: side
        )

        setNeedsDisplay()
        layoutScanLine()
        startScanLineAnimation()
    }

    private func layoutScanLine() {
        guard boxRect != .zero else { return }
        scanLine.isHidden = false
        scanLine.frame = CGRect(
            x: boxRect.minX + 14,
            y: boxRect.minY + 12,
            width: boxRect.width - 28,
            height: 3
        )
    }

    private func startScanLineAnimation() {
        guard boxRect != .zero else { return }
        scanLine.layer.removeAnimation(forKey: scanLineAnimationKey)

        let animation = CABasicAnimation(keyPath: "position.y")
        animation.fromValue = boxRect.minY + 12
        animation.toValue = boxRect.maxY - 12
        animation.duration = 2.2
        animation.repeatCount = .infinity
        animation.autoreverses = true
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        scanLine.layer.add(animation, forKey: scanLineAnimationKey)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), boxRect != .zero else { return }

        // Dim everything outside the scan box.
        context.setFillColor(UIColor.black.withAlphaComponent(0.5).cgColor)
        let dimPath = UIBezierPath(rect: rect)
        let boxPath = UIBezierPath(roundedRect: boxRect, cornerRadius: boxCornerRadius)
        dimPath.append(boxPath)
        dimPath.usesEvenOddFillRule = true
        context.addPath(dimPath.cgPath)
        context.fillPath(using: .evenOdd)

        // Draw the four corner brackets with a soft glow.
        context.setStrokeColor(UIColor.white.cgColor)
        context.setLineWidth(4)
        context.setLineCap(.round)
        context.setShadow(offset: .zero, blur: 6, color: UIColor.black.withAlphaComponent(0.6).cgColor)

        let b = boxRect
        let c = cornerLength
        let path = UIBezierPath()
        path.lineWidth = 4
        path.lineCapStyle = .round

        // Top-left bracket
        path.move(to: CGPoint(x: b.minX, y: b.minY + c))
        path.addLine(to: CGPoint(x: b.minX, y: b.minY))
        path.addLine(to: CGPoint(x: b.minX + c, y: b.minY))

        // Top-right bracket
        path.move(to: CGPoint(x: b.maxX - c, y: b.minY))
        path.addLine(to: CGPoint(x: b.maxX, y: b.minY))
        path.addLine(to: CGPoint(x: b.maxX, y: b.minY + c))

        // Bottom-right bracket
        path.move(to: CGPoint(x: b.maxX, y: b.maxY - c))
        path.addLine(to: CGPoint(x: b.maxX, y: b.maxY))
        path.addLine(to: CGPoint(x: b.maxX - c, y: b.maxY))

        // Bottom-left bracket
        path.move(to: CGPoint(x: b.minX + c, y: b.maxY))
        path.addLine(to: CGPoint(x: b.minX, y: b.maxY))
        path.addLine(to: CGPoint(x: b.minX, y: b.maxY - c))

        path.stroke()
    }
}