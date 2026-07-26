import Foundation

// ModelAnswer lives in Engine/Contracts.swift, same app target — no import needed.

enum ResponseParser {
    // Phrasing the model tends to use when it can't confidently answer.
    // Checked instead of trusting a low-confidence guess, per the spec's trust requirement.
    private static let uncertaintyMarkers = [
        "couldn't", "could not", "don't see", "do not see", "not sure", "not confident",
        "no visible text", "can't tell", "cannot tell", "unable to", "hard to tell",
        "not clear", "i don't know", "no clear text",
    ]

    private static let preambles = [
        "based on the image, ", "based on the image,",
        "looking at the image, ", "looking at the image,",
        "i can see that ", "i can see ",
        "the image shows ",
    ]

    private static let fallbackAnswer = "I couldn't read that clearly, try moving closer."
    private static let maxSentences = 2

    static func parse(_ raw: String, intent: QueryIntent) -> ModelAnswer {
        let stripped = stripPreamble(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        let cleaned: String
        if case .readText = intent {
            // Reading a page or menu must preserve the complete transcription.
            // The two-sentence cap is only appropriate for short-answer tasks.
            cleaned = stripped
        } else {
            cleaned = capSentences(stripped)
        }
        let text = (cleaned.isEmpty || isUncertain(cleaned)) ? fallbackAnswer : cleaned

        return ModelAnswer(spokenText: text, displayText: text, isFinal: isFinal(for: intent, text: text))
    }

    /// One-shot tasks always finish in a single answer. Only `.guideTo`'s repeat-until-arrival
    /// loop needs `isFinal == false` to keep going — driven by a simple substring check on the
    /// arrival phrase the prompt instructs the model to use verbatim ("You have arrived at ...").
    /// This also means an uncertain/garbled frame during guidance (replaced by fallbackAnswer,
    /// which never contains "arrived at") correctly keeps the loop going instead of ending it.
    private static func isFinal(for intent: QueryIntent, text: String) -> Bool {
        guard case .guideTo = intent else { return true }
        return text.lowercased().contains("arrived at")
    }

    private static func stripPreamble(_ text: String) -> String {
        let lower = text.lowercased()
        for preamble in preambles where lower.hasPrefix(preamble) {
            return String(text.dropFirst(preamble.count))
        }
        return text
    }

    private static func capSentences(_ text: String, max: Int = maxSentences) -> String {
        let sentences = text.split(separator: ".", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard sentences.count > max else { return text }
        return sentences.prefix(max).joined(separator: ". ") + "."
    }

    private static func isUncertain(_ text: String) -> Bool {
        let lower = text.lowercased()
        return uncertaintyMarkers.contains { lower.contains($0) }
    }
}
