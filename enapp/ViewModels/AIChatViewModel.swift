import Foundation
import Observation

/// 悬浮入口共享一个实例，确保下载、录音、推理不会重复执行。
@MainActor @Observable final class AIChatViewModel {
    var presented = false
    var managingModel = false
    var input = ""
    var scene = "自我介绍 / Introductions"
    let scenes = ["自我介绍 / Introductions", "咖啡店点单 / Ordering coffee", "购物 / Shopping", "问路 / Directions"]
    var messages: [AIChatMessage] = []
    var source = AIModelSource.mirror
    private(set) var selectedModel: AIModelID = .qwen06
    var ready = false
    var mode: AIConversationMode = .general {
        didSet { if persistsHistory { UserDefaults.standard.set(mode.rawValue, forKey: "aiConversationMode") } }
    }
    var speechLanguage: AISpeechLanguage = .chinese {
        didSet { if persistsHistory { UserDefaults.standard.set(speechLanguage.rawValue, forKey: "aiSpeechLanguage") } }
    }
    var busy = false
    var downloading = false
    var progress = 0.0
    var status = ""
    var failure: String?
    var autoSpeak = true
    var experimentalEnabled = false {
        didSet { if persistsHistory { UserDefaults.standard.set(experimentalEnabled, forKey: "aiExperimentalEnabled") } }
    }
    var importing = false
    var waitingToSendVoice = false
    @ObservationIgnored private let persistsHistory: Bool
    let speech = SpeechDictationService()
    let speaker = Speaker()
    let tier = AIHardware.tier
    @ObservationIgnored private var store = QwenModelStore()
    @ObservationIgnored private let engine = LocalAIService()
    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private var jobID: UUID?
    @ObservationIgnored private var loadedValidation = false
    var modelFitsDevice: Bool { selectedModel.supports(memory: ProcessInfo.processInfo.physicalMemory) }
    var allowed: Bool { modelFitsDevice && (tier == .recommended || (tier == .experimental && experimentalEnabled)) }
    var canChangeConfiguration: Bool { !busy && !speech.recording && !speech.preparing && !speech.finalizing && !waitingToSendVoice }
    var outgoingText: String { AIComposerPolicy.outgoing(draft: input, transcript: speech.transcript) }
    // 发送本身就是结束录音的操作，不让录音/整理标记锁住已识别的文字。
    var canSend: Bool { ready && allowed && !busy && !waitingToSendVoice && (!outgoingText.isEmpty || speech.recording || speech.finalizing) }
    init(persistsHistory: Bool = true) {
        self.persistsHistory = persistsHistory
        if persistsHistory {
            let defaults = UserDefaults.standard
            selectedModel = defaults.string(forKey: "aiSelectedModel").flatMap(AIModelID.init(rawValue:))
                ?? (QwenModelStore.hasReceipt() ? .qwen06 : (AIModelID.qwen35.supports(memory: ProcessInfo.processInfo.physicalMemory) ? .qwen35 : .qwen06))
            mode = defaults.string(forKey: "aiConversationMode").flatMap(AIConversationMode.init(rawValue:)) ?? .general
            speechLanguage = defaults.string(forKey: "aiSpeechLanguage").flatMap(AISpeechLanguage.init(rawValue:)) ?? .chinese
            experimentalEnabled = defaults.bool(forKey: "aiExperimentalEnabled")
        }
        store = QwenModelStore(model: selectedModel)
        ready = QwenModelStore.hasReceipt(for: selectedModel)
        speech.onCompletion = { [weak self] text in self?.receiveDictation(text) }
        do { if persistsHistory { messages = try AIChatArchive.load() } }
        catch { failure = "无法读取本地对话：\(error.localizedDescription)" }
    }
    func selectModel(_ model: AIModelID) {
        guard canChangeConfiguration, model != selectedModel else { return }
        speaker.stop()
        selectedModel = model; store = QwenModelStore(model: model)
        ready = QwenModelStore.hasReceipt(for: model); loadedValidation = false
        progress = 0; status = ""; failure = nil
        if persistsHistory { UserDefaults.standard.set(model.rawValue, forKey: "aiSelectedModel") }
    }
    func fixedModelURL() -> URL {
        let revision = (try? QwenManifest.bundled(for: selectedModel).revision) ?? "main"
        return URL(string: "https://huggingface.co/\(selectedModel.repository)/tree/\(revision)")!
    }
    func download() { runDownload { [store, source] callback in try await store.download(source: source, progress: callback) } }
    func importFolder(_ url: URL) { runDownload { [store] callback in try await store.importFolder(url, progress: callback) } }
    private func runDownload(_ operation: @escaping @Sendable (@escaping @Sendable (Double, String) -> Void) async throws -> Void) {
        guard !busy else { return }
        speaker.stop(); speech.cancel(); failure = nil; busy = true; downloading = true; progress = 0; status = "准备模型…"
        let id = UUID(); jobID = id
        job = Task {
            defer { finish(id) }
            do {
                try await operation { [self] fraction, text in
                    Task { @MainActor [self] in
                        guard self.jobID == id else { return }
                        self.progress = max(self.progress, fraction); self.status = text
                    }
                }
                try Task.checkCancellation()
                ready = QwenModelStore.hasReceipt(for: selectedModel); loadedValidation = false
                progress = 1; status = "模型已保存，可以离线对话"; managingModel = false
            } catch is CancellationError { status = "已取消，已校验的文件保留，重试可继续。" }
            catch { failure = "模型未准备完成：\(error.localizedDescription)" }
        }
    }
    func send() {
        guard canSend else { return }
        let text = outgoingText
        if text.isEmpty {
            waitingToSendVoice = true
            status = "正在结束录音，识别完成后自动发送…"
            if speech.recording, !speech.finish() {
                waitingToSendVoice = false; speech.cancel()
                failure = "录音已结束但没有识别文字，请重新录入或直接输入。"
            }
            return
        }
        waitingToSendVoice = false
        speaker.stop(); speech.cancel(); speech.transcript = ""; speech.message = nil
        do { try AIHardware.checkRuntime(model: selectedModel) }
        catch { input = text; failure = error.localizedDescription; return }
        failure = nil; busy = true; status = "正在准备本地模型…"
        messages.append(.init(role: "user", text: text)); input = ""
        let context = messages
        let chosenModel = selectedModel, chosenMode = mode
        let modelStore = store
        messages.append(.init(role: "assistant", text: ""))
        let replyID = messages.last!.id, id = UUID(); jobID = id
        saveHistory()
        job = Task {
            defer { finish(id) }
            do {
                let directory: URL
                if loadedValidation { directory = try QwenModelStore.directory(for: chosenModel) }
                else { directory = try await modelStore.validate(); loadedValidation = true }
                try Task.checkCancellation(); status = "正在本机生成回复…"
                let result = try await engine.respond(directory: directory, history: context, scene: scene, experimental: tier == .experimental, modelID: chosenModel, mode: chosenMode) { [self] output in
                    Task { @MainActor [self] in
                        guard self.jobID == id, let index = self.messages.firstIndex(where: { $0.id == replyID }) else { return }
                        self.messages[index].text = Self.visibleReply(output)
                    }
                }
                try Task.checkCancellation()
                let visible = Self.visibleReply(result)
                guard !visible.isEmpty else { throw AIModelError.message("模型没有给出可显示的回复，请换一个简短问题重试。") }
                if let index = messages.firstIndex(where: { $0.id == replyID }) { messages[index].text = visible }
                status = "回复完成 · 本机运行"
                if autoSpeak && presented { speaker.say(visible) }
            } catch is CancellationError { status = "已停止" }
            catch { failure = error.localizedDescription; status = "本轮已结束，可重试或新建对话" }
            messages.removeAll { $0.role == "assistant" && $0.text.isEmpty }
            if messages.count > 100 { messages = Array(messages.suffix(100)) }
            saveHistory()
            // 不保留常驻模型，降低其他学习页面的内存占用。
            await engine.unload()
        }
    }
    static func visibleReply(_ raw: String) -> String {
        var text = raw
        while let start = text.range(of: "<think>") {
            guard let end = text.range(of: "</think>", range: start.upperBound..<text.endIndex) else {
                return String(text[..<start.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return text.replacingOccurrences(of: "</think>", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func toggleRecording() async {
        guard !busy, ready, allowed, !speech.finalizing else { return }
        speaker.stop()
        if speech.recording { speech.finish() } else { await speech.start(localeIdentifier: speechLanguage.rawValue) }
    }
    private func receiveDictation(_ text: String) {
        guard presented else { return }
        input = AIComposerPolicy.appending(transcript: text, to: input)
        speech.transcript = ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            speech.message = "识别结果已填入输入框，可修改后发送。"
        }
        if waitingToSendVoice {
            waitingToSendVoice = false
            if outgoingText.isEmpty {
                failure = "没有识别到文字，请再说一次或直接输入。"
                status = "未发送"
            } else { send() }
        }
    }
    func cancel() {
        waitingToSendVoice = false
        job?.cancel(); speech.cancel(); speaker.stop()
        status = busy ? "正在停止…" : status
    }
    func leave() { presented = false; cancel(); Task { await engine.unload() } }
    func newConversation() {
        guard !busy else { return }
        speaker.stop(); speech.cancel(); speech.transcript = ""; speech.message = nil; messages = []; input = ""; saveHistory(); status = "已开始新对话"
    }
    func deleteModel() {
        guard !busy else { return }
        busy = true
        let id = UUID(); jobID = id
        job = Task {
            defer { finish(id) }
            await engine.unload()
            do { try await store.delete(); ready = false; loadedValidation = false; status = "模型已删除，对话记录保留" }
            catch { failure = error.localizedDescription }
        }
    }
    private func saveHistory() {
        guard persistsHistory else { return }
        do { try AIChatArchive.save(messages) } catch { failure = "对话尚未保存：\(error.localizedDescription)" }
    }
    private func finish(_ id: UUID) {
        guard jobID == id else { return }
        busy = false; downloading = false; job = nil; jobID = nil
    }
}
