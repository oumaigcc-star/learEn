import Foundation
import Observation

@MainActor @Observable final class TextCaptureViewModel {
    let speech = SpeechDictationService()
    var candidates: [String] = []
    var selectedWord: String?
    var sourceSentence = ""
    func extract(_ text: String) {
        candidates = EnglishTextAnalysis.candidateWords(text)
        sourceSentence = EnglishTextAnalysis.sentences(text).first ?? text
    }
    func example(for word: String, in text: String) -> String {
        EnglishTextAnalysis.sentences(text).first { $0.localizedCaseInsensitiveContains(word) } ?? sourceSentence
    }
}
