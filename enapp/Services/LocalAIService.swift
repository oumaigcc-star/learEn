import Foundation
import Metal
import Darwin
import MLX
import MLXLLM
import MLXLMCommon

nonisolated struct AIHardware {
    static var machine: String {
        var info = utsname(); uname(&info)
        let capacity = MemoryLayout.size(ofValue: info.machine)
        return withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: capacity) { String(cString: $0) }
        }
    }
    static var tier: AIHardwarePolicy.Tier {
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        return AIHardwarePolicy.tier(machine: machine, memory: ProcessInfo.processInfo.physicalMemory,
                                     metal: MTLCreateSystemDefaultDevice() != nil, simulator: simulator)
    }
    static func checkRuntime(model: AIModelID = .qwen06, loading: Bool = true) throws {
        guard tier != .unsupported else { throw AIModelError.message("此设备暂不支持本地 AI 推理；模拟器仅供界面预览，请使用 iPhone 12 或更新的真机测试。") }
        guard model.supports(memory: ProcessInfo.processInfo.physicalMemory) else {
            throw AIModelError.message("\(model.name) 需要内存更充足的设备，请切换到 Qwen3-0.6B。")
        }
        guard ProcessInfo.processInfo.thermalState != .serious, ProcessInfo.processInfo.thermalState != .critical else {
            throw AIModelError.message("手机温度较高，请稍后再试。")
        }
        guard os_proc_available_memory() > (loading ? model.loadingMemory : 300_000_000) else { throw AIModelError.message("当前可用运行内存不足，请关闭其他 App 后重试。") }
    }
}

/// 只从已验证的本地目录加载模型；推理 actor 与 UI 隔离。
actor LocalAIService {
    private var model: ModelContainer?
    private var loadedDirectory: URL?
    func unload() { model = nil; loadedDirectory = nil; Memory.clearCache() }
    func respond(directory: URL, history: [AIChatMessage], scene: String, experimental: Bool,
                 modelID: AIModelID = .qwen06, mode: AIConversationMode = .general,
                 update: @escaping @Sendable (String) -> Void) async throws -> String {
        try Task.checkCancellation(); try AIHardware.checkRuntime(model: modelID)
        Memory.cacheLimit = 20 * 1024 * 1024
        if model == nil || loadedDirectory != directory {
            model = nil; Memory.clearCache()
            model = try await LLMModelFactory.shared.loadContainer(configuration: ModelConfiguration(directory: directory))
            loadedDirectory = directory
        }
        try Task.checkCancellation(); try AIHardware.checkRuntime(model: modelID, loading: false)
        guard let model else { throw AIModelError.message("模型尚未就绪。") }
        let recent = Array(history.suffix(modelID == .qwen35 ? 9 : (experimental ? 3 : 5)))
        let instructions = mode.instructions(scene: scene)
        let inputLimit = modelID == .qwen35 ? 2048 : (experimental ? 768 : 1280)
        var parameters = GenerateParameters(maxTokens: modelID == .qwen35 ? 512 : (experimental ? 160 : 256),
                                            maxKVSize: modelID == .qwen35 ? 3072 : (experimental ? 1024 : 2048),
                                            temperature: 0.6, topP: 0.9, repetitionPenalty: 1.1)
        parameters.prefillStepSize = experimental ? 64 : 128
        let options = parameters
        return try await model.perform { context in
            var boundedChat: [Chat.Message] = [.system(instructions)]
            for message in recent {
                if message.role == "user" { boundedChat.append(.user(String(message.text.prefix(500)))) }
                else if message.role == "assistant", !message.text.isEmpty { boundedChat.append(.assistant(String(message.text.prefix(modelID == .qwen35 ? 1600 : 800)))) }
            }
            var input = try await context.processor.prepare(input: UserInput(chat: boundedChat, additionalContext: ["enable_thinking": false]))
            // 超过预算时丢弃最早一轮上下文，保留系统说明和本次问题，避免长聊后无法发送。
            while input.text.tokens.size > inputLimit && boundedChat.count > 2 {
                boundedChat.remove(at: 1)
                input = try await context.processor.prepare(input: UserInput(chat: boundedChat, additionalContext: ["enable_thinking": false]))
            }
            try Task.checkCancellation()
            guard input.text.tokens.size <= inputLimit else { throw AIModelError.message("本次问题太长，请缩短后再试。") }
            let iterator = try TokenIterator(input: input, model: context.model, parameters: options)
            let (stream, worker) = MLXLMCommon.generateTask(promptTokenCount: input.text.tokens.size,
                modelConfiguration: context.configuration, tokenizer: context.tokenizer, iterator: iterator)
            return try await withTaskCancellationHandler {
                var output = "", last = Date.distantPast
                let deadline = Date().addingTimeInterval(modelID == .qwen35 ? 90 : (experimental ? 45 : 60))
                var interruption: String?
                for await item in stream {
                    if Task.isCancelled { worker.cancel(); break }
                    if Date() > deadline { interruption = "已达到本轮时间上限，可以继续提问。"; worker.cancel(); break }
                    if ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical || os_proc_available_memory() < 180_000_000 {
                        interruption = "温度或内存触发保护，本轮已停止。"; worker.cancel(); break
                    }
                    if let chunk = item.chunk {
                        output += chunk
                        if Date().timeIntervalSince(last) > 0.08 { update(output); last = Date() }
                    }
                }
                await worker.value
                try Task.checkCancellation()
                if let interruption { throw AIModelError.message(interruption) }
                guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIModelError.message("本轮没有生成回复，请换一个简短问题重试。") }
                update(output)
                return output
            } onCancel: { worker.cancel() }
        }
    }
}
