import AVFoundation
import CoreVideo
import Foundation

// MARK: - Shared data types
//
// Owned by Karthik as part of the orchestration layer. Sanjay's Model/ and
// Naman's UI/ both build against these — coordinate changes in the main
// thread before altering these shapes.

struct CapturedFrame {
    let image: CVPixelBuffer
    let timestamp: Date
}

enum QueryIntent {
    case readText
    case identifyObject(hint: String)   // e.g. "black jacket"
    case checkStatus(hint: String)       // e.g. "expiration date", "dosage"
    case followUp(question: String)      // reuses last CapturedFrame, no recapture
}

struct ModelAnswer {
    let spokenText: String   // short, e.g. "That is a $20 bill."
    let displayText: String  // same or slightly expanded, for large-text mode
}

// MARK: - Cross-module protocols

protocol GlanceEngineProtocol {
    func handle(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (ModelAnswer) -> Void)
}

/// Owned by Sanjay: loads Gemma 3n, builds the per-task prompt, runs
/// inference, and parses raw model output into a ModelAnswer.
protocol GemmaModelClient {
    func answer(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (Result<ModelAnswer, Error>) -> Void)
}

protocol CaptureProviding {
    func captureFrame(completion: @escaping (CapturedFrame) -> Void)
    var lastFrame: CapturedFrame? { get }
}

protocol VoiceInputProviding {
    func startListening(completion: @escaping (String) -> Void)
    func stopListening()
}

protocol VoiceOutputProviding {
    func speak(_ text: String)
    func stop()
}

protocol IntentRouting {
    func classify(query: String, hasActiveSession: Bool) -> QueryIntent
}
