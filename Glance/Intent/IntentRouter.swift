import Foundation

/// Interface Sanjay's `Engine` depends on. See docs/karthik-backend-spec.md.
protocol IntentRouting {
    func classify(query: String, hasActiveSession: Bool) -> QueryIntent
}

/// Classifies a transcribed/typed query into a `QueryIntent` via keyword
/// matching — no ML classifier, per spec. Checked in order from most to
/// least specific: a status-check keyword (dosage/expiration) beats the
/// generic "read" keyword, since "read the dosage on this bottle" should
/// extract the dosage line, not just dump raw OCR text.
final class IntentRouter: IntentRouting {

    private let checkStatusKeywords: [(keywords: [String], hint: String)] = [
        (["dosage", "prescription", "medication", "how many pills", "how many tablets"], "dosage"),
        (["expired", "expiration", "expire", "best by", "use by", "sell by"], "expiration date")
    ]

    private let identifyObjectKeywords = ["which", "identify", "is this a", "is that a", "what color", "what colour"]

    private let readTextKeywords = ["read"]

    private let freshCaptureTriggers = ["look again", "new picture", "take another", "look at this"]

    func classify(query: String, hasActiveSession: Bool) -> QueryIntent {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowercased = trimmed.lowercased()

        if let hint = checkStatusHint(in: lowercased) {
            return .checkStatus(hint: hint)
        }

        if identifyObjectKeywords.contains(where: { lowercased.contains($0) }) {
            return .identifyObject(hint: extractObjectHint(from: trimmed, lowercased: lowercased))
        }

        if readTextKeywords.contains(where: { lowercased.contains($0) }) {
            return .readText
        }

        let requestsFreshCapture = freshCaptureTriggers.contains { lowercased.contains($0) }
        if hasActiveSession && !requestsFreshCapture {
            return .followUp(question: trimmed)
        }

        return .readText
    }

    private func checkStatusHint(in lowercased: String) -> String? {
        for entry in checkStatusKeywords {
            if entry.keywords.contains(where: { lowercased.contains($0) }) {
                return entry.hint
            }
        }
        return nil
    }

    private func extractObjectHint(from original: String, lowercased: String) -> String {
        let leadInPatterns = [
            "which one is the ", "which one is ", "which is the ", "which is ", "which ",
            "identify the ", "identify ",
            "is this a ", "is that a "
        ]

        for pattern in leadInPatterns {
            if let range = lowercased.range(of: pattern) {
                let offset = lowercased.distance(from: lowercased.startIndex, to: range.upperBound)
                let hintStart = original.index(original.startIndex, offsetBy: offset)
                let hint = String(original[hintStart...]).trimmingCharacters(in: .whitespaces)
                if !hint.isEmpty {
                    return hint
                }
            }
        }
        return original
    }
}
