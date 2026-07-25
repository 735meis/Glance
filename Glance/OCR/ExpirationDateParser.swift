import Foundation

/// Pulls a date-like substring out of raw OCR text for the "read expiration
/// dates" MVP task. Hackathon-scope heuristic, not a general date parser:
/// handles the label formats we actually expect on packaged food
/// ("EXP 03/2027", "Best By March 2027", "03 27" where OCR mangled a slash
/// into a space) and nothing more exotic.
enum ExpirationDateParser {

    private static let monthNames = "January|February|March|April|May|June|July|August|September|October|November|December|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec"

    /// Keyword immediately followed by a date, e.g. "EXP 03/2027", "Best By March 2027".
    private static let keywordedDatePattern =
        "(?:EXP(?:IRES?|IRATION)?|BEST\\s*BY|USE\\s*BY|SELL\\s*BY|BB)\\.?\\s*[:\\-]?\\s*" +
        "((?:\\d{1,2}[\\/\\-\\s]\\d{1,2}[\\/\\-\\s]\\d{2,4})" +
        "|(?:\\d{1,2}[\\/\\-\\s]\\d{2,4})" +
        "|(?:(?:\(monthNames))\\.?\\s+\\d{1,2},?\\s*\\d{2,4})" +
        "|(?:(?:\(monthNames))\\.?\\s+\\d{4}))"

    /// Bare date, used only if no keyword-prefixed date was found — still
    /// numeric-looking enough (2-3 groups) that it's unlikely to be noise.
    private static let bareDatePattern =
        "\\b(\\d{1,2}[\\/\\-]\\d{1,2}[\\/\\-]\\d{2,4}|\\d{1,2}[\\/\\-]\\d{4})\\b"

    static func extract(from rawText: String) -> String? {
        if let match = firstMatch(pattern: keywordedDatePattern, in: rawText, caseInsensitive: true) {
            return match
        }
        return firstMatch(pattern: bareDatePattern, in: rawText, caseInsensitive: true)
    }

    private static func firstMatch(pattern: String, in text: String, caseInsensitive: Bool) -> String? {
        let options: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }

        let range = NSRange(text.startIndex..., in: text)
        guard let result = regex.firstMatch(in: text, options: [], range: range) else { return nil }

        let groupIndex = result.numberOfRanges > 1 ? 1 : 0
        guard let matchRange = Range(result.range(at: groupIndex), in: text) else { return nil }
        return text[matchRange].trimmingCharacters(in: .whitespaces)
    }
}
