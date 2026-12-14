import SwiftUI
import SwiftData

/// 卡片页面只处理布局、手势位移和动画；持久化成功后才播放移出动画。
struct VocabularyView: View {
    @Environment(\.modelContext) private var context
    @Query private var words: [VocabularyWord]
    @Query private var reviews: [WordReview]
    @Query private var completions: [LessonCompletion]
    @Query(sort: \WordStudyStage.number) private var stages: [WordStudyStage]
    @Query private var events: [WordStudyEvent]
    @State private var viewModel = VocabularyViewModel()
    var body: some View {
        // 每次渲染只计算一次摘要，避免大词库重复筛选与排序。
        let summary = viewModel.summary(words: words, reviews: reviews, completions: completions, stages: stages, events: events)
        let active = summary.active
        let pending = summary.pending
        let reviewWords = summary.reviewWords
        LearningCanvas {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("第 \(active?.number ?? summary.nextNumber) 阶段").font(.title2.bold())
                    Spacer()
                    Text("每阶段最多 10 词").font(.caption).foregroundStyle(.secondary)
                }
                if let active {
                    let total = active.wordKeys.count
                    ProgressView(value: Double(total - pending.count), total: Double(max(total, 1)))
                    Text("已背 \(total - pending.count) / \(total) 个 · 可以随时暂停，下次继续")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("一次专注一个单词或短语，完成当前阶段后再开始下一阶段。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Button { viewModel.beginStage(context: context) } label: {
                    Label(active == nil ? "开始本阶段" : "继续背诵", systemImage: "play.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }.buttonStyle(.borderedProminent)
                    .disabled(!summary.canStart)
                HStack {
                    Label("左滑：再练", systemImage: "arrow.left")
                    Spacer()
                    Label("右滑：记住", systemImage: "arrow.right")
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(20).background(.background, in: RoundedRectangle(cornerRadius: 16))
            if !summary.canStart {
                Text("暂无新词。可以完成下一课、添加自己的词汇，或从词库管理中下载词包。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            NavigationLink(destination: WordStudyHistoryView()) {
                LearningTile(symbol: "clock.arrow.circlepath", title: "已背记录", subtitle: "已学习 \(summary.studiedCount) 个词 · 查看记住和待加强的词汇")
            }.buttonStyle(CardPressStyle())
            Button {
                viewModel.review(reviewWords)
            } label: {
                LearningTile(symbol: "arrow.clockwise", title: "到期复习", subtitle: reviewWords.isEmpty ? "暂时没有到期任务" : "本轮 \(reviewWords.count) 个词，继续巩固记忆")
            }.buttonStyle(CardPressStyle()).disabled(reviewWords.isEmpty)
            if !stages.isEmpty {
                SectionCaption(title: "阶段进度", detail: "已完成 \(stages.filter { $0.completedAt != nil }.count) 阶段")
                ForEach(Array(stages.suffix(5).reversed())) { stage in
                    HStack {
                        Image(systemName: stage.completedAt == nil ? "circle.lefthalf.filled" : "checkmark.circle")
                            .foregroundStyle(Color.learningGreen)
                        Text("第 \(stage.number) 阶段")
                        Spacer()
                        Text(stage.completedAt == nil ? "进行中" : "已完成 · \(stage.wordKeys.count) 词")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }.padding(16).background(.background, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            NavigationLink(destination: WordLibraryView()) {
                LearningTile(symbol: "books.vertical", title: "词库管理", subtitle: "下载词包、添加单词或搜索全部词汇")
            }.buttonStyle(CardPressStyle())
        }.navigationTitle("单词背诵")
            .sheet(item: $viewModel.deck) { deck in NavigationStack { WordCardDeckView(deck: deck) } }
            .alert("暂时无法保存", isPresented: Binding(get: { viewModel.failure != nil }, set: { if !$0 { viewModel.failure = nil } })) {
                Button("知道了") { viewModel.failure = nil }
            } message: { Text(viewModel.failure ?? "") }
            .task { viewModel.prepare(context: context) }
    }
}


struct WordCardDeckView: View {
    let deck: WordCardDeck
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = WordDeckViewModel()
    var body: some View {
        Group {
            if viewModel.index < deck.words.count {
                VStack(spacing: 16) {
                    HStack {
                        Text("\(viewModel.index + 1) / \(deck.words.count)").font(.subheadline.monospacedDigit())
                        Spacer()
                        Text("左滑再练 · 右滑记住").font(.caption).foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(viewModel.index), total: Double(deck.words.count))
                    SwipeWordCard(word: deck.words[viewModel.index], stage: deck.stage) { success in
                        viewModel.advance(success)
                    }.id(deck.words[viewModel.index].key)
                }.padding(20).frame(maxWidth: 650).frame(maxWidth: .infinity)
                    .background(Color.learningPaper.ignoresSafeArea())
            } else {
                VStack(spacing: 24) {
                    Image(systemName: "checkmark.circle").font(.system(size: 56)).foregroundStyle(Color.learningGreen)
                    Text("本轮完成").font(.title.bold())
                    Text("记住 \(viewModel.remembered) 个 · 再练 \(viewModel.retry) 个").foregroundStyle(.secondary)
                    Text("结果已保存。待加强的词会进入复习，不会被删除。")
                        .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("返回背诵首页") { dismiss() }.buttonStyle(.borderedProminent)
                }.padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.learningPaper)
            }
        }.navigationTitle(deck.stage.map { "第 \($0.number) 阶段" } ?? "卡片复习")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("暂停") { dismiss() } }
    }
}

struct SwipeWordCard: View {
    let word: VocabularyWord
    let stage: WordStudyStage?
    let onRecorded: (Bool) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel = SwipeWordCardViewModel()
    @State private var drag: CGFloat = 0
    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Text(word.word).font(.system(.largeTitle, design: .rounded, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        PronunciationButton(text: word.word, speaker: viewModel.speaker)
                    }
                    if viewModel.revealed {
                        Text(word.meaning).font(.title3).textSelection(.enabled)
                        if !word.example.isEmpty {
                            Divider()
                            HStack(alignment: .top) {
                                Text(word.example).font(.body)
                                Spacer(minLength: 8)
                                PronunciationButton(text: word.example, speaker: viewModel.speaker)
                            }
                            if !word.exampleTranslation.isEmpty { Text(word.exampleTranslation).foregroundStyle(.secondary) }
                            if !word.exampleAttribution.isEmpty { Text(word.exampleAttribution).font(.caption2).foregroundStyle(.secondary) }
                        }
                        if let url = URL(string: word.sourceURL), url.scheme == "https" { Link("词汇来源：\(word.sourceName)", destination: url).font(.caption) }
                        if !word.exampleAttribution.isEmpty { Link("例句来源 · Tatoeba（CC BY 2.0 FR）", destination: URL(string: "https://tatoeba.org")!).font(.caption) }
                    } else {
                        Text("先回忆含义，再核对答案。").foregroundStyle(.secondary)
                        Button("查看释义和例句") { viewModel.revealed = true }.buttonStyle(.bordered)
                    }
                    if abs(drag) > 25 {
                        Label(drag > 0 ? "记住了" : "再练习", systemImage: drag > 0 ? "checkmark.circle" : "arrow.clockwise")
                            .font(.headline).foregroundStyle(drag > 0 ? Color.learningGreen : .orange)
                    }
                }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background, in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.learningGreen.opacity(0.12)))
            .offset(x: drag).rotationEffect(.degrees(Double(drag / 30)))
            .simultaneousGesture(DragGesture(minimumDistance: 20)
                .onChanged { value in
                    guard !viewModel.busy, abs(value.translation.width) > abs(value.translation.height) else { return }
                    drag = value.translation.width
                }
                .onEnded { value in
                    guard !viewModel.busy else { return }
                    if abs(value.translation.width) > 80 && abs(value.translation.width) > abs(value.translation.height) * 1.2 {
                        record(value.translation.width > 0)
                    } else { withAnimation(.spring(duration: 0.25)) { drag = 0 } }
                })
            HStack(spacing: 16) {
                Button { record(false) } label: { Label("再练习", systemImage: "arrow.left").frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.bordered)
                Button { record(true) } label: { Label("记住了", systemImage: "arrow.right").frame(maxWidth: .infinity).padding(.vertical, 8) }
                    .buttonStyle(.borderedProminent)
            }.disabled(viewModel.busy)
            Text("滑动只记录学习结果，不会删除词汇。").font(.caption).foregroundStyle(.secondary)
        }.onDisappear { viewModel.speaker.stop() }
            .alert("记录未保存", isPresented: Binding(get: { viewModel.failure != nil }, set: { if !$0 { viewModel.failure = nil } })) {
                Button("重试") { viewModel.failure = nil }
            } message: { Text(viewModel.failure ?? "") }
    }
    private func record(_ success: Bool) {
        guard let savedResult = viewModel.record(success, word: word, stage: stage, context: context) else { drag = 0; return }
        if reduceMotion { onRecorded(savedResult) }
        else {
            withAnimation(.easeOut(duration: 0.18)) { drag = success ? 650 : -650 } completion: { onRecorded(savedResult) }
        }
    }
}
