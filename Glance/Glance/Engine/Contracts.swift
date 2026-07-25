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
    case describeScene                   // "what's in front of me" — Phase 2
    case guideTo(hint: String)           // vision-guided walking nudge — Phase 2
    case navigateTo(destination: String) // real-place MapKit navigation — Phase 2, never reaches the model
}

struct ModelAnswer {
    let spokenText: String   // short, e.g. "That is a $20 bill."
    let displayText: String  // same or slightly expanded, for large-text mode
    let isFinal: Bool        // true for one-shot tasks; for guideTo loops, false = "keep going," true = arrived

    init(spokenText: String, displayText: String, isFinal: Bool = true) {
        self.spokenText = spokenText
        self.displayText = displayText
        self.isFinal = isFinal
    }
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

/// Owned by Karthik (Navigation/GuidanceSession). Vision-guided local
/// walking nudges — loops capture -> GemmaModelClient -> speak until the
/// model reports arrival (ModelAnswer.isFinal) or stopGuidance() is called.
protocol GuidanceSessionProviding {
    func startGuidance(hint: String)
    func stopGuidance()
}

/// Owned by Karthik (Navigation/MapNavigator). Real-place walking
/// directions via MapKit/CoreLocation — the one deliberate cloud-call
/// exception (Apple Maps routing). Never touches the camera or the model.
protocol MapNavigating {
    func startNavigation(to destination: String, completion: @escaping (Result<Void, Error>) -> Void)
    func stopNavigation()
}
