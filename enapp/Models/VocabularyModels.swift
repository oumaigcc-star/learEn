import Foundation
import SwiftData
import LearningToolkit

enum WordMode: String, CaseIterable, Identifiable {
    case meaning = "认词", listening = "听词", speaking = "回忆", spelling = "拼写"
    var id: String { rawValue }
}

/// 词形规范化后唯一；来源字段有默认值，兼容早期本地数据。
@Model final class VocabularyWord {
    @Attribute(.unique) var key: String
    var word: String
    var meaning: String
    var example: String
    var lessonID: Int
    /// 首次实际练习时间，而非仅打开或查看答案的时间。
    var firstStudiedAt: Date?
    var sourceName: String = ""
    var sourceURL: String = ""
    var packID: String = ""
    var frequencyRank: Int = 0
    var exampleTranslation: String = ""
    var exampleAttribution: String = ""
    init(word: String, meaning: String, example: String, lessonID: Int = 0) {
        self.key = Self.normalized(word); self.word = word; self.meaning = meaning
        self.example = example; self.lessonID = lessonID
    }
    static func normalized(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

/// 同一个词的不同练习模式分别安排复习。
@Model final class WordReview {
    var wordKey: String
    var mode: String
    var attempts: Int
    var streak: Int
    var due: Date
    init(wordKey: String, mode: String) {
        self.wordKey = wordKey; self.mode = mode; attempts = 0; streak = 0; due = .now
    }
    func record(_ success: Bool, now: Date = .now) {
        attempts += 1; streak = success ? streak + 1 : 0
        let days = [1, 2, 4, 7, 14, 30][min(max(streak - 1, 0), 5)]
        due = now.addingTimeInterval(success ? Double(days) * 86400 : 600)
    }
}

/// 纯计划算法：根据解锁状态、到期时间和词频生成有上限的任务。
struct WordPlan {
    static func available(_ word: VocabularyWord, completed: Set<Int>) -> Bool {
        word.lessonID == 0 || Lesson.all.first { $0.id == word.lessonID }?.isUnlocked(completed: completed) == true
    }
    static func queue(words: [VocabularyWord], reviews: [WordReview], mode: WordMode, completed: Set<Int>, now: Date = .now, calendar: Calendar = .current) -> [VocabularyWord] {
        let lookup = Dictionary(reviews.filter { $0.mode == mode.rawValue }.map { ($0.wordKey, $0) }, uniquingKeysWith: { a, _ in a })
        let eligible = words.filter { available($0, completed: completed) }
        let todayCount = words.filter { $0.firstStudiedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false }.count
        let newWords = eligible.filter { $0.firstStudiedAt == nil }.sorted {
            let a = $0.lessonID > 0 ? 0 : ($0.packID.isEmpty ? 1 : 2)
            let b = $1.lessonID > 0 ? 0 : ($1.packID.isEmpty ? 1 : 2)
            if a != b { return a < b }
            if $0.lessonID != $1.lessonID { return $0.lessonID < $1.lessonID }
            if $0.frequencyRank != $1.frequencyRank { return $0.frequencyRank < $1.frequencyRank }
            return $0.key < $1.key
        }.prefix(max(0, 5 - todayCount))
        let candidates = eligible.filter { word in
            guard word.firstStudiedAt != nil else { return false }
            return lookup[word.key].map { $0.due <= now } ?? true
        }
        let keys = LearningAlgorithms.earliest(candidates.map { ReviewCandidate(key: $0.key, due: lookup[$0.key]?.due ?? .distantPast) }, limit: 20)
        let byKey = Dictionary(candidates.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let due = keys.compactMap { byKey[$0] }
        return Array(due) + Array(newWords)
    }
}

@Model final class WordPackReceipt {
    @Attribute(.unique) var packID: String
    var title: String
    var date: Date
    var count: Int
    init(packID: String, title: String, count: Int) {
        self.packID = packID; self.title = title; self.count = count; date = .now
    }
}
