import Foundation
import Observation
import SwiftData

/// 页面可观察状态的共同错误边界；依赖在操作时传入，便于使用临时数据库测试。
@MainActor @Observable class LearningViewModel {
    var failure: String?
    @discardableResult func perform(in context: ModelContext, _ action: (LearningRepository) throws -> Void) -> Bool {
        do { try action(LearningRepository(context: context)); return true }
        catch { context.rollback(); failure = error.localizedDescription; return false }
    }
}

@MainActor @Observable final class TodayViewModel {
    func nextLesson(_ completions: [LessonCompletion]) -> Lesson? {
        Lesson.all.first { lesson in !completions.contains { $0.lessonID == lesson.id } }
    }
    func dueReviews(_ progress: [SkillProgress]) -> [SkillProgress] {
        progress.filter { $0.due <= .now }.sorted { $0.due < $1.due }
    }
}

@MainActor @Observable final class LessonViewModel: LearningViewModel {
    let speaker = Speaker()
    func add(_ phrase: Phrase, lesson: Lesson, context: ModelContext) {
        perform(in: context) { try $0.addSentence(english: phrase.english, chinese: phrase.chinese, source: lesson.title) }
    }
    func complete(_ lesson: Lesson, context: ModelContext) { perform(in: context) { try $0.completeLesson(lesson) } }
}

@MainActor @Observable final class SentenceLibraryViewModel: LearningViewModel {
    var adding = false
    var importingMarkdown = false
    var search = ""
    func filtered(_ cards: [LearningCard]) -> [LearningCard] {
        cards.filter { search.isEmpty || $0.english.localizedCaseInsensitiveContains(search) || $0.chinese.contains(search) }
    }
    func delete(_ card: LearningCard, context: ModelContext) { perform(in: context) { try $0.deleteSentence(card) } }
}

@MainActor @Observable final class AddSentenceViewModel: LearningViewModel {
    var english = ""
    var chinese = ""
    var cleaned: String { english.trimmingCharacters(in: .whitespacesAndNewlines) }
    func duplicate(in cards: [LearningCard]) -> Bool { cards.contains { $0.english.lowercased() == cleaned.lowercased() } }
    func save(context: ModelContext) -> Bool {
        guard !cleaned.isEmpty else { return false }
        return perform(in: context) { try $0.addSentence(english: cleaned, chinese: chinese.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }
}

/// 听写只比对内容，不将语音转写或文本匹配解释为发音评分。
@MainActor @Observable final class SentencePracticeViewModel: LearningViewModel {
    var skill = PracticeSkill.listening
    var revealed = false
    var answer = ""
    var feedback = ""
    var recorded = false
    let speaker = Speaker()
    func record(_ success: Bool, card: LearningCard, context: ModelContext) {
        guard !recorded else { return }
        if perform(in: context, { try $0.recordSentence(card, skill: skill, success: success) }) {
            recorded = true
            feedback = success ? "已记录，稍后按间隔复习。" : "已记录，10 分钟后再试一次。"
        }
    }
    func check(_ card: LearningCard, context: ModelContext) {
        revealed = true
        record(Self.normalized(answer) == Self.normalized(card.english), card: card, context: context)
    }
    func reveal(_ card: LearningCard, context: ModelContext) {
        revealed = true
        if skill == .dictation { record(false, card: card, context: context) }
    }
    func reset() { revealed = false; answer = ""; feedback = ""; recorded = false; speaker.stop() }
    static func normalized(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: "’", with: "'").components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }
    var instruction: String {
        switch skill {
        case .listening: "先听英文，在心里说出意思。"
        case .meaning: "先读英文，回忆它的含义。"
        case .speaking: "根据中文提示，开口说英文。"
        case .dictation: "听一句，写下你听到的英文。"
        }
    }
}

@MainActor @Observable final class CheckViewModel: LearningViewModel {
    var index = 0
    var response = ""
    var showHint = false
    var saved = false
    let tasks = [
        ("你在旅途中认识了一位新朋友。用自己的姓名和国家介绍自己，再问问对方来自哪里。", "试着用 I'm…、I'm from…、Where… 组织两三句话。"),
        ("你想买两杯茶，并询问价格。请向店员表达需求。", "可以从 I'd like… 开始。两杯茶可以说 two cups of tea。"),
        ("对方说得太快，你没听懂。请对方放慢速度或再说一遍。", "试着回忆 Please… 或 Could you… 的表达。"),
        ("你想去附近的酒店。向路人询问位置，并问是否离这里近。", "把学过的 station 换成 hotel，再问距离。")
    ]
    func next() { index = (index + 1) % tasks.count; response = ""; showHint = false; saved = false }
    func save(_ independent: Bool, context: ModelContext) {
        guard !saved, !response.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        saved = perform(in: context) { try $0.saveCheck(question: tasks[index].0, response: response, independent: independent && !showHint) }
    }
}

/// 课程分组和解锁判定集中在展示模型；锁定规则本身由 Lesson 的领域方法定义。
@MainActor @Observable final class RouteViewModel {
    let stages = ["基础起步", "生活应用", "工作与日常", "经历与交流", "综合运用"]
    func lessons(in stage: Int) -> [Lesson] { Lesson.all.filter { ($0.id - 1) / 20 == stage } }
    func completed(_ lesson: Lesson, in records: [LessonCompletion]) -> Bool { records.contains { $0.lessonID == lesson.id } }
    func unlocked(_ lesson: Lesson, in records: [LessonCompletion]) -> Bool { lesson.isUnlocked(completed: Set(records.map(\.lessonID))) }
}
