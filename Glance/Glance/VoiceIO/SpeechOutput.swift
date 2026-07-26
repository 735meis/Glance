import AVFoundation
import Foundation

/// Spoken output with interruption and completion support.
///
/// Speech owns the audio route while an utterance is playing so answers use
/// the speaker at the device's current media volume instead of the quiet
/// measurement/recording route left behind by recognition.
final class SpeechOutput: NSObject, VoiceOutputProviding {
    private static let selectedVoiceKey = "glance.selectedSpeechVoiceIdentifier"

    private let synthesizer = AVSpeechSynthesizer()
    private let defaults: UserDefaults
    private let availableVoices: [AVSpeechSynthesisVoice]
    private var selectedVoice: AVSpeechSynthesisVoice

    private var completion: ((Bool) -> Void)?
    private var activeUtterance: AVSpeechUtterance?

    var onWillSpeak: ((String) -> Void)?
    var onDidFinish: ((String, Bool) -> Void)?

    private(set) var currentText: String?

    var selectedVoiceName: String {
        selectedVoice.name
    }

    var isSpeaking: Bool {
        synthesizer.isSpeaking
    }

    override convenience init() {
        self.init(defaults: .standard)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults

        let englishVoices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("en") }
            .sorted {
                if $0.language == $1.language {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return $0.language < $1.language
            }
        let fallback = AVSpeechSynthesisVoice(language: "en-US")
            ?? AVSpeechSynthesisVoice.speechVoices().first!
        self.availableVoices = englishVoices.isEmpty ? [fallback] : englishVoices

        if let savedIdentifier = defaults.string(forKey: Self.selectedVoiceKey),
           let savedVoice = self.availableVoices.first(where: {
               $0.identifier == savedIdentifier
           }) {
            self.selectedVoice = savedVoice
        } else {
            self.selectedVoice = self.availableVoices.first(where: {
                $0.language == "en-US"
            }) ?? self.availableVoices[0]
        }

        super.init()
        synthesizer.delegate = self
    }

    @discardableResult
    func selectNextVoice() -> String {
        let currentIndex = availableVoices.firstIndex(where: {
            $0.identifier == selectedVoice.identifier
        }) ?? 0
        let nextIndex = availableVoices.index(
            after: currentIndex
        ) % availableVoices.count
        selectedVoice = availableVoices[nextIndex]
        defaults.set(selectedVoice.identifier, forKey: Self.selectedVoiceKey)
        return selectedVoice.name
    }

    func speak(_ text: String) {
        speak(text, completion: nil)
    }

    func speak(
        _ text: String,
        completion: ((Bool) -> Void)?
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }

            self.cancelActiveSpeech()

            let audioSession = AVAudioSession.sharedInstance()
            try? audioSession.setCategory(
                .playAndRecord,
                mode: .voiceChat,
                options: [
                    .defaultToSpeaker,
                    .allowBluetoothHFP,
                    .duckOthers,
                    .interruptSpokenAudioAndMixWithOthers,
                ]
            )
            try? audioSession.setActive(true)

            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = self.selectedVoice
            utterance.rate = AVSpeechUtteranceDefaultSpeechRate
            utterance.volume = 1.0
            self.currentText = text
            self.completion = completion
            self.activeUtterance = utterance
            self.onWillSpeak?(text)
            self.synthesizer.speak(utterance)
        }
    }

    func stop() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cancelActiveSpeech()
        }
    }

    private func cancelActiveSpeech() {
        let completion = completion
        let interruptedText = activeUtterance?.speechString
        self.completion = nil
        activeUtterance = nil
        currentText = nil

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        completion?(false)
        if let text = interruptedText {
            onDidFinish?(text, false)
        }
    }

    private func finishSpeech(
        for utterance: AVSpeechUtterance,
        completed: Bool
    ) {
        guard utterance === activeUtterance else { return }
        let completion = completion
        self.completion = nil
        activeUtterance = nil
        currentText = nil
        completion?(completed)
        onDidFinish?(utterance.speechString, completed)
    }
}

extension SpeechOutput: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        finishSpeech(for: utterance, completed: true)
    }

    func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        finishSpeech(for: utterance, completed: false)
    }
}
