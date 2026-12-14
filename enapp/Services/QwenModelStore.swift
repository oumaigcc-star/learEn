import Foundation
import CryptoKit

private nonisolated final class AIFileDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let limit: Int64
    let progress: @Sendable (Int64) -> Void
    init(limit: Int64, progress: @escaping @Sendable (Int64) -> Void) { self.limit = limit; self.progress = progress }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit { downloadTask.cancel() }
        else { progress(totalBytesWritten) }
    }
}

/// 分段进度聚合；重试不重复计算同一段字节。
private nonisolated final class AIChunkProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var received: [Int: Int64] = [:]
    private let report: @Sendable (Int64) -> Void
    init(report: @escaping @Sendable (Int64) -> Void) { self.report = report }
    func update(_ index: Int, bytes: Int64) {
        lock.lock()
        received[index] = max(received[index] ?? 0, bytes)
        let total = received.values.reduce(0, +)
        lock.unlock()
        report(total)
    }
}

/// 下载与校验在独立 actor 上执行；只接受清单固定版本，已校验文件可复用。
actor QwenModelStore {
    private let model: AIModelID
    private let testRoot: URL?
    private let testManifest: QwenManifest?
    init(model: AIModelID = .qwen06, root: URL? = nil, manifest: QwenManifest? = nil) { self.model = model; testRoot = root; testManifest = manifest }
    private func location() throws -> URL { try testRoot ?? Self.directory(for: model) }
    private func manifest() throws -> QwenManifest { try testManifest ?? QwenManifest.bundled(for: model) }

    static func directory(for model: AIModelID = .qwen06) throws -> URL {
        var root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("AIModels/\(model.folder)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        return root
    }
    static func hasReceipt(for model: AIModelID = .qwen06) -> Bool {
        guard let root = try? directory(for: model), let manifest = try? QwenManifest.bundled(for: model),
              (try? String(contentsOf: root.appendingPathComponent("ready"), encoding: .utf8)) == manifest.revision else { return false }
        return manifest.files.allSatisfy { file in
            (try? root.appendingPathComponent(file.name).resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(file.size)
        }
    }
    private func matches(_ url: URL, file: QwenManifest.File) throws -> Bool {
        guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(file.size) else { return false }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
            try Task.checkCancellation(); hash.update(data: chunk)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }
    func validate() throws -> URL {
        let root = try location(), manifest = try manifest()
        for file in manifest.files {
            guard try matches(root.appendingPathComponent(file.name), file: file) else {
                try? FileManager.default.removeItem(at: root.appendingPathComponent("ready"))
                throw AIModelError.message("模型文件不完整：\(file.name)。请重新下载或导入模型文件夹。")
            }
        }
        return root
    }
    func download(source: AIModelSource, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        let root = try location(), manifest = try manifest()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 45; configuration.timeoutIntervalForResource = 1800
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var completed: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            let target = root.appendingPathComponent(file.name)
            if try matches(target, file: file) {
                completed += file.size
                progress(min(0.99, Double(completed) / Double(manifest.totalBytes)), "已校验 \(file.name)")
                continue
            }
            let capacity = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
            let required = file.size * 2 + 150_000_000
            guard capacity > required else {
                throw AIModelError.message("储存空间不足，处理当前文件还需约 \(ByteCountFormatter.string(fromByteCount: required, countStyle: .decimal)) 空闲空间。")
            }
            let offset = completed
            let url = URL(string: "\(source.baseURL)/\(manifest.repository)/resolve/\(manifest.revision)/\(file.name)")!
            for attempt in 1...3 {
                do {
                    progress(Double(offset) / Double(manifest.totalBytes), "下载 \(file.name) · 第 \(attempt)/3 次")
                    let delegate = AIFileDownloadDelegate(limit: file.size) { bytes in
                        progress(min(0.99, Double(offset + bytes) / Double(manifest.totalBytes)), "下载 \(file.name)")
                    }
                    let temporary: URL
                    let response: URLResponse
                    if file.size > 16_000_000 {
                        temporary = try await Self.downloadChunks(file: file, url: url, root: root, session: session) { bytes in
                            progress(min(0.99, Double(offset + bytes) / Double(manifest.totalBytes)), "分段下载 \(file.name)")
                        }
                        response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    } else {
                        (temporary, response) = try await session.download(for: URLRequest(url: url), delegate: delegate)
                    }
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                        throw AIModelError.message("下载源返回 HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)，请切换来源或从文件夹导入。")
                    }
                    progress(min(0.99, Double(offset + file.size) / Double(manifest.totalBytes)), "正在校验 \(file.name)")
                    guard try matches(temporary, file: file) else {
                        try? FileManager.default.removeItem(at: root.appendingPathComponent("parts-\(file.name)"))
                        throw AIModelError.message("\(file.name) 校验失败，未安装该文件，请切换下载源后重试。") }
                    try Task.checkCancellation()
                    if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                    try FileManager.default.moveItem(at: temporary, to: target)
                    try? FileManager.default.removeItem(at: root.appendingPathComponent("parts-\(file.name)"))
                    break
                } catch {
                    try Task.checkCancellation()
                    guard PackDownload.shouldRetry(error, attempt: attempt) else { throw error }
                    try await Task.sleep(for: .seconds(attempt))
                }
            }
            completed += file.size
        }
        try finish(root: root, manifest: manifest)
        progress(1, "模型已保存，可以离线对话")
    }
    func importFolder(_ folder: URL, progress: @escaping @Sendable (Double, String) -> Void) throws {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let root = try location(), manifest = try manifest()
        var completed: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            let source = folder.appendingPathComponent(file.name), target = root.appendingPathComponent(file.name)
            progress(Double(completed) / Double(manifest.totalBytes), "校验并导入 \(file.name)")
            guard try matches(source, file: file) else { throw AIModelError.message("所选文件夹缺少匹配的 \(file.name)。请下载本页链接中的固定版本全部文件。") }
            if try !matches(target, file: file) {
                let staging = root.appendingPathComponent("incoming-\(file.name)")
                try? FileManager.default.removeItem(at: staging)
                defer { try? FileManager.default.removeItem(at: staging) }
                try FileManager.default.copyItem(at: source, to: staging)
                try Task.checkCancellation()
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: staging, to: target)
            }
            completed += file.size
        }
        try finish(root: root, manifest: manifest); progress(1, "模型导入完成")
    }
    /// 大权重使用 4 路、每段 4 MiB 下载；仅复用完整分段，最终仍校验整个权重 SHA-256。
    private nonisolated static func downloadChunks(file: QwenManifest.File, url: URL, root: URL, session: URLSession,
                                                   progress: @escaping @Sendable (Int64) -> Void) async throws -> URL {
        let chunkSize: Int64 = 4 * 1024 * 1024
        let count = Int((file.size + chunkSize - 1) / chunkSize)
        let parts = root.appendingPathComponent("parts-\(file.name)", isDirectory: true)
        try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
        let meter = AIChunkProgress(report: progress)
        @Sendable func fetch(_ index: Int) async throws {
            try Task.checkCancellation()
            let start = Int64(index) * chunkSize, end = min(file.size, start + chunkSize) - 1
            let expected = end - start + 1, target = parts.appendingPathComponent(String(index))
            if (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(expected) {
                meter.update(index, bytes: expected); return
            }
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            components.queryItems = [URLQueryItem(name: "download", value: "true"), URLQueryItem(name: "enappPart", value: String(index))]
            for attempt in 1...3 {
                do {
                    var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData)
                    request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
                    let delegate = AIFileDownloadDelegate(limit: expected) { meter.update(index, bytes: min(expected, $0)) }
                    let (temporary, response) = try await session.download(for: request, delegate: delegate)
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                          http.value(forHTTPHeaderField: "Content-Range") == "bytes \(start)-\(end)/\(file.size)",
                          (try temporary.resourceValues(forKeys: [.fileSizeKey]).fileSize) == Int(expected) else {
                        throw AIModelError.message("下载源未返回正确分段，请切换来源或导入模型文件夹。")
                    }
                    try Task.checkCancellation()
                    if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                    try FileManager.default.moveItem(at: temporary, to: target)
                    meter.update(index, bytes: expected); return
                } catch {
                    try Task.checkCancellation()
                    guard PackDownload.shouldRetry(error, attempt: attempt) else { throw error }
                    try await Task.sleep(for: .seconds(attempt))
                }
            }
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<min(4, count) { group.addTask { try await fetch(index) } }
            var next = min(4, count)
            while try await group.next() != nil {
                if next < count {
                    let index = next; next += 1
                    group.addTask { try await fetch(index) }
                }
            }
        }
        let assembled = root.appendingPathComponent("assembling-\(file.name)")
        try? FileManager.default.removeItem(at: assembled)
        FileManager.default.createFile(atPath: assembled.path, contents: nil)
        let output = try FileHandle(forWritingTo: assembled)
        do {
            defer { try? output.close() }
            for index in 0..<count {
                try Task.checkCancellation()
                try output.write(contentsOf: Data(contentsOf: parts.appendingPathComponent(String(index)), options: .mappedIfSafe))
            }
        } catch {
            try? FileManager.default.removeItem(at: assembled); throw error
        }
        return assembled
    }
    private func finish(root: URL, manifest: QwenManifest) throws {
        try Task.checkCancellation()
        try manifest.revision.write(to: root.appendingPathComponent("ready"), atomically: true, encoding: .utf8)
    }
    func delete() throws {
        try FileManager.default.removeItem(at: location())
    }
}
