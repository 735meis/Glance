//
//  GlanceRuntime.swift
//  Glance
//
//  App-level composition only. Backend modules remain independently owned.
//

import AVFoundation
import Combine
import Foundation

@MainActor
final class GlanceRuntime: ObservableObject {
    typealias ProcessingHandler = @MainActor () -> Void
    typealias AnswerHandler = @MainActor (CapturedFrame, ModelAnswer) -> Void

    private let cameraManager: CameraSessionManager
    private let frameCapture: FrameCapture
    private let speechInput: SpeechInput
    private let intentRouter: IntentRouter
    private let engine: any GlanceEngineProtocol

    private var requestToken = UUID()
    private var fallbackWorkItem: DispatchWorkItem?

    var previewSession: AVCaptureSession? {
#if targetEnvironment(simulator)
        nil
#else
        cameraManager.session
#endif
    }

    init() {
        let cameraManager = CameraSessionManager()
        let speechOutput = SpeechOutput()

        self.cameraManager = cameraManager
        self.frameCapture = FrameCapture(cameraSessionManager: cameraManager)
        self.speechInput = SpeechInput()
        self.intentRouter = IntentRouter()
        self.engine = GlanceEngine(
            modelClient: StubGemmaModelClient(simulatedDelay: 1.8),
            voiceOutput: speechOutput
        )
    }

    func start() {
#if !targetEnvironment(simulator)
        cameraManager.start()
#endif
    }

    func stop() {
        cancelRequest()
        // iOS interrupts the session while the app is backgrounded and
        // resumes it when the app becomes active again.
    }

    func performRequest(
        reusing previousFrame: CapturedFrame?,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        cancelRequest()

        let token = UUID()
        requestToken = token

        speechInput.requestPermission { [weak self] isAuthorized in
            guard let self, self.requestToken == token else { return }

            guard isAuthorized else {
                self.process(
                    query: previousFrame == nil ? "read this" : "What else can you tell me?",
                    previousFrame: previousFrame,
                    token: token,
                    onProcessing: onProcessing,
                    completion: completion
                )
                return
            }

            self.beginListening(
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
        }
    }

    func cancelRequest() {
        requestToken = UUID()
        fallbackWorkItem?.cancel()
        fallbackWorkItem = nil
        speechInput.stopListening()
    }

    private func beginListening(
        previousFrame: CapturedFrame?,
        token: UUID,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        let fallback = DispatchWorkItem { [weak self] in
            guard let self, self.requestToken == token else { return }
            self.speechInput.stopListening()
            self.process(
                query: previousFrame == nil ? "read this" : "What else can you tell me?",
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
        }
        fallbackWorkItem = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 8.5, execute: fallback)

        speechInput.startListening { [weak self] transcript in
            guard let self, self.requestToken == token else { return }
            self.fallbackWorkItem?.cancel()
            self.fallbackWorkItem = nil
            self.process(
                query: transcript,
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
        }
    }

    private func process(
        query: String,
        previousFrame: CapturedFrame?,
        token: UUID,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        guard requestToken == token else { return }
        onProcessing()

        if let previousFrame {
            runEngine(
                frame: previousFrame,
                intent: .followUp(question: query),
                token: token,
                completion: completion
            )
            return
        }

        let intent = intentRouter.classify(query: query, hasActiveSession: false)
#if targetEnvironment(simulator)
        guard let frame = MockCapturedFrame.make() else { return }
        runEngine(
            frame: frame,
            intent: intent,
            token: token,
            completion: completion
        )
#else
        frameCapture.captureFrame { [weak self] frame in
            guard let self, self.requestToken == token else { return }
            self.runEngine(
                frame: frame,
                intent: intent,
                token: token,
                completion: completion
            )
        }
#endif
    }

    private func runEngine(
        frame: CapturedFrame,
        intent: QueryIntent,
        token: UUID,
        completion: @escaping AnswerHandler
    ) {
        engine.handle(frame: frame, intent: intent) { [weak self] answer in
            Task { @MainActor in
                guard let self, self.requestToken == token else { return }
                completion(frame, answer)
            }
        }
    }
}
