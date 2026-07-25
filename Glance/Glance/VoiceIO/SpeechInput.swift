import AVFoundation
import Foundation
import Speech

/// Wraps SFSpeechRecognizer: transcribes the user's spoken query when they
/// use voice invocation. Tap-only invocation may skip this entirely and
/// pass a default query string straight to IntentRouter.
final class SpeechInput: NSObject, VoiceInputProviding {
    /// Hard cap on a single listening session, so a query that never
    /// auto-finalizes (e.g. background noise, no silence detected) doesn't
    /// leave the mic and audio session tied up indefinitely.
    private static let maxListenDuration: TimeInterval = 8.0

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()

    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeoutWorkItem: DispatchWorkItem?

    func requestPermission(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { completion(status == .authorized) }
        }
    }

    func startListening(completion: @escaping (String) -> Void) {
        stopListening()

        guard let recognizer, recognizer.isAvailable else { return }

        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        try? audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        self.request = request

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        try? audioEngine.start()

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            if error != nil {
                // Recognition failed (denied permission, no speech, etc).
                // There's no error case in VoiceInputProviding to report
                // through, but we must still release the mic/audio session
                // rather than leaving them running indefinitely.
                self?.stopListening()
                return
            }
            guard let result, result.isFinal else { return }
            DispatchQueue.main.async {
                completion(result.bestTranscription.formattedString)
            }
            self?.stopListening()
        }

        let timeout = DispatchWorkItem { [weak self] in self?.stopListening() }
        timeoutWorkItem = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.maxListenDuration, execute: timeout)
    }

    func stopListening() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
