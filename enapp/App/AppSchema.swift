import SwiftData

/// 唯一的持久化模型注册清单。移动源码目录不改变类型名或存储字段，无需清空数据库。
enum AppSchema {
    static let models: [any PersistentModel.Type] = [
        LearningCard.self, SkillProgress.self, LessonCompletion.self, CheckRecord.self,
        VocabularyWord.self, WordReview.self, WordPackReceipt.self,
        WordStudyStage.self, WordStudyEvent.self
    ]
}
