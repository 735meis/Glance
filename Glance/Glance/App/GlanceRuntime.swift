//
//  GlanceRuntime.swift
//  Glance
//
//  App-level composition and foreground interaction coordination.
//

import AVFoundation
import Combine
import Foundation

enum GlanceVoiceEvent {
    case listening
    case followUpListening
    case followUp(query: String)
    case followUpTimedOut
    case ask(query: String?)
    case newScan
    case stopGuidance
    case stopped
}

@MainActor
final class GlanceRuntime: ObservableObject {
    typealias ProcessingHandler = @MainActor () -> Void
    typealias GuidanceUpdateHandler = @MainActor (ModelAnswer) -> Void
    typealias AnswerHandler = @MainActor (
        CapturedFrame?,
        QueryIntent,
        ModelAnswer,
        Bool
    ) -> Void
    typealias VoiceEventHandler = @MainActor (GlanceVoiceEvent) -> Void

    private enum ActiveSession {
        case visionGuidance
        case mapNavigation
    }

    private enum ListenerMode {
        case inactive
        case passive
        case focused
        case followUp
    }

    private let cameraManager: CameraSessionManager
    private let frameCapture: FrameCapture
    private let speechInput: SpeechInput
    private let speechOutput: SpeechOutput
    private let intentRouter: IntentRouter
    private let modelClient: AppObservingModelClient
    private let engine: any GlanceEngineProtocol
    private let guidanceSession: any GuidanceSessionProviding
    private let mapNavigator: any MapNavigating
    let navigationManager: NavigationManager

    private var requestToken = UUID()
    private var activeSession: ActiveSession?
    private var guidanceUpdateHandler: GuidanceUpdateHandler?
    private var voiceEventHandler: VoiceEventHandler?
    private var listenerMode: ListenerMode = .inactive
    private var thinkingTask: Task<Void, Never>?
    private var followUpTimer: Task<Void, Never>?
    private var pendingFollowUpAnswerText: String?
    private var isAppActive = false
    private var isRequestProcessing = false
    private var isVoicePermissionRequestInFlight = false
    private var hasVoicePermission = false
    private var hasSpokenOnboarding = false
    private var isHandlingVoiceCommand = false
    private var didInterruptSpeech = false
    private var interruptedSpeech: String?
    private let backendSetupNotice: String?

    @Published private(set) var selectedVoiceName: String
    @Published private(set) var activeNavigationDestination: String?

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

        let baseModelClient: GemmaModelClient
        let backendSetupNotice: String?
        do {
            let configuration = try GeminiAPIConfiguration.fromBundle()
            baseModelClient = GeminiAPIModelClient(configuration: configuration)
            backendSetupNotice = nil
        } catch let error as UserPresentableGlanceError {
            baseModelClient = UnavailableAppModelClient(
                message: error.spokenMessage
            )
            backendSetupNotice = error.spokenMessage
        } catch {
            let message = "Gemini is not configured. Add the API key and rebuild Glance."
            baseModelClient = UnavailableAppModelClient(message: message)
            backendSetupNotice = message
        }

        let modelClient = AppObservingModelClient(base: baseModelClient)
        let speechOutput = SpeechOutput()
        let voiceOutput = AppObservingVoiceOutput(base: speechOutput)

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
        let navigationManager = NavigationManager(voiceOutput: voiceOutput)
        let mapNavigator = AppObservingMapNavigator(base: navigationManager)

        self.cameraManager = cameraManager
        self.frameCapture = frameCapture
        self.speechInput = SpeechInput()
        self.speechOutput = speechOutput
        self.backendSetupNotice = backendSetupNotice
        self.selectedVoiceName = speechOutput.selectedVoiceName
        self.intentRouter = IntentRouter()
        self.modelClient = modelClient
        self.guidanceSession = guidanceSession
        self.navigationManager = navigationManager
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
        speechOutput.onDidFinish = { [weak self] text, completed in
            Task { @MainActor in
                self?.speechDidFinish(text: text, completed: completed)
            }
        }
    }

    func registerVoiceControl(handler: @escaping VoiceEventHandler) {
        voiceEventHandler = handler
        beginVoiceControlIfPossible()
    }

    func start() {
        isAppActive = true
#if !targetEnvironment(simulator)
        cameraManager.start()
#endif
        beginVoiceControlIfPossible()
    }

    func stop() {
        isAppActive = false
        cancelFollowUpTimer()
        pendingFollowUpAnswerText = nil
        stopThinkingAnnouncements()
        speechInput.deactivateAudioSession()
        cancelRequest(restartVoiceControl: false)
        endActiveSession()
        speechOutput.stop()
    }

    func performRequest(
        query providedQuery: String?,
        reusing previousFrame: CapturedFrame?,
        onProcessing: @escaping ProcessingHandler,
        onGuidanceUpdate: @escaping GuidanceUpdateHandler,
        completion: @escaping AnswerHandler
    ) {
        speechOutput.stop()
        cancelRequest(restartVoiceControl: false)

        let token = UUID()
        requestToken = token
        guidanceUpdateHandler = onGuidanceUpdate

        if let providedQuery {
            let trimmedSpeech = providedQuery
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmedSpeech.count > 2 else {
                closeFocusedQuestionWindow()
                return
            }
            process(
                query: trimmedSpeech,
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
            return
        }

        guard hasVoicePermission else {
            process(
                query: previousFrame == nil ? "read this" : "What else can you tell me?",
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
            return
        }

        beginFocusedQuestion(
            previousFrame: previousFrame,
            token: token,
            onProcessing: onProcessing,
            completion: completion
        )
    }

    func cancelRequest() {
        cancelRequest(restartVoiceControl: true)
    }

    func stopGuidance() {
        endActiveSession()
        guidanceUpdateHandler = nil
        cancelRequest(restartVoiceControl: true)
    }

    func selectNextVoice() {
        selectedVoiceName = speechOutput.selectNextVoice()
        speechOutput.speak("Voice changed to \(selectedVoiceName).")
    }

    private func beginVoiceControlIfPossible() {
        guard
            isAppActive,
            voiceEventHandler != nil,
            !isVoicePermissionRequestInFlight
        else { return }

        if hasVoicePermission {
            speakOnboardingOrMonitor()
            return
        }

        isVoicePermissionRequestInFlight = true
        speechInput.requestPermission { [weak self] isAuthorized in
            guard let self else { return }
            self.isVoicePermissionRequestInFlight = false
            self.hasVoicePermission = isAuthorized
            self.speakOnboardingOrMonitor()
        }
    }

    private func speakOnboardingOrMonitor() {
        guard isAppActive else { return }

        guard !hasSpokenOnboarding else {
            startPassiveListening()
            return
        }

        hasSpokenOnboarding = true
        var instructions = """
        Glance is listening while this app is open. \
        Ask a question at any time, or tap anywhere on the screen. \
        Say stop whenever you want Glance to stop. \
        Say navigation followed by a destination for walking directions.
        """
        if let backendSetupNotice {
            instructions += " \(backendSetupNotice)"
        }
        speechOutput.speak(instructions) { [weak self] completed in
            Task { @MainActor in
                if completed {
                    self?.startPassiveListening()
                }
            }
        }
    }

    private func beginFocusedQuestion(
        previousFrame: CapturedFrame?,
        token: UUID,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        listenerMode = .focused
        speechInput.startListening(
            maximumDuration: 12,
            silenceDuration: 1.15,
            minimumTrimmedCharacterCount: 3,
            onPartialResult: { [weak self] transcript in
                guard let self, self.requestToken == token else { return }
                if VoiceCommandParser.parse(transcript) == .stop {
                    self.handleGlobalStop()
                }
            },
            completion: { [weak self] transcript in
                guard
                    let self,
                    self.requestToken == token,
                    self.listenerMode == .focused
                else { return }

                self.listenerMode = .inactive

                guard let transcript else {
                    self.closeFocusedQuestionWindow()
                    return
                }
                let trimmedSpeech = transcript
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmedSpeech.count > 2 else {
                    self.closeFocusedQuestionWindow()
                    return
                }

                switch VoiceCommandParser.parse(trimmedSpeech) {
                case .stop:
                    self.handleGlobalStop()
                case .continueSpeaking:
                    self.resumeInterruptedSpeech()
                case let .navigation(destination):
                    if let destination {
                        self.process(
                            query: "directions to \(destination)",
                            previousFrame: previousFrame,
                            token: token,
                            onProcessing: onProcessing,
                            completion: completion
                        )
                    } else {
                        self.askForNavigationDestination()
                    }
                case let .wake(query):
                    if let query {
                        self.handleFocusedCommand(
                            query,
                            previousFrame: previousFrame,
                            token: token,
                            onProcessing: onProcessing,
                            completion: completion
                        )
                    } else {
                        self.beginFocusedQuestion(
                            previousFrame: previousFrame,
                            token: token,
                            onProcessing: onProcessing,
                            completion: completion
                        )
                    }
                case .newScan:
                    self.voiceEventHandler?(.newScan)
                case .askFollowUp:
                    self.dispatchVoiceQuestion(nil)
                case .stopGuidance:
                    self.voiceEventHandler?(.stopGuidance)
                case .nextVoice:
                    self.selectNextVoice()
                case .none:
                    self.process(
                        query: trimmedSpeech,
                        previousFrame: previousFrame,
                        token: token,
                        onProcessing: onProcessing,
                        completion: completion
                    )
                }
            }
        )
    }

    private func process(
        query: String,
        previousFrame: CapturedFrame?,
        token: UUID,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        guard requestToken == token else { return }
        let trimmedSpeech = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedSpeech.count > 2 else {
            closeFocusedQuestionWindow()
            return
        }

        let intent = intentRouter.classify(
            query: trimmedSpeech,
            hasActiveSession: previousFrame != nil
        )

        onProcessing()
        isRequestProcessing = true

        switch intent {
        case .navigateTo:
            speechOutput.speak("Finding directions.")
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene, .guideTo:
            startThinkingAnnouncements()
        }
        startPassiveListening()

        if case let .navigateTo(destination) = intent {
            startMapNavigation(
                to: destination,
                intent: intent,
                token: token,
                completion: completion
            )
            return
        }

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
        case .guideTo:
            guard let frame = previousFrame ?? MockCapturedFrame.make() else {
                finishFailedCapture()
                return
            }
            runEngine(
                frame: frame,
                intent: intent,
                token: token,
                completion: completion
            )
        case .navigateTo:
            // Handled above without touching capture, vision, or the model.
            break
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene:
            captureAndRun(
                intent: intent,
                token: token,
                completion: completion
            )
        }
    }

    /// Geographic navigation is a separate MapKit/Core Location path.
    /// It completes with no frame so camera capture, Vision, and Gemini
    /// are absent from this branch by construction.
    private func startMapNavigation(
        to destination: String,
        intent: QueryIntent,
        token: UUID,
        completion: @escaping AnswerHandler
    ) {
        guard requestToken == token else {
            isRequestProcessing = false
            stopThinkingAnnouncements()
            return
        }

        // Stop any prior vision-guidance capture loop before activating
        // geographic navigation.
        endActiveSession()
        activeSession = .mapNavigation
        activeNavigationDestination = destination
#if !targetEnvironment(simulator)
        cameraManager.stop()
#endif
        mapNavigator.startNavigation(to: destination) { [weak self] result in
            Task { @MainActor in
                guard let self, self.requestToken == token else { return }
                self.isRequestProcessing = false
                self.stopThinkingAnnouncements()

                switch result {
                case .success:
                    completion(
                        nil,
                        intent,
                        ModelAnswer(
                            spokenText: "Apple Maps navigation is active.",
                            displayText: "Apple Maps navigation is active.",
                            isFinal: false
                        ),
                        true
                    )
                case let .failure(error):
                    self.activeSession = nil
                    self.activeNavigationDestination = nil
#if !targetEnvironment(simulator)
                    if self.isAppActive {
                        self.cameraManager.start()
                    }
#endif
                    let message = (error as? LocalizedError)?.errorDescription
                        ?? "Apple Maps could not calculate that route."
                    completion(
                        nil,
                        intent,
                        ModelAnswer(
                            spokenText: message,
                            displayText: message
                        ),
                        false
                    )
                }
            }
        }
    }

    private func captureAndRun(
        intent: QueryIntent,
        token: UUID,
        completion: @escaping AnswerHandler
    ) {
#if targetEnvironment(simulator)
        guard let frame = MockCapturedFrame.make() else {
            finishFailedCapture()
            return
        }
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
                self.isRequestProcessing = false
                self.stopThinkingAnnouncements()
                completion(
                    frame,
                    intent,
                    answer,
                    self.activeSession != nil
                )
            }
        }
    }

    private func startThinkingAnnouncements() {
        stopThinkingAnnouncements()
        isRequestProcessing = true

        thinkingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isRequestProcessing else { return }
                self.speechOutput.speak("Thinking")
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func stopThinkingAnnouncements() {
        isRequestProcessing = false
        thinkingTask?.cancel()
        thinkingTask = nil
    }

    private func startPassiveListening() {
        guard
            isAppActive,
            hasVoicePermission,
            voiceEventHandler != nil,
            listenerMode == .inactive,
            !isHandlingVoiceCommand
        else { return }

        speechInput.stopListening()
        listenerMode = .passive

        speechInput.startListening(
            maximumDuration: 55,
            silenceDuration: 1,
            commitAfterSilence: true,
            minimumTrimmedCharacterCount: 3,
            onPartialResult: { [weak self] transcript in
                self?.handlePassivePartial(transcript)
            },
            completion: { [weak self] transcript in
                self?.handlePassiveCompletion(transcript)
            }
        )
    }

    private func handlePassivePartial(_ transcript: String) {
        guard listenerMode == .passive, !isHandlingVoiceCommand else { return }

        let command = VoiceCommandParser.parse(transcript)
        if command == .stop {
            speechInput.stopListening()
            listenerMode = .inactive
            handleGlobalStop()
            return
        }

        if speechOutput.isSpeaking {
            guard !looksLikeCurrentSpokenOutput(transcript) else { return }

            // Only treat speech during TTS as a barge-in once it contains
            // enough substance to distinguish a person from an echo fragment.
            guard VoiceCommandParser.normalize(transcript).count >= 3 else {
                return
            }

            let currentText = speechOutput.currentText
            if currentText != "Thinking" {
                interruptedSpeech = currentText
            }
            didInterruptSpeech = true
            speechOutput.stop()
        }

        // Fire directly from partial recognition instead of waiting for a
        // silence/final-result callback. stopListening() invalidates the
        // recognition session and flushes its transcription, so subsequent
        // partial callbacks cannot dispatch the same wake phrase twice.
        if case let .wake(query) = command {
            speechInput.stopListening()
            listenerMode = .inactive
            if let query {
                handleSpokenCommand(query)
            } else {
                dispatchVoiceQuestion(nil)
            }
        }
    }

    private func handlePassiveCompletion(_ transcript: String?) {
        guard listenerMode == .passive else { return }
        listenerMode = .inactive

        guard let transcript else {
            schedulePassiveRestart()
            return
        }
        let trimmedSpeech = transcript
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedSpeech.count > 2 else {
            schedulePassiveRestart()
            return
        }

        if didInterruptSpeech, VoiceCommandParser.isLikelyMistake(trimmedSpeech) {
            didInterruptSpeech = false
            speechOutput.speak("Say continue to keep going.") { [weak self] completed in
                Task { @MainActor in
                    if completed {
                        self?.startPassiveListening()
                    }
                }
            }
            return
        }

        didInterruptSpeech = false
        handleSpokenCommand(trimmedSpeech)
    }

    private func handleSpokenCommand(_ transcript: String) {
        switch VoiceCommandParser.parse(transcript) {
        case .stop:
            handleGlobalStop()
        case .continueSpeaking:
            resumeInterruptedSpeech()
        case let .navigation(destination):
            if let destination {
                dispatchVoiceQuestion("directions to \(destination)")
            } else {
                askForNavigationDestination()
            }
        case .newScan:
            dispatchInterfaceAction(.newScan)
        case .askFollowUp:
            dispatchVoiceQuestion(nil)
        case .stopGuidance:
            dispatchInterfaceAction(.stopGuidance)
        case .nextVoice:
            selectNextVoice()
        case let .wake(nestedQuery):
            if let nestedQuery {
                handleSpokenCommand(nestedQuery)
            } else {
                dispatchVoiceQuestion(nil)
            }
        case .none:
            dispatchVoiceQuestion(transcript)
        }
    }

    private func handleFocusedCommand(
        _ query: String,
        previousFrame: CapturedFrame?,
        token: UUID,
        onProcessing: @escaping ProcessingHandler,
        completion: @escaping AnswerHandler
    ) {
        switch VoiceCommandParser.parse(query) {
        case .stop:
            handleGlobalStop()
        case .continueSpeaking:
            resumeInterruptedSpeech()
        case let .navigation(destination):
            if let destination {
                process(
                    query: "directions to \(destination)",
                    previousFrame: previousFrame,
                    token: token,
                    onProcessing: onProcessing,
                    completion: completion
                )
            } else {
                askForNavigationDestination()
            }
        case .newScan:
            dispatchInterfaceAction(.newScan)
        case .askFollowUp:
            dispatchVoiceQuestion(nil)
        case .stopGuidance:
            dispatchInterfaceAction(.stopGuidance)
        case .nextVoice:
            selectNextVoice()
        case let .wake(nestedQuery):
            if let nestedQuery {
                handleFocusedCommand(
                    nestedQuery,
                    previousFrame: previousFrame,
                    token: token,
                    onProcessing: onProcessing,
                    completion: completion
                )
            } else {
                beginFocusedQuestion(
                    previousFrame: previousFrame,
                    token: token,
                    onProcessing: onProcessing,
                    completion: completion
                )
            }
        case .none:
            process(
                query: query,
                previousFrame: previousFrame,
                token: token,
                onProcessing: onProcessing,
                completion: completion
            )
        }
    }

    private func dispatchInterfaceAction(_ event: GlanceVoiceEvent) {
        isHandlingVoiceCommand = true
        speechInput.stopListening()
        listenerMode = .inactive
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()
        speechOutput.stop()
        requestToken = UUID()
        isHandlingVoiceCommand = false
        voiceEventHandler?(event)
        schedulePassiveRestart()
    }

    private func dispatchVoiceQuestion(_ query: String?) {
        isHandlingVoiceCommand = true
        speechInput.stopListening()
        listenerMode = .inactive
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()
        endActiveSession()
        speechOutput.stop()
        requestToken = UUID()
        voiceEventHandler?(.ask(query: query))
        isHandlingVoiceCommand = false
    }

    private func askForNavigationDestination() {
        isHandlingVoiceCommand = true
        speechInput.stopListening()
        listenerMode = .inactive
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()
        endActiveSession()
        speechOutput.stop()
        voiceEventHandler?(.listening)

        speechOutput.speak("Where would you like to go?") { [weak self] completed in
            Task { @MainActor in
                guard let self else { return }
                self.isHandlingVoiceCommand = false
                if completed {
                    self.listenForNavigationDestination()
                } else {
                    self.startPassiveListening()
                }
            }
        }
    }

    private func listenForNavigationDestination() {
        guard isAppActive, hasVoicePermission else { return }
        isHandlingVoiceCommand = false
        listenerMode = .focused

        speechInput.startListening(
            maximumDuration: 12,
            silenceDuration: 1.15,
            minimumTrimmedCharacterCount: 3,
            onPartialResult: { [weak self] transcript in
                if VoiceCommandParser.parse(transcript) == .stop {
                    self?.handleGlobalStop()
                }
            },
            completion: { [weak self] transcript in
                guard let self, self.listenerMode == .focused else { return }
                self.listenerMode = .inactive

                guard let transcript else {
                    self.speechOutput.speak("I didn't hear a destination.") { [weak self] completed in
                        Task { @MainActor in
                            guard let self else { return }
                            self.voiceEventHandler?(.stopped)
                            if completed {
                                self.startPassiveListening()
                            }
                        }
                    }
                    return
                }
                let trimmedSpeech = transcript
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmedSpeech.count > 2 else {
                    self.voiceEventHandler?(.stopped)
                    self.schedulePassiveRestart()
                    return
                }

                if VoiceCommandParser.parse(trimmedSpeech) == .stop {
                    self.handleGlobalStop()
                } else {
                    self.dispatchVoiceQuestion("directions to \(trimmedSpeech)")
                }
            }
        )
    }

    private func handleGlobalStop() {
        guard !isHandlingVoiceCommand else { return }
        isHandlingVoiceCommand = true

        if let current = speechOutput.currentText, current != "Thinking" {
            interruptedSpeech = current
        }

        speechInput.stopListening()
        listenerMode = .inactive
        speechOutput.stop()
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()
        endActiveSession()
        requestToken = UUID()
        guidanceUpdateHandler = nil
        voiceEventHandler?(.stopped)

        speechOutput.speak(
            "Stopped. If that was a mistake, say continue to keep going."
        ) { [weak self] completed in
            Task { @MainActor in
                guard let self else { return }
                self.isHandlingVoiceCommand = false
                if completed {
                    self.startPassiveListening()
                }
            }
        }
    }

    private func resumeInterruptedSpeech() {
        didInterruptSpeech = false
        guard let interruptedSpeech else {
            speechOutput.speak("Ready. Say Hey Glance when you need me.") { [weak self] completed in
                Task { @MainActor in
                    if completed {
                        self?.startPassiveListening()
                    }
                }
            }
            return
        }

        self.interruptedSpeech = nil
        startPassiveListening()
        speechOutput.speak(interruptedSpeech)
    }

    private func looksLikeCurrentSpokenOutput(_ transcript: String) -> Bool {
        guard let currentText = speechOutput.currentText else { return false }
        let heard = VoiceCommandParser.normalize(transcript)
        let spoken = VoiceCommandParser.normalize(currentText)
        guard !heard.isEmpty, !spoken.isEmpty else { return false }
        return spoken.hasPrefix(heard) || heard.hasPrefix(spoken)
    }

    private func beginFollowUpWindow() {
        guard
            isAppActive,
            hasVoicePermission,
            voiceEventHandler != nil
        else {
            voiceEventHandler?(.followUpTimedOut)
            return
        }

        cancelFollowUpTimer()

        // Flush the answer and prior question completely. startListening
        // creates a brand-new request and audio-engine tap after this reset.
        speechInput.resetRecognitionBuffers()
        listenerMode = .inactive
        listenerMode = .followUp
        voiceEventHandler?(.followUpListening)

        followUpTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.followUpDidTimeout()
        }

        speechInput.startListening(
            maximumDuration: 5,
            silenceDuration: 1,
            commitAfterSilence: true,
            minimumTrimmedCharacterCount: 3,
            onPartialResult: { [weak self] transcript in
                guard let self, self.listenerMode == .followUp else { return }
                let trimmedSpeech = transcript
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmedSpeech.count > 2 else { return }

                self.cancelFollowUpTimer()
                if VoiceCommandParser.parse(trimmedSpeech) == .stop {
                    self.handleGlobalStop()
                }
            },
            completion: { [weak self] transcript in
                guard let self, self.listenerMode == .followUp else { return }
                self.cancelFollowUpTimer()

                guard let transcript else {
                    self.followUpDidTimeout()
                    return
                }
                let trimmedSpeech = transcript
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmedSpeech.count > 2 else {
                    self.followUpDidTimeout()
                    return
                }

                self.listenerMode = .inactive
                self.dispatchFollowUpQuestion(trimmedSpeech)
            }
        )
    }

    private func dispatchFollowUpQuestion(_ query: String) {
        let trimmedSpeech = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedSpeech.count > 2 else {
            followUpDidTimeout()
            return
        }

        isHandlingVoiceCommand = true
        cancelFollowUpTimer()
        speechInput.resetRecognitionBuffers()
        listenerMode = .inactive
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()
        speechOutput.stop()
        requestToken = UUID()
        voiceEventHandler?(.followUp(query: trimmedSpeech))
        isHandlingVoiceCommand = false
    }

    private func followUpDidTimeout() {
        guard listenerMode == .followUp else { return }

        cancelFollowUpTimer()
        speechInput.resetRecognitionBuffers()
        listenerMode = .inactive
        pendingFollowUpAnswerText = nil
        voiceEventHandler?(.followUpTimedOut)
        schedulePassiveRestart()
    }

    private func closeFocusedQuestionWindow() {
        cancelFollowUpTimer()
        speechInput.resetRecognitionBuffers()
        listenerMode = .inactive
        voiceEventHandler?(.followUpTimedOut)
        schedulePassiveRestart()
    }

    private func cancelFollowUpTimer() {
        followUpTimer?.cancel()
        followUpTimer = nil
    }

    private func normalizedSpeech(_ text: String) -> String {
        VoiceCommandParser.normalize(text)
    }

    private func speechDidFinish(text: String, completed: Bool) {
        guard completed else { return }

        // A passive recognition session that overlapped TTS may contain the
        // app's own voice. Discard that session before it can commit a
        // transcript and begin a fresh wake-only session once Glance is idle.
        if listenerMode == .passive, !didInterruptSpeech {
            speechInput.stopListening()
            listenerMode = .inactive
        }

        guard !isHandlingVoiceCommand else { return }
        if let pendingFollowUpAnswerText,
           normalizedSpeech(text) == normalizedSpeech(pendingFollowUpAnswerText) {
            self.pendingFollowUpAnswerText = nil
            beginFollowUpWindow()
            return
        }
        schedulePassiveRestart()
    }

    private func schedulePassiveRestart() {
        guard isAppActive else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.startPassiveListening()
        }
    }

    private func cancelRequest(restartVoiceControl: Bool) {
        requestToken = UUID()
        cancelFollowUpTimer()
        pendingFollowUpAnswerText = nil
        speechInput.stopListening()
        listenerMode = .inactive
        stopThinkingAnnouncements()
        modelClient.cancelPendingAnswers()

        if restartVoiceControl {
            schedulePassiveRestart()
        }
    }

    private func endActiveSession() {
        let wasMapNavigation = activeSession == .mapNavigation
        switch activeSession {
        case .visionGuidance:
            guidanceSession.stopGuidance()
        case .mapNavigation:
            mapNavigator.stopNavigation()
        case nil:
            break
        }
        activeSession = nil
        activeNavigationDestination = nil
#if !targetEnvironment(simulator)
        if wasMapNavigation, isAppActive {
            cameraManager.start()
        }
#endif
    }

    private func finishFailedCapture() {
        stopThinkingAnnouncements()
        speechOutput.speak("Camera frame unavailable. Try again.")
        voiceEventHandler?(.stopped)
    }

    private func modelDidAnswer(intent: QueryIntent, answer: ModelAnswer) {
        switch intent {
        case .guideTo:
            guard activeSession == .visionGuidance else { return }
            guidanceUpdateHandler?(answer)

            if answer.isFinal {
                activeSession = nil
                guidanceUpdateHandler = nil
            }
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene:
            pendingFollowUpAnswerText = answer.spokenText
        case .navigateTo:
            break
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
        activeNavigationDestination = nil
#if !targetEnvironment(simulator)
        if isAppActive {
            cameraManager.start()
        }
#endif
    }
}

private final class UnavailableAppModelClient: GemmaModelClient {
    private let message: String

    init(message: String) {
        self.message = message
    }

    func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        completion(
            .success(
                ModelAnswer(
                    spokenText: message,
                    displayText: message
                )
            )
        )
    }
}

private final class AppObservingModelClient: GemmaModelClient {
    private let base: any GemmaModelClient
    private var generation = UUID()
    var onAnswer: ((QueryIntent, ModelAnswer) -> Void)?

    init(base: any GemmaModelClient) {
        self.base = base
    }

    func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        let requestGeneration = generation
        base.answer(frame: frame, intent: intent) { [weak self] result in
            guard let self, self.generation == requestGeneration else { return }
            if case let .success(answer) = result {
                self.onAnswer?(intent, answer)
            }
            completion(result)
        }
    }

    func cancelPendingAnswers() {
        generation = UUID()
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
