import Foundation
import Observation

/// 网络连通不等同于课程站点可访问；HEAD 检测独立报告每个站点结果。
@MainActor @Observable final class NetworkSettingsViewModel {
    var network = NetworkStatus()
    var results: [String: String] = [:]
    var testing = false
    func testConnections() async {
                    guard testing else { return }
                    defer { testing = false }
                    for course in Course.all {
                        if Task.isCancelled { return }
                        results[course.id] = "正在连接…"
                        var request = URLRequest(url: course.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
                        request.httpMethod = "HEAD"
                        request.allowsCellularAccess = true
                        do {
                            let (_, response) = try await URLSession.shared.data(for: request)
                            try Task.checkCancellation()
                            if let http = response as? HTTPURLResponse {
                                results[course.id] = (200..<400).contains(http.statusCode) ? "页面连接成功 · HTTP \(http.statusCode)" : "网站响应 HTTP \(http.statusCode)，请尝试浏览器打开"
                            } else { results[course.id] = "未收到有效网页响应" }
                        } catch is CancellationError { return }
                        catch { results[course.id] = "连接失败：\(error.localizedDescription)" }
                    }
    }
}
