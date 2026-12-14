import Foundation
import SwiftData
import LearningToolkit

/// 主线程学习数据仓库。ViewModel 调用业务操作，View 不直接插入或删除模型。
/// 写操作显式 save；失败由 ViewModel rollback 并显示错误，避免界面先显示“成功”。
@MainActor struct LearningRepository {
    let context: ModelContext

    func seedVocabulary() throws {
        var existing = Set(try context.fetch(FetchDescriptor<VocabularyWord>()).map(\.key))
        for seed in WordSeed.all where existing.insert(VocabularyWord.normalized(seed.word)).inserted {
            context.insert(VocabularyWord(word: seed.word, meaning: seed.meaning, example: seed.example, lessonID: seed.lessonID))
        }
        try context.save()
    }
    func addSentence(english: String, chinese: String, source: String = "个人采集") throws {
        let cards = try context.fetch(FetchDescriptor<LearningCard>())
        guard !cards.contains(where: { $0.english.lowercased() == english.lowercased() }) else { return }
        context.addLearningCard(LearningCard(english: english, chinese: chinese, source: source))
        try context.save()
    }
    func completeLesson(_ lesson: Lesson) throws {
        let completions = try context.fetch(FetchDescriptor<LessonCompletion>())
        guard lesson.isUnlocked(completed: Set(completions.map(\.lessonID))), !completions.contains(where: { $0.lessonID == lesson.id }) else { return }
        var existing = Set(try context.fetch(FetchDescriptor<LearningCard>()).map(\.english))
        for phrase in lesson.phrases where existing.insert(phrase.english).inserted {
            context.addLearningCard(LearningCard(english: phrase.english, chinese: phrase.chinese, source: lesson.title))
        }
        context.insert(LessonCompletion(lesson.id))
        try context.save()
    }
    func deleteSentence(_ card: LearningCard) throws {
        for progress in try context.fetch(FetchDescriptor<SkillProgress>()) where progress.english == card.english { context.delete(progress) }
        context.delete(card)
        try context.save()
    }
    func recordSentence(_ card: LearningCard, skill: PracticeSkill, success: Bool) throws {
        let all = try context.fetch(FetchDescriptor<SkillProgress>())
        let item: SkillProgress
        if let previous = all.first(where: { $0.english == card.english && $0.skill == skill.rawValue }) { item = previous }
        else { item = SkillProgress(english: card.english, skill: skill.rawValue); context.insert(item) }
        item.record(success: success)
        try context.save()
    }
    func addWord(word: String, meaning: String, example: String) throws {
        let key = VocabularyWord.normalized(word)
        let existing = try context.fetch(FetchDescriptor<VocabularyWord>())
        guard !existing.contains(where: { $0.key == key }) else { return }
        context.insert(VocabularyWord(word: word, meaning: meaning, example: example))
        try context.save()
    }
    func deleteWord(_ word: VocabularyWord) throws {
        guard word.lessonID == 0 else { return }
        for item in try context.fetch(FetchDescriptor<WordReview>()) where item.wordKey == word.key { context.delete(item) }
        for item in try context.fetch(FetchDescriptor<WordStudyEvent>()) where item.wordKey == word.key { context.delete(item) }
        context.delete(word)
        try context.save()
    }
    func recordWord(_ word: VocabularyWord, mode: WordMode, success: Bool) throws -> Date {
        let all = try context.fetch(FetchDescriptor<WordReview>())
        let review: WordReview
        if let previous = all.first(where: { $0.wordKey == word.key && $0.mode == mode.rawValue }) { review = previous }
        else { review = WordReview(wordKey: word.key, mode: mode.rawValue); context.insert(review) }
        review.record(success)
        if word.firstStudiedAt == nil { word.firstStudiedAt = .now }
        context.insert(WordStudyEvent(wordKey: word.key, remembered: success, stageID: nil, mode: mode.rawValue))
        try context.save()
        return review.due
    }
    func saveCheck(question: String, response: String, independent: Bool) throws {
        context.insert(CheckRecord(question: question, response: response, independent: independent))
        try context.save()
    }
}

extension LearningRepository {
    /// 删除个人词后自动收束空阶段，防止恢复会话时找不到卡片。
    func prepareStages() throws {
        try seedVocabulary()
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let events = try context.fetch(FetchDescriptor<WordStudyEvent>())
        let stages = try context.fetch(FetchDescriptor<WordStudyStage>())
        let keys = Set(words.map(\.key))
        for stage in stages where stage.completedAt == nil && WordStagePlan.pendingKeys(stage: stage, events: events, existing: keys).isEmpty { stage.completedAt = .now }
        try context.save()
    }
    func resumeOrCreateStage() throws -> WordCardDeck? {
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let stages = try context.fetch(FetchDescriptor<WordStudyStage>(sortBy: [SortDescriptor(\.number)]))
        let events = try context.fetch(FetchDescriptor<WordStudyEvent>())
        let completed = Set(try context.fetch(FetchDescriptor<LessonCompletion>()).map(\.lessonID))
        if let active = stages.first(where: { $0.completedAt == nil }) {
            let lookup = Dictionary(words.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            let remaining = WordStagePlan.pendingKeys(stage: active, events: events, existing: Set(lookup.keys)).compactMap { lookup[$0] }
            if remaining.isEmpty { active.completedAt = .now; try context.save(); return nil }
            return WordCardDeck(words: remaining, stage: active)
        }
        let batch = WordStagePlan.newWords(words, completed: completed)
        guard !batch.isEmpty else { return nil }
        let stage = WordStudyStage(number: (stages.map(\.number).max() ?? 0) + 1, wordKeys: batch.map(\.key))
        context.insert(stage)
        try context.save()
        return WordCardDeck(words: batch, stage: stage)
    }
}

extension LearningRepository {
    func importMarkdown(_ sentences: [MarkdownSentence]) throws -> (added: Int, skipped: Int) {
        var existing = Set(try context.fetch(FetchDescriptor<LearningCard>()).map { $0.english.lowercased() })
        var added = 0, skipped = 0
        for sentence in sentences {
            guard existing.insert(sentence.english.lowercased()).inserted else { skipped += 1; continue }
            context.addLearningCard(LearningCard(english: sentence.english, chinese: sentence.chinese, source: "Markdown · \(sentence.section)"))
            added += 1
        }
        try context.save()
        return (added, skipped)
    }
}
