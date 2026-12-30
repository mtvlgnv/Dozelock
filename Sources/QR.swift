@preconcurrency import AVFoundation
import SwiftUI
import Vision

enum QR {
    static func read(_ image: CGImage) -> [String] {
        payloads(VNImageRequestHandler(cgImage: image))
    }

    static func payloads(_ handler: VNImageRequestHandler) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? handler.perform([request])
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
    private let queue = DispatchQueue(label: "latch.camera")
    private var lastLook = CFAbsoluteTime(0)
    private let onPayload: @MainActor (String) -> Void

    init(onPayload: @escaping @MainActor (String) -> Void) {
        self.onPayload = onPayload
    }

    func start() async throws {
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Problem.denied }
        // Prefer the Mac's own camera. The default can be an iPhone over Continuity Camera,
        // which is most likely the very phone showing the QR code.
        let builtIn = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera], mediaType: .video, position: .unspecified).devices.first
        guard let device = builtIn ?? AVCaptureDevice.default(for: .video) else { throw Problem.noCamera }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        session.sessionPreset = .high
        guard session.canAddInput(input), session.canAddOutput(output) else {
            session.commitConfiguration()
            throw Problem.noCamera
        }
        session.addInput(input)
        session.addOutput(output)
        session.commitConfiguration()
        queue.async { [session] in session.startRunning() }
    }

    func stop() {
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    func captureOutput(_: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from _: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastLook > 0.15 else { return }
        lastLook = now
        for payload in QR.payloads(VNImageRequestHandler(cmSampleBuffer: buffer)) {
            Task { @MainActor [onPayload] in onPayload(payload) }
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context _: Context) -> NSView {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context _: Context) {
        // Mirror it so moving the phone feels like looking in a mirror.
        guard let connection = (view.layer as? AVCaptureVideoPreviewLayer)?.connection,
              connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
    }
}
