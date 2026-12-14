import Foundation
import SwiftData

@main struct WordStageChecks {
    @MainActor static func main() throws {
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("enapp-stage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = folder.appendingPathComponent("words.store")
        try writeStage(store)
        let container = try makeContainer(store)
        let context = container.mainContext
        let stages = try context.fetch(FetchDescriptor<WordStudyStage>())
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let events = try context.fetch(FetchDescriptor<WordStudyEvent>())
        assert(stages.count == 1 && events.count == 2)
        let stage = stages[0]
        let keys = Set(words.map(\.key))
        let remaining = WordStagePlan.pendingKeys(stage: stage, events: events, existing: keys)
        assert(remaining.count == 8 && stage.completedAt == nil)
        assert(words.filter { $0.firstStudiedAt != nil }.count == 2)
        for key in remaining {
            try WordCardRecorder.record(word: words.first { $0.key == key }!, remembered: true, stage: stage, context: context)
        }
        assert(stage.completedAt != nil)
        let reviews = try context.fetch(FetchDescriptor<WordReview>())
        let failed = reviews.first { $0.wordKey == stage.wordKeys[1] }!
        assert(failed.streak == 0 && failed.due.timeIntervalSinceNow < 601 && failed.due.timeIntervalSinceNow > 590)
        let savedEvents = try context.fetch(FetchDescriptor<WordStudyEvent>())
        assert(savedEvents.count == 10)
        assert(WordStagePlan.pendingKeys(stage: stage, events: savedEvents, existing: keys).isEmpty)
        try WordCardRecorder.record(word: words.first { $0.key == stage.wordKeys[0] }!, remembered: false, stage: stage, context: context)
        assert(tryCount(context) == 10) // A repeated swipe must not record a card twice.
        let next = WordStagePlan.newWords(words, completed: [])
        assert(next.count == 2 && Set(next.map(\.key)).isDisjoint(with: Set(stage.wordKeys)))
        let revisit = words.first { $0.key == stage.wordKeys[1] }!
        try WordCardRecorder.record(word: revisit, remembered: true, stage: nil, context: context)
        let latest = WordStagePlan.latestEvents(try context.fetch(FetchDescriptor<WordStudyEvent>()))
        assert(latest[revisit.key]?.remembered == true)
        let missing = WordStagePlan.pendingKeys(stage: WordStudyStage(number: 3, wordKeys: ["deleted"]), events: [], existing: keys)
        assert(missing.isEmpty)
        print("PASS: 10-word stages, persisted pause/resume, left/right records, retry scheduling, stage completion, duplicate-swipe guard, next-stage selection and history")
    }
    @MainActor static func tryCount(_ context: ModelContext) -> Int { try! context.fetchCount(FetchDescriptor<WordStudyEvent>()) }
    @MainActor static func makeContainer(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: VocabularyWord.self, WordReview.self, WordStudyStage.self, WordStudyEvent.self, configurations: ModelConfiguration(url: url))
    }
    @MainActor static func writeStage(_ url: URL) throws {
        let container = try makeContainer(url), context = container.mainContext
        for index in 0..<12 { context.insert(VocabularyWord(word: "word\(index)", meaning: "测试", example: "")) }
        let locked = VocabularyWord(word: "locked", meaning: "未解锁", example: "", lessonID: 100)
        context.insert(locked)
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let batch = WordStagePlan.newWords(words, completed: [])
        assert(batch.count == 10 && !batch.contains { $0.key == "locked" })
        let stage = WordStudyStage(number: 1, wordKeys: batch.map(\.key))
        context.insert(stage)
        try context.save()
        try WordCardRecorder.record(word: batch[0], remembered: true, stage: stage, context: context)
        try WordCardRecorder.record(word: batch[1], remembered: false, stage: stage, context: context)
        assert(stage.completedAt == nil)
    }
}
