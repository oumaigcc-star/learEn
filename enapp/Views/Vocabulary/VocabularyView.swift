import SwiftUI
import SwiftData

struct WordLibraryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \VocabularyWord.lessonID) private var words: [VocabularyWord]
    @Query private var completions: [LessonCompletion]
    @State private var viewModel = WordLibraryViewModel()
    private var available: [VocabularyWord] { viewModel.available(words, completions: completions) }
    var body: some View {
        List {
            Section("已开放词汇") {
                ForEach(Array(viewModel.filtered(available).prefix(viewModel.visibleLimit))) { word in
                    HStack(spacing: 12) {
                        NavigationLink(destination: WordDetailView(word: word)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(word.word).font(.headline)
                                Text(word.meaning).foregroundStyle(.secondary)
                                Text(word.lessonID == 0 ? (word.sourceName.isEmpty ? "个人收藏" : word.sourceName) : "第 \(word.lessonID) 课 · \(word.firstStudiedAt == nil ? "未学习" : "已学习")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
                        PronunciationButton(text: word.word, speaker: viewModel.speaker)
                    }.swipeActions {
                        if word.lessonID == 0 {
                            Button("删除", role: .destructive) {
                                viewModel.delete(word, context: context)
                            }
                        }
                    }
                }
            }
            Section {
                if viewModel.filtered(available).count > viewModel.visibleLimit {
                    Button("显示更多词汇") { viewModel.visibleLimit += 100 }
                }
                Text("内置 \(WordSeed.all.count) 个课程词汇及例句，随课程解锁。认词、听词、回忆分别自评，拼写核对输入；学习记录不代表发音达标。手动复习不受每日新词计划限制。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.modifier(PaperListStyle()).navigationTitle("词库管理")
            .onDisappear { viewModel.speaker.stop() }
            .task { await viewModel.searchInput.observe() }
            .searchable(text: $viewModel.search, prompt: "查找单词或中文")
            .toolbar {
                Button("下载词库", systemImage: "arrow.down.circle") { viewModel.downloads = true }
                Button("添加单词", systemImage: "plus") { viewModel.addWord = true }
            }
            .onChange(of: viewModel.search) { _, _ in viewModel.visibleLimit = 100 }
            .sheet(isPresented: $viewModel.downloads) { WordDownloadsView() }
            .sheet(isPresented: $viewModel.addWord) { AddWordView() }
            .task { viewModel.prepare(context: context) }
            .modifier(SaveErrorAlert(message: $viewModel.failure))
    }
}


struct WordPracticeView: View {
    let word: VocabularyWord
    let mode: WordMode
    var onNext: (() -> Void)? = nil
    @Environment(\.modelContext) private var context
    @State private var viewModel = WordPracticeViewModel()
    var body: some View {
        List {
            Section {
                Text(viewModel.instruction(mode)).font(.subheadline).foregroundStyle(.secondary)
                if mode == .meaning && !viewModel.revealed {
                    HStack {
                        Text(word.word).font(.largeTitle.bold())
                        Spacer()
                        PronunciationButton(text: word.word, speaker: viewModel.speaker)
                    }
                }
                if mode == .speaking { Text(word.meaning).font(.title.bold()) }
                if mode == .listening || mode == .spelling {
                    Button("播放单词", systemImage: "speaker.wave.2") { viewModel.speaker.say(word.word) }
                }
                if mode == .spelling {
                    TextField("输入听到的单词", text: $viewModel.answer).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("核对拼写") {
                        viewModel.check(word, mode: mode, context: context)
                    }.disabled(viewModel.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.feedback != nil)
                }
                if !viewModel.revealed {
                    Button("显示答案") {
                        viewModel.reveal(word, mode: mode, context: context)
                    }
                } else {
                    HStack {
                        Text(word.word).font(.title.bold())
                        Spacer()
                        PronunciationButton(text: word.word, speaker: viewModel.speaker)
                    }
                    Text(word.meaning)
                    if !word.example.isEmpty {
                        HStack(alignment: .top) {
                            Text(word.example).font(.body)
                            Spacer(minLength: 8)
                            PronunciationButton(text: word.example, speaker: viewModel.speaker)
                        }
                        if !word.exampleTranslation.isEmpty { Text(word.exampleTranslation).foregroundStyle(.secondary) }
                        if !word.exampleAttribution.isEmpty {
                            Text(word.exampleAttribution).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            Link("例句来源 · Tatoeba（CC BY 2.0 FR）", destination: URL(string: "https://tatoeba.org")!)
                        }
                    }
                }
            }
            if viewModel.revealed && !word.sourceName.isEmpty {
                Section("词库来源") {
                    Text(word.sourceName).font(.footnote)
                    if let url = URL(string: word.sourceURL), url.scheme == "https" { Link("查看词库来源", destination: url) }
                }
            }
            if viewModel.revealed && mode != .spelling {
                Section("根据刚才的回忆表现自评") {
                    Button("记住了") { viewModel.record(true, word: word, mode: mode, context: context) }.disabled(viewModel.feedback != nil)
                    Button("还没记住") { viewModel.record(false, word: word, mode: mode, context: context) }.disabled(viewModel.feedback != nil)
                }
            }
            if let feedback = viewModel.feedback {
                Section {
                    Text(feedback).foregroundStyle(Color.learningGreen)
                    if let onNext { Button("下一个") { onNext() } }
                }
            }
        }.modifier(PaperListStyle()).modifier(SaveErrorAlert(message: $viewModel.failure)).onDisappear { viewModel.speaker.stop() }
    }
}

struct WordDetailView: View {
    let word: VocabularyWord
    @State private var mode = WordMode.meaning
    var body: some View {
        VStack(spacing: 0) {
            Picker("练习方式", selection: $mode) { ForEach(WordMode.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).padding()
            WordPracticeView(word: word, mode: mode).id(mode)
        }.navigationTitle("单词练习").background(Color.learningPaper)
    }
}

struct AddWordView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var words: [VocabularyWord]
    @State private var viewModel: AddWordViewModel
    init(initialWord: String = "", initialExample: String = "") {
        let model = AddWordViewModel()
        model.word = initialWord; model.example = initialExample
        _viewModel = State(initialValue: model)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("单词或短语") { TextField("例如 coffee", text: $viewModel.word).autocorrectionDisabled().textInputAutocapitalization(.never) }
                Section("系统翻译") { TranslationControl(english: $viewModel.word, chinese: $viewModel.meaning) }
                Section("中文含义") { TextField("例如 咖啡", text: $viewModel.meaning) }
                Section("例句 · 可选") { TextField("可粘贴图片识别得到的句子", text: $viewModel.example, axis: .vertical) }
                if viewModel.duplicate(in: words) { Text("词库中已有这个词，请返回搜索。课程词汇需先解锁对应课程。") }
            }.scrollDismissesKeyboard(.immediately)
                .modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle("添加单词")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("保存") {
                        if viewModel.save(context: context) { dismiss() }
                    }.disabled(viewModel.key.isEmpty || viewModel.meaning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.duplicate(in: words)) }
                }
        }
    }
}

struct PronunciationButton: View {
    let text: String
    let speaker: Speaker
    var body: some View {
        Button { speaker.say(text) } label: {
            Image(systemName: "speaker.wave.2")
                .font(.body)
                .foregroundStyle(Color.learningGreen)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("朗读：\(text)")
        .accessibilityHint("播放英文发音")
    }
}
