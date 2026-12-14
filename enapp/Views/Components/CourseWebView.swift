import SwiftUI
import WebKit

/// WKWebView 与 SwiftUI 的系统适配层，只传递加载状态，不保存学习业务数据。
#if os(iOS)
struct CourseWebView: UIViewRepresentable {
    let url: URL
    @Binding var loading: Bool
    @Binding var error: String?
    func makeCoordinator() -> WebCoordinator { WebCoordinator(loading: $loading, error: $error) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.allowsCellularAccess = true
        view.load(request)
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
#elseif os(macOS)
struct CourseWebView: NSViewRepresentable {
    let url: URL
    @Binding var loading: Bool
    @Binding var error: String?
    func makeCoordinator() -> WebCoordinator { WebCoordinator(loading: $loading, error: $error) }
    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.allowsCellularAccess = true
        view.load(request)
        return view
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
#endif
final class WebCoordinator: NSObject, WKNavigationDelegate {
    @Binding var loading: Bool
    @Binding var error: String?
    init(loading: Binding<Bool>, error: Binding<String?>) { _loading = loading; _error = error }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { loading = true }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame == nil, let url = action.request.url, ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            webView.load(action.request)
            decisionHandler(.cancel)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
            loading = false
            error = "网站返回 HTTP \(http.statusCode)。请重试或用浏览器打开；部分网站会限制地区或内嵌浏览器访问。"
            decisionHandler(.cancel)
        } else { decisionHandler(.allow) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError failure: Error) { report(failure) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError failure: Error) { report(failure) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false; error = "网页进程已停止，请点击刷新重新加载。"
    }
    private func report(_ failure: Error) {
        let nsError = failure as NSError
        guard !(nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled) else { return }
        loading = false; error = failure.localizedDescription
    }
}
