import SwiftUI

private struct ExtractedWord: Identifiable { let id = UUID(); let word: String; let example: String }

/// 识别结果先进入预览，确认后写入表单；提取的词会进入既有的添加单词流程。
struct TextCaptureSection: View {
    @Binding var english: String
    @State private var viewModel = TextCaptureViewModel()
    @State private var selected: ExtractedWord?
    @State private var confirmSpeech = false
    var body: some View {
        Section("语音录入") {
            Button(viewModel.speech.recording ? "停止录音" : "开始英语语音录入", systemImage: viewModel.speech.recording ? "stop.circle" : "mic") {
                if viewModel.speech.recording { viewModel.speech.finish() }
                else { Task { await viewModel.speech.start() } }
            }
            .disabled(viewModel.speech.preparing || viewModel.speech.finalizing)
            if viewModel.speech.preparing { ProgressView("正在准备语音录入…") }
            if viewModel.speech.recording { ProgressView("正在听你说英语…") }
            if viewModel.speech.finalizing { ProgressView("正在整理识别文字…") }
            if let message = viewModel.speech.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            if !viewModel.speech.transcript.isEmpty {
                Text(viewModel.speech.transcript).textSelection(.enabled)
                Button("使用识别文字") {
                    if english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { english = viewModel.speech.transcript }
                    else { confirmSpeech = true }
                }.disabled(viewModel.speech.recording || viewModel.speech.finalizing)
            }
        }
        Section("提取词汇") {
            Button("从英文中提取候选词", systemImage: "text.magnifyingglass") { viewModel.extract(english) }
                .disabled(english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            ForEach(viewModel.candidates, id: \.self) { word in
                Button {
                    viewModel.speech.cancel()
                    selected = ExtractedWord(word: word, example: viewModel.example(for: word, in: english))
                } label: { HStack { Text(word); Spacer(); Image(systemName: "plus.circle") } }
            }
            Text("系统按词性与词形提出候选词，点击可填写或翻译中文含义后收藏。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $selected) { item in AddWordView(initialWord: item.word, initialExample: item.example) }
        .confirmationDialog("英文栏已有内容", isPresented: $confirmSpeech, titleVisibility: .visible) {
            Button("替换英文") { english = viewModel.speech.transcript }
            Button("追加到末尾") { english += "\n" + viewModel.speech.transcript }
            Button("取消", role: .cancel) {}
        }
        .onDisappear { viewModel.speech.cancel() }
    }
}
