import Foundation

/// Vision-guided local navigation: "guide me to the door". Loops
/// capture -> GemmaModelClient.answer(intent: .guideTo) -> speak, roughly
/// every `interval` seconds, until the model reports arrival
/// (ModelAnswer.isFinal) or stopGuidance() is called.
final class GuidanceSession: GuidanceSessionProviding {
    private let captureProvider: CaptureProviding
    private let modelClient: GemmaModelClient
    private let voiceOutput: VoiceOutputProviding
    private let interval: TimeInterval

    private var sessionToken = UUID()
    private var isActive = false

    init(
        captureProvider: CaptureProviding,
        modelClient: GemmaModelClient,
        voiceOutput: VoiceOutputProviding,
        interval: TimeInterval = 2.0
    ) {
        self.captureProvider = captureProvider
        self.modelClient = modelClient
        self.voiceOutput = voiceOutput
        self.interval = interval
    }

    func startGuidance(hint: String) {
        let token = UUID()
        sessionToken = token
        isActive = true
        step(hint: hint, token: token)
    }

    func stopGuidance() {
        guard isActive else { return }
        isActive = false
        sessionToken = UUID()
        voiceOutput.speak("Stopped guiding you.")
    }

    /// Recursive scheduling (rather than a fixed-rate Timer) so the next
    /// capture never fires while a model call is still in flight.
    private func step(hint: String, token: UUID) {
        guard isActive, sessionToken == token else { return }

        captureProvider.captureFrame { [weak self] frame in
            guard let self, self.isActive, self.sessionToken == token else { return }

            self.modelClient.answer(frame: frame, intent: .guideTo(hint: hint)) { [weak self] result in
                guard let self, self.isActive, self.sessionToken == token else { return }

                switch result {
                case .success(let answer):
                    self.voiceOutput.speak(answer.spokenText)
                    if answer.isFinal {
                        self.isActive = false
                        return
                    }
                case .failure:
                    self.voiceOutput.speak("I lost track of the way. Still trying.")
                }

                DispatchQueue.main.asyncAfter(deadline: .now() + self.interval) { [weak self] in
                    self?.step(hint: hint, token: token)
                }
            }
        }
    }
}
