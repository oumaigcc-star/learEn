import Foundation

/// 不改变原有 SwiftData 模型；对话独立保存，最多保留 100 条。
nonisolated struct AIChatMessage: Identifiable, Codable, Sendable {
    var id = UUID()
    let role: String
    var text: String
}

nonisolated enum AIModelError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

nonisolated struct QwenManifest: Decodable, Sendable {
    nonisolated struct File: Decodable, Sendable {
        let name: String
        let size: Int64
        let sha256: String
    }
    let repository: String
    let revision: String
    let files: [File]
    var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }
    static func bundled(for model: AIModelID = .qwen06) throws -> Self {
        guard let url = Bundle.main.url(forResource: model.manifestResource, withExtension: "json") else {
            throw AIModelError.message("缺少模型清单，请重新安装 App。")
        }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }
}

nonisolated enum AIModelSource: String, CaseIterable, Identifiable, Sendable {
    case mirror = "国内镜像（第三方）"
    case official = "Hugging Face 原站"
    var id: String { rawValue }
    var baseURL: String { self == .mirror ? "https://hf-mirror.com" : "https://huggingface.co" }
}

/// 机型策略是体验分级，内存和 Metal 的运行检查仍不可省略。
nonisolated enum AIHardwarePolicy {
    enum Tier: String { case recommended, experimental, unsupported }
    static func tier(machine: String, memory: UInt64, metal: Bool, simulator: Bool) -> Tier {
        guard !simulator, metal, memory >= 3_500_000_000 else { return .unsupported }
        guard machine.hasPrefix("iPhone"), let generation = Int(machine.dropFirst(6).split(separator: ",").first ?? "") else { return .unsupported }
        if machine == "iPhone16,2" || (generation >= 17 && memory >= 7_000_000_000) { return .recommended }
        // iPhone13,* 是 iPhone 12 系列；12 至 15 的其余设备提供保守参数试用。
        return generation >= 13 ? .experimental : .unsupported
    }
}

/// 发送内容同时接受文字草稿和已结束的语音结果，不要求额外点击转换。
nonisolated enum AIComposerPolicy {
    static func outgoing(draft: String, transcript: String) -> String {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((text.isEmpty ? transcript.trimmingCharacters(in: .whitespacesAndNewlines) : text).prefix(500))
    }
    static func appending(transcript: String, to draft: String) -> String {
        let speech = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !speech.isEmpty else { return draft }
        let existing = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return String((existing.isEmpty ? speech : existing + "\n" + speech).prefix(500))
    }
}
