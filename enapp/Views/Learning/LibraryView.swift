import SwiftUI
import SwiftData

struct LibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \LearningCard.createdAt, order: .reverse) private var cards: [LearningCard]
    @State private var viewModel = SentenceLibraryViewModel()
    var body: some View {
        List {
            Section { Text("一条句子，四种练法。听懂、理解、说出与听写分别记录。").font(.subheadline).foregroundStyle(.secondary) }
            if cards.isEmpty { ContentUnavailableView("从一句话开始", systemImage: "text.badge.plus", description: Text("点击右上角添加文字，或从入门课收藏表达。")) }
            ForEach(viewModel.filtered(cards)) { card in
                NavigationLink(destination: PracticeView(card: card)) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.english).font(.headline); Text(card.chinese).foregroundStyle(.secondary)
                        Text(card.source).font(.caption).foregroundStyle(.teal)
                    }.padding(.vertical, 4)
                }.swipeActions { Button("删除", role: .destructive) {
                    viewModel.delete(card, context: context)
                } }
            }
        }.modifier(PaperListStyle()).searchable(text: $viewModel.search, prompt: "查找英文或中文")
            .modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle("练习资料库")
            .toolbar {
                NavigationLink("单词背诵", destination: VocabularyView())
                Button("导入材料", systemImage: "doc.badge.plus") { viewModel.importingMarkdown = true }
                Button("添加", systemImage: "plus") { viewModel.adding = true }
            }
            .sheet(isPresented: $viewModel.importingMarkdown) { MarkdownImportView() }
            .sheet(isPresented: $viewModel.adding) { AddCardView() }
    }
}
