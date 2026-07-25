import AVFoundation
import CoreMedia
import CoreVideo
import Foundation

/// Grabs a single CapturedFrame on invocation (tap or voice command).
/// v1 heuristic: keep a rolling "latest frame" from the live feed, and on
/// `captureFrame` wait a brief settle delay (lets autofocus/exposure
/// catch up) before handing back whatever frame is most recent.
final class FrameCapture: NSObject, CaptureProviding {
    private let settleDelay: TimeInterval
    private let maxWait: TimeInterval
    private let output = AVCaptureVideoDataOutput()
    private let sampleQueue = DispatchQueue(label: "com.glance.frame-capture")

    private var latestBuffer: CVPixelBuffer?
    private(set) var lastFrame: CapturedFrame?

    /// - Parameter maxWait: upper bound on how long `captureFrame` will keep
    ///   polling for a frame before giving up (e.g. camera still warming up
    ///   right after launch). Total worst case is settleDelay + maxWait.
    init(cameraSessionManager: CameraSessionManager, settleDelay: TimeInterval = 0.3, maxWait: TimeInterval = 2.0) {
        self.settleDelay = settleDelay
        self.maxWait = maxWait
        super.init()

        output.setSampleBufferDelegate(self, queue: sampleQueue)
        output.alwaysDiscardsLateVideoFrames = true
        cameraSessionManager.addOutput(output)
    }

    func captureFrame(completion: @escaping (CapturedFrame) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak self] in
            self?.pollForFrame(deadline: .now() + (self?.maxWait ?? 0), completion: completion)
        }
    }

    private func pollForFrame(deadline: DispatchTime, completion: @escaping (CapturedFrame) -> Void) {
        sampleQueue.async { [weak self] in
            guard let self else { return }

            guard let buffer = self.latestBuffer else {
                guard DispatchTime.now() < deadline else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    self?.pollForFrame(deadline: deadline, completion: completion)
                }
                return
            }

            let frame = CapturedFrame(image: buffer, timestamp: Date())
            self.lastFrame = frame
            DispatchQueue.main.async { completion(frame) }
        }
    }
}

extension FrameCapture: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        latestBuffer = pixelBuffer
    }
}
