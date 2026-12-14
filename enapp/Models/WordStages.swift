import Foundation
import SwiftData

/// 阶段保存固定词序；下载新词不会改变进行中的阶段。
@Model final class WordStudyStage {
    @Attribute(.unique) var id: UUID
    var number: Int
    var wordKeys: [String]
    var createdAt: Date
    var completedAt: Date?
    init(number: Int, wordKeys: [String]) {
        id = UUID(); self.number = number; self.wordKeys = wordKeys; createdAt = .now
    }
}

/// 背词事件是历史记录依据；左滑也保留记录，便于查找待加强词。
@Model final class WordStudyEvent {
    var wordKey: String
    var remembered: Bool
    var date: Date
    var stageID: UUID?
    var mode: String = "认词"
    init(wordKey: String, remembered: Bool, stageID: UUID?, mode: String = "认词") {
        self.wordKey = wordKey; self.remembered = remembered; self.stageID = stageID; self.mode = mode; date = .now
    }
}

struct WordStagePlan {
    static func newWords(_ words: [VocabularyWord], completed: Set<Int>) -> [VocabularyWord] {
        Array(words.filter { $0.firstStudiedAt == nil && WordPlan.available($0, completed: completed) }.sorted {
            let a = $0.lessonID > 0 ? 0 : ($0.packID.isEmpty ? 1 : 2)
            let b = $1.lessonID > 0 ? 0 : ($1.packID.isEmpty ? 1 : 2)
            if a != b { return a < b }
            if $0.lessonID != $1.lessonID { return $0.lessonID < $1.lessonID }
            if $0.frequencyRank != $1.frequencyRank { return $0.frequencyRank < $1.frequencyRank }
            return $0.key < $1.key
        }.prefix(10))
    }
    static func pendingKeys(stage: WordStudyStage, events: [WordStudyEvent], existing: Set<String>) -> [String] {
        let done = Set(events.filter { $0.stageID == stage.id }.map(\.wordKey))
        return stage.wordKeys.filter { existing.contains($0) && !done.contains($0) }
    }
    static func latestEvents(_ events: [WordStudyEvent]) -> [String: WordStudyEvent] {
        Dictionary(events.map { ($0.wordKey, $0) }, uniquingKeysWith: { $0.date >= $1.date ? $0 : $1 })
    }
}

