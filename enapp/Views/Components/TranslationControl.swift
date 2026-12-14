import SwiftUI
import Translation

/// 系统翻译桥接，已有中文在确认后才覆盖；迟到结果不会写入已改变的原文。
struct TranslationControl: View {
    @Binding var english: String
    @Binding var chinese: String
    @State private var viewModel = TextTranslationViewModel()
    @State private var originalChinese = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(viewModel.busy ? "正在翻译…" : "翻译成中文", systemImage: "character.bubble") {
                if chinese.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { begin() }
                else { viewModel.confirmReplacement = true }
            }.disabled(viewModel.busy || english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if viewModel.busy { ProgressView() }
            if let message = viewModel.message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
        .confirmationDialog("翻译将替换已有中文内容", isPresented: $viewModel.confirmReplacement, titleVisibility: .visible) {
            Button("翻译并替换") { begin() }
            Button("取消", role: .cancel) {}
        }
        .translationTask(viewModel.configuration) { session in
            if let result = await viewModel.translate(using: session) {
                guard english.trimmingCharacters(in: .whitespacesAndNewlines) == viewModel.requestedText else { viewModel.discardChangedSource(); return }
                guard chinese == originalChinese else { viewModel.message = "中文内容已更改，已保留你的输入。"; return }
                chinese = result
            }
        }
        .onDisappear { viewModel.cancel() }
    }
    private func begin() { originalChinese = chinese; viewModel.begin(english) }
}
