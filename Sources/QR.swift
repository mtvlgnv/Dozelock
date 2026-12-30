@preconcurrency import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import Vision

enum QR {
    /// Ways to look at one picture. Google packs up to ten accounts into a code, and a Mac camera with
    /// 720 lines and fixed focus can't always tell its squares apart. Enlarging and sharpening brings
    /// blurred ones back, and darkening first brings back a phone screen that is too bright.
    enum Look: CaseIterable {
        case plain, sharp, dark, darker

        fileprivate var gamma: Float {
            switch self {
            case .plain, .sharp: 1
            case .dark: 3
            case .darker: 6
            }
        }
    }

    // No color management: this only needs light and dark, and it is quicker.
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(),
                                                     .cacheIntermediates: false])

    /// For pictures. Takes the extra looks only when a plain one finds nothing.
    static func read(_ image: CGImage) -> [String] {
        for look in Look.allCases {
            let found = read(CIImage(cgImage: image), look)
            if !found.isEmpty { return found }
        }
        return []
    }

    static func read(_ image: CIImage, _ look: Look) -> [String] {
        guard look != .plain else { return payloads(image) }
        let area = image.extent
        let scale = min(3, 2400 / max(area.width, area.height))
        var picture = image
        if look.gamma > 1 {
            let darken = CIFilter.gammaAdjust()
            darken.inputImage = picture
            darken.power = look.gamma
            picture = darken.outputImage ?? picture
        }
        let enlarge = CIFilter.lanczosScaleTransform()
        enlarge.inputImage = picture
        enlarge.scale = Float(scale)
        enlarge.aspectRatio = 1
        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = enlarge.outputImage
        sharpen.radius = Float(max(scale, 1) * 1.4)
        sharpen.intensity = 1.5
        let frame = CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
        guard let output = sharpen.outputImage, let drawn = context.createCGImage(output, from: frame.integral) else { return [] }
        return payloads(CIImage(cgImage: drawn))
    }

    /// The square in the middle of a camera frame, which is what the viewfinder shows.
    static func center(of frame: CIImage) -> CIImage {
        let area = frame.extent, side = min(area.width, area.height)
        return frame.cropped(to: CGRect(x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side))
    }

    private static func payloads(_ image: CIImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        // Vision prefers the Neural Engine, and then waits in line when macOS is busy with it, say while it
        // sorts your photos. The processor is quick enough and always free.
        if let devices = try? request.supportedComputeStageDevices {
            for (stage, options) in devices {
                if let processor = options.first(where: { if case .cpu = $0 { true } else { false } }) { request.setComputeDevice(processor, for: stage) }
            }
        }
        request.symbologies = [.qr]
        try? VNImageRequestHandler(ciImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}

/// Reads QR codes off the Mac's camera. Frames are examined in memory and dropped.
final class CameraScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Problem: LocalizedError {
        case denied, noCamera
        var errorDescription: String? {
            switch self {
            case .denied: "Camera is off for Dozelock. Turn it on in System Settings › Privacy & Security › Camera."
            case .noCamera: "No camera found. Paste or choose an image of the QR code instead."
            }
        }
    }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "dozelock.camera")
    private var frames = 0
    private let onPayload: @MainActor (String) -> Void

    init(onPayload: @escaping @MainActor (String) -> Void) {
        self.onPayload = onPayload
    }

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Problem.denied }
        guard let device = Self.camera() else { throw Problem.noCamera }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw Problem.noCamera
        }
        session.addInput(input)
        session.addOutput(output)
        // Every extra line helps with a dense code.
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        session.commitConfiguration()
        queue.async { [session] in session.startRunning() }
    }

    /// Prefers the Mac's own camera, then one that is plugged in. An iPhone over Continuity Camera comes
    /// last, because it is most likely the very phone showing the QR code.
    private static func camera() -> AVCaptureDevice? {
        let all = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                                   mediaType: .video, position: .unspecified).devices
            // Closing the lid suspends the built-in one.
            .filter { !$0.isSuspended }
        return all.first { $0.deviceType == .builtInWideAngleCamera } ?? all.first { !$0.isContinuityCamera } ?? all.first
    }

    func stop() {
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        // A different look at each frame, so all of them get their turn several times a second.
        let look = QR.Look.allCases[frames % QR.Look.allCases.count]
        frames += 1
        for payload in QR.read(QR.center(of: CIImage(cvPixelBuffer: pixels)), look) {
            Task { @MainActor [onPayload] in onPayload(payload) }
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    final class Screen: NSView {
        private var started: NSObjectProtocol?

        init(_ session: AVCaptureSession) {
            super.init(frame: .zero)
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            layer = preview
            wantsLayer = true
            // The connection only exists once the camera is attached.
            started = NotificationCenter.default.addObserver(forName: AVCaptureSession.didStartRunningNotification,
                                                             object: session, queue: .main) { [weak preview] _ in
                // Mirrored, so moving the phone feels like looking in a mirror.
                guard let connection = preview?.connection, connection.isVideoMirroringSupported else { return }
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }

        required init?(coder _: NSCoder) { nil }

        deinit { started.map(NotificationCenter.default.removeObserver) }
    }

    func makeNSView(context _: Context) -> NSView { Screen(session) }
    func updateNSView(_: NSView, context _: Context) {}
}
