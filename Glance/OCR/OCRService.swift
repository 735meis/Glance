import Vision
import CoreVideo

/// Interface Sanjay's `Engine` depends on. See docs/karthik-backend-spec.md.
protocol OCRProviding {
    func recognizeText(in frame: CapturedFrame, completion: @escaping (OCRResult) -> Void)
}

/// Wraps `VNRecognizeTextRequest` against a `CapturedFrame`. Uses `.accurate`
/// recognition level throughout — menus, prescriptions, and expiration labels
/// all benefit more from accuracy than from the extra latency budget saved by
/// `.fast`.
final class OCRService: OCRProviding {

    private let recognitionLanguages: [String]

    init(recognitionLanguages: [String] = ["en-US"]) {
        self.recognitionLanguages = recognitionLanguages
    }

    func recognizeText(in frame: CapturedFrame, completion: @escaping (OCRResult) -> Void) {
        let request = VNRecognizeTextRequest { request, error in
            guard
                error == nil,
                let observations = request.results as? [VNRecognizedTextObservation],
                !observations.isEmpty
            else {
                completion(OCRResult(rawText: "", confidence: 0))
                return
            }

            var lines: [String] = []
            var confidenceSum: Float = 0

            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else { continue }
                lines.append(candidate.string)
                confidenceSum += candidate.confidence
            }

            let rawText = lines.joined(separator: "\n")
            let averageConfidence = observations.isEmpty ? 0 : confidenceSum / Float(observations.count)

            completion(OCRResult(rawText: rawText, confidence: averageConfidence))
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = recognitionLanguages

        let handler = VNImageRequestHandler(cvPixelBuffer: frame.image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            completion(OCRResult(rawText: "", confidence: 0))
        }
    }
}
