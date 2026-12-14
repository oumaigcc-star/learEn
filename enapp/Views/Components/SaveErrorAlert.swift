import SwiftUI

/// 统一保存失败提示。错误消息由 ViewModel 提供，关闭弹窗属于展示状态操作。
struct SaveErrorAlert: ViewModifier {
    @Binding var message: String?
    func body(content: Content) -> some View {
        content.alert("暂时无法保存", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("知道了") { message = nil }
        } message: { Text(message ?? "") }
    }
}
