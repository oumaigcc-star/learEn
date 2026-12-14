import Foundation
import SwiftData

/// 一次事务保存卡片结果、复习时间和阶段完成状态；同阶段重复提交幂等。
@MainActor enum WordCardRecorder {
    @discardableResult static func record(word: VocabularyWord, remembered: Bool, stage: WordStudyStage?, context: ModelContext) throws -> Bool {
        let allEvents = try context.fetch(FetchDescriptor<WordStudyEvent>())
        if let stage, let previous = allEvents.first(where: { $0.stageID == stage.id && $0.wordKey == word.key }) {
            return previous.remembered
        }
        let key = word.key, mode = WordMode.meaning.rawValue
        var request = FetchDescriptor<WordReview>(predicate: #Predicate { $0.wordKey == key && $0.mode == mode })
        request.fetchLimit = 1
        let review: WordReview
        if let previous = try context.fetch(request).first { review = previous }
        else { review = WordReview(wordKey: key, mode: mode); context.insert(review) }
        review.record(remembered)
        if word.firstStudiedAt == nil { word.firstStudiedAt = .now }
        let event = WordStudyEvent(wordKey: key, remembered: remembered, stageID: stage?.id)
        context.insert(event)
        if let stage {
            let keys = stage.wordKeys
            let existing = try context.fetch(FetchDescriptor<VocabularyWord>(predicate: #Predicate { keys.contains($0.key) }))
            if WordStagePlan.pendingKeys(stage: stage, events: allEvents + [event], existing: Set(existing.map(\.key))).isEmpty {
                stage.completedAt = .now
            }
        }
        try context.save()
        return remembered
    }
}
