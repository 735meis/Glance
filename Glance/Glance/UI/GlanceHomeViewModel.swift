//
//  GlanceHomeViewModel.swift
//  Glance
//

import Combine
import SwiftUI
import UIKit

@MainActor
final class GlanceHomeViewModel: ObservableObject {
    enum State: Equatable {
        case ready
        case listening
        case processing
        case answer(String)

        var isBusy: Bool {
            self == .listening || self == .processing
        }
    }

    enum Invocation {
        case tap
        case voice
    }

    @Published private(set) var state: State = .ready

    private let engine: any GlanceEngineProtocol
    private let captureFrame: @MainActor () -> CapturedFrame?
    private var requestTask: Task<Void, Never>?
    private var requestID = UUID()
    private var currentFrame: CapturedFrame?

    init(
        engine: any GlanceEngineProtocol,
        captureFrame: @escaping @MainActor () -> CapturedFrame?
    ) {
        self.engine = engine
        self.captureFrame = captureFrame
    }

    deinit {
        requestTask?.cancel()
    }

    func ask(using invocation: Invocation = .tap) {
        guard !state.isBusy else { return }

        let isFollowUp: Bool
        if case .answer = state {
            isFollowUp = true
        } else {
            isFollowUp = false
        }

        let frame: CapturedFrame
        if isFollowUp, let currentFrame {
            frame = currentFrame
        } else if let capturedFrame = captureFrame() {
            frame = capturedFrame
            currentFrame = capturedFrame
        } else {
            announce("Camera frame unavailable. Try again.")
            return
        }

        requestTask?.cancel()
        requestID = UUID()
        let currentRequestID = requestID
        state = .listening
        Haptics.capture()
        announce(invocation == .voice ? "Listening for your question" : "Listening")

        let query: QueryIntent = isFollowUp
            ? .followUp(question: "Follow-up question")
            : .readText

        requestTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled, let self else { return }

            state = .processing
            announce("Processing")

            engine.handle(frame: frame, intent: query) { [weak self] result in
                Task { @MainActor in
                    guard
                        let self,
                        !Task.isCancelled,
                        self.requestID == currentRequestID
                    else { return }
                    self.state = .answer(result.displayText)
                    Haptics.answerReady()
                    self.announce("Answer ready. \(result.displayText)")
                }
            }
        }
    }

    func startFreshCapture() {
        requestTask?.cancel()
        requestID = UUID()
        currentFrame = nil
        state = .ready
        announce("Ready for a new question")
    }

    private func announce(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

private enum Haptics {
    static func capture() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func answerReady() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
