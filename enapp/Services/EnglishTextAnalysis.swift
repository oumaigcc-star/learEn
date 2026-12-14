import Foundation
import NaturalLanguage
import LearningToolkit

/// 利用系统分词/词形分析提出候选词；筛选结果由用户核对，不自动判定掌握程度。
enum EnglishTextAnalysis {
    nonisolated static func sentences(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        tokenizer.setLanguage(.english)
        var result = [String]()
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            result.append(String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)); return true
        }
        return result
    }
    nonisolated static func candidateWords(_ text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lemma, .lexicalClass])
        tagger.string = String(text.prefix(20_000))
        guard let value = tagger.string else { return [] }
        tagger.setLanguage(.english, range: value.startIndex..<value.endIndex)
        var candidates = [String]()
        tagger.enumerateTags(in: value.startIndex..<value.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitPunctuation, .omitWhitespace]) { tag, range in
            guard let tag, [.noun, .verb, .adjective, .adverb].contains(tag) else { return true }
            let original = String(value[range]).lowercased()
            let lemma = tagger.tag(at: range.lowerBound, unit: .word, scheme: .lemma).0?.rawValue.lowercased() ?? original
            if lemma.count >= 2, lemma.range(of: "^[a-z]+(?:[-'][a-z]+)*$", options: .regularExpression) != nil { candidates.append(lemma) }
            return true
        }
        return Array(LearningAlgorithms.unique(candidates).prefix(20))
    }
}
