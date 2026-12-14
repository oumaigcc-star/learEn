import Foundation

/// 对话单独保存到本机，不修改旧版学习数据结构。
nonisolated enum AIChatArchive {
    private static func url() throws -> URL {
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return root.appendingPathComponent("english-ai-chat.json")
    }
    static func load() throws -> [AIChatMessage] {
        let location = try url()
        guard FileManager.default.fileExists(atPath: location.path) else { return [] }
        let data = try Data(contentsOf: location)
        guard data.count < 1_000_000 else { throw AIModelError.message("对话记录过大，请清空后重试。") }
        return Array(try JSONDecoder().decode([AIChatMessage].self, from: data).suffix(100))
    }
    static func save(_ messages: [AIChatMessage]) throws {
        try JSONEncoder().encode(Array(messages.suffix(100))).write(to: url(), options: .atomic)
    }
}
