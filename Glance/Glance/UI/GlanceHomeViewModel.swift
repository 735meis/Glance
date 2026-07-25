//
//  GlanceHomeViewModel.swift
//  Glance
//

import Combine
import SwiftUI
import UIKit

@MainActor
final class GlanceHomeViewModel: ObservableObject {
    typealias LiveRequest = (
        _ previousFrame: CapturedFrame?,
        _ onProcessing: @escaping @MainActor () -> Void,
        _ onGuidanceUpdate: @escaping @MainActor (ModelAnswer) -> Void,
        _ completion: @escaping @MainActor (
            CapturedFrame,
            QueryIntent,
            ModelAnswer,
            Bool
        ) -> Void
    ) -> Void

    enum State: Equatable {
        case ready
        case listening
        case processing
        case answer(String)
        case guiding(String)

        var isBusy: Bool {
            switch self {
            case .listening, .processing, .guiding:
                true
            case .ready, .answer:
                false
            }
        }
    }

    enum Invocation {
        case tap
        case voice
    }

    @Published private(set) var state: State = .ready

    private let engine: any GlanceEngineProtocol
    private let captureFrame: @MainActor () -> CapturedFrame?
    private let liveRequest: LiveRequest?
    private let cancelLiveRequest: @MainActor () -> Void
    private let stopGuidance: @MainActor () -> Void
    private var requestTask: Task<Void, Never>?
    private var requestID = UUID()
    private var currentFrame: CapturedFrame?

    init(
        engine: any GlanceEngineProtocol,
        captureFrame: @escaping @MainActor () -> CapturedFrame?,
        liveRequest: LiveRequest? = nil,
        cancelLiveRequest: @escaping @MainActor () -> Void = {},
        stopGuidance: @escaping @MainActor () -> Void = {}
    ) {
        self.engine = engine
        self.captureFrame = captureFrame
        self.liveRequest = liveRequest
        self.cancelLiveRequest = cancelLiveRequest
        self.stopGuidance = stopGuidance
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

        if let liveRequest {
            beginLiveRequest(
                reusing: isFollowUp ? currentFrame : nil,
                invocation: invocation,
                liveRequest: liveRequest
            )
            return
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
        cancelLiveRequest()
        requestID = UUID()
        currentFrame = nil
        state = .ready
        announce("Ready for a new question")
    }

    func beginGuidance(with instruction: String) {
        requestTask?.cancel()
        state = .guiding(instruction)
        Haptics.guidanceUpdate()
        announce("Guiding. \(instruction)")
    }

    func updateGuidance(with instruction: String) {
        guard case .guiding = state else { return }
        state = .guiding(instruction)
        Haptics.guidanceUpdate()
        announce(instruction)
    }

    func stopGuidanceSession() {
        stopGuidance()
        requestID = UUID()
        currentFrame = nil
        state = .ready
        announce("Guidance stopped. Ready for a new question.")
    }

    private func announce(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func beginLiveRequest(
        reusing previousFrame: CapturedFrame?,
        invocation: Invocation,
        liveRequest: LiveRequest
    ) {
        requestTask?.cancel()
        cancelLiveRequest()

        requestID = UUID()
        let currentRequestID = requestID
        state = .listening
        Haptics.capture()
        announce(invocation == .voice ? "Listening for your follow-up question" : "Listening for your question")

        liveRequest(
            previousFrame,
            { [weak self] in
                guard let self, self.requestID == currentRequestID else { return }
                self.state = .processing
                self.announce("Processing on device")
            },
            { [weak self] update in
                guard let self, self.requestID == currentRequestID else { return }
                if update.isFinal {
                    self.state = .answer(update.displayText)
                    Haptics.answerReady()
                    self.announce("Arrived. \(update.displayText)")
                } else if case .guiding = self.state {
                    self.updateGuidance(with: update.displayText)
                } else {
                    self.beginGuidance(with: update.displayText)
                }
            },
            { [weak self] frame, _, result, isOngoing in
                guard let self, self.requestID == currentRequestID else { return }
                self.currentFrame = frame
                if isOngoing {
                    self.beginGuidance(with: result.displayText)
                } else {
                    self.state = .answer(result.displayText)
                    Haptics.answerReady()
                    self.announce("Answer ready. \(result.displayText)")
                }
            }
        )
    }
}

private enum Haptics {
    static func capture() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func answerReady() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func guidanceUpdate() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
