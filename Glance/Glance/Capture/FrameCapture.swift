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
    private let output = AVCaptureVideoDataOutput()
    private let sampleQueue = DispatchQueue(label: "com.glance.frame-capture")

    private var latestBuffer: CVPixelBuffer?
    private(set) var lastFrame: CapturedFrame?

    init(session: AVCaptureSession, settleDelay: TimeInterval = 0.3) {
        self.settleDelay = settleDelay
        super.init()

        output.setSampleBufferDelegate(self, queue: sampleQueue)
        output.alwaysDiscardsLateVideoFrames = true

        if session.canAddOutput(output) {
            session.addOutput(output)
        }
    }

    func captureFrame(completion: @escaping (CapturedFrame) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak self] in
            guard let self else { return }
            self.sampleQueue.sync {
                guard let buffer = self.latestBuffer else { return }
                let frame = CapturedFrame(image: buffer, timestamp: Date())
                self.lastFrame = frame
                DispatchQueue.main.async { completion(frame) }
            }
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
