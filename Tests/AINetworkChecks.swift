import Foundation

/// 可选真实网络验收：复用开发机已校验分段，只重新获取第一段，仍走 App 的下载/校验/组装路径。
@main struct AINetworkChecks {
    static func main() async throws {
        let manifest = try JSONDecoder().decode(QwenManifest.self, from: Data(contentsOf: URL(fileURLWithPath: "enapp/Resources/QwenModelManifest.json")))
        let fixture = URL(fileURLWithPath: CommandLine.arguments[1]), segments = URL(fileURLWithPath: CommandLine.arguments[2])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("enapp-ai-network-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for file in manifest.files where file.name != "model.safetensors" {
            try FileManager.default.copyItem(at: fixture.appendingPathComponent(file.name), to: root.appendingPathComponent(file.name))
        }
        let parts = root.appendingPathComponent("parts-model.safetensors")
        try FileManager.default.copyItem(at: segments, to: parts)
        try FileManager.default.removeItem(at: parts.appendingPathComponent("0"))
        let store = QwenModelStore(root: root, manifest: manifest)
        let start = Date()
        try await store.download(source: .mirror) { _, _ in }
        _ = try await store.validate()
        let receipt = try String(contentsOf: root.appendingPathComponent("ready"), encoding: .utf8)
        assert(receipt == manifest.revision)
        assert(!FileManager.default.fileExists(atPath: parts.path))
        print("PASS: URLSession real HTTPS range download, cached chunk reuse, whole-model SHA-256, atomic receipt and offline validation (\(Int(Date().timeIntervalSince(start)))s)")
    }
}
