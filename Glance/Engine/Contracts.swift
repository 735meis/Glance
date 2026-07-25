// TEMPORARY STUB — owned by Sanjay long-term.
//
// Engine/Contracts.swift did not exist yet when the Capture/OCR/Intent modules
// were started (empty repo, first commit). This file exists only so Karthik's
// modules have something to build against. It should be overwritten wholesale
// by Sanjay's session — do not extend it here without pinging the group, per
// CLAUDE.md ("changes coordinated in the main thread — don't fork these silently").

import Foundation
import CoreVideo

struct CapturedFrame {
    let image: CVPixelBuffer
    let timestamp: Date
}

enum QueryIntent {
    case readText
    case identifyObject(hint: String)
    case checkStatus(hint: String)
    case followUp(question: String)
}

struct OCRResult {
    let rawText: String
    let confidence: Float
}

struct IdentificationResult {
    let label: String
    let detail: String?
}

struct AnswerResult {
    let spokenText: String
    let displayText: String
}

protocol GlanceEngineProtocol {
    func handle(query: QueryIntent, completion: @escaping (AnswerResult) -> Void)
}
