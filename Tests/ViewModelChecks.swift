import Foundation
import SwiftData
import Observation
import LearningToolkit

@main struct ViewModelChecks {
    @MainActor static func main() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: LearningCard.self, SkillProgress.self, LessonCompletion.self, CheckRecord.self, VocabularyWord.self, WordReview.self, WordPackReceipt.self, WordStudyStage.self, WordStudyEvent.self, configurations: config)
        let context = container.mainContext

        let add = AddSentenceViewModel()
        add.english = "  Hello, friend!  "; add.chinese = "你好，朋友"
        let sentenceSaved = add.save(context: context)
        assert(sentenceSaved)
        let cards = try context.fetch(FetchDescriptor<LearningCard>())
        assert(cards.count == 1 && cards[0].english == "Hello, friend!")
        assert(add.duplicate(in: cards))
        let initialSkills = try context.fetchCount(FetchDescriptor<SkillProgress>())
        assert(initialSkills == 4)
        let practice = SentencePracticeViewModel()
        practice.skill = .dictation; practice.answer = "hello FRIEND"
        practice.check(cards[0], context: context)
        assert(practice.recorded && practice.failure == nil)
        practice.record(true, card: cards[0], context: context)
        let listening = try context.fetch(FetchDescriptor<SkillProgress>()).first { $0.skill == "听写" }!
        assert(listening.attempts == 1)
        practice.reset(); practice.reveal(cards[0], context: context)
        assert(listening.attempts == 2 && listening.successes == 0)

        let lesson = LessonViewModel()
        lesson.complete(Lesson.all[2], context: context)
        assert(tryCountLessons(context) == 0) // Locked lessons cannot be completed through the ViewModel.
        lesson.complete(Lesson.all[0], context: context)
        lesson.complete(Lesson.all[0], context: context)
        assert(tryCountLessons(context) == 1)
        let check = CheckViewModel()
        check.response = "I would like tea."; check.showHint = true
        check.save(true, context: context)
        assert(check.saved)
        let checkRecords = try context.fetch(FetchDescriptor<CheckRecord>())
        assert(checkRecords.first?.independent == false)

        let vocabulary = VocabularyViewModel()
        vocabulary.prepare(context: context)
        vocabulary.beginStage(context: context)
        let deck = vocabulary.deck!
        assert(!deck.words.isEmpty && deck.words.count <= 10)
        let card = SwipeWordCardViewModel()
        let first = card.record(true, word: deck.words[0], stage: deck.stage, context: context)
        assert(first == true && card.busy)
        let repeatedSwipe = card.record(false, word: deck.words[0], stage: deck.stage, context: context)
        assert(repeatedSwipe == nil)
        let before = try context.fetchCount(FetchDescriptor<WordStudyEvent>())
        assert(before == 1)
        let history = WordHistoryViewModel()
        let words = try context.fetch(FetchDescriptor<VocabularyWord>())
        let events = try context.fetch(FetchDescriptor<WordStudyEvent>())
        history.scope = "记住了"
        assert(history.filtered(words, events: events).count == 1)
        history.scope = "待加强"
        assert(history.filtered(words, events: events).isEmpty)
        let deckModel = WordDeckViewModel()
        deckModel.advance(true); deckModel.advance(false)
        assert(deckModel.index == 2 && deckModel.remembered == 1 && deckModel.retry == 1)
        let spelling = WordPracticeViewModel()
        spelling.reveal(deck.words[0], mode: .spelling, context: context)
        assert(spelling.feedback != nil)

        let suite = "enapp-mvvm-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.darkMode = true; settings.dailyMinutes = 30
        let reloaded = AppSettings(defaults: defaults)
        assert(reloaded.darkMode && reloaded.dailyMinutes == 30)
        let course = CourseViewModel(course: Course.all[0], defaults: defaults)
        course.completed = true
        assert(CourseViewModel(course: Course.all[0], defaults: defaults).completed)
        course.error = "failure"; course.reload()
        assert(course.error == nil && course.loading)

        let downloads = WordDownloadsViewModel()
        downloads.start(.common)
        let old = downloads.job!
        downloads.phase = .parse
        let callback = downloads.workProgress(old, phase: .parse)
        callback(PackWorkProgress(fraction: 0.4, detail: "fixture"))
        for _ in 0..<50 {
            if downloads.progress == 0.4 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        assert(downloads.progress == 0.4)
        downloads.cancel(); downloads.start(.extended)
        callback(PackWorkProgress(fraction: 0.9, detail: "stale"))
        for _ in 0..<10 { await Task.yield() }
        assert(downloads.progress == nil && downloads.detail != "stale")
        let fixture = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("words-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: fixture) }
        try "word,translation,bnc,frq\nfixtureimport,导入,1,1\n".write(to: fixture, atomically: true, encoding: .utf8)
        downloads.fileKind = .common; downloads.selectFile(fixture)
        await downloads.run(downloads.job!, context: context)
        assert(downloads.job == nil && downloads.result.contains("导入完成"))
        let phrases = EnglishTextAnalysis.sentences("I read books. You like tea.")
        assert(phrases.count == 2)
        let candidates = EnglishTextAnalysis.candidateWords("The friendly teacher reads books. The teacher smiles.")
        assert(candidates.contains("teacher") && Set(candidates).count == candidates.count)
        let markdown = MarkdownLessons.parse("# Test\n\nGood evening. | 晚上好。")
        let imported = try LearningRepository(context: context).importMarkdown(markdown)
        let repeated = try LearningRepository(context: context).importMarkdown(markdown)
        assert(imported.added == 1 && repeated.skipped == 1)
        let search = DebouncedSearch()
        let consumer = Task { await search.observe() }
        for _ in 0..<5 { await Task.yield() }
        search.text = "coffee"
        try await Task.sleep(for: .milliseconds(350))
        assert(search.query == "coffee")
        consumer.cancel(); await consumer.value
        let restarted = Task { await search.observe() }
        for _ in 0..<5 { await Task.yield() }
        search.text = "tea"
        try await Task.sleep(for: .milliseconds(350))
        assert(search.query == "tea")
        restarted.cancel(); await restarted.value
        print("PASS: Natural Language extraction, Markdown deduplicated import and search cancellation/re-entry")
        print("PASS: MVVM save commands, duplicate guards, course locking, hint policy, card state, history filtering, preferences, stale progress callbacks and local-file import")
    }
    @MainActor static func tryCountLessons(_ context: ModelContext) -> Int { try! context.fetchCount(FetchDescriptor<LessonCompletion>()) }
}
