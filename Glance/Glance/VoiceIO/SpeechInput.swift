import AVFoundation
import Foundation
import Speech

/// Foreground speech transcription for focused questions and passive commands.
///
/// Partial results matter for accessibility: they let Glance stop speaking as
/// soon as the user begins to interrupt. A short silence commits the latest
/// transcript rather than waiting indefinitely for Speech to mark it final.
final class SpeechInput: NSObject, VoiceInputProviding {
    private static let focusedListenDuration: TimeInterval = 12
    private static let silenceDuration: TimeInterval = 1.15

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private let audioEngine = AVAudioEngine()

    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var timeoutWorkItem: DispatchWorkItem?
    private var silenceWorkItem: DispatchWorkItem?
    private var sessionID = UUID()
    private var latestTranscript: String?
    private var completion: ((String?) -> Void)?
    private var hasInstalledTap = false

    func requestPermission(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                DispatchQueue.main.async { completion(false) }
                return
            }

            AVAudioApplication.requestRecordPermission { microphoneGranted in
                DispatchQueue.main.async { completion(microphoneGranted) }
            }
        }
    }

    func startListening(completion: @escaping (String) -> Void) {
        startListening(
            minimumTrimmedCharacterCount: 3,
            onPartialResult: { _ in },
            completion: { transcript in
                guard let transcript, transcript.count > 2 else { return }
                completion(transcript)
            }
        )
    }

    /// Starts one foreground recognition session.
    ///
    /// - Parameters:
    ///   - maximumDuration: A safety cap. Passive monitoring uses a longer cap
    ///     and restarts automatically in `GlanceRuntime`.
    ///   - silenceDuration: Time after the latest partial result before Glance
    ///     treats the utterance as complete.
    ///   - commitAfterSilence: Focused questions commit after a pause. Wake-word
    ///     monitoring keeps the same request alive until recognition ends or
    ///     Glance explicitly resets it after detecting the wake phrase.
    ///   - onPartialResult: Called on the main queue as words arrive.
    ///   - completion: Called once on the main queue with the final/latest
    ///     transcript, or nil when nothing usable was heard.
    func startListening(
        maximumDuration: TimeInterval = focusedListenDuration,
        silenceDuration: TimeInterval = silenceDuration,
        commitAfterSilence: Bool = true,
        minimumTrimmedCharacterCount: Int = 3,
        onPartialResult: @escaping (String) -> Void,
        completion: @escaping (String?) -> Void
    ) {
        stopListening()

        guard
            let recognizer,
            recognizer.isAvailable,
            recognizer.supportsOnDeviceRecognition
        else {
            DispatchQueue.main.async { completion(nil) }
            return
        }

        let currentSessionID = UUID()
        sessionID = currentSessionID
        self.completion = completion
        latestTranscript = nil

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers]
            )
            try audioSession.setActive(true)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request

            let inputNode = audioEngine.inputNode
            let recordingFormat = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(
                onBus: 0,
                bufferSize: 1_024,
                format: recordingFormat
            ) { buffer, _ in
                request.append(buffer)
            }
            hasInstalledTap = true

            audioEngine.prepare()
            try audioEngine.start()

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                guard let self, self.sessionID == currentSessionID else { return }

                if let result {
                    let transcript = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)

                    if transcript.count >= minimumTrimmedCharacterCount {
                        self.latestTranscript = transcript
                        DispatchQueue.main.async {
                            guard self.sessionID == currentSessionID else { return }
                            onPartialResult(transcript)
                        }
                        if commitAfterSilence {
                            self.scheduleSilenceCommit(
                                after: silenceDuration,
                                sessionID: currentSessionID
                            )
                        }
                    }

                    if result.isFinal {
                        self.finishSession(
                            transcript: self.latestTranscript,
                            sessionID: currentSessionID
                        )
                    }
                } else if error != nil {
                    self.finishSession(
                        transcript: self.latestTranscript,
                        sessionID: currentSessionID
                    )
                }
            }

            let timeout = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.finishSession(
                    transcript: self.latestTranscript,
                    sessionID: currentSessionID
                )
            }
            timeoutWorkItem = timeout
            DispatchQueue.main.asyncAfter(
                deadline: .now() + maximumDuration,
                execute: timeout
            )
        } catch {
            finishSession(transcript: nil, sessionID: currentSessionID)
        }
    }

    func stopListening() {
        sessionID = UUID()
        completion = nil
        tearDownRecognition()
    }

    /// Fully tears down the current audio tap and recognition request.
    /// The next `startListening` call creates a new request with no residual
    /// transcript or buffered audio from the previous session.
    func resetRecognitionBuffers() {
        stopListening()
    }

    func deactivateAudioSession() {
        stopListening()
        try? AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
        )
    }

    private func scheduleSilenceCommit(
        after delay: TimeInterval,
        sessionID: UUID
    ) {
        silenceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.finishSession(
                transcript: self.latestTranscript,
                sessionID: sessionID
            )
        }
        silenceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    private func finishSession(transcript: String?, sessionID: UUID) {
        guard self.sessionID == sessionID else { return }

        let completion = completion
        self.sessionID = UUID()
        self.completion = nil
        tearDownRecognition()

        DispatchQueue.main.async {
            completion?(transcript)
        }
    }

    private func tearDownRecognition() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        silenceWorkItem?.cancel()
        silenceWorkItem = nil

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if hasInstalledTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasInstalledTap = false
        }

        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        latestTranscript = nil
    }
}
