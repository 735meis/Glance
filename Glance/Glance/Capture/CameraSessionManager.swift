import AVFoundation
import Foundation

/// Wraps AVCaptureSession: handles camera permission and start/stop of a
/// live preview feed for Naman's UI to render via AVCaptureVideoPreviewLayer.
final class CameraSessionManager: NSObject {
    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "com.glance.camera-session")
    private var videoDeviceInput: AVCaptureDeviceInput?

    enum PermissionStatus {
        case authorized
        case denied
        case notDetermined
    }

    func requestPermission(completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        case .denied, .restricted:
            completion(false)
        @unknown default:
            completion(false)
        }
    }

    /// Requests permission (if needed), configures the session, and starts
    /// running it. Safe to call once; call `stop()` when the preview is no
    /// longer visible.
    func start(completion: ((Bool) -> Void)? = nil) {
        requestPermission { [weak self] granted in
            guard let self else { return }
            guard granted else {
                completion?(false)
                return
            }
            self.configureAndStart(completion: completion)
        }
    }

    private func configureAndStart(completion: ((Bool) -> Void)?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard !self.session.isRunning else {
                DispatchQueue.main.async { completion?(true) }
                return
            }

            self.session.beginConfiguration()
            self.session.sessionPreset = .high

            guard
                let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                let input = try? AVCaptureDeviceInput(device: device),
                self.session.canAddInput(input)
            else {
                self.session.commitConfiguration()
                DispatchQueue.main.async { completion?(false) }
                return
            }

            self.session.addInput(input)
            self.videoDeviceInput = input
            self.session.commitConfiguration()
            self.session.startRunning()

            DispatchQueue.main.async { completion?(true) }
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    /// Thread-safe way for other Capture/ types (e.g. FrameCapture) to add
    /// an output to the session. All session mutation is serialized on
    /// `sessionQueue` — AVCaptureSession is not safe to configure from
    /// multiple queues concurrently.
    func addOutput(_ output: AVCaptureOutput) {
        sessionQueue.sync {
            guard session.canAddOutput(output) else { return }
            session.beginConfiguration()
            session.addOutput(output)
            session.commitConfiguration()
        }
    }
}
