import Foundation
import zlib

/// 纯解析服务：不访问数据库，不写 UI 状态，进度通过回调传出。
enum WordPackParser {
    nonisolated static func dictionaryFile(_ url: URL, kind: WordPackKind, progress: @escaping @Sendable (PackWorkProgress) -> Void = { _ in }) async throws -> [ParsedWord] {
        let worker = Task.detached(priority: .userInitiated) {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 100_000_000 else { throw WordPackError.invalid("词库超过 100 MB。") }
            return try dictionary(Data(contentsOf: url, options: .mappedIfSafe), kind: kind, progress: progress)
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
    nonisolated static func examplesFile(_ url: URL, progress: @escaping @Sendable (PackWorkProgress) -> Void = { _ in }) async throws -> [ParsedExample] {
        let worker = Task.detached(priority: .userInitiated) {
            try examples(Data(contentsOf: url, options: .mappedIfSafe), progress: progress)
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
    /// 支持 UTF-8、逗号、转义引号及字段内换行；解析循环响应取消。
    nonisolated static func csv(_ data: Data, progress: (Int, Int) -> Void = { _, _ in }, consume: ([String]) throws -> Void) throws {
        var fields: [String] = [], field: [UInt8] = []
        var quoted = false, pendingQuote = false
        func endField() throws {
            guard let value = String(bytes: field, encoding: .utf8) else { throw WordPackError.invalid("词库不是有效的 UTF-8 文本。") }
            fields.append(value); field.removeAll(keepingCapacity: true)
        }
        func endRow() throws {
            try endField()
            if fields.contains(where: { !$0.isEmpty }) { try consume(fields) }
            fields.removeAll(keepingCapacity: true)
        }
        for (offset, byte) in data.enumerated() {
            if offset % 262144 == 0 {
                try Task.checkCancellation()
                progress(offset, data.count)
            }
            if quoted {
                if pendingQuote {
                    if byte == 34 { field.append(34); pendingQuote = false; continue }
                    quoted = false; pendingQuote = false
                } else {
                    if byte == 34 { pendingQuote = true } else { field.append(byte) }
                    continue
                }
            }
            switch byte {
            case 34:
                guard field.isEmpty else { throw WordPackError.invalid("CSV 引号格式不正确。") }
                quoted = true
            case 44: try endField()
            case 10: try endRow()
            case 13: break
            default: field.append(byte)
            }
            if field.count > 1_000_000 || fields.count > 100 { throw WordPackError.invalid("词库单行过大或格式不正确。") }
        }
        if quoted && !pendingQuote { throw WordPackError.invalid("CSV 引号未闭合。") }
        if !field.isEmpty || !fields.isEmpty { try endRow() }
        progress(data.count, data.count)
    }

    nonisolated static func dictionary(_ data: Data, kind: WordPackKind, progress: @Sendable (PackWorkProgress) -> Void = { _ in }) throws -> [ParsedWord] {
        var header: [String: Int] = [:], entries: [ParsedWord] = [], seen = Set<String>(), wordRanks: [String: Int] = [:]
        try csv(data, progress: { completed, total in
            let read = ByteCountFormatter.string(fromByteCount: Int64(completed), countStyle: .file)
            let size = ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file)
            progress(PackWorkProgress(fraction: total > 0 ? Double(completed) / Double(total) * 0.95 : 0, detail: "已读取 \(read) / \(size)"))
        }) { row in
            if header.isEmpty {
                for (index, name) in row.enumerated() { header[name.replacingOccurrences(of: "\u{feff}", with: "").lowercased()] = index }
                guard header["word"] != nil, header["translation"] != nil else { throw WordPackError.invalid("未找到 ECDICT 的 word、translation 字段。") }
                return
            }
            func value(_ key: String) -> String { header[key].flatMap { $0 < row.count ? row[$0] : nil } ?? "" }
            let word = value("word").trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = value("translation").replacingOccurrences(of: "\\\\n", with: "\n").replacingOccurrences(of: "\\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = word.lowercased()
            guard !word.isEmpty, word.count <= 80, !meaning.isEmpty,
                  word.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) || " '-.".unicodeScalars.contains($0) }),
                  word.unicodeScalars.contains(where: { (65...90).contains($0.value) || (97...122).contains($0.value) }) else { return }
            let rank = [Int(value("bnc")), Int(value("frq"))].compactMap { $0 }.filter { $0 > 0 }.min() ?? 999999
            if !word.contains(" "), rank < 999999 { wordRanks[key] = rank }
            switch kind {
            case .common, .extended:
                guard !word.contains(" "), rank <= kind.limit else { return }
            case .phrases:
                let count = word.split(separator: " ").count
                guard (2...6).contains(count), word == word.lowercased() else { return }
            }
            guard seen.insert(key).inserted else { return }
            entries.append(ParsedWord(word: word, meaning: meaning, rank: rank))
        }
        guard !header.isEmpty else { throw WordPackError.invalid("词库为空。") }
        progress(PackWorkProgress(fraction: 0.96, detail: "文件读取完成，正在筛选和排序词条…"))
        if kind == .phrases {
            entries = entries.compactMap { entry in
                let tokens = entry.word.split(separator: " ").map(String.init)
                let ranks = tokens.map { wordRanks[$0] ?? 999999 }
                guard let highest = ranks.max(), highest <= 10000 else { return nil }
                return ParsedWord(word: entry.word, meaning: entry.meaning, rank: highest + tokens.count * 100)
            }
        }
        let result = Array(entries.sorted { $0.rank == $1.rank ? $0.word < $1.word : $0.rank < $1.rank }.prefix(kind.limit))
        progress(PackWorkProgress(fraction: 1, detail: "解析完成，共 \(result.count.formatted()) 个词条"))
        return result
    }

    /// 仅在内存读取指定 ZIP 条目，不展开外部文件路径；校验大小与 CRC。
    nonisolated static func zipText(_ data: Data, name: String) throws -> Data {
        let bytes = [UInt8](data)
        func number(_ offset: Int, _ width: Int) throws -> Int {
            guard offset >= 0, offset + width <= bytes.count else { throw WordPackError.invalid("例句压缩包不完整。") }
            return (0..<width).reduce(0) { $0 | Int(bytes[offset + $1]) << ($1 * 8) }
        }
        guard bytes.count >= 22 else { throw WordPackError.invalid("不是有效 ZIP 文件。") }
        var end: Int?
        for pos in stride(from: bytes.count - 22, through: max(0, bytes.count - 65557), by: -1) {
            if try number(pos, 4) == 0x06054b50 { end = pos; break }
        }
        guard let end else { throw WordPackError.invalid("例句 ZIP 目录缺失。") }
        var pos = try number(end + 16, 4)
        let count = try number(end + 10, 2)
        for _ in 0..<count {
            guard try number(pos, 4) == 0x02014b50 else { throw WordPackError.invalid("例句 ZIP 目录损坏。") }
            let flags = try number(pos + 8, 2), method = try number(pos + 10, 2)
            let size = try number(pos + 20, 4), outputSize = try number(pos + 24, 4)
            let length = try number(pos + 28, 2), extra = try number(pos + 30, 2), comment = try number(pos + 32, 2)
            let local = try number(pos + 42, 4)
            guard pos + 46 + length <= bytes.count else { throw WordPackError.invalid("例句文件名损坏。") }
            let entry = String(bytes: bytes[(pos + 46)..<(pos + 46 + length)], encoding: .utf8)
            pos += 46 + length + extra + comment
            guard entry == name else { continue }
            guard flags & 1 == 0, outputSize <= 50_000_000,
                  try number(local, 4) == 0x04034b50 else { throw WordPackError.invalid("例句文件加密、过大或格式不支持。") }
            let start = try local + 30 + number(local + 26, 2) + number(local + 28, 2)
            guard start >= 0, start + size <= bytes.count else { throw WordPackError.invalid("例句数据不完整。") }
            let compressed = Array(bytes[start..<(start + size)])
            if method == 0 {
                let checksum = compressed.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(size)) }
                guard size == outputSize, checksum == (try number(pos - 46 - length - extra - comment + 16, 4)) else { throw WordPackError.invalid("例句校验失败。") }
                return Data(compressed)
            }
            guard method == 8, outputSize > 0 else { throw WordPackError.invalid("不支持这种 ZIP 压缩格式。") }
            var output = [UInt8](repeating: 0, count: outputSize)
            var stream = z_stream()
            guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw WordPackError.invalid("无法初始化解压。") }
            defer { inflateEnd(&stream) }
            let status = compressed.withUnsafeBytes { input in
                output.withUnsafeMutableBytes { destination -> Int32 in
                    stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                    stream.avail_in = uInt(size)
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress
                    stream.avail_out = uInt(outputSize)
                    return inflate(&stream, Z_FINISH)
                }
            }
            guard status == Z_STREAM_END, stream.total_out == outputSize else { throw WordPackError.invalid("例句解压失败。") }
            let checksum = output.withUnsafeBytes { crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(outputSize)) }
            guard checksum == (try number(pos - 46 - length - extra - comment + 16, 4)) else { throw WordPackError.invalid("例句校验失败，请重新下载。") }
            return Data(output)
        }
        throw WordPackError.invalid("压缩包中未找到 \(name)。")
    }

    nonisolated static func examples(_ data: Data, progress: @Sendable (PackWorkProgress) -> Void = { _ in }) throws -> [ParsedExample] {
        progress(PackWorkProgress(fraction: 0, detail: "正在解压例句文件…"))
        let textData = try zipText(data, name: "cmn.txt")
        guard let text = String(data: textData, encoding: .utf8) else { throw WordPackError.invalid("例句编码不正确。") }
        var seen = Set<String>(), result: [ParsedExample] = []
        let lines = text.split(whereSeparator: \.isNewline)
        for (index, line) in lines.enumerated() {
            if index % 500 == 0 {
                try Task.checkCancellation()
                progress(PackWorkProgress(fraction: 0.1 + Double(index) / Double(max(lines.count, 1)) * 0.85, detail: "已解析 \(index.formatted()) / \(lines.count.formatted()) 行例句"))
            }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 3 else { continue }
            let en = String(fields[0]), zh = String(fields[1]), credit = String(fields[2])
            guard en.count <= 180, !zh.isEmpty, credit.contains("tatoeba.org"), seen.insert(en.lowercased()).inserted else { continue }
            result.append(ParsedExample(english: en, chinese: zh, attribution: credit))
        }
        progress(PackWorkProgress(fraction: 1, detail: "解析完成，共 \(result.count.formatted()) 组双语例句"))
        return result
    }
}
