import Foundation
import CryptoKit

@main struct AIModelChecks {
    static func main() async throws {
        assert(AIComposerPolicy.outgoing(draft: "", transcript: " Hello from voice. ") == "Hello from voice.")
        assert(AIComposerPolicy.outgoing(draft: " Edited draft ", transcript: "old recognition") == "Edited draft")
        assert(AIComposerPolicy.outgoing(draft: "  ", transcript: "\n") == "")
        assert(AIComposerPolicy.appending(transcript: "How are you?", to: "Hello.") == "Hello.\nHow are you?")
        assert(AIComposerPolicy.appending(transcript: " ", to: "Keep my draft") == "Keep my draft")
        assert(AIComposerPolicy.outgoing(draft: "", transcript: String(repeating: "a", count: 600)).count == 500)
        assert(AIModelID.qwen35.supports(memory: 8_000_000_000))
        assert(!AIModelID.qwen35.supports(memory: 4_000_000_000))
        assert(AIModelID.qwen06.supports(memory: 4_000_000_000))
        assert(AIModelID.qwen06.folder != AIModelID.qwen35.folder)
        assert(AIModelID.qwen06.manifestResource == "QwenModelManifest")
        assert(AIConversationMode.general.instructions(scene: "").contains("中文问题用中文"))
        assert(AIConversationMode.english.instructions(scene: "购物").contains("用户请求其它帮助时正常回答"))
        assert(AISpeechLanguage.chinese.rawValue == "zh-CN")
        let advanced = try JSONDecoder().decode(QwenManifest.self, from: Data(contentsOf: URL(fileURLWithPath: "enapp/Resources/Qwen35ModelManifest.json")))
        assert(advanced.repository == "mlx-community/Qwen3.5-2B-4bit")
        assert(advanced.revision.count == 40 && advanced.revision != "main")
        assert(advanced.files.contains { $0.name == "chat_template.jinja" })
        assert(advanced.totalBytes > 1_700_000_000 && advanced.totalBytes < 1_800_000_000)
        assert(advanced.files.allSatisfy { !$0.name.contains("/") && $0.sha256.count == 64 })
        let policy = AIHardwarePolicy.self
        assert(policy.tier(machine: "iPhone13,2", memory: 4_000_000_000, metal: true, simulator: false) == .experimental)
        assert(policy.tier(machine: "iPhone13,4", memory: 6_000_000_000, metal: true, simulator: false) == .experimental)
        assert(policy.tier(machine: "iPhone16,2", memory: 8_000_000_000, metal: true, simulator: false) == .recommended)
        assert(policy.tier(machine: "iPhone17,3", memory: 8_000_000_000, metal: true, simulator: false) == .recommended)
        assert(policy.tier(machine: "iPhone12,5", memory: 4_000_000_000, metal: true, simulator: false) == .unsupported)
        assert(policy.tier(machine: "iPhone13,2", memory: 2_000_000_000, metal: true, simulator: false) == .unsupported)
        assert(policy.tier(machine: "iPhone16,2", memory: 8_000_000_000, metal: false, simulator: false) == .unsupported)
        assert(policy.tier(machine: "iPhone16,2", memory: 8_000_000_000, metal: true, simulator: true) == .unsupported)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let source = temp.appendingPathComponent("source"), root = temp.appendingPathComponent("installed")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let bytes = Data("test model bytes".utf8), name = "model.safetensors"
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let manifest = QwenManifest(repository: "test", revision: "fixed-test", files: [.init(name: name, size: Int64(bytes.count), sha256: hash)])
        let store = QwenModelStore(root: root, manifest: manifest)
        do { _ = try await store.validate(); assertionFailure("missing model accepted") } catch {}
        try bytes.write(to: source.appendingPathComponent(name))
        try await store.importFolder(source) { _, _ in }
        _ = try await store.validate()
        let receipt = try String(contentsOf: root.appendingPathComponent("ready"), encoding: .utf8)
        assert(receipt == "fixed-test")
        try await store.importFolder(source) { _, _ in }
        try Data(repeating: 0, count: bytes.count).write(to: root.appendingPathComponent(name))
        do { _ = try await store.validate(); assertionFailure("tampered model accepted") } catch {}
        assert(!FileManager.default.fileExists(atPath: root.appendingPathComponent("ready").path))
        try await store.importFolder(source) { _, _ in }
        _ = try await store.validate()
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try await store.validate()
        }
        do { _ = try await cancelled.value; assertionFailure("cancel ignored") } catch is CancellationError {} catch { assertionFailure("unexpected cancellation error") }
        try await store.delete()
        assert(!FileManager.default.fileExists(atPath: root.path))
        assert(FileManager.default.fileExists(atPath: source.path))
        let real = try JSONDecoder().decode(QwenManifest.self, from: Data(contentsOf: URL(fileURLWithPath: "enapp/Resources/QwenModelManifest.json")))
        assert(real.files.count == 9 && real.totalBytes > 350_000_000 && real.totalBytes < 352_000_000)
        assert(Set(real.files.map(\.name)).count == real.files.count)
        assert(real.files.allSatisfy { !$0.name.contains("/") && $0.sha256.count == 64 })
        print("PASS: model catalogue, Qwen3.5 memory gate and pinned manifest, bilingual/general prompts, voice-only send, edited draft priority, empty recognition, append preservation, iPhone 12 experimental gate, recommended devices, simulator exclusion, model hashes, tamper rejection, import repair, cancellation and isolated deletion")
    }
}
