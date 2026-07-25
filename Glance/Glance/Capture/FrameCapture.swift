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
                guard DispatchTime.now() < deadline else {
                    // maxWait elapsed with no frame ever delivered (camera still
                    // warming up, permission denied, session not running, etc.).
                    // Previously this just returned here, leaving the caller's
                    // completion never invoked — the whole request would hang
                    // silently in "processing" forever. Fall back to the last
                    // frame we do have, if any, rather than dropping the request.
                    if let fallback = self.lastFrame {
                        DispatchQueue.main.async { completion(fallback) }
                    } else if let blank = FrameCapture.blankFallbackFrame() {
                        DispatchQueue.main.async { completion(blank) }
                    }
                    return
                }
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

    /// Last-resort fallback so `captureFrame` always eventually calls its
    /// completion even if the camera has never produced a single frame yet.
    /// The model will get a blank image and answer accordingly (or fail
    /// gracefully through GlanceEngine's existing error path) rather than the
    /// UI being stuck in "processing" with no way out.
    private static func blankFallbackFrame() -> CapturedFrame? {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 2, 2, kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
        guard status == kCVReturnSuccess, let pixelBuffer else { return nil }
        return CapturedFrame(image: pixelBuffer, timestamp: Date())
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
