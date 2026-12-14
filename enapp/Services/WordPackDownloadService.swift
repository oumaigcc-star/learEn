import Foundation

/// 公开 HTTPS 资源下载、缓存与有限重试；不操作 SwiftData 或页面状态。
final class PackDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let onProgress: @Sendable (Double?, Int64) -> Void
    init(onProgress: @escaping @Sendable (Double?, Int64) -> Void) { self.onProgress = onProgress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > 100_000_000 { downloadTask.cancel(); return }
        onProgress(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : nil, totalBytesWritten)
    }
}

enum PackDownload {
    static let dictionaryURL = URL(string: "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv")!
    static let examplesURL = URL(string: "https://www.manythings.org/anki/cmn-eng.zip")!
    nonisolated static func cache(_ name: String) throws -> URL {
        let folder = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("WordPacks", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }
    nonisolated static func shouldRetry(_ error: Error, attempt: Int) -> Bool {
        guard attempt < 3, let error = error as? URLError else { return false }
        return [.timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(error.code)
    }
    nonisolated static func failureDescription(_ error: Error, host: String, attempts: Int) -> String {
        let reason: String
        if let network = error as? URLError {
            switch network.code {
            case .timedOut: reason = "连接或传输超时"
            case .notConnectedToInternet: reason = "当前没有可用网络，或 App 的联网权限被关闭"
            case .cannotFindHost, .dnsLookupFailed: reason = "无法解析下载服务器地址"
            case .cannotConnectToHost: reason = "无法连接下载服务器"
            case .networkConnectionLost: reason = "下载过程中网络连接中断"
            case .secureConnectionFailed, .serverCertificateUntrusted: reason = "无法建立可信的 HTTPS 连接"
            default: reason = network.localizedDescription
            }
        } else { reason = error.localizedDescription }
        return "\(host)：\(reason)（已尝试 \(attempts) 次）。可以切换网络后重试，或在浏览器下载文件后从本地导入。"
    }
    nonisolated static func fetch(url: URL, name: String, onStatus: @escaping @Sendable (String) -> Void = { _ in }, progress: @escaping @Sendable (Double?, Int64) -> Void) async throws -> URL {
        let target = try cache(name)
        if FileManager.default.fileExists(atPath: target.path) {
            let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            onStatus("使用已下载的文件缓存")
            progress(1, Int64(size))
            return target
        }
        // 持续传输可用更长时间，但单次连接停滞不能无限等待。
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 900
        configuration.allowsCellularAccess = true
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let host = url.host ?? "下载服务器"
        for attempt in 1...3 {
            try Task.checkCancellation()
            onStatus("正在连接 \(host) · 第 \(attempt)/3 次")
            progress(nil, 0)
            do {
                var request = URLRequest(url: url, timeoutInterval: 45)
                request.allowsCellularAccess = true
                let delegate = PackDownloadDelegate(onProgress: progress)
                let (temporary, response) = try await session.download(for: request, delegate: delegate)
                guard let response = response as? HTTPURLResponse else { throw WordPackError.invalid("下载服务器返回无效响应。") }
                guard (200..<300).contains(response.statusCode) else { throw WordPackError.invalid("服务器返回 HTTP \(response.statusCode)，暂时无法下载。") }
                let size = try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size > 0, size <= 100_000_000 else { throw WordPackError.invalid("下载文件为空或超过 100 MB。") }
                try Task.checkCancellation()
                try FileManager.default.moveItem(at: temporary, to: target)
                progress(1, Int64(size))
                return target
            } catch {
                try Task.checkCancellation()
                if shouldRetry(error, attempt: attempt) {
                    onStatus("连接暂时失败，正在准备第 \(attempt + 1)/3 次尝试…")
                    try await Task.sleep(for: .seconds(attempt))
                } else {
                    throw WordPackError.invalid(failureDescription(error, host: host, attempts: attempt))
                }
            }
        }
        throw WordPackError.invalid("下载未完成，请稍后重试。")
    }
}
