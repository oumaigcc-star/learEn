import Foundation
import Observation
import SwiftData
import LearningToolkit

/// 先在后台解析，再让用户选择；导入复用既有句子和技能进度模型。
@MainActor @Observable final class MarkdownImportViewModel: LearningViewModel {
    var choosingFile = false
    var reading = false
    var candidates: [MarkdownSentence] = []
    var selected = Set<String>()
    var result = ""
    var file: URL?
    var fileID = UUID()
    func choose(_ url: URL) { file = url; fileID = UUID() }
    func load(_ url: URL) async {
        reading = true; result = ""; candidates = []; selected = []
        let access = url.startAccessingSecurityScopedResource()
        defer { reading = false; if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let worker = Task.detached {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 2_000_000 else { throw WordPackError.invalid("Markdown 文件请控制在 2 MB 以内。") }
                let text = try String(contentsOf: url, encoding: .utf8)
                return MarkdownLessons.parse(text)
            }
            let values = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
            try Task.checkCancellation()
            candidates = values; selected = Set(values.map(\.id))
            result = values.isEmpty ? "未找到可导入的英文段落，请参考下方格式。" : "解析到 \(values.count) 条，可核对并选择导入。"
        } catch is CancellationError {} catch { failure = error.localizedDescription }
    }
    func toggle(_ id: String) { if !selected.insert(id).inserted { selected.remove(id) } }
    func save(context: ModelContext) {
        perform(in: context) {
            let summary = try $0.importMarkdown(candidates.filter { selected.contains($0.id) })
            result = "导入完成：新增 \(summary.added) 条，重复跳过 \(summary.skipped) 条。"
            candidates = []; selected = []
        }
    }
}
