import SwiftUI
import SwiftData

/// 课程展示。收藏与完成动作交给 ViewModel，保存成功后才更新本地状态。
struct LessonView: View {
    let lesson: Lesson
    @Environment(\.modelContext) private var context
    @Query private var cards: [LearningCard]
    @Query private var completions: [LessonCompletion]
    @State private var viewModel = LessonViewModel()
    private var unlocked: Bool { lesson.isUnlocked(completed: Set(completions.map(\.lessonID))) }
    var body: some View {
        Group {
            if !unlocked {
                ContentUnavailableView("课程尚未解锁", systemImage: "lock", description: Text("请先完成前面的课程，再学习第 \(lesson.id) 课。"))
            } else {
        List {
            Section("本课目标") { Text(lesson.goal).font(.headline); Text(lesson.note) }
            Section("听一听，试着说") {
                ForEach(lesson.phrases) { phrase in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(phrase.english).font(.title3.bold()); Text(phrase.chinese).foregroundStyle(.secondary)
                        HStack {
                            Button("朗读", systemImage: "speaker.wave.2") { viewModel.speaker.say(phrase.english) }
                            Button("慢速") { viewModel.speaker.say(phrase.english, slow: true) }
                            Spacer()
                            if cards.contains(where: { $0.english == phrase.english }) { Text("已加入").font(.caption) }
                            else { Button("加入练习") { viewModel.add(phrase, lesson: lesson, context: context) } }
                        }.buttonStyle(.borderless)
                    }.padding(.vertical, 8)
                }
            }
            Section("脱离提示") { Text("遮住英文，用自己的姓名、喜好或需要替换原句，再说一遍。遇到困难可以回看；完成课程不代表已经掌握。") }
            Section {
                Button(completions.contains { $0.lessonID == lesson.id } ? "本课已学过" : "完成本课，解锁下一课") {
                    viewModel.complete(lesson, context: context)
                }.disabled(completions.contains { $0.lessonID == lesson.id })
            }
            if completions.contains(where: { $0.lessonID == lesson.id }) {
                Section {
                    if let next = Lesson.all.first(where: { $0.id == lesson.id + 1 }), next.isUnlocked(completed: Set(completions.map(\.lessonID))) {
                        NavigationLink("下一课：\(next.title)", destination: LessonView(lesson: next))
                    } else if lesson.id == Lesson.all.count {
                        Label("已完成全部 100 节课程", systemImage: "checkmark.circle")
                    }
                }
            }
        }.modifier(PaperListStyle())
            }
        }.modifier(SaveErrorAlert(message: $viewModel.failure)).navigationTitle(lesson.title).onDisappear { viewModel.speaker.stop() }
    }
}
