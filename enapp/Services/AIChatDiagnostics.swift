#if DEBUG
import Foundation
import MLX
import UIKit

/// 仅 Debug、显式环境变量启用的真机验收；不修改用户对话或学习记录。
@MainActor enum AIChatDiagnostics {
    static func runIfRequested() async {
        if ProcessInfo.processInfo.environment["ENAPP_QWEN35_TEST"] == "1" {
            await runQwen35Checks(); return
        }
        if ProcessInfo.processInfo.environment["ENAPP_AI_COMPOSER_TEST"] == "1" {
            await runComposerChecks(); return
        }
        guard ProcessInfo.processInfo.environment["ENAPP_AI_SMOKE_TEST"] == "1" else { return }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let report = documents.appendingPathComponent("ai-smoke-result.json")
        let start = Date()
        var result: [String: Any] = ["machine": AIHardware.machine, "tier": AIHardware.tier.rawValue,
                                    "physicalMemory": ProcessInfo.processInfo.physicalMemory]
        let store = QwenModelStore(), engine = LocalAIService()
        func write(_ phase: String) {
            result["phase"] = phase; result["elapsedSeconds"] = Date().timeIntervalSince(start)
            if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: report, options: .atomic) }
        }
        write("starting")
        do {
            let fixture = documents.appendingPathComponent("AIModelTest")
            if FileManager.default.fileExists(atPath: fixture.path) {
                try await store.importFolder(fixture) { _, _ in }
                try FileManager.default.removeItem(at: fixture)
            }
            write("validating")
            let directory = try await store.validate()
            write("generating")
            let response = try await engine.respond(directory: directory,
                history: [.init(role: "user", text: "Hello! My name is Lin. Please say hello and ask me one easy question.")],
                scene: "Introductions", experimental: AIHardware.tier == .experimental) { _ in }
            result["reply"] = AIChatViewModel.visibleReply(response)
            result["success"] = true
            await engine.unload(); write("finished")
        } catch {
            result["error"] = error.localizedDescription; result["success"] = false
            await engine.unload(); write("failed")
        }
    }
    /// 注入识别完成事件以验证状态链；不申请麦克风，不发送消息或写入聊天历史。
    private static func runComposerChecks() async {
        let report = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ai-composer-result.json")
        var result: [String: Any] = ["machine": AIHardware.machine, "kind": "injected-transcript-to-real-local-inference"]
        func require(_ value: @autoclosure () -> Bool, _ label: String) throws {
            guard value() else { throw AIModelError.message(label) }
        }
        if let data = try? JSONSerialization.data(withJSONObject: result) { try? data.write(to: report, options: .atomic) }
        do {
            let model = AIChatViewModel(persistsHistory: false)
            model.presented = true; model.ready = true; model.experimentalEnabled = true
            model.speech.transcript = "Hello from the microphone."
            model.speech.recording = true
            try require(model.canSend, "已有识别文字时录音状态不能锁住发送")
            model.speech.recording = false; model.speech.finalizing = true
            try require(model.canSend, "已有识别文字时整理状态不能锁住发送")
            model.speech.finalizing = false
            model.speech.onCompletion?(model.speech.transcript)
            try require(model.input == "Hello from the microphone." && model.canSend, "识别完成后应自动回填并启用发送")
            try require(model.speech.transcript.isEmpty, "识别结果只消费一次")
            model.input = "I edited my answer."
            try require(model.outgoingText == "I edited my answer.", "发送用户修改后的草稿")
            model.input = ""; model.speech.transcript = "Fallback voice text."
            try require(model.canSend && model.outgoingText == "Fallback voice text.", "纯语音结果可直接发送")
            model.speech.preparing = true
            try require(model.canSend, "残留准备状态不能锁住已有文字")
            model.speech.finalizing = true
            model.cancel()
            try require(!model.speech.finalizing && !model.speech.preparing && !model.speech.recording, "取消清除录音锁定状态")
            model.input = "Existing draft"; model.speech.transcript = "More voice."
            model.speech.onCompletion?(model.speech.transcript)
            try require(model.input == "Existing draft\nMore voice." && model.canSend, "录音保留原草稿并追加")
            model.input = ""; model.speech.transcript = "Hello! Please ask me one easy English question."
            model.speech.recording = true
            model.autoSpeak = false
            try require(model.canSend, "录音中识别文字出现后启用发送")
            model.send()
            try require(model.busy && !model.speech.recording && model.speech.transcript.isEmpty, "发送立即结束录音并进入真实推理")
            let firstDeadline = Date().addingTimeInterval(90)
            while model.busy && Date() < firstDeadline { try await Task.sleep(for: .milliseconds(100)) }
            try require(!model.busy && model.failure == nil, "第一轮发送失败：\(model.failure ?? model.status)")
            try require(model.messages.last?.role == "assistant" && !(model.messages.last?.text.isEmpty ?? true), "第一轮未收到模型回复")
            result["recordingSendReply"] = model.messages.last?.text
            model.input = "I am fine. What is your name?"; model.speech.finalizing = true
            try require(model.canSend, "输入框已有文字时允许结束整理并发送")
            model.send()
            try require(model.busy && !model.speech.finalizing, "发送清除整理状态")
            let secondDeadline = Date().addingTimeInterval(90)
            while model.busy && Date() < secondDeadline { try await Task.sleep(for: .milliseconds(100)) }
            try require(!model.busy && model.failure == nil, "第二轮发送失败：\(model.failure ?? model.status)")
            try require(model.messages.last?.role == "assistant" && !(model.messages.last?.text.isEmpty ?? true), "第二轮未收到模型回复")
            result["finalizingSendReply"] = model.messages.last?.text
            result["success"] = true
            result["checks"] = ["send while recording", "send while finalizing", "automatic draft fill", "single consumption", "edited draft", "voice fallback", "cancel reset", "append preservation", "two real local inference rounds"]
        } catch { result["success"] = false; result["error"] = error.localizedDescription }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: report, options: .atomic) }
    }

    /// Qwen3.5 的真实中文常识、算术和英文编程问答；独立报告，不写入用户聊天。
    private static func runQwen35Checks() async {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let report = documents.appendingPathComponent("qwen35-result.json")
        let store = QwenModelStore(model: .qwen35), engine = LocalAIService()
        let started = Date()
        var result: [String: Any] = ["machine": AIHardware.machine, "model": "Qwen3.5-2B-4bit", "phase": "starting"]
        var answers: [[String: Any]] = []
        func write(_ phase: String) {
            result["phase"] = phase; result["elapsedSeconds"] = Date().timeIntervalSince(started)
            result["answers"] = answers
            if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: report, options: .atomic) }
        }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        write("starting")
        do {
            let fixture = documents.appendingPathComponent("Qwen35ModelTest")
            if FileManager.default.fileExists(atPath: fixture.path) {
                write("importing")
                try await store.importFolder(fixture) { _, _ in }
                try FileManager.default.removeItem(at: fixture)
            }
            write("validating")
            let directory = try await store.validate()
            let questions = ["请用中文简短解释：为什么晴天天空通常是蓝色的？", "一打铅笔有12支，买3打共有多少支？请用中文简短回答。", "Explain what a variable is in programming in two simple English sentences."]
            for (index, question) in questions.enumerated() {
                write("generating-\(index + 1)")
                let start = Date()
                let raw = try await engine.respond(directory: directory, history: [.init(role: "user", text: question)],
                    scene: "", experimental: false, modelID: .qwen35, mode: .general) { _ in }
                let reply = AIChatViewModel.visibleReply(raw)
                guard !reply.isEmpty else { throw AIModelError.message("没有可显示的回复") }
                answers.append(["question": question, "reply": reply, "seconds": Date().timeIntervalSince(start)])
                result["mlxPeakMemoryBytes"] = Memory.peakMemory
                await engine.unload()
                write("answered-\(index + 1)")
            }
            let sky = answers[0]["reply"] as? String ?? ""
            let math = answers[1]["reply"] as? String ?? ""
            let code = answers[2]["reply"] as? String ?? ""
            result["chineseScienceCheck"] = sky.contains("散射")
            result["arithmeticCheck"] = math.contains("36") || math.contains("三十六")
            result["englishProgrammingCheck"] = code.localizedCaseInsensitiveContains("variable")
            result["success"] = (result["chineseScienceCheck"] as? Bool == true) && (result["arithmeticCheck"] as? Bool == true) && (result["englishProgrammingCheck"] as? Bool == true)
            write("finished")
        } catch {
            result["success"] = false; result["error"] = error.localizedDescription
            await engine.unload(); write("failed")
        }
    }

}
#endif
