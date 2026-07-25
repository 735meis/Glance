import Foundation

/// Keyword/phrase classification of a transcribed or typed query into a
/// QueryIntent. Hackathon-scoped: no ML classifier, just substring matching.
final class IntentRouter: IntentRouting {
    private let identifyKeywords = ["which", "identify", "is this a", "is this an"]
    private let statusKeywords = ["expired", "dosage", "expiration", "is this on", "how many", "milligrams"]
    private let readKeywords = ["read"]
    private let lookAgainKeywords = ["look again", "new picture", "take another"]

    func classify(query: String, hasActiveSession: Bool) -> QueryIntent {
        let lowered = query.lowercased()

        let wantsFreshCapture = lookAgainKeywords.contains { lowered.contains($0) }

        if hasActiveSession, !wantsFreshCapture, !readKeywords.contains(where: { lowered.contains($0) }),
           !identifyKeywords.contains(where: { lowered.contains($0) }),
           !statusKeywords.contains(where: { lowered.contains($0) }) {
            return .followUp(question: query)
        }

        if let keyword = statusKeywords.first(where: { lowered.contains($0) }) {
            return .checkStatus(hint: hint(after: keyword, in: query) ?? keyword)
        }

        if let keyword = identifyKeywords.first(where: { lowered.contains($0) }) {
            return .identifyObject(hint: hint(after: keyword, in: query) ?? query)
        }

        if readKeywords.contains(where: { lowered.contains($0) }) {
            return .readText
        }

        return hasActiveSession ? .followUp(question: query) : .readText
    }

    /// Pulls the substring after a matched keyword, trimmed, to use as the
    /// hint passed through to Sanjay's prompt builder — kept close to the
    /// user's actual words rather than normalized.
    private func hint(after keyword: String, in query: String) -> String? {
        guard let range = query.lowercased().range(of: keyword) else { return nil }
        let remainder = query[range.upperBound...]
            .trimmingCharacters(in: .whitespaces)
        return remainder.isEmpty ? nil : remainder
    }
}
