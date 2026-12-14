import Foundation
import AsyncAlgorithms

/// 数据处理可以频繁报告进度，界面更新最多每 100ms 一次，结束状态单独立即处理。
public enum AsyncUpdates {
    public static func throttled<Value: Sendable>(_ stream: AsyncStream<Value>, interval: Duration = .milliseconds(100), consume: @escaping @Sendable (Value) async -> Void) async {
        for await (_, value) in zip(AsyncTimerSequence(interval: interval, clock: .continuous), stream) {
            guard !Task.isCancelled else { break }
            await consume(value)
        }
    }
    public static func debounced(_ stream: AsyncStream<String>, interval: Duration = .milliseconds(250), consume: @escaping @Sendable (String) async -> Void) async {
        for await query in stream.debounce(for: interval) {
            guard !Task.isCancelled else { break }
            await consume(query)
        }
    }
}
