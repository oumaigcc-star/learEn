import SwiftUI
import SwiftData

/// 句子练习视图。输入、核对与防重复提交由 ViewModel 管理。
struct PracticeView: View {
    let card: LearningCard
    var initialSkill: PracticeSkill = .listening
    @Environment(\.modelContext) private var context
    @Query private var progress: [SkillProgress]
    @State private var viewModel = SentencePracticeViewModel()
    var body: some View {
        List {
            Section {
                Picker("练习方式", selection: $viewModel.skill) { ForEach(PracticeSkill.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            }
            Section {
                Text(viewModel.instruction).font(.headline)
                if viewModel.skill == .speaking { Text(card.chinese.isEmpty ? "回忆这句话，并尝试独立说出。" : card.chinese).font(.title2) }
                if viewModel.skill == .meaning { Text(card.english).font(.title2) }
                if viewModel.skill != .meaning {
                    Button("播放英文", systemImage: "speaker.wave.2") { viewModel.speaker.say(card.english) }.buttonStyle(.borderless)
                }
                if viewModel.skill == .dictation {
                    TextField("输入听到的英文", text: $viewModel.answer, axis: .vertical).autocorrectionDisabled()
                    Button("核对听写") {
                        viewModel.check(card, context: context)
                    }.disabled(viewModel.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.recorded)
                }
                if viewModel.revealed {
                    Text(card.english).font(.title3.bold()); Text(card.chinese)
                } else {
                    Button("显示参考答案") { viewModel.reveal(card, context: context) }
                }
            }
            if viewModel.revealed && viewModel.skill != .dictation {
                Section("这次练习怎么样？") {
                    Button("可以独立完成") { viewModel.record(true, card: card, context: context) }.disabled(viewModel.recorded)
                    Button("还需要提示或重练") { viewModel.record(false, card: card, context: context) }.disabled(viewModel.recorded)
                }
            }
            if !viewModel.feedback.isEmpty { Section { Text(viewModel.feedback).foregroundStyle(.teal) } }
            Section("这项技能的记录") {
                if let item = progress.first(where: { $0.english == card.english && $0.skill == viewModel.skill.rawValue }) {
                    Text("已练习 \(item.attempts) 次 · 连续独立完成 \(item.successes) 次")
                    Text("下次复习：\(item.due.formatted(date: .abbreviated, time: .shortened))")
                } else { Text("尚未练习") }
                Text("口述和理解使用自评；听写核对忽略大小写及标点，不是发音评分。").font(.footnote).foregroundStyle(.secondary)
            }
        }.modifier(PaperListStyle()).modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle("一句，多种练习")
            .onAppear { viewModel.skill = initialSkill }
            .onChange(of: viewModel.skill) { _, _ in viewModel.reset() }
            .onDisappear { viewModel.speaker.stop() }
    }
}
