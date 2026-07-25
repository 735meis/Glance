import Foundation
import GlanceEngine
import LiteRTLM

public enum GlanceModelError: Error {
    case imageConversionFailed
}

/// Wraps the on-device LiteRT-LM engine (Gemma 3n E2B) behind the shared `GemmaModelClient`
/// protocol. One `Engine` is created per client and reused across calls — initialization is
/// the expensive part (~seconds), so paying it once at first use matters far more than any
/// per-call optimization.
public final class GlanceGemmaModelClient: GemmaModelClient {
    private let engine: Engine
    private var initializeTask: Task<Void, Error>?

    /// - Parameter modelPath: Absolute path to the bundled/downloaded `.litertlm` model file.
    public init(modelPath: String) throws {
        let config = try EngineConfig(
            modelPath: modelPath,
            backend: .cpu(),
            visionBackend: .gpu,
            cacheDir: NSTemporaryDirectory()
        )
        self.engine = Engine(engineConfig: config)
    }

    public func answer(
        frame: CapturedFrame,
        intent: QueryIntent,
        completion: @escaping (Result<ModelAnswer, Error>) -> Void
    ) {
        Task {
            do {
                try await ensureInitialized()

                guard let imageData = ImageConversion.jpegData(from: frame.image) else {
                    throw GlanceModelError.imageConversionFailed
                }

                let conversation = try await engine.createConversation()
                let promptText = PromptBuilder.prompt(for: intent)
                let message = Message(of: .imageData(imageData), .text(promptText))
                let response = try await conversation.sendMessage(message)

                completion(.success(ResponseParser.parse(response.toString, intent: intent)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// Multiple concurrent calls before the first one finishes would each try to initialize
    /// the engine; `initializeTask` makes them all await the same one-time initialization.
    private func ensureInitialized() async throws {
        if let initializeTask {
            try await initializeTask.value
            return
        }
        let task = Task { try await engine.initialize() }
        initializeTask = task
        try await task.value
    }
}
