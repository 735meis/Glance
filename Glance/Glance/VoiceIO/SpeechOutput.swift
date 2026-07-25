import AVFoundation
import Foundation

/// Wraps AVSpeechSynthesizer: one utterance at a time, cancel-and-restart
/// if a new answer arrives mid-speech.
final class SpeechOutput: VoiceOutputProviding {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice = AVSpeechSynthesisVoice(language: "en-US")

    func speak(_ text: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}
