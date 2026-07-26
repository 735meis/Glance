//
//  GlanceHomeViewModel.swift
//  Glance
//

import Combine
import SwiftUI
import UIKit

@MainActor
final class GlanceHomeViewModel: ObservableObject {
    private static let stateAnimation = Animation.spring(
        response: 0.4,
        dampingFraction: 0.75
    )

    typealias LiveRequest = (
        _ query: String?,
        _ previousFrame: CapturedFrame?,
        _ onProcessing: @escaping @MainActor () -> Void,
        _ onGuidanceUpdate: @escaping @MainActor (ModelAnswer) -> Void,
        _ completion: @escaping @MainActor (
            CapturedFrame?,
            QueryIntent,
            ModelAnswer,
            Bool
        ) -> Void
    ) -> Void
    typealias VoiceControlRegistration = (
        _ handler: @escaping GlanceRuntime.VoiceEventHandler
    ) -> Void

    enum State: Equatable {
        case ready
        case listening
        case followUp
        case processing
        case answer(String)
        case guiding(String)

        var isBusy: Bool {
            switch self {
            case .listening, .followUp, .processing, .guiding:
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
    private let registerVoiceControl: VoiceControlRegistration
    private var requestTask: Task<Void, Never>?
    private var requestID = UUID()
    private var currentFrame: CapturedFrame?
    private var hasRegisteredVoiceControl = false

    init(
        engine: any GlanceEngineProtocol,
        captureFrame: @escaping @MainActor () -> CapturedFrame?,
        liveRequest: LiveRequest? = nil,
        cancelLiveRequest: @escaping @MainActor () -> Void = {},
        stopGuidance: @escaping @MainActor () -> Void = {},
        registerVoiceControl: @escaping VoiceControlRegistration = { _ in }
    ) {
        self.engine = engine
        self.captureFrame = captureFrame
        self.liveRequest = liveRequest
        self.cancelLiveRequest = cancelLiveRequest
        self.stopGuidance = stopGuidance
        self.registerVoiceControl = registerVoiceControl
    }

    deinit {
        requestTask?.cancel()
    }

    func activateVoiceControl() {
        guard !hasRegisteredVoiceControl else { return }
        hasRegisteredVoiceControl = true

        registerVoiceControl { [weak self] event in
            self?.handleVoiceEvent(event)
        }
    }

    func handleScreenTap() {
        switch state {
        case .ready:
            ask()
        case .answer:
            ask(using: .voice)
        case .listening, .followUp, .processing, .guiding:
            break
        }
    }

    func ask(
        using invocation: Invocation = .tap,
        query: String? = nil
    ) {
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
                query: query,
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
        transition(to: .listening)
        Haptics.capture()
        announce(invocation == .voice ? "Listening for your question" : "Listening")

        let query: QueryIntent = isFollowUp
            ? .followUp(question: "Follow-up question")
            : .readText

        requestTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_200))
            guard !Task.isCancelled, let self else { return }

            transition(to: .processing)
            announce("Processing")

            engine.handle(frame: frame, intent: query) { [weak self] result in
                Task { @MainActor in
                    guard
                        let self,
                        !Task.isCancelled,
                        self.requestID == currentRequestID
                    else { return }
                    self.transition(to: .answer(result.displayText))
                    Haptics.answerReady()
                    self.announce("Answer ready")
                }
            }
        }
    }

    func startFreshCapture() {
        requestTask?.cancel()
        cancelLiveRequest()
        requestID = UUID()
        currentFrame = nil
        transition(to: .ready)
        announce("Ready for a new question")
    }

    func beginGuidance(with instruction: String) {
        requestTask?.cancel()
        transition(to: .guiding(instruction))
        Haptics.guidanceUpdate()
        announce("Guiding. \(instruction)")
    }

    func updateGuidance(with instruction: String) {
        guard case .guiding = state else { return }
        transition(to: .guiding(instruction))
        Haptics.guidanceUpdate()
        announce(instruction)
    }

    func stopGuidanceSession() {
        stopGuidance()
        requestID = UUID()
        currentFrame = nil
        transition(to: .ready)
        announce("Guidance stopped. Ready for a new question.")
    }

    private func announce(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func beginLiveRequest(
        reusing previousFrame: CapturedFrame?,
        invocation: Invocation,
        query: String?,
        liveRequest: LiveRequest
    ) {
        requestTask?.cancel()
        cancelLiveRequest()

        requestID = UUID()
        let currentRequestID = requestID
        transition(to: .listening)
        Haptics.capture()
        announce(invocation == .voice ? "Listening for your follow-up question" : "Listening for your question")

        liveRequest(
            query,
            previousFrame,
            { [weak self] in
                guard let self, self.requestID == currentRequestID else { return }
                self.transition(to: .processing)
                self.announce("Processing on device")
            },
            { [weak self] update in
                guard let self, self.requestID == currentRequestID else { return }
                if update.isFinal {
                    self.transition(to: .answer(update.displayText))
                    Haptics.answerReady()
                    self.announce("Arrived. \(update.displayText)")
                } else if case .guiding = self.state {
                    self.updateGuidance(with: update.displayText)
                } else {
                    self.beginGuidance(with: update.displayText)
                }
            },
            { [weak self] frame, intent, result, isOngoing in
                guard let self, self.requestID == currentRequestID else { return }
                if let frame {
                    self.currentFrame = frame
                }
                if isOngoing {
                    if case .navigateTo = intent, case .guiding = self.state {
                        // NavigationManager already published the richer
                        // Apple Maps summary through the guidance callback.
                    } else {
                        self.beginGuidance(with: result.displayText)
                    }
                } else {
                    self.transition(to: .answer(result.displayText))
                    Haptics.answerReady()
                    self.announce("Answer ready")
                }
            }
        )
    }

    private func handleVoiceEvent(_ event: GlanceVoiceEvent) {
        switch event {
        case .listening:
            requestTask?.cancel()
            requestID = UUID()
            transition(to: .listening)
            Haptics.capture()
            announce("Listening for a destination")

        case .followUpListening:
            requestTask?.cancel()
            requestID = UUID()
            transition(to: .followUp)
            Haptics.capture()
            announce("Listening for a follow-up question")

        case let .followUp(query):
            guard
                let liveRequest,
                let currentFrame
            else {
                transition(to: .ready)
                ask(using: .voice, query: query)
                return
            }
            beginLiveRequest(
                reusing: currentFrame,
                invocation: .voice,
                query: query,
                liveRequest: liveRequest
            )

        case .followUpTimedOut:
            requestTask?.cancel()
            requestID = UUID()
            transition(to: .ready)
            Haptics.followUpClosed()
            announce("Follow-up window closed")

        case let .ask(query):
            if state.isBusy {
                requestTask?.cancel()
                cancelLiveRequest()
                requestID = UUID()
                transition(to: .ready)
            }
            ask(using: .voice, query: query)

        case .newScan:
            startFreshCapture()

        case .stopGuidance:
            stopGuidanceSession()

        case .stopped:
            requestTask?.cancel()
            requestID = UUID()
            currentFrame = nil
            transition(to: .ready)
            announce("Stopped")
        }
    }

    private func transition(to newState: State) {
        withAnimation(Self.stateAnimation) {
            state = newState
        }
    }
}

private enum Haptics {
    static func capture() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }

    static func answerReady() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func guidanceUpdate() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func followUpClosed() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred(intensity: 0.55)
    }
}
