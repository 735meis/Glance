import Foundation

/// Orchestrator: capture -> Gemma model -> speech out.
/// Does no inference itself; the seam to Sanjay's half is the single
/// `GemmaModelClient.answer` call below.
final class GlanceEngine: GlanceEngineProtocol {
    private let modelClient: GemmaModelClient
    private let voiceOutput: VoiceOutputProviding

    init(modelClient: GemmaModelClient, voiceOutput: VoiceOutputProviding) {
        self.modelClient = modelClient
        self.voiceOutput = voiceOutput
    }

    func handle(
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
                let fallback = ModelAnswer(
                    spokenText: "Sorry, I couldn't process that.",
                    displayText: "Error: \(error.localizedDescription)"
                )
                self.voiceOutput.speak(fallback.spokenText)
                completion(fallback)
            }
        }
    }
}
