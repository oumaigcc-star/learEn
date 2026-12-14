import SwiftUI
import SwiftData

/// 历史页面订阅 SwiftData；过滤和排序由 WordHistoryViewModel 处理。
struct WordStudyHistoryView: View {
    @Query private var words: [VocabularyWord]
    @Query(sort: \WordStudyEvent.date, order: .reverse) private var events: [WordStudyEvent]
    @State private var viewModel = WordHistoryViewModel()
    private var latest: [String: WordStudyEvent] { WordStagePlan.latestEvents(events) }
    private var studied: [VocabularyWord] { words.filter { $0.firstStudiedAt != nil } }
    private var filtered: [VocabularyWord] { viewModel.filtered(words, events: events) }
    var body: some View {
        List {
            Section {
                Text("已背 \(studied.count) 个词").font(.title2.bold())
                Text("按最近一次学习结果分类；以前的学习记录也会保留。").font(.footnote).foregroundStyle(.secondary)
                Picker("学习结果", selection: $viewModel.scope) {
                    ForEach(["全部", "记住了", "待加强"], id: \.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
            }
            if filtered.isEmpty {
                ContentUnavailableView("暂无记录", systemImage: "clock", description: Text("背过的词会自动出现在这里，可搜索、朗读和再次练习。"))
            }
            ForEach(Array(filtered.prefix(viewModel.visible))) { word in
                HStack(spacing: 12) {
                    NavigationLink(destination: WordDetailView(word: word)) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(word.word).font(.headline)
                            Text(word.meaning).font(.subheadline).foregroundStyle(.secondary)
                            if let event = latest[word.key] {
                                Text("\(event.mode) · \(event.remembered ? "记住了" : "待加强") · \(event.date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            } else if let date = word.firstStudiedAt {
                                Text("已学习 · \(date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 4)
                    }
                    PronunciationButton(text: word.word, speaker: viewModel.speaker)
                }
            }
            if filtered.count > viewModel.visible { Button("显示更多记录") { viewModel.visible += 100 } }
        }.modifier(PaperListStyle()).navigationTitle("已背记录")
            .task { await viewModel.searchInput.observe() }
            .searchable(text: $viewModel.search, prompt: "查找背过的单词或短语")
            .onChange(of: viewModel.search) { _, _ in viewModel.visible = 100 }
            .onChange(of: viewModel.scope) { _, _ in viewModel.visible = 100 }
            .onDisappear { viewModel.speaker.stop() }
    }
}
