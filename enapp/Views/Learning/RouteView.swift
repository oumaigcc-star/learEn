import SwiftUI
import SwiftData

struct RouteView: View {
    @Query private var completions: [LessonCompletion]
    @State private var viewModel = RouteViewModel()
    var body: some View {
        LearningCanvas {
            VStack(alignment: .leading, spacing: 10) {
                Text("零基础入门").font(.title2.bold())
                Text("100 节课程，完成一课解锁下一课。已学课程可随时复习。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }.padding(.vertical, 8)
            ForEach(0..<5, id: \.self) { stage in
                SectionCaption(title: viewModel.stages[stage], detail: "第 \(stage * 20 + 1)–\((stage + 1) * 20) 课")
                ForEach(viewModel.lessons(in: stage)) { lesson in
                    let done = viewModel.completed(lesson, in: completions)
                    let unlocked = viewModel.unlocked(lesson, in: completions)
                    if unlocked {
                        NavigationLink(destination: LessonView(lesson: lesson)) {
                            LearningTile(symbol: done ? "checkmark.circle" : "book", title: lesson.title, subtitle: lesson.goal, badge: done ? "第 \(lesson.id) 课 · 已完成" : "第 \(lesson.id) 课 · 可学习")
                        }.buttonStyle(CardPressStyle())
                    } else {
                        LearningTile(symbol: "lock", title: lesson.title, subtitle: "完成第 \(lesson.id - 1) 课后解锁", badge: "第 \(lesson.id) 课 · 未解锁")
                            .opacity(0.55).accessibilityElement(children: .combine)
                    }
                }
            }
            SectionCaption(title: "下一步", detail: "")
            NavigationLink(destination: CheckView()) {
                LearningTile(symbol: "flag.checkered", title: "阶段交流检查", subtitle: "练习在新情境中表达。")
            }.buttonStyle(CardPressStyle())
            NavigationLink(destination: CoursesView()) {
                LearningTile(symbol: "safari", title: "精选网页课程", subtitle: "British Council 与 VOA 入门教程")
            }.buttonStyle(CardPressStyle())
        }.navigationTitle("学习路线")
    }
}
