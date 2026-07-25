//
//  TemporaryEngineContract.swift
//  Glance
//
//  Delete this file when Engine/Contracts.swift is added to the target.
//  These declarations intentionally mirror the shared contract verbatim so
//  the UI can be built and rehearsed independently in the meantime.
//

import CoreVideo
import Foundation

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

struct ModelAnswer {
    let spokenText: String
    let displayText: String
}

protocol GlanceEngineProtocol {
    func handle(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (ModelAnswer) -> Void
    )
}
