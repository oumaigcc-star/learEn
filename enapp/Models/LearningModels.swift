import Foundation
import SwiftData

/// 同一表达的四种技能独立复习，不能以一次选择题代替全部掌握。
enum PracticeSkill: String, CaseIterable, Identifiable {
    case listening = "听懂", meaning = "理解", speaking = "说出", dictation = "听写"
    var id: String { rawValue }
}

/// 用户收藏的句子；数据层不依赖 SwiftUI。
@Model final class LearningCard {
    var english: String
    var chinese: String
    var source: String
    var createdAt: Date
    init(english: String, chinese: String, source: String = "个人采集") {
        self.english = english; self.chinese = chinese; self.source = source; createdAt = .now
    }
}

/// 句子技能进度。失败缩短到 10 分钟，成功逐步延长复习间隔。
@Model final class SkillProgress {
    var english: String
    var skill: String
    var successes: Int
    var attempts: Int
    var due: Date
    init(english: String, skill: String) {
        self.english = english; self.skill = skill; successes = 0; attempts = 0; due = .now
    }
    func record(success: Bool) {
        attempts += 1
        successes = success ? successes + 1 : 0
        let days = [1, 2, 4, 7, 14, 30][min(max(successes - 1, 0), 5)]
        due = Date.now.addingTimeInterval(success ? Double(days) * 86400 : 600)
    }
}

/// 课程完成标记用于顺序解锁，不代表语言能力认证。
@Model final class LessonCompletion {
    var lessonID: Int
    var date: Date
    init(_ id: Int) { lessonID = id; date = .now }
}

@Model final class CheckRecord {
    var question: String
    var response: String
    var independent: Bool
    var date: Date
    init(question: String, response: String, independent: Bool) {
        self.question = question; self.response = response; self.independent = independent; date = .now
    }
}

struct Phrase: Identifiable {
    var id: String { english }
    let english: String
    let chinese: String
}
struct Lesson: Identifiable {
    let id: Int
    let title: String
    let goal: String
    let note: String
    let phrases: [Phrase]
    static let all: [Lesson] = [
        Lesson(id: 1, title: "你好，第一次见面", goal: "打招呼并介绍自己", note: "先听句子，再替换姓名。I'm 是 I am 的缩写，表示“我是”。不必一次记住所有语法。", phrases: [.init(english: "Hello!", chinese: "你好！"), .init(english: "I'm Anna.", chinese: "我是安娜。"), .init(english: "Nice to meet you.", chinese: "很高兴认识你。")]),
        Lesson(id: 2, title: "聊聊你来自哪里", goal: "询问和回答来自哪里", note: "Where 用来问地点。from 表示来自；把 China 换成你熟悉的国家。", phrases: [.init(english: "Where are you from?", chinese: "你来自哪里？"), .init(english: "I'm from China.", chinese: "我来自中国。"), .init(english: "And you?", chinese: "你呢？")]),
        Lesson(id: 3, title: "没听懂也能交流", goal: "请对方重复或说慢一点", note: "交流中可以主动请求帮助。先熟练使用这几句，再继续新的话题。", phrases: [.init(english: "Sorry, I don't understand.", chinese: "抱歉，我没听懂。"), .init(english: "Could you say that again?", chinese: "你能再说一遍吗？"), .init(english: "Please speak slowly.", chinese: "请说慢一点。")]),
        Lesson(id: 4, title: "买一杯饮料", goal: "点饮料并表达感谢", note: "I'd like 表示“我想要”，适合礼貌点单。替换 water、tea、coffee 练习。", phrases: [.init(english: "I'd like a coffee, please.", chinese: "请给我一杯咖啡。"), .init(english: "How much is it?", chinese: "多少钱？"), .init(english: "Thank you!", chinese: "谢谢！")]),
        Lesson(id: 5, title: "找到想去的地方", goal: "询问位置和方向", note: "Where is 后面接你想找的地方。听到 left 是左，right 是右。", phrases: [.init(english: "Where is the station?", chinese: "车站在哪里？"), .init(english: "Turn left.", chinese: "向左转。"), .init(english: "Is it near here?", chinese: "离这里近吗？")]),
        Lesson(id: 6, title: "说说自己的日常", goal: "描述喜好并接续话题", note: "I like 后面可以接事物。用 What about you? 邀请对方继续聊。", phrases: [.init(english: "I like music.", chinese: "我喜欢音乐。"), .init(english: "I work in Shanghai.", chinese: "我在上海工作。"), .init(english: "What about you?", chinese: "你呢？")])
    ] + additional

    func isUnlocked(completed: Set<Int>) -> Bool {
        completed.contains(id) || (1..<id).allSatisfy { completed.contains($0) }
    }
}

