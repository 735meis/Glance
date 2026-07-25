// Shared contract between Glance modules, as agreed in CLAUDE.md.
//
// Owned by Karthik (Engine). This file is a placeholder staged verbatim from the
// CLAUDE.md contract so Glance/Model could be implemented and tested against a real
// package before Engine/ existed. Replace/extend freely — Model only depends on the
// shapes below, not on this file's location or packaging.

import Foundation
import CoreVideo

public struct CapturedFrame {
    public let image: CVPixelBuffer
    public let timestamp: Date

    public init(image: CVPixelBuffer, timestamp: Date) {
        self.image = image
        self.timestamp = timestamp
    }
}

public enum QueryIntent {
    case readText
    case identifyObject(hint: String)   // e.g. "black jacket"
    case checkStatus(hint: String)      // e.g. "expiration date", "dosage"
    case followUp(question: String)     // reuses last CapturedFrame, no recapture
    case describeScene                  // "what's in front of me" — Phase 2
    case guideTo(hint: String)          // vision-guided walking nudge toward a target — Phase 2
    case navigateTo(destination: String) // real-place MapKit navigation, never reaches GemmaModelClient — Phase 2
}

public struct ModelAnswer {
    public let spokenText: String   // short, e.g. "That is a $20 bill."
    public let displayText: String  // same or slightly expanded, for large-text mode
    public let isFinal: Bool        // true for one-shot tasks; for .guideTo loops, false = "keep going", true = arrived

    public init(spokenText: String, displayText: String, isFinal: Bool) {
        self.spokenText = spokenText
        self.displayText = displayText
        self.isFinal = isFinal
    }
}

public protocol GlanceEngineProtocol {
    func handle(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (ModelAnswer) -> Void)
}

public protocol GemmaModelClient {
    func answer(frame: CapturedFrame, intent: QueryIntent, completion: @escaping (Result<ModelAnswer, Error>) -> Void)
}
