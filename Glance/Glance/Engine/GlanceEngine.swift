import Foundation

/// Orchestrator: capture -> Gemma model -> speech out, plus the two
/// Phase 2 side channels that skip or extend that path (navigateTo skips
/// the model entirely; guideTo hands off to a looping GuidanceSession).
final class GlanceEngine: GlanceEngineProtocol {
    private let modelClient: GemmaModelClient
    private let voiceOutput: VoiceOutputProviding
    private let guidanceSession: GuidanceSessionProviding
    private let mapNavigator: MapNavigating

    /// `guidanceSession`/`mapNavigator` default to graceful "not set up
    /// yet" stand-ins so existing callers (e.g. GlanceRuntime) keep
    /// compiling unchanged until they're ready to wire in real
    /// Navigation/ instances — see UnavailableGuidanceSession/
    /// UnavailableMapNavigator below.
    init(
        modelClient: GemmaModelClient,
        voiceOutput: VoiceOutputProviding,
        guidanceSession: GuidanceSessionProviding? = nil,
        mapNavigator: MapNavigating? = nil
    ) {
        self.modelClient = modelClient
        self.voiceOutput = voiceOutput
        self.guidanceSession = guidanceSession ?? UnavailableGuidanceSession(voiceOutput: voiceOutput)
        self.mapNavigator = mapNavigator ?? UnavailableMapNavigator()
    }

    func handle(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (ModelAnswer) -> Void
    ) {
        switch intent {
        case .navigateTo(let destination):
            handleNavigate(to: destination, completion: completion)
        case .guideTo(let hint):
            handleGuide(hint: hint, completion: completion)
        case .readText, .identifyObject, .checkStatus, .followUp, .describeScene:
            handleModelIntent(frame: frame, intent: intent, completion: completion)
        }
    }

    private func handleModelIntent(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (ModelAnswer) -> Void
    ) {
        modelClient.answer(frame: frame, intent: intent) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let answer):
                self.voiceOutput.speak(answer.spokenText)
                completion(answer)
            case .failure(let error):
                let spokenMessage = (
                    error as? UserPresentableGlanceError
                )?.spokenMessage ?? "Sorry, I couldn't process that."
                let fallback = ModelAnswer(
                    spokenText: spokenMessage,
                    displayText: "Error: \(error.localizedDescription)"
                )
                self.voiceOutput.speak(fallback.spokenText)
                completion(fallback)
            }
        }
    }

    /// MapNavigator owns the actual turn-by-turn narration once a route is
    /// found (it has its own VoiceOutputProviding), so this only speaks on
    /// failure — avoids a confirmation utterance colliding with the first
    /// turn-by-turn step.
    private func handleNavigate(to destination: String, completion: @escaping (ModelAnswer) -> Void) {
        mapNavigator.startNavigation(to: destination) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                completion(ModelAnswer(
                    spokenText: "Navigating to \(destination).",
                    displayText: "Navigating to \(destination)."
                ))
            case .failure(let error):
                let message = "Sorry, I couldn't find directions to \(destination)."
                self.voiceOutput.speak(message)
                completion(ModelAnswer(
                    spokenText: message,
                    displayText: "Navigation error: \(error.localizedDescription)"
                ))
            }
        }
    }

    /// GuidanceSession speaks its own repeated nudges independently; this
    /// only speaks the initial acknowledgment and returns immediately
    /// (isFinal: false signals "session started, more updates to come").
    private func handleGuide(hint: String, completion: @escaping (ModelAnswer) -> Void) {
        let answer = ModelAnswer(
            spokenText: "Guiding you to the \(hint).",
            displayText: "Guiding you to the \(hint).",
            isFinal: false
        )
        voiceOutput.speak(answer.spokenText)
        guidanceSession.startGuidance(hint: hint)
        completion(answer)
    }
}

private struct UnavailableMapNavigator: MapNavigating {
    func startNavigation(to destination: String, completion: @escaping (Result<Void, Error>) -> Void) {
        completion(.failure(NavigationUnavailableError()))
    }

    func stopNavigation() {}
}

private final class UnavailableGuidanceSession: GuidanceSessionProviding {
    private let voiceOutput: VoiceOutputProviding

    init(voiceOutput: VoiceOutputProviding) {
        self.voiceOutput = voiceOutput
    }

    func startGuidance(hint: String) {
        voiceOutput.speak("Guided navigation isn't set up yet.")
    }

    func stopGuidance() {}
}

private struct NavigationUnavailableError: LocalizedError {
    var errorDescription: String? { "Navigation isn't set up yet." }
}
