import Foundation

/// Finds the Gemma 3n `.litertlm` file on-device so `GlanceRuntime` doesn't need
/// to know how the model got there. Checked in order:
///  1. Bundled into the app (dropped into the Xcode target as a resource).
///  2. Downloaded once into Documents (e.g. transferred via Xcode's device file
///     sharing, or a one-time in-app download step) — matches CLAUDE.md's
///     "bundled with the app or downloaded once to local storage" allowance.
/// Returns nil (rather than throwing) when neither is present, so callers can
/// fall back to StubGemmaModelClient instead of crashing the app.
enum ModelLocator {
    static let modelFileName = "gemma-3n-E2B-it-int4.litertlm"

    static func resolveModelPath() -> String? {
        if let bundlePath = Bundle.main.path(forResource: "gemma-3n-E2B-it-int4", ofType: "litertlm") {
            return bundlePath
        }

        guard let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return nil }

        let documentsPath = documentsURL.appendingPathComponent(modelFileName).path
        return FileManager.default.fileExists(atPath: documentsPath) ? documentsPath : nil
    }
}
