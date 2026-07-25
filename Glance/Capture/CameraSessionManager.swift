import AVFoundation
import CoreVideo

/// Wraps `AVCaptureSession`: permissions, session lifecycle, and a live
/// preview layer for the UI. Also streams recent pixel buffers to
/// `FrameCapture` so it can pick the sharpest frame on invocation.
final class CameraSessionManager: NSObject {

    enum PermissionState {
        case authorized
        case denied
        case notDetermined
    }

    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.glance.capture.session")
    private let frameQueue = DispatchQueue(label: "com.glance.capture.frames")

    /// Rolling buffer of the most recent frames, newest last. Read by
    /// `FrameCapture` when a burst is requested; bounded so it never grows
    /// unbounded while the preview is just idling.
    private(set) var recentFrames: [(buffer: CVPixelBuffer, timestamp: Date)] = []
    private let maxRecentFrames = 10

    var isRunning: Bool { session.isRunning }

    func requestPermission(completion: @escaping (PermissionState) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(.authorized)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    completion(granted ? .authorized : .denied)
                }
            }
        default:
            completion(.denied)
        }
    }

    func configureSessionIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.inputs.isEmpty else { return }

            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                let input = try? AVCaptureDeviceInput(device: device),
                self.session.canAddInput(input)
            else {
                self.session.commitConfiguration()
                return
            }
            self.session.addInput(input)

            self.videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            self.videoOutput.alwaysDiscardsLateVideoFrames = true
            self.videoOutput.setSampleBufferDelegate(self, queue: self.frameQueue)
            if self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }

            self.session.commitConfiguration()
        }
    }

    func start() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    /// Preview layer for the UI to embed. Naman's SwiftUI view wraps this in
    /// a `UIViewRepresentable` — Capture doesn't own any SwiftUI itself.
    func makePreviewLayer() -> AVCaptureVideoPreviewLayer {
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        return layer
    }
}

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        frameQueue.async { [weak self] in
            guard let self else { return }
            self.recentFrames.append((pixelBuffer, Date()))
            if self.recentFrames.count > self.maxRecentFrames {
                self.recentFrames.removeFirst(self.recentFrames.count - self.maxRecentFrames)
            }
        }
    }
}
