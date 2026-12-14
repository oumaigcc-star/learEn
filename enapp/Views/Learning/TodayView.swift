import SwiftUI
import SwiftData

/// 首页展示与导航。查询只订阅本地数据，计划筛选交给 TodayViewModel。
struct TodayView: View {
    @Query private var completions: [LessonCompletion]
    @Query private var progress: [SkillProgress]
    @Query private var cards: [LearningCard]
    @Environment(AppSettings.self) private var settings
    @State private var viewModel = TodayViewModel()
    private var next: Lesson? { viewModel.nextLesson(completions) }
    var body: some View {
        @Bindable var settings = settings
        LearningCanvas {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("入门进度").font(.headline)
                    Spacer()
                    Text("\(Set(completions.map(\.lessonID)).count) / \(Lesson.all.count) 课").font(.subheadline).foregroundStyle(.secondary)
                }
                ProgressView(value: Double(Set(completions.map(\.lessonID)).count), total: Double(Lesson.all.count))
                HStack {
                    Text("每日目标").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Picker("每日目标", selection: $settings.dailyMinutes) {
                        ForEach([10, 20, 30], id: \.self) { Text("\($0) 分钟").tag($0) }
                    }.labelsHidden().pickerStyle(.menu)
                }
            }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 14))
            SectionCaption(title: "继续学习", detail: "中文入门课程")
            if let next {
                NavigationLink(destination: LessonView(lesson: next)) {
                    LearningTile(symbol: "book", title: next.title, subtitle: next.goal, badge: "第 \(next.id) 课")
                }.buttonStyle(CardPressStyle())
            } else {
                LearningTile(symbol: "checkmark.circle", title: "入门课程已完成", subtitle: "100 节课程已学完，可继续复习或进行阶段检查。")
            }
            NavigationLink(destination: VocabularyView()) {
                LearningTile(symbol: "character.book.closed", title: "今日单词", subtitle: "每阶段最多 10 词 · 左右滑动卡片背诵")
            }.buttonStyle(CardPressStyle())
            SectionCaption(title: "练习与检查", detail: "")
            VStack(spacing: 0) {
                NavigationLink(destination: LibraryView()) {
                    LearningTile(symbol: "rectangle.stack", title: "句子练习", subtitle: "已收藏 \(cards.count) 条表达 · 听力、口述与听写")
                }.buttonStyle(CardPressStyle())
                Divider().padding(.horizontal, 16)
                NavigationLink(destination: CheckView()) {
                    LearningTile(symbol: "bubble.left.and.bubble.right", title: "阶段交流检查", subtitle: "通过新情境检查独立表达能力")
                }.buttonStyle(CardPressStyle())
            }.background(.background, in: RoundedRectangle(cornerRadius: 14))
            let due = viewModel.dueReviews(progress)
            if !due.isEmpty {
                SectionCaption(title: "到期复习", detail: "今日最多 \(settings.dailyMinutes / 2) 项")
                ForEach(Array(due.prefix(settings.dailyMinutes / 2))) { item in
                    if let card = cards.first(where: { $0.english == item.english }) {
                        NavigationLink(destination: PracticeView(card: card, initialSkill: PracticeSkill(rawValue: item.skill) ?? .meaning)) {
                            LearningTile(symbol: "arrow.clockwise", title: item.english, subtitle: "\(item.skill) · 待复习")
                        }.buttonStyle(CardPressStyle())
                    }
                }
            }
            Label("学习记录保存在本机", systemImage: "lock")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }.navigationTitle("哈喽英语")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        settings.darkMode.toggle()
                    } label: {
                        Image(systemName: settings.darkMode ? "sun.max" : "moon")
                            .foregroundStyle(.primary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(settings.darkMode ? "切换浅色模式" : "切换深色模式")
                    .accessibilityValue(settings.darkMode ? "深色模式" : "浅色模式")
                }
            }
    }
}
