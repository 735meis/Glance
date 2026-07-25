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
    typealias GuidanceUpdateHandler = @MainActor (ModelAnswer) -> Void
    typealias AnswerHandler = @MainActor (
        CapturedFrame,
        QueryIntent,
        ModelAnswer,
        Bool
    ) -> Void

    private enum ActiveSession {
        case visionGuidance
        case mapNavigation
    }

    private let cameraManager: CameraSessionManager
    private let frameCapture: FrameCapture
    private let speechInput: SpeechInput
    private let intentRouter: IntentRouter
    private let engine: any GlanceEngineProtocol
    private let guidanceSession: any GuidanceSessionProviding
    private let mapNavigator: any MapNavigating

    private var requestToken = UUID()
    private var fallbackWorkItem: DispatchWorkItem?
    private var activeSession: ActiveSession?
    private var guidanceUpdateHandler: GuidanceUpdateHandler?

    var previewSession: AVCaptureSession? {
#if targetEnvironment(simulator)
        nil
#else
        cameraManager.session
#endif
    }

    init() {
        let cameraManager = CameraSessionManager()
        let frameCapture = FrameCapture(cameraSessionManager: cameraManager)

        // Use the real on-device Gemma 3n model when it's findable (bundled or
        // downloaded once to Documents); otherwise fall back to canned answers
        // so the rest of the pipeline still demos end-to-end.
        let baseModelClient: GemmaModelClient
        if let modelPath = ModelLocator.resolveModelPath(),
           let realClient = try? GlanceGemmaModelClient(modelPath: modelPath) {
            baseModelClient = realClient
        } else {
            baseModelClient = StubGemmaModelClient(simulatedDelay: 1.8)
        }
        let modelClient = AppObservingModelClient(base: baseModelClient)
        let baseVoiceOutput = SpeechOutput()
        let voiceOutput = AppObservingVoiceOutput(base: baseVoiceOutput)

#if targetEnvironment(simulator)
        let guidanceCapture: any CaptureProviding = AppMockCaptureProvider()
#else
        let guidanceCapture: any CaptureProviding = frameCapture
#endif

        let guidanceSession = GuidanceSession(
            captureProvider: guidanceCapture,
            modelClient: modelClient,
            voiceOutput: voiceOutput
        )
        let mapNavigator = AppObservingMapNavigator(
            base: MapNavigator(voiceOutput: voiceOutput)
        )

        self.cameraManager = cameraManager
        self.frameCapture = frameCapture
        self.speechInput = SpeechInput()
        self.intentRouter = IntentRouter()
        self.guidanceSession = guidanceSession
        self.mapNavigator = mapNavigator
        self.engine = GlanceEngine(
            modelClient: modelClient,
            voiceOutput: voiceOutput,
            guidanceSession: guidanceSession,
            mapNavigator: mapNavigator
        )

        modelClient.onAnswer = { [weak self] intent, answer in
            Task { @MainActor in
                self?.modelDidAnswer(intent: intent, answer: answer)
            }
        }
        voiceOutput.onSpeak = { [weak self] text in
            Task { @MainActor in
                self?.voiceOutputDidSpeak(text)
            }
        }
        mapNavigator.onResult = { [weak self] result in
            Task { @MainActor in
                self?.mapNavigationDidResolve(result)
            }
        }
    }

    func start() {
#if !targetEnvironment(simulator)
        cameraManager.start()
#endif
    }

    func stop() {
        cancelRequest()
        stopGuidance()
        // iOS interrupts the camera session while the app is backgrounded.
    }

    func performRequest(
        reusing previousFrame: CapturedFrame?,
        onProcessing: @escaping ProcessingHandler,
        onGuidanceUpdate: @escaping GuidanceUpdateHandler,
        completion: @escaping AnswerHandler
    ) {
        cancelRequest()

        let token = UUID()
        requestToken = token
        guidanceUpdateHandler = onGuidanceUpdate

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

    func stopGuidance() {
        switch activeSession {
        case .visionGuidance:
            guidanceSession.stopGuidance()
        case .mapNavigation:
            mapNavigator.stopNavigation()
        case nil:
            break
        }

        activeSession = nil
        guidanceUpdateHandler = nil
        cancelRequest()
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

        let intent = intentRouter.classify(
            query: query,
            hasActiveSession: previousFrame != nil
        )

        if case .followUp = intent, let previousFrame {
            runEngine(
                frame: previousFrame,
                intent: intent,
                token: token,
                completion: completion
            )
            return
        }

        switch intent {
        case .guideTo, .navigateTo:
            guard let frame = previousFrame ?? MockCapturedFrame.make() else { return }
            runEngine(
                frame: frame,
                intent: intent,
                token: token,
                completion: completion
            )
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene:
            captureAndRun(
                intent: intent,
                token: token,
                completion: completion
            )
        }
    }

    private func captureAndRun(
        intent: QueryIntent,
        token: UUID,
        completion: @escaping AnswerHandler
    ) {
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
        switch intent {
        case .guideTo:
            activeSession = .visionGuidance
        case .navigateTo:
            activeSession = .mapNavigation
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene:
            activeSession = nil
        }

        engine.handle(frame: frame, intent: intent) { [weak self] answer in
            Task { @MainActor in
                guard let self, self.requestToken == token else { return }
                completion(
                    frame,
                    intent,
                    answer,
                    self.activeSession != nil
                )
            }
        }
    }

    private func modelDidAnswer(intent: QueryIntent, answer: ModelAnswer) {
        guard case .guideTo = intent, activeSession == .visionGuidance else { return }
        guidanceUpdateHandler?(answer)

        if answer.isFinal {
            activeSession = nil
            guidanceUpdateHandler = nil
        }
    }

    private func voiceOutputDidSpeak(_ text: String) {
        guard activeSession == .mapNavigation else { return }
        guidanceUpdateHandler?(
            ModelAnswer(
                spokenText: text,
                displayText: text,
                isFinal: false
            )
        )
    }

    private func mapNavigationDidResolve(_ result: Result<Void, Error>) {
        guard case .failure = result else { return }
        activeSession = nil
    }
}

private final class AppObservingModelClient: GemmaModelClient {
    private let base: any GemmaModelClient
    var onAnswer: ((QueryIntent, ModelAnswer) -> Void)?

    init(base: any GemmaModelClient) {
        self.base = base
    }

    func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        base.answer(frame: frame, intent: intent) { [weak self] result in
            if case let .success(answer) = result {
                self?.onAnswer?(intent, answer)
            }
            completion(result)
        }
    }
}

private final class AppObservingVoiceOutput: VoiceOutputProviding {
    private let base: any VoiceOutputProviding
    var onSpeak: ((String) -> Void)?

    init(base: any VoiceOutputProviding) {
        self.base = base
    }

    func speak(_ text: String) {
        onSpeak?(text)
        base.speak(text)
    }

    func stop() {
        base.stop()
    }
}

private final class AppObservingMapNavigator: MapNavigating {
    private let base: any MapNavigating
    var onResult: ((Result<Void, Error>) -> Void)?

    init(base: any MapNavigating) {
        self.base = base
    }

    func startNavigation(
        to destination: String,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        base.startNavigation(to: destination) { [weak self] result in
            self?.onResult?(result)
            completion(result)
        }
    }

    func stopNavigation() {
        base.stopNavigation()
    }
}

private final class AppMockCaptureProvider: CaptureProviding {
    private(set) var lastFrame: CapturedFrame?

    func captureFrame(completion: @escaping (CapturedFrame) -> Void) {
        guard let frame = MockCapturedFrame.make() else { return }
        lastFrame = frame
        completion(frame)
    }
}
