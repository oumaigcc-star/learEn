import Foundation
import Observation
import AVFoundation
import NaturalLanguage

/// 封装系统朗读；切换内容先停止上一句，避免多段语音叠加。
@MainActor @Observable final class Speaker {
    private let synthesizer = AVSpeechSynthesizer()
    func say(_ text: String, slow: Bool = false) {
        synthesizer.stopSpeaking(at: .immediate)
        #if os(iOS)
        // 语音录入会切换到录音会话；朗读时恢复播放模式，避免录入后无法出声。
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let speech = AVSpeechUtterance(string: text)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let language: String
        switch recognizer.dominantLanguage {
        case .simplifiedChinese: language = "zh-CN"
        case .traditionalChinese: language = "zh-TW"
        default: language = "en-US"
        }
        speech.voice = AVSpeechSynthesisVoice(language: language)
        speech.rate = slow ? 0.35 : 0.46
        synthesizer.speak(speech)
    }
    func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
