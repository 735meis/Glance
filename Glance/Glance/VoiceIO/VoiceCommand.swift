import Foundation

enum VoiceCommand: Equatable {
    case wake(query: String?)
    case stop
    case continueSpeaking
    case navigation(destination: String?)
    case newScan
    case askFollowUp
    case stopGuidance
    case nextVoice
    case none
}

enum VoiceCommandParser {
    private static let stopPhrases = [
        "stop",
        "glance stop",
        "hey glance stop",
        "stop glance",
        "cancel",
        "cancel glance",
    ]

    private static let mistakePhrases = [
        "mistake",
        "never mind",
        "nevermind",
        "sorry",
        "oops",
        "uh",
        "um",
    ]

    static func parse(_ transcript: String) -> VoiceCommand {
        let normalized = normalize(transcript)
        guard !normalized.isEmpty else { return .none }

        if stopPhrases.contains(normalized) {
            return .stop
        }

        if normalized == "continue" || normalized == "glance continue" {
            return .continueSpeaking
        }

        if ["new scan", "scan again", "start over"].contains(normalized) {
            return .newScan
        }

        if ["ask more", "ask a follow up", "ask follow up", "follow up"].contains(normalized) {
            return .askFollowUp
        }

        if ["stop guidance", "end guidance", "stop directions"].contains(normalized) {
            return .stopGuidance
        }

        if ["next voice", "change voice", "switch voice"].contains(normalized) {
            return .nextVoice
        }

        if normalized == "navigation" || normalized == "directions" {
            return .navigation(destination: nil)
        }

        for prefix in [
            "navigation to ",
            "navigate to ",
            "directions to ",
            "walking directions to ",
            "walk me to ",
            "take me to ",
            "guide me to ",
        ] {
            if normalized.hasPrefix(prefix) {
                let destination = String(normalized.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespaces)
                return .navigation(destination: destination.isEmpty ? nil : destination)
            }
        }

        if let wakeRange = normalized.range(of: "hey glance") {
            let query = normalized[wakeRange.upperBound...]
                .trimmingCharacters(in: .whitespaces)
            return .wake(query: query.isEmpty ? nil : query)
        }

        return .none
    }

    static func isLikelyMistake(_ transcript: String) -> Bool {
        mistakePhrases.contains(normalize(transcript))
    }

    static func normalize(_ transcript: String) -> String {
        transcript
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
