import Foundation

/// Keyword/phrase classification of a transcribed or typed query into a
/// QueryIntent. Hackathon-scoped: no ML classifier, just substring matching.
final class IntentRouter: IntentRouting {
    private let identifyKeywords = ["which", "identify", "is this a", "is this an"]
    private let statusKeywords = ["expired", "dosage", "expiration", "is this on", "milligrams"]
    private let readKeywords = ["read"]
    private let lookAgainKeywords = ["look again", "new picture", "take another"]
    private let describeSceneKeywords = ["what's in front of me", "whats in front of me", "what is in front of me", "what do you see"]
    private let guideKeywords = ["guide me to", "take me to"]
    private let navigateKeywords = ["navigate to", "directions to"]

    func classify(query: String, hasActiveSession: Bool) -> QueryIntent {
        let lowered = query.lowercased()

        let wantsFreshCapture = lookAgainKeywords.contains { lowered.contains($0) }

        if let keyword = statusKeywords.first(where: { lowered.contains($0) }) {
            return .checkStatus(hint: hint(after: keyword, in: query) ?? keyword)
        }

        if let keyword = identifyKeywords.first(where: { lowered.contains($0) }) {
            return .identifyObject(hint: hint(after: keyword, in: query) ?? query)
        }

        if readKeywords.contains(where: { lowered.contains($0) }) {
            return .readText
        }

        // Navigation/guidance/scene-description are brand-new task
        // requests, not follow-ups — check them before the followUp
        // fallback even mid-session, same reasoning as "look again" below.
        if let keyword = navigateKeywords.first(where: { lowered.contains($0) }) {
            return .navigateTo(destination: hint(after: keyword, in: query) ?? query)
        }

        if let keyword = guideKeywords.first(where: { lowered.contains($0) }) {
            return .guideTo(hint: hint(after: keyword, in: query) ?? query)
        }

        if describeSceneKeywords.contains(where: { lowered.contains($0) }) {
            return .describeScene
        }

        // No specific task keyword matched. An explicit "look again" always
        // forces a fresh capture (never a follow-up), even mid-session.
        if hasActiveSession, !wantsFreshCapture {
            return .followUp(question: query)
        }

        return .readText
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
