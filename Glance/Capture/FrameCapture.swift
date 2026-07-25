import AVFoundation
import CoreVideo

/// Interface Sanjay's `Engine` depends on to get frames without touching
/// Capture internals. See docs/karthik-backend-spec.md.
protocol CaptureProviding {
    func captureFrame(completion: @escaping (CapturedFrame) -> Void)
    var lastFrame: CapturedFrame? { get }
}

/// On invocation, grabs a short burst of recent frames from
/// `CameraSessionManager` and picks the sharpest one via a cheap luma-gradient
/// proxy for Laplacian variance (full Laplacian convolution isn't worth the
/// cost here — a hackathon-grade focus heuristic just needs to reject the
/// occasional motion-blurred frame in a burst of otherwise-similar shots).
final class FrameCapture: CaptureProviding {

    private let cameraSession: CameraSessionManager
    private let burstDuration: TimeInterval
    private let settleQueue = DispatchQueue(label: "com.glance.capture.burst")

    private(set) var lastFrame: CapturedFrame?

    init(cameraSession: CameraSessionManager, burstDuration: TimeInterval = 0.5) {
        self.cameraSession = cameraSession
        self.burstDuration = burstDuration
    }

    func captureFrame(completion: @escaping (CapturedFrame) -> Void) {
        settleQueue.asyncAfter(deadline: .now() + burstDuration) { [weak self] in
            guard let self else { return }

            let candidates = self.cameraSession.recentFrames
            guard !candidates.isEmpty else { return }

            let sharpest = candidates.max { lhs, rhs in
                Self.sharpnessScore(of: lhs.buffer) < Self.sharpnessScore(of: rhs.buffer)
            }!

            let frame = CapturedFrame(image: sharpest.buffer, timestamp: sharpest.timestamp)
            self.lastFrame = frame

            DispatchQueue.main.async {
                completion(frame)
            }
        }
    }

    /// Sum of absolute horizontal luma differences, sampled on a coarse grid.
    /// Higher = more high-frequency detail = more likely in focus. This is a
    /// deliberately cheap stand-in for Laplacian variance, not the real thing.
    private static func sharpnessScore(of pixelBuffer: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let lumaBase = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return 0 }
        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let luma = lumaBase.assumingMemoryBound(to: UInt8.self)

        let strideX = max(1, width / 100)
        let strideY = max(1, height / 100)

        var total = 0
        var samples = 0
        var y = 0
        while y < height {
            var x = strideX
            while x < width {
                let row = y * bytesPerRow
                let current = Int(luma[row + x])
                let previous = Int(luma[row + x - strideX])
                total += abs(current - previous)
                samples += 1
                x += strideX
            }
            y += strideY
        }

        return samples > 0 ? Double(total) / Double(samples) : 0
    }
}
