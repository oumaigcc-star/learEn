import SwiftUI

extension Color {
    static let learningInk = Color("ThemeInk")
    static let learningPaper = Color("ThemePaper")
    static let learningGreen = Color("ThemeAccent")
}

struct LearningCanvas<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) { content }
                .padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.immediately)
            .background(Color.learningPaper.ignoresSafeArea())
    }
}

struct LearningTile: View {
    let symbol: String
    let title: String
    let subtitle: String
    var color: Color = .learningGreen
    var badge: String? = nil
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color.learningGreen)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 7) {
                if let badge { Text(badge).font(.caption.bold()).foregroundStyle(Color.learningGreen) }
                Text(title).font(.headline).foregroundStyle(Color.learningInk)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct SectionCaption: View {
    let title: String
    let detail: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold()).foregroundStyle(Color.learningInk)
            Spacer()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct CardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct PaperListStyle: ViewModifier {
    func body(content: Content) -> some View {
        // 列表中的搜索、听写等输入在开始滚动时收起键盘。
        content.scrollDismissesKeyboard(.immediately)
            .scrollContentBackground(.hidden).background(Color.learningPaper)
    }
}
