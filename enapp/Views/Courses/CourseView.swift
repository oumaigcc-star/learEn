import SwiftUI
import SwiftData

struct CourseView: View {
    let course: Course
    @State private var viewModel: CourseViewModel
    init(course: Course) {
        self.course = course
        _viewModel = State(initialValue: CourseViewModel(course: course))
    }
    var body: some View {
        VStack(spacing: 0) {
            if viewModel.loading { ProgressView("正在加载课程…").padding(8) }
            if let error = viewModel.error {
                ContentUnavailableView { Label("暂时无法加载", systemImage: "wifi.exclamationmark") } description: { Text(error) } actions: {
                    Button("重试") { viewModel.reload() }
                    Link("用浏览器打开", destination: course.url)
                }
            } else { CourseWebView(url: course.url, loading: $viewModel.loading, error: $viewModel.error).id(viewModel.retryID) }
            Divider()
            HStack {
                Button("保存句子", systemImage: "plus") { viewModel.adding = true }
                Spacer()
                Toggle("已学过本页", isOn: $viewModel.completed).fixedSize()
            }.font(.subheadline).padding()
        }.navigationTitle(course.title)
            .toolbar {
                Button("刷新", systemImage: "arrow.clockwise") { viewModel.reload() }
                Link(destination: course.url) { Image(systemName: "safari") }
            }
            .sheet(isPresented: $viewModel.adding) { AddCardView() }
    }
}
