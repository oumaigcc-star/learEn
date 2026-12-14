import SwiftUI
import SwiftData

struct CoursesView: View {
    @State private var network = NetworkStatus()
    @State private var showNetworkSettings = false
    var body: some View {
        LearningCanvas {
            Button { showNetworkSettings = true } label: {
                Label(network.summary, systemImage: network.isOffline ? "wifi.slash" : "wifi")
                    .font(.subheadline)
            }
            Text("按学习阶段选择课程，在线学习后可收藏句子用于练习。")
                .font(.subheadline).foregroundStyle(.secondary)
            SectionCaption(title: "入门课程", detail: "在线学习")
            ForEach(Course.all) { course in
                NavigationLink(destination: CourseView(course: course)) {
                    LearningTile(symbol: course.id == "british-a1" ? "bubble.left.and.text.bubble.right.fill" : "play.rectangle.fill", title: course.title, subtitle: course.detail, badge: course.id == "british-a1" ? "情境口语 · A1" : "生活故事 · 入门")
                }.buttonStyle(CardPressStyle())
            }
            Label("网页需要网络，内容版权归原作者所有。", systemImage: "wifi").font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("网页课程")
            .toolbar { Button("网络设置", systemImage: "network") { showNetworkSettings = true } }
            .sheet(isPresented: $showNetworkSettings) { NetworkSettingsView() }
    }
}
