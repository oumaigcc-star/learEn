import SwiftUI
import SwiftData
import LearningToolkit
import UniformTypeIdentifiers

struct MarkdownImportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var viewModel = MarkdownImportViewModel()
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("选择 Markdown 文件", systemImage: "doc.text") { viewModel.choosingFile = true }.disabled(viewModel.reading)
                    if viewModel.reading { ProgressView("正在解析学习材料…") }
                    if !viewModel.result.isEmpty { Text(viewModel.result).font(.subheadline).foregroundStyle(.secondary) }
                }
                if !viewModel.candidates.isEmpty {
                    Section("选择需要保存的表达") {
                        ForEach(viewModel.candidates) { item in
                            Button { viewModel.toggle(item.id) } label: {
                                HStack(alignment: .top) {
                                    Image(systemName: viewModel.selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(item.english).foregroundStyle(.primary)
                                        if !item.chinese.isEmpty { Text(item.chinese).foregroundStyle(.secondary) }
                                        Text(item.section).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    Button("导入所选 \(viewModel.selected.count) 条") { viewModel.save(context: context) }.disabled(viewModel.selected.isEmpty)
                }
                Section("文件格式示例") {
                    Text("# At a café\n\nI'd like a coffee. | 请给我一杯咖啡。\n\nCould I have the menu? | 可以给我菜单吗？")
                        .font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    Text("支持标题、列表及相邻的英汉段落。导入为句子卡并创建复习记录；不会改变原有 100 节课程的解锁顺序。单次最多 300 条。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.modifier(PaperListStyle()).navigationTitle("导入 Markdown")
                .toolbar { Button("完成") { dismiss() } }
                .fileImporter(isPresented: $viewModel.choosingFile, allowedContentTypes: [.plainText, .text]) { result in
                    switch result {
                    case .success(let url): viewModel.choose(url)
                    case .failure(let error): viewModel.failure = error.localizedDescription
                    }
                }
                .task(id: viewModel.fileID) { if let file = viewModel.file { await viewModel.load(file) } }
                .modifier(SaveErrorAlert(message: $viewModel.failure))
        }
    }
}
