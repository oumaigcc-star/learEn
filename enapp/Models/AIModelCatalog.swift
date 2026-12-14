import Foundation

/// 模型配置与学习存储独立；旧模型目录及回执沿用原路径，升级不必重下。
nonisolated enum AIModelID: String, CaseIterable, Identifiable, Sendable {
    case qwen06 = "qwen3-0.6b"
    case qwen35 = "qwen3.5-2b"
    var id: String { rawValue }
    var name: String { self == .qwen35 ? "Qwen3.5-2B" : "Qwen3-0.6B" }
    var folder: String { self == .qwen35 ? "Qwen3.5-2B-4bit" : "Qwen3-0.6B-4bit" }
    var manifestResource: String { self == .qwen35 ? "Qwen35ModelManifest" : "QwenModelManifest" }
    var sizeDescription: String { self == .qwen35 ? "约 1.75 GB" : "约 351 MB" }
    var deviceDescription: String { self == .qwen35 ? "建议 8 GB 内存及以上的 iPhone，下载期间预留约 4 GB 空间。" : "轻量模型，iPhone 12 可开启实验模式。" }
    var minimumMemory: UInt64 { self == .qwen35 ? 7_000_000_000 : 3_500_000_000 }
    var loadingMemory: Int { self == .qwen35 ? 2_300_000_000 : 650_000_000 }
    var repository: String { "mlx-community/\(folder)" }
    var originalURL: URL { URL(string: "https://huggingface.co/Qwen/\(self == .qwen35 ? "Qwen3.5-2B" : "Qwen3-0.6B")")! }
    func supports(memory: UInt64) -> Bool { memory >= minimumMemory }
}

nonisolated enum AIConversationMode: String, CaseIterable, Identifiable, Sendable {
    case general = "自由问答"
    case english = "英语陪练"
    var id: String { rawValue }
    func instructions(scene: String) -> String {
        let general = """
        你是哈喽助手，一个友好、务实的本地 AI 助手。可以回答学习、生活、科学、写作、编程等一般问题。
        默认使用用户提问的语言回答；中文问题用中文，英文问题用英文；用户要求翻译或切换语言时遵从。
        直接回答当前问题，按问题需要解释，不强制追问或重复自我介绍。不确定时说明不确定，不编造事实。
        你没有联网搜索能力，不要声称查到了实时新闻或最新数据。不要输出思考过程或 think 标签。/no_think
        """
        switch self {
        case .general: return general
        case .english:
            return general + "\n当前为英语陪练模式，场景：\(scene)。按用户水平练习简单英语；中文提问时用中文解释，例句可用英文。每次练习问一个问题；用户请求其它帮助时正常回答，不限制为英语话题。不要声称能评分发音。"
        }
    }
}

nonisolated enum AISpeechLanguage: String, CaseIterable, Identifiable, Sendable {
    case chinese = "zh-CN"
    case english = "en-US"
    var id: String { rawValue }
    var title: String { self == .chinese ? "中文（普通话）" : "English" }
}
