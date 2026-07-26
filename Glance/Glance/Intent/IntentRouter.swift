import Foundation

/// Keyword/phrase classification of a transcribed or typed query into a
/// QueryIntent. Hackathon-scoped: no ML classifier, just substring matching.
final class IntentRouter: IntentRouting {
    private let identifyKeywords = [
        "what is this",
        "what's this",
        "whats this",
        "what is it",
        "tell me what this is",
        "which",
        "identify",
        "is this a",
        "is this an",
    ]
    // Checked before identifyKeywords: a currency question ("which bill is this")
    // also matches "which", but must route to .identifyObject(hint: "") per the
    // Model/Contracts convention (empty hint == currency), not a generic object hint.
    private let currencyKeywords = ["bill", "dollar", "banknote", "cash", "$"]
    private let statusKeywords = ["expired", "dosage", "expiration", "is this on", "milligrams"]
    private let readKeywords = ["read"]
    private let lookAgainKeywords = ["look again", "new picture", "take another"]
    private let describeSceneKeywords = ["what's in front of me", "whats in front of me", "what is in front of me", "what do you see"]
    private let guideKeywords = ["guide me toward"]
    private let navigateKeywords = [
        "walking directions to",
        "directions to",
        "navigation to",
        "navigate to",
        "take me to",
        "walk me to",
        "guide me to",
    ]

    func classify(query: String, hasActiveSession: Bool) -> QueryIntent {
        // Wake-word recognition normally removes this prefix before routing,
        // but sanitize it here as well so direct engine/UI callers cannot leak
        // "Hey Glance" into object hints or Gemini prompts.
        let routedQuery = removingWakePhrase(from: query)
        let lowered = routedQuery.lowercased()

        let wantsFreshCapture = lookAgainKeywords.contains { lowered.contains($0) }

        // Geographic destination phrases must be intercepted before every
        // visual-task rule. They route directly to MapKit and can never
        // reach camera capture or Gemini Vision.
        if let keyword = navigateKeywords.first(where: { lowered.contains($0) }) {
            return .navigateTo(
                destination: hint(after: keyword, in: routedQuery) ?? routedQuery
            )
        }

        if let keyword = statusKeywords.first(where: { lowered.contains($0) }) {
            // Always keep the matched keyword in the hint text (not just whatever
            // trails it in the sentence) — Sanjay's PromptBuilder sniffs this hint
            // for "dosage"/"prescription" to pick the right prompt, and a query like
            // "read the dosage on this label" would otherwise hand it just "on this
            // label", losing the one word that disambiguates dosage from expiration.
            let remainder = hint(after: keyword, in: routedQuery)
            let combinedHint = remainder.map { "\(keyword) \($0)" } ?? keyword
            return .checkStatus(hint: combinedHint)
        }

        if currencyKeywords.contains(where: { lowered.contains($0) }) {
            return .identifyObject(hint: "")
        }

        if let keyword = identifyKeywords.first(where: { lowered.contains($0) }) {
            return .identifyObject(
                hint: hint(after: keyword, in: routedQuery) ?? routedQuery
            )
        }

        if readKeywords.contains(where: { lowered.contains($0) }) {
            return .readText
        }

        // Navigation/guidance/scene-description are brand-new task
        // requests, not follow-ups — check them before the followUp
        // fallback even mid-session, same reasoning as "look again" below.
        if let keyword = guideKeywords.first(where: { lowered.contains($0) }) {
            return .guideTo(
                hint: hint(after: keyword, in: routedQuery) ?? routedQuery
            )
        }

        if describeSceneKeywords.contains(where: { lowered.contains($0) }) {
            return .describeScene
        }

        // No specific task keyword matched. An explicit "look again" always
        // forces a fresh capture (never a follow-up), even mid-session.
        if hasActiveSession, !wantsFreshCapture {
            return .followUp(question: routedQuery)
        }

        // Preserve an open-ended spoken question verbatim so Gemini receives
        // the user's actual words instead of silently treating every unknown
        // request as "read text."
        return .followUp(question: routedQuery)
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

    private func removingWakePhrase(from query: String) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("hey glance") else { return trimmed }

        let wakeEnd = trimmed.index(
            trimmed.startIndex,
            offsetBy: "hey glance".count
        )
        return trimmed[wakeEnd...]
            .trimmingCharacters(in: CharacterSet(
                charactersIn: " ,.!?:;-\n\t"
            ))
    }
}
