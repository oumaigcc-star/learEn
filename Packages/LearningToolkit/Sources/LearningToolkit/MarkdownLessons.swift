import Foundation
import Markdown
import Algorithms

public struct MarkdownSentence: Equatable, Sendable, Identifiable {
    public var id: String { english.lowercased() }
    public let english: String
    public let chinese: String
    public let section: String
}
public enum MarkdownLessons {
    /// 导入格式为段落“英文 | 中文”，也支持相邻的英文、中文段落；代码块不当作教材。
    public static func parse(_ source: String) -> [MarkdownSentence] {
        let document = Document(parsing: source)
        var section = "导入材料"
        var pending: String?
        var result = [MarkdownSentence]()
        func append(_ en: String, _ zh: String) {
            let en = en.trimmingCharacters(in: .whitespacesAndNewlines)
            guard en.range(of: "[A-Za-z]", options: .regularExpression) != nil else { return }
            result.append(MarkdownSentence(english: en, chinese: zh.trimmingCharacters(in: .whitespacesAndNewlines), section: section))
        }
        func flush() { if let pending { append(pending, "") }; pending = nil }
        func visit(_ node: any Markup) {
            if let heading = node as? Heading { flush(); section = text(heading); return }
            if node is CodeBlock || node is HTMLBlock { return }
            if let paragraph = node as? Paragraph {
                for line in text(paragraph).split(whereSeparator: \.isNewline) {
                    let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                    if parts.count == 2 { flush(); append(String(parts[0]), String(parts[1])); continue }
                    let value = String(line)
                    if value.range(of: "[\\p{Han}]", options: .regularExpression) != nil, let en = pending {
                        append(en, value); pending = nil
                    } else { flush(); pending = value }
                }
                return
            }
            for child in node.children { visit(child) }
        }
        visit(document); flush()
        return Array(result.uniqued(on: { $0.english.lowercased() }).prefix(300))
    }
    private static func text(_ node: any Markup) -> String {
        if let value = node as? Markdown.Text { return value.string }
        if let value = node as? InlineCode { return value.code }
        if node is SoftBreak || node is LineBreak { return "\n" }
        return node.children.map(text).joined()
    }
}
