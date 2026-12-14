import Foundation
import Observation
import LearningToolkit

/// 每次进入页面建立新流，避免 AsyncStream 取消后再次使用已终止的流。
@MainActor @Observable final class DebouncedSearch {
    var text = "" { didSet { continuation?.yield(text) } }
    private(set) var query = ""
    @ObservationIgnored private var continuation: AsyncStream<String>.Continuation?
    @ObservationIgnored private var generation: UUID?
    func observe() async {
        let token = UUID(); generation = token
        let pair = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation = pair.continuation; query = text
        defer { if generation == token { continuation = nil }; pair.continuation.finish() }
        await AsyncUpdates.debounced(pair.stream) { [weak self] value in await self?.apply(value, token: token) }
    }
    private func apply(_ value: String, token: UUID) { if generation == token { query = value } }
}
