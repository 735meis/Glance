import Speech
import AVFoundation

/// Thin wrapper around `SFSpeechRecognizer` for voice-invoked queries.
/// Tap-only invocation doesn't go through this at all — per
/// docs/karthik-backend-spec.md, that path carries an implicit default query
/// (e.g. "read this") straight into `IntentRouter`.
final class VoiceInputManager: NSObject {

    enum AuthorizationState {
        case authorized
        case denied
        case notDetermined
    }

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func requestAuthorization(completion: @escaping (AuthorizationState) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                switch status {
                case .authorized:
                    completion(.authorized)
                case .notDetermined:
                    completion(.notDetermined)
                default:
                    completion(.denied)
                }
            }
        }
    }

    /// Starts streaming mic audio to the recognizer. `onTranscription` fires
    /// repeatedly as the hypothesis improves; `isFinal` marks the last call.
    func startListening(
        onTranscription: @escaping (_ text: String, _ isFinal: Bool) -> Void,
        onError: @escaping (Error) -> Void
    ) throws {
        stopListening()

        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            throw VoiceInputError.recognizerUnavailable
        }

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            if let result {
                onTranscription(result.bestTranscription.formattedString, result.isFinal)
                if result.isFinal {
                    self?.stopListening()
                }
            }
            if let error {
                self?.stopListening()
                onError(error)
            }
        }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()
    }

    func stopListening() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionRequest = nil
        recognitionTask = nil
    }

    enum VoiceInputError: Error {
        case recognizerUnavailable
    }
}
