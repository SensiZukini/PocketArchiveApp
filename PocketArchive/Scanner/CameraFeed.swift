import AVFoundation
import SwiftUI

/// The back camera, set up for cards: near focus, enough zoom that a card fills the frame where the lens can still focus
/// on it, and full-size frames.
final class CameraFeed: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Trouble: Error { case notAllowed, noCamera }

    let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let control = DispatchQueue(label: "camera")          // starting and stopping blocks
    private let frames = DispatchQueue(label: "camera.frames", qos: .userInitiated)
    private var device: AVCaptureDevice?
    /// Called for one frame at a time; frames that arrive meanwhile are dropped.
    var onFrame: ((CVPixelBuffer) -> Void)?

    static var isAvailable: Bool { AVCaptureDevice.default(for: .video) != nil }
    var hasTorch: Bool { device?.hasTorch == true }

    func start(page: Bool) async throws {
        guard Self.isAvailable else { throw Trouble.noCamera }
        guard await AVCaptureDevice.requestAccess(for: .video) else { throw Trouble.notAllowed }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            control.async {
                do {
                    if self.device == nil { try self.configure() }
                    self.zoom(page: page)
                    if !self.session.isRunning { self.session.startRunning() }
                    done.resume()
                } catch { done.resume(throwing: error) }
            }
        }
    }
    func stop() { control.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func configure() throws {
        // The cameras that change to the close-up lens by themselves come first.
        let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera], mediaType: .video, position: .back)
        guard let camera = found.devices.first ?? AVCaptureDevice.default(for: .video) else { throw Trouble.noCamera }
        let input = try AVCaptureDeviceInput(device: camera)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = session.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .high
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Trouble.noCamera }
        session.addInput(input); session.addOutput(output)
        if session.sessionPreset != .hd4K3840x2160, session.canSetSessionPreset(.hd4K3840x2160) { session.sessionPreset = .hd4K3840x2160 }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frames)
        if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }   // upright frames
        try camera.lockForConfiguration()
        if camera.isFocusModeSupported(.continuousAutoFocus) { camera.focusMode = .continuousAutoFocus }
        if camera.isAutoFocusRangeRestrictionSupported { camera.autoFocusRangeRestriction = .near }
        if camera.isExposureModeSupported(.continuousAutoExposure) { camera.exposureMode = .continuousAutoExposure }
        camera.unlockForConfiguration()
        device = camera
    }

    /// One card close up, or a whole binder page.
    func setPage(_ page: Bool) { control.async { self.zoom(page: page) } }
    private func zoom(page: Bool) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        // On phones with several lenses, 1x of the main one is where the first change of lens is.
        let main = CGFloat(truncating: device.virtualDeviceSwitchOverVideoZoomFactors.first ?? 1)
        device.ramp(toVideoZoomFactor: min(max(main * (page ? 1 : 1.6), device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor), withRate: 8)
        device.unlockForConfiguration()
    }

    func setTorch(_ on: Bool) {
        control.async {
            guard let d = self.device, d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
            if on { try? d.setTorchModeOn(level: 0.35) } else { d.torchMode = .off }   // full strength only adds glare on foil
            d.unlockForConfiguration()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        if let frame = CMSampleBufferGetImageBuffer(sample) { onFrame?(frame) }
    }
}

/// The live picture, filling its frame.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.preview.session = session; v.preview.videoGravity = .resizeAspectFill; v.backgroundColor = .black
        return v
    }
    func updateUIView(_ v: PreviewView, context: Context) {}
}
