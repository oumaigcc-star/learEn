import Foundation
import Observation
import SwiftData

/// 管理下载任务、三阶段进度、取消及失败恢复；重型解析与导入由后台服务执行。
@MainActor @Observable final class WordDownloadsViewModel {
    var job: PackJob?
    var progress: Double?
    var phase = PackPhase.download
    var detail = ""
    var downloadTotal: Int64?
    var bytes: Int64 = 0
    var status = ""
    var result = ""
    var fileImport = false
    var fileKind = WordPackKind.common
    var showLicense = false
    var waitingSince = Date.now
    @ObservationIgnored private var workPipes: [UUID: [AsyncProgressPipe<PackWorkProgress>]] = [:]
    @ObservationIgnored private var downloadPipes: [UUID: AsyncProgressPipe<DownloadProgressSnapshot>] = [:]
    private func stopPipes(_ id: UUID) {
        workPipes.removeValue(forKey: id)?.forEach { $0.finish() }
        downloadPipes.removeValue(forKey: id)?.finish()
    }
    func selectFile(_ url: URL) {
        resetProgress(); phase = .parse
        job = PackJob(kind: url.pathExtension.lowercased() == "zip" ? nil : fileKind, file: url)
    }
    func cancel() {
        if let job { stopPipes(job.id) }
        job = nil
        result = "已取消。已经保存的词汇会保留，重试会跳过重复词。"
    }
    func clearCache() {
        do {
            for name in ["ecdict.csv", "cmn-eng.zip"] {
                let url = try PackDownload.cache(name)
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            }
            result = "下载缓存已清理，本地词汇和学习记录保留。"
        } catch { result = error.localizedDescription }
    }
    func resetProgress() {
        if let job { stopPipes(job.id) }
        result = ""; bytes = 0; progress = nil; downloadTotal = nil
        phase = .download; status = "准备下载…"; detail = "等待服务器响应…"; waitingSince = .now
    }
    /// 旧任务的迟到回调必须匹配任务 ID 和阶段，避免取消后覆盖新任务状态。
    func workProgress(_ current: PackJob, phase expected: PackPhase) -> @Sendable (PackWorkProgress) -> Void {
        let pipe = AsyncProgressPipe<PackWorkProgress> { [weak self] update in
            self?.apply(update, current: current, expected: expected)
        }
        workPipes[current.id, default: []].append(pipe)
        let send = pipe.sender()
        return { [weak self] update in
            if update.fraction >= 1 {
                Task { @MainActor in self?.apply(update, current: current, expected: expected) }
            } else { send(update) }
        }
    }
    private func apply(_ update: PackWorkProgress, current: PackJob, expected: PackPhase) {
        guard job?.id == current.id, phase == expected, update.fraction >= (progress ?? 0) else { return }
        progress = min(max(update.fraction, 0), 1); detail = update.detail
    }
    private func downloadProgress(_ current: PackJob) -> @Sendable (Double?, Int64) -> Void {
        let pipe = AsyncProgressPipe<DownloadProgressSnapshot> { [weak self] value in self?.applyDownload(value, current: current) }
        downloadPipes[current.id] = pipe
        let send = pipe.sender()
        return { [weak self] fraction, count in
            let value = DownloadProgressSnapshot(fraction: fraction, count: count)
            if fraction == 1 { Task { @MainActor in self?.applyDownload(value, current: current) } }
            else { send(value) }
        }
    }
    private func applyDownload(_ value: DownloadProgressSnapshot, current: PackJob) {
        guard job?.id == current.id, phase == .download, value.count > 0, value.count >= bytes else { return }
        progress = value.fraction.map { min(max($0, 0), 1) }; bytes = value.count
        status = current.kind == nil ? "正在下载双语例句…" : "正在下载英汉词库…"
        let received = ByteCountFormatter.string(fromByteCount: value.count, countStyle: .file)
        if let fraction = value.fraction, fraction > 0 {
            downloadTotal = Int64(Double(value.count) / fraction)
            let total = ByteCountFormatter.string(fromByteCount: downloadTotal ?? value.count, countStyle: .file)
            detail = "已下载 \(received) / \(total)"
        } else { detail = "已下载 \(received) · 服务器未提供总大小" }
    }
    var licenseText: String {
        guard let url = Bundle.main.url(forResource: "ECDICT-LICENSE", withExtension: "txt"), let text = try? String(contentsOf: url, encoding: .utf8) else { return "MIT License — https://github.com/skywind3000/ECDICT/blob/master/LICENSE" }
        return text
    }
    func start(_ kind: WordPackKind?) {
        resetProgress(); job = PackJob(kind: kind)
    }
    /// 由 View 的 .task 驱动生命周期，离开或取消页面时传播取消信号。
    @MainActor func run(_ current: PackJob, context: ModelContext) async {
        defer { stopPipes(current.id); if job?.id == current.id { job = nil } }
        do {
            status = current.file == nil ? "准备下载；如有缓存将直接解析…" : "读取本地词库…"
            let url: URL
            if let file = current.file { url = file }
            else {
                url = try await PackDownload.fetch(url: current.kind == nil ? PackDownload.examplesURL : PackDownload.dictionaryURL, name: current.kind == nil ? "cmn-eng.zip" : "ecdict.csv", onStatus: { [self] message in
                    Task { @MainActor in
                        guard job?.id == current.id, phase == .download else { return }
                        status = current.kind == nil ? "下载双语例句" : "下载英汉词库"
                        detail = message; progress = nil; bytes = 0; waitingSince = .now
                    }
                }, progress: downloadProgress(current))
            }
            try Task.checkCancellation()
            phase = .parse; status = "正在本机解析…"; progress = 0; detail = "正在读取文件…"
            let access = current.file != nil && url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let importer = WordPackImporter(modelContainer: context.container)
            let report: PackImportReport
            if let kind = current.kind {
                let entries: [ParsedWord]
                do {
                    entries = try await WordPackParser.dictionaryFile(url, kind: kind, progress: workProgress(current, phase: .parse))
                } catch {
                    if current.file == nil, !(error is CancellationError) { try? FileManager.default.removeItem(at: url) }
                    throw error
                }
                try Task.checkCancellation()
                guard !entries.isEmpty else { throw WordPackError.invalid("没有找到符合条件的词条，请检查文件内容。") }
                phase = .importing; progress = 0
                status = "正在导入词汇…"; detail = "准备处理 \(entries.count.formatted()) 个词条…"
                report = try await importer.importWords(entries, kind: kind, progress: workProgress(current, phase: .importing))
                guard job?.id == current.id else { return }
                result = "导入完成：新增 \(report.added) 个，重复跳过 \(report.skipped) 个。可返回单词页背诵，并下载例句补充。"
            } else {
                let examples: [ParsedExample]
                do {
                    examples = try await WordPackParser.examplesFile(url, progress: workProgress(current, phase: .parse))
                } catch {
                    if current.file == nil, !(error is CancellationError) { try? FileManager.default.removeItem(at: url) }
                    throw error
                }
                try Task.checkCancellation()
                phase = .importing; progress = 0
                status = "正在匹配并保存例句…"; detail = "正在建立匹配索引…"
                report = try await importer.importExamples(examples, progress: workProgress(current, phase: .importing))
                guard job?.id == current.id else { return }
                result = "已补充 \(report.updated) 个词的英汉例句。仍有 \(report.skipped) 个词缺少匹配，已有例句保持不变。"
            }
        } catch is CancellationError {
            // Cancellation can leave already-saved batches; retry safely deduplicates.
        } catch {
            guard job?.id == current.id else { return }
            let resource = current.kind?.title ?? "双语例句"
            switch phase {
            case .download:
                let amount = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                result = "\(resource)下载未完成（本次已接收 \(amount)），尚未开始解析和导入。\n\(error.localizedDescription)\n原有词库和学习记录不受影响。"
            case .parse:
                result = "\(resource)文件已取得，但解析未完成：\(error.localizedDescription)\n原有词库和学习记录保留。"
            case .importing:
                result = "\(resource)已解析，导入未完成：\(error.localizedDescription)\n已保存批次保留，重试会跳过重复词。"
            }
        }
    }
}
