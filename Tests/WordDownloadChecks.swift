import Foundation
import SwiftData

final class WorkProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [PackWorkProgress] = []
    func append(_ update: PackWorkProgress) { lock.lock(); updates.append(update); lock.unlock() }
    func verify() {
        lock.lock(); defer { lock.unlock() }
        assert(updates.count >= 2)
        assert(updates.first!.fraction == 0 && updates.last!.fraction == 1)
        assert(updates.allSatisfy { (0...1).contains($0.fraction) && !$0.detail.isEmpty })
        assert(zip(updates, updates.dropFirst()).allSatisfy { $0.fraction <= $1.fraction })
    }
    var count: Int { lock.lock(); defer { lock.unlock() }; return updates.count }
}

@main struct WordDownloadChecks {
    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        assert(PackDownload.shouldRetry(URLError(.timedOut), attempt: 1))
        assert(!PackDownload.shouldRetry(URLError(.timedOut), attempt: 3))
        assert(PackDownload.shouldRetry(URLError(.networkConnectionLost), attempt: 2))
        assert(!PackDownload.shouldRetry(URLError(.cancelled), attempt: 1))
        assert(!PackDownload.shouldRetry(URLError(.notConnectedToInternet), attempt: 1))
        assert(!PackDownload.shouldRetry(URLError(.serverCertificateUntrusted), attempt: 1))
        let timeout = PackDownload.failureDescription(URLError(.timedOut), host: "example.test", attempts: 3)
        assert(timeout.contains("example.test") && timeout.contains("超时") && timeout.contains("3"))
        print("PASS: bounded retry policy, cancellation and actionable timeout diagnostics")
        var rows: [[String]] = []
        try WordPackParser.csv(Data("word,translation\r\n\"hello, friend\",\"say \"\"hello\"\"\nagain\"\r\n".utf8)) { rows.append($0) }
        assert(rows.count == 2 && rows[1] == ["hello, friend", "say \"hello\"\nagain"])
        do {
            _ = try WordPackParser.dictionary(Data("<html>not csv</html>".utf8), kind: .common)
            fatalError("HTML must be rejected")
        } catch is WordPackError {}
        do {
            _ = try WordPackParser.examples(Data([1, 2, 3]))
            fatalError("Invalid ZIP must be rejected")
        } catch is WordPackError {}
        let csv = try Data(contentsOf: URL(fileURLWithPath: args[1]), options: .mappedIfSafe)
        for kind in WordPackKind.allCases {
            let parseProgress = WorkProgressLog()
            let entries = try WordPackParser.dictionary(csv, kind: kind, progress: { parseProgress.append($0) })
            parseProgress.verify()
            assert(parseProgress.count > 100)
            assert(entries.count == kind.limit)
            assert(Set(entries.map { $0.word.lowercased() }).count == entries.count)
            assert(entries.allSatisfy { !$0.meaning.isEmpty })
            print("PASS: \(kind.id) parsed \(entries.count) unique entries")
        }
        let exampleProgress = WorkProgressLog()
        let examples = try WordPackParser.examples(Data(contentsOf: URL(fileURLWithPath: args[2])), progress: { exampleProgress.append($0) })
        exampleProgress.verify()
        assert(examples.count > 10000)
        assert(examples.allSatisfy { !$0.chinese.isEmpty && $0.attribution.contains("tatoeba.org") })
        print("PASS: decompressed and parsed \(examples.count) attributed examples")
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: VocabularyWord.self, WordReview.self, WordPackReceipt.self, configurations: config)
        let original = VocabularyWord(word: "coffee", meaning: "原有释义", example: "Keep my example.")
        original.firstStudiedAt = Date(timeIntervalSince1970: 12345)
        container.mainContext.insert(original)
        let review = WordReview(wordKey: "coffee", mode: "认词")
        review.record(true)
        container.mainContext.insert(review)
        try container.mainContext.save()
        let importer = WordPackImporter(modelContainer: container)
        let entries = [ParsedWord(word: "coffee", meaning: "咖啡", rank: 10), ParsedWord(word: "afternoon", meaning: "下午", rank: 20)]
        let first = try await importer.importWords(entries, kind: .common)
        assert(first.added == 1 && first.skipped == 1)
        let second = try await importer.importWords(entries, kind: .common)
        assert(second.added == 0 && second.skipped == 2)
        let matchProgress = WorkProgressLog()
        _ = try await importer.importExamples(examples, progress: { matchProgress.append($0) })
        matchProgress.verify()
        let check = ModelContext(container)
        let persisted = try check.fetch(FetchDescriptor<VocabularyWord>())
        assert(persisted.count == 2)
        let coffee = persisted.first { $0.key == "coffee" }!
        assert(coffee.meaning == "原有释义" && coffee.example == "Keep my example.")
        assert(coffee.firstStudiedAt == Date(timeIntervalSince1970: 12345))
        let afternoon = persisted.first { $0.key == "afternoon" }!
        assert(!afternoon.example.isEmpty && !afternoon.exampleTranslation.isEmpty && afternoon.exampleAttribution.contains("tatoeba.org"))
        let reviewCount = try check.fetchCount(FetchDescriptor<WordReview>())
        assert(reviewCount == 1)
        print("PASS: imports, deduplication, preservation of progress and examples, bilingual example matching")
        let batchProgress = WorkProgressLog()
        let batch = (0..<1000).map { ParsedWord(word: "fixture-\($0)", meaning: "测试", rank: $0) }
        let batchReport = try await importer.importWords(batch, kind: .extended, progress: { batchProgress.append($0) })
        batchProgress.verify()
        assert(batchProgress.count >= 5 && batchReport.added == 1000)
        print("PASS: parser, example matching and batch-import progress is monotonic and reaches 100% after saving")
        if args.contains("--network") {
            let downloaded = try await PackDownload.fetch(url: PackDownload.examplesURL, name: "smoke-\(UUID().uuidString).zip") { _, _ in }
            defer { try? FileManager.default.removeItem(at: downloaded) }
            let remoteExamples = try await WordPackParser.examplesFile(downloaded)
            assert(remoteExamples.count > 10000)
            print("PASS: real URLSession download, cache and local parsing")
        }
    }
}
