import Foundation

// Contracts (QueryIntent, etc.) live in Engine/Contracts.swift, same app target
// — no import needed.

enum PromptBuilder {
    static func prompt(for intent: QueryIntent) -> String {
        switch intent {
        case .readText:
            return "Read the visible text in this image aloud, exactly as written. If there's no clear text, say so."

        case .identifyObject(let hint) where hint.trimmingCharacters(in: .whitespaces).isEmpty:
            // Intent contract: an empty hint means "identify the currency bill" (per CLAUDE.md).
            return """
            Identify the denomination of the bill in this image (e.g. $1, $5, $10, $20). \
            Answer in one short sentence, e.g. 'That is a $20 bill.' \
            If you're not confident, say so instead of guessing.
            """

        case .identifyObject(let hint):
            return """
            Identify which object in this image matches this description: '\(hint)'. \
            Answer in one short sentence stating what you found and roughly where (e.g. 'on the left'), \
            or say you don't see it.
            """

        case .checkStatus(let hint) where isDosageHint(hint):
            return """
            Find the medication name and dosage instructions on this label and state them in one short sentence. \
            Do not add any medical advice or interpretation beyond what's printed.
            """

        case .checkStatus:
            return """
            Find the expiration or best-by date in this image and state it in one short sentence, \
            e.g. 'The expiration date is March 2027.' If you can't find one, say you couldn't find it.
            """

        case .followUp(let question):
            return "\(question) Answer in one short sentence based on this image."

        case .describeScene:
            return """
            Describe the single most prominent object or obstacle directly in front of the camera \
            in one short sentence, in the form 'X is in front of you.' If nothing notable is visible, \
            say 'Nothing notable is in front of you right now.'
            """

        case .guideTo(let hint):
            return """
            You are giving a blind user real-time walking guidance toward this target: '\(hint)'. \
            Look at this image and respond with ONE short directional instruction (e.g. 'Turn slightly \
            left and keep walking', 'It's straight ahead, a few more steps', 'Move right, you're close'). \
            If the target appears very close, centered, and large in frame, respond with exactly the \
            phrase 'You have arrived at \(hint).' instead. Never give more than one short phrase.
            """

        case .navigateTo:
            // Contract: Engine intercepts .navigateTo before it ever reaches GemmaModelClient
            // (routes straight to MapNavigating). This case only exists so the switch above stays
            // exhaustive if that invariant is ever violated — not expected to run for real.
            return "Navigation requests are handled without the camera; this prompt should not be used."
        }
    }

    private static func isDosageHint(_ hint: String) -> Bool {
        let lower = hint.lowercased()
        return lower.contains("dosage") || lower.contains("prescription") || lower.contains("medication")
    }
}
