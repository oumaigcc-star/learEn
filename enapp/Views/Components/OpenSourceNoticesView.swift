import SwiftUI

struct OpenSourceNoticesView: View {
    private var notices: String {
        guard let url = Bundle.main.url(forResource: "OpenSourceNotices", withExtension: "txt"), let text = try? String(contentsOf: url, encoding: .utf8) else { return "许可资源暂不可用。" }
        return text
    }
    var body: some View {
        ScrollView { Text(notices).font(.footnote).textSelection(.enabled).padding().frame(maxWidth: .infinity, alignment: .leading) }
            .navigationTitle("开源组件与许可")
    }
}
