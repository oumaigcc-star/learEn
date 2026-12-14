import SwiftData

/// 为新句子同时创建四项技能记录。事务提交由调用方的 Repository 统一负责。
@MainActor extension ModelContext {
    func addLearningCard(_ card: LearningCard) {
        insert(card)
        for skill in PracticeSkill.allCases {
            insert(SkillProgress(english: card.english, skill: skill.rawValue))
        }
    }
}
