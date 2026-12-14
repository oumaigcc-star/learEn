import Foundation

/// 开发验收使用实际 App 下载器，不调用推理，不会写入用户学习记录。
@main struct DownloadAIModel {
    static func main() async throws {
        let manifest = try JSONDecoder().decode(QwenManifest.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
        let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let store = QwenModelStore(root: root, manifest: manifest)
        try await store.download(source: .official) { _, _ in }
        _ = try await store.validate()
        print("PASS: model downloaded and all files SHA-256 verified: \(root.path)")
    }
}
