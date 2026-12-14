import Foundation

/// 一次背诵会话的稳定快照；阶段词序在会话开始后不会因下载新词而改变。
struct WordCardDeck: Identifiable {
    let id = UUID()
    let words: [VocabularyWord]
    let stage: WordStudyStage?
}

struct VocabularySummary {
    let active: WordStudyStage?
    let nextNumber: Int
    let studiedCount: Int
    let pending: [String]
    let reviewWords: [VocabularyWord]
    let canStart: Bool
}
