import Foundation

/// 下载和后台处理之间传递的不可变 DTO；可安全跨 actor 传递。
enum WordPackKind: String, CaseIterable, Identifiable, Sendable {
    case common, extended, phrases
    nonisolated var id: String { rawValue }
    nonisolated var title: String {
        switch self { case .common: "常用词汇 · 最多 5,000 词"; case .extended: "进阶词汇 · 最多 20,000 词"; case .phrases: "词组与短语 · 最多 2,000 条" }
    }
    nonisolated var limit: Int { switch self { case .common: 5000; case .extended: 20000; case .phrases: 2000 } }
}
struct ParsedWord: Sendable {
    let word: String
    let meaning: String
    let rank: Int
}
struct ParsedExample: Sendable {
    let english: String
    let chinese: String
    let attribution: String
}
enum WordPackError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { switch self { case .invalid(let message): message } }
}

struct PackWorkProgress: Sendable {
    let fraction: Double
    let detail: String
}

