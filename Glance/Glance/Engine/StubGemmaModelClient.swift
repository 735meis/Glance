import Foundation

/// Fake GemmaModelClient returning canned answers, so the rest of the
/// pipeline (capture -> intent -> engine -> speech) can be built and
/// tested end-to-end before Sanjay's real Gemma 3n integration lands.
/// Swap this out for his implementation as soon as it exists, even partial.
final class StubGemmaModelClient: GemmaModelClient {
    private let simulatedDelay: TimeInterval

    init(simulatedDelay: TimeInterval = 0.5) {
        self.simulatedDelay = simulatedDelay
    }

    func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        let canned = cannedAnswer(for: intent)
        DispatchQueue.main.asyncAfter(deadline: .now() + simulatedDelay) {
            completion(.success(canned))
        }
    }

    private func cannedAnswer(for intent: QueryIntent) -> ModelAnswer {
        switch intent {
        case .readText:
            return ModelAnswer(
                spokenText: "This page reads: the quick brown fox jumps over the lazy dog.",
                displayText: "This page reads: \"The quick brown fox jumps over the lazy dog.\""
            )
        case .identifyObject(let hint):
            return ModelAnswer(
                spokenText: "That looks like the \(hint) on the left.",
                displayText: "Identified: \(hint) (on the left)."
            )
        case .checkStatus(let hint):
            return ModelAnswer(
                spokenText: "The \(hint) says March 2027.",
                displayText: "\(hint.capitalized): March 2027."
            )
        case .followUp(let question):
            return ModelAnswer(
                spokenText: "About your follow-up \"\(question)\": still a $20 bill.",
                displayText: "Follow-up (\(question)): still a $20 bill."
            )
        case .describeScene:
            return ModelAnswer(
                spokenText: "A desk with a laptop is in front of you.",
                displayText: "In front of you: a desk with a laptop."
            )
        case .guideTo(let hint):
            // Stub never reports arrival (isFinal: false) — GuidanceSession's
            // demo loop relies on stopGuidance() to end instead, until the
            // real model can judge when the user has actually arrived.
            return ModelAnswer(
                spokenText: "Keep going, the \(hint) is ahead of you.",
                displayText: "Guiding to \(hint): keep going.",
                isFinal: false
            )
        case .navigateTo:
            // Never actually reached — GlanceEngine routes .navigateTo
            // straight to MapNavigating without calling the model.
            return ModelAnswer(
                spokenText: "Navigation doesn't use the model.",
                displayText: "Navigation doesn't use the model."
            )
        }
    }
}
