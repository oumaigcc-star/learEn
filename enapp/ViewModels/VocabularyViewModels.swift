import Foundation
import Observation
import SwiftData

/// 背词首页：把 SwiftData 的查询快照转换成阶段摘要，持有会话而不持有 View。
@MainActor @Observable final class VocabularyViewModel: LearningViewModel {
    var deck: WordCardDeck?
    func summary(words: [VocabularyWord], reviews: [WordReview], completions: [LessonCompletion], stages: [WordStudyStage], events: [WordStudyEvent]) -> VocabularySummary {
        let active = stages.first { $0.completedAt == nil }
        let completed = Set(completions.map(\.lessonID))
        let pending = active.map { WordStagePlan.pendingKeys(stage: $0, events: events, existing: Set(words.map(\.key))) } ?? []
        let reviewWords = Array(WordPlan.queue(words: words, reviews: reviews, mode: .meaning, completed: completed).filter { $0.firstStudiedAt != nil }.prefix(10))
        return VocabularySummary(active: active, nextNumber: (stages.map(\.number).max() ?? 0) + 1, studiedCount: words.filter { $0.firstStudiedAt != nil }.count, pending: pending, reviewWords: reviewWords, canStart: active != nil || !WordStagePlan.newWords(words, completed: completed).isEmpty)
    }
    func prepare(context: ModelContext) { perform(in: context) { try $0.prepareStages() } }
    func beginStage(context: ModelContext) { perform(in: context) { deck = try $0.resumeOrCreateStage() } }
    func review(_ words: [VocabularyWord]) { guard !words.isEmpty else { return }; deck = WordCardDeck(words: words, stage: nil) }
}

/// 会话内的计数在记录成功后才前进；重开会话由持久化事件恢复剩余卡片。
@MainActor @Observable final class WordDeckViewModel {
    var index = 0
    var remembered = 0
    var retry = 0
    func advance(_ success: Bool) {
        if success { remembered += 1 } else { retry += 1 }
        index += 1
    }
}

@MainActor @Observable final class SwipeWordCardViewModel: LearningViewModel {
    let speaker = Speaker()
    var revealed = false
    var busy = false
    func record(_ success: Bool, word: VocabularyWord, stage: WordStudyStage?, context: ModelContext) -> Bool? {
        guard !busy else { return nil }
        busy = true
        do {
            let result = try WordCardRecorder.record(word: word, remembered: success, stage: stage, context: context)
            speaker.stop()
            return result
        } catch { context.rollback(); failure = error.localizedDescription; busy = false; return nil }
    }
}

@MainActor @Observable final class WordLibraryViewModel: LearningViewModel {
    let searchInput = DebouncedSearch()
    var search: String { get { searchInput.text } set { searchInput.text = newValue } }
    var addWord = false
    var downloads = false
    var visibleLimit = 100
    let speaker = Speaker()
    func available(_ words: [VocabularyWord], completions: [LessonCompletion]) -> [VocabularyWord] {
        words.filter { WordPlan.available($0, completed: Set(completions.map(\.lessonID))) }
    }
    func filtered(_ words: [VocabularyWord]) -> [VocabularyWord] {
        words.filter { searchInput.query.isEmpty || $0.word.localizedCaseInsensitiveContains(searchInput.query) || $0.meaning.contains(searchInput.query) }
    }
    func delete(_ word: VocabularyWord, context: ModelContext) { perform(in: context) { try $0.deleteWord(word) } }
    func prepare(context: ModelContext) { perform(in: context) { try $0.seedVocabulary() } }
}

@MainActor @Observable final class AddWordViewModel: LearningViewModel {
    var word = ""
    var meaning = ""
    var example = ""
    var key: String { VocabularyWord.normalized(word) }
    func duplicate(in words: [VocabularyWord]) -> Bool { words.contains { $0.key == key } }
    func save(context: ModelContext) -> Bool {
        guard !key.isEmpty, !meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return perform(in: context) {
            try $0.addWord(word: word.trimmingCharacters(in: .whitespacesAndNewlines), meaning: meaning.trimmingCharacters(in: .whitespacesAndNewlines), example: example.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

@MainActor @Observable final class WordPracticeViewModel: LearningViewModel {
    let speaker = Speaker()
    var revealed = false
    var answer = ""
    var feedback: String?
    func record(_ success: Bool, word: VocabularyWord, mode: WordMode, context: ModelContext) {
        guard feedback == nil else { return }
        perform(in: context) {
            let due = try $0.recordWord(word, mode: mode, success: success)
            feedback = success ? "已记录：\(due.formatted(date: .abbreviated, time: .shortened)) 再复习。" : "已记录：10 分钟后再复习。"
        }
    }
    func check(_ word: VocabularyWord, mode: WordMode, context: ModelContext) {
        revealed = true
        record(VocabularyWord.normalized(answer) == word.key, word: word, mode: mode, context: context)
    }
    func reveal(_ word: VocabularyWord, mode: WordMode, context: ModelContext) {
        revealed = true
        if mode == .spelling { record(false, word: word, mode: mode, context: context) }
    }
    func instruction(_ mode: WordMode) -> String {
        switch mode {
        case .meaning: "看英文，先回忆中文意思，再查看答案。"
        case .listening: "只听声音，回忆单词及其含义。"
        case .speaking: "看中文，尝试说出英文，再查看答案。"
        case .spelling: "听单词并拼写；先看答案将记录为需要重练。"
        }
    }
}

@MainActor @Observable final class WordHistoryViewModel {
    let searchInput = DebouncedSearch()
    var search: String { get { searchInput.text } set { searchInput.text = newValue } }
    var scope = "全部"
    var visible = 100
    let speaker = Speaker()
    func filtered(_ words: [VocabularyWord], events: [WordStudyEvent]) -> [VocabularyWord] {
        let latest = WordStagePlan.latestEvents(events)
        return words.filter { word in
            guard word.firstStudiedAt != nil else { return false }
            let matches = searchInput.query.isEmpty || word.word.localizedCaseInsensitiveContains(searchInput.query) || word.meaning.contains(searchInput.query)
            let result = latest[word.key]
            return matches && (scope == "全部" || (scope == "记住了" && result?.remembered == true) || (scope == "待加强" && result?.remembered == false))
        }.sorted {
            let a = latest[$0.key]?.date ?? $0.firstStudiedAt ?? .distantPast
            let b = latest[$1.key]?.date ?? $1.firstStudiedAt ?? .distantPast
            return a == b ? $0.key < $1.key : a > b
        }
    }
}
