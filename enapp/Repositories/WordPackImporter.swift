import Foundation
import SwiftData
import LearningToolkit

struct PackImportReport: Sendable {
    var added = 0
    var updated = 0
    var skipped = 0
}

/// 后台数据库仓库：每 250 条提交后报告进度，取消时保留已提交批次。
@ModelActor actor WordPackImporter {
    func importWords(_ entries: [ParsedWord], kind: WordPackKind, progress: @Sendable (PackWorkProgress) -> Void = { _ in }) async throws -> PackImportReport {
        progress(PackWorkProgress(fraction: 0, detail: "正在读取本地词库，检查重复词…"))
        let words = try modelContext.fetch(FetchDescriptor<VocabularyWord>())
        var existing = Dictionary(words.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var report = PackImportReport()
        var processed = 0
        for batch in LearningAlgorithms.batches(entries, size: 250) {
            try Task.checkCancellation()
            for entry in batch {
                let key = VocabularyWord.normalized(entry.word)
                if existing[key] != nil { report.skipped += 1; continue }
                let word = VocabularyWord(word: entry.word, meaning: entry.meaning, example: "")
                word.sourceName = "ECDICT · MIT"
                word.sourceURL = "https://github.com/skywind3000/ECDICT"
                word.packID = kind.rawValue
                word.frequencyRank = entry.rank
                modelContext.insert(word); existing[key] = word; report.added += 1
            }
            try modelContext.save()
            processed += batch.count
            // 最终 receipt 尚未提交时不提前报告 100%。
            progress(PackWorkProgress(fraction: min(0.99, Double(processed) / Double(max(entries.count, 1))), detail: "已处理 \(processed.formatted()) / \(entries.count.formatted()) 个 · 新增 \(report.added.formatted()) · 重复 \(report.skipped.formatted())"))
            await Task.yield()
        }
        try receipt(id: kind.rawValue, title: kind.title, count: entries.count)
        try modelContext.save()
        progress(PackWorkProgress(fraction: 1, detail: "已保存 \(entries.count.formatted()) / \(entries.count.formatted()) 个 · 新增 \(report.added.formatted()) · 重复 \(report.skipped.formatted())"))
        return report
    }

    func importExamples(_ examples: [ParsedExample], progress: @Sendable (PackWorkProgress) -> Void = { _ in }) async throws -> PackImportReport {
        progress(PackWorkProgress(fraction: 0, detail: "正在建立词汇匹配索引…"))
        let words = try modelContext.fetch(FetchDescriptor<VocabularyWord>())
        var byToken: [String: [Int]] = [:]
        // 只索引缺少例句的词，不覆盖课程或用户自己的例句。
        for (index, word) in words.enumerated() where word.example.isEmpty {
            let first = word.key.split(whereSeparator: { !$0.isLetter && $0 != "'" }).first.map(String.init) ?? ""
            byToken[first, default: []].append(index)
        }
        var updated = Set<String>(), report = PackImportReport()
        for (index, example) in examples.enumerated() {
            if index % 250 == 0 {
                try Task.checkCancellation(); try modelContext.save()
                progress(PackWorkProgress(fraction: Double(index) / Double(max(examples.count, 1)), detail: "已匹配 \(index.formatted()) / \(examples.count.formatted()) 组例句 · 已补充 \(report.updated.formatted()) 个词"))
                await Task.yield()
            }
            let sentence = " " + example.english.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" }).joined(separator: " ") + " "
            for token in Set(sentence.split(separator: " ").map(String.init)) {
                for wordIndex in byToken[token] ?? [] {
                    let word = words[wordIndex]
                    guard !updated.contains(word.key), word.example.isEmpty else { continue }
                    let normalized = word.key.split(whereSeparator: { !$0.isLetter && $0 != "'" }).joined(separator: " ")
                    guard !normalized.isEmpty, sentence.contains(" " + normalized + " ") else { continue }
                    word.example = example.english
                    word.exampleTranslation = example.chinese
                    word.exampleAttribution = example.attribution
                    updated.insert(word.key); report.updated += 1
                }
            }
        }
        report.skipped = words.filter { $0.example.isEmpty }.count
        try receipt(id: "examples", title: "Tatoeba 双语例句", count: report.updated)
        try modelContext.save()
        progress(PackWorkProgress(fraction: 1, detail: "例句匹配完成，已保存 \(report.updated.formatted()) 个词的例句"))
        return report
    }
    private func receipt(id: String, title: String, count: Int) throws {
        let all = try modelContext.fetch(FetchDescriptor<WordPackReceipt>())
        if let previous = all.first(where: { $0.packID == id }) { previous.date = .now; previous.count = count }
        else { modelContext.insert(WordPackReceipt(packID: id, title: title, count: count)) }
    }
}

