import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(AppSettings.self) private var settings
    @State private var aiChat = AIChatViewModel()
    var body: some View {
        TabView {
            NavigationStack { TodayView() }.tabItem { Label("今天", systemImage: "sun.max") }
            NavigationStack { RouteView() }.tabItem { Label("路线", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
            NavigationStack { CoursesView() }.tabItem { Label("课程", systemImage: "globe") }
            NavigationStack { LibraryView() }.tabItem { Label("资料库", systemImage: "rectangle.stack") }
            NavigationStack { CheckView() }.tabItem { Label("能力检查", systemImage: "bubble.left.and.bubble.right") }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { aiChat.presented = true } label: {
                Label("AI 助手", systemImage: "waveform")
                    .font(.subheadline.bold()).padding(.horizontal, 16).padding(.vertical, 13)
                    .foregroundStyle(.white).background(Color.learningGreen, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .accessibilityHint("打开本地 Qwen 中英文语音与一般问答")
            .padding(.trailing, 20).padding(.bottom, 66)
        }
        .task {
            #if DEBUG
            await AIChatDiagnostics.runIfRequested()
            #endif
        }
        .sheet(isPresented: $aiChat.presented) { AIChatView(viewModel: aiChat) }
        .tint(.learningGreen).preferredColorScheme(settings.darkMode ? .dark : .light)
    }
}
