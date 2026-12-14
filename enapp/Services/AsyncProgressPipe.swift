import Foundation
import LearningToolkit

/// 输入缓冲只保留最新快照，消费由官方异步计时/组合算法限频；退出任务时关闭流。
@MainActor final class AsyncProgressPipe<Value: Sendable> {
    private let continuation: AsyncStream<Value>.Continuation
    private var task: Task<Void, Never>?
    init(deliver: @escaping @MainActor @Sendable (Value) -> Void) {
        let pair = AsyncStream<Value>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation = pair.continuation
        task = Task {
            await AsyncUpdates.throttled(pair.stream) { value in await deliver(value) }
        }
    }
    func sender() -> @Sendable (Value) -> Void {
        let continuation = continuation
        return { continuation.yield($0) }
    }
    func finish() { continuation.finish(); task?.cancel(); task = nil }
}

struct DownloadProgressSnapshot: Sendable {
    let fraction: Double?
    let count: Int64
}
