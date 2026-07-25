import Foundation

/// Isolates the dosage-looking line out of raw prescription label OCR text
/// for the "read prescription labels" MVP task. A keyword/regex pass over
/// each line, not medical NLP — good enough to answer "1 tablet, 500mg,
/// twice daily" style questions in a hackathon demo.
enum PrescriptionParser {

    private static let dosageAmountPattern = "\\d+(?:\\.\\d+)?\\s*(mg|mcg|ml|g|iu)\\b"

    private static let dosageKeywords = [
        "tablet", "capsule", "pill", "by mouth", "orally",
        "daily", "once a day", "twice a day", "times a day", "as needed",
        "every", "hour", "hours", "dose", "take"
    ]

    static func extractDosage(from rawText: String) -> String? {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return nil }

        let scored = lines.map { line -> (line: String, score: Int) in
            (line, score(for: line))
        }

        guard let best = scored.max(by: { $0.score < $1.score }), best.score > 0 else {
            return nil
        }
        return best.line
    }

    private static func score(for line: String) -> Int {
        var score = 0
        let lowercased = line.lowercased()

        if let regex = try? NSRegularExpression(pattern: dosageAmountPattern, options: [.caseInsensitive]) {
            let range = NSRange(line.startIndex..., in: line)
            score += regex.numberOfMatches(in: line, options: [], range: range) * 2
        }

        for keyword in dosageKeywords where lowercased.contains(keyword) {
            score += 1
        }

        return score
    }
}
