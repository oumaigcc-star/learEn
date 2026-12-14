import Foundation
import Observation
import Translation

/// TranslationSession 由 SwiftUI 系统任务提供；先准备语言资源，再翻译用户确认的快照。
@MainActor @Observable final class TextTranslationViewModel {
    var configuration: TranslationSession.Configuration?
    var busy = false
    var message: String?
    var confirmReplacement = false
    private(set) var requestedText = ""
    private var generation = UUID()
    func begin(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        requestedText = text; busy = true; message = "正在准备中英翻译资源…"; generation = UUID()
        if configuration != nil { configuration?.invalidate() }
        else { configuration = .init(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "zh-Hans")) }
    }
    func translate(using session: TranslationSession) async -> String? {
        let token = generation, text = requestedText
        defer { if token == generation { busy = false } }
        do {
            try await session.prepareTranslation()
            try Task.checkCancellation()
            guard token == generation else { return nil }
            message = "正在翻译…"
            let response = try await session.translate(text)
            try Task.checkCancellation()
            guard token == generation else { return nil }
            message = "翻译完成，请核对词义与语境。"
            return response.targetText
        } catch is CancellationError { return nil }
        catch { if token == generation { message = "翻译暂不可用：\(error.localizedDescription)" }; return nil }
    }
    func discardChangedSource() { message = "原文已变化，请重新翻译。" }
    func cancel() { generation = UUID(); configuration = nil; busy = false }
}
