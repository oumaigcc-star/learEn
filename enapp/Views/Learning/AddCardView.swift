import SwiftUI
import SwiftData

struct AddCardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var cards: [LearningCard]
    @State private var viewModel = AddSentenceViewModel()
    var body: some View {
        NavigationStack {
            Form {
                PhotoTextImportSection(english: $viewModel.english, chinese: $viewModel.chinese)
                Section("英文 · 可粘贴") { TextEditor(text: $viewModel.english).frame(minHeight: 100) }
                Section("系统翻译") { TranslationControl(english: $viewModel.english, chinese: $viewModel.chinese) }
                TextCaptureSection(english: $viewModel.english)
                Section("中文含义或学习提示") { TextEditor(text: $viewModel.chinese).frame(minHeight: 80) }
                Section { Text("建议一次保存一个短句。保存后可以生成听力、提示口述和听写练习。").font(.footnote) }
                if viewModel.duplicate(in: cards) { Text("这句话已经在资料库中。") }
            }.scrollDismissesKeyboard(.immediately)
                .modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle("添加学习句子")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("保存") {
                        if viewModel.save(context: context) { dismiss() }
                    }.disabled(viewModel.cleaned.isEmpty || viewModel.duplicate(in: cards)) }
                }
        }
    }
}
