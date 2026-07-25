//
//  MockGlanceEngine.swift
//  Glance
//

import CoreVideo
import Foundation

struct MockGlanceEngine: GlanceEngineProtocol {
    private let delay: Duration

    init(delay: Duration = .milliseconds(2_400)) {
        self.delay = delay
    }

    func handle(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (ModelAnswer) -> Void
    ) {
        Task {
            try? await Task.sleep(for: delay)

            let text: String
            switch intent {
            case .followUp:
                text = "It is a United States twenty-dollar bill."
            default:
                text = "That is a $20 bill."
            }

            completion(ModelAnswer(spokenText: text, displayText: text))
        }
    }
}

enum MockCapturedFrame {
    static func make() -> CapturedFrame? {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            2,
            2,
            kCVPixelFormatType_32BGRA,
            nil,
            &pixelBuffer
        )

        guard status == kCVReturnSuccess, let pixelBuffer else { return nil }
        return CapturedFrame(image: pixelBuffer, timestamp: Date())
    }
}
