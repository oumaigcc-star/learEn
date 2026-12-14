import Foundation
import Observation
import Speech
import AVFoundation

/// 仅请求设备端英语识别；不支持时明确提示，不静默上传音频。
@MainActor @Observable final class SpeechDictationService {
    var transcript = ""
    var recording = false
    var preparing = false
    var finalizing = false
    @ObservationIgnored var onCompletion: (@MainActor (String) -> Void)?
    var message: String?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var activeID: UUID?
    @ObservationIgnored private var tapInstalled = false

    func start(localeIdentifier: String = "en-US") async {
        guard !preparing, !recording, !finalizing else { return }
        cancel(); preparing = true
        let token = UUID(); activeID = token
        defer { if activeID == token { preparing = false } }
        transcript = ""; message = "正在检查录音与语音识别权限…"
        let speechAllowed = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard token == activeID else { return }
        guard speechAllowed else { message = "请在系统设置中允许语音识别。"; return }
        let microphoneAllowed = await AVAudioApplication.requestRecordPermission()
        guard token == activeID else { return }
        guard microphoneAllowed else { message = "请在系统设置中允许麦克风。"; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)), recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            message = "此设备当前无法进行所选语言的本机识别，请检查系统语言资源，或改用文字输入。"; return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.record, mode: .measurement)
            try audio.setActive(true)
            let engine = AVAudioEngine()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            self.engine = engine; self.request = request
            let input = engine.inputNode, format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw DictationError.noMicrophone }
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
            tapInstalled = true
            recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let finished = result?.isFinal ?? false
                let failure = error?.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self, self.activeID == token else { return }
                    if let text { self.transcript = text }
                    if finished || failure != nil {
                        self.complete(token: token, message: failure.map { "识别结束：\($0)" } ?? "录入完成，请核对文字。")
                    }
                }
            }
            engine.prepare(); try engine.start()
            recording = true; message = "正在本机识别语音，点击停止结束。最长录入 60 秒。"
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(60)); self?.finish() } catch {}
            }
        } catch { cancel(); message = "录音暂不可用：\(error.localizedDescription)" }
    }
    @discardableResult func finish() -> Bool {
        guard let token = activeID, recording, !finalizing else { return false }
        stopAudio(); finalizing = true; preparing = false
        request?.endAudio()
        message = "录音已停止，正在整理识别结果…"
        // 部分系统版本不及时返回 isFinal；使用已有结果兜底，不能一直锁住发送。
        timeout = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(2))
                self?.complete(token: token, message: "录入完成，请核对文字。")
            } catch {}
        }
        return true
    }
    func cancel() {
        activeID = nil; preparing = false; finalizing = false
        stopAudio(); recognition?.cancel(); recognition = nil; request = nil
    }
    private func complete(token: UUID, message: String) {
        guard activeID == token else { return }
        // 先使旧回调失效，再取消任务，保证一次录音只回填一次。
        activeID = nil; preparing = false; finalizing = false
        stopAudio(); recognition?.cancel(); recognition = nil; request = nil
        self.message = transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "没有识别到文字，请再说一次，或直接输入。" : message
        onCompletion?(transcript)
    }
    private func stopAudio() {
        timeout?.cancel(); timeout = nil
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
        engine = nil; recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    private enum DictationError: LocalizedError {
        case noMicrophone
        var errorDescription: String? { "没有可用的麦克风输入。" }
    }
}
