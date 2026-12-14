import Foundation
import Testing
@testable import LearningToolkit

@Test("有序去重保留首次出现的词序")
func orderedWords() {
    #expect(LearningAlgorithms.unique(["tea", "coffee", "tea"]) == ["tea", "coffee"])
}
@Test("导入分批不丢数据，最后一个批次允许不足")
func importBatches() {
    let batches = LearningAlgorithms.batches(Array(0..<501), size: 250)
    #expect(batches.map(\.count) == [250, 250, 1])
    #expect(batches.flatMap { $0 } == Array(0..<501))
    #expect(LearningAlgorithms.batches([1], size: 0).isEmpty)
}
@Test("复习优先队列按到期时间排序，同时间按词形稳定排序")
func reviewHeap() {
    let date = Date(timeIntervalSince1970: 100)
    #expect(LearningAlgorithms.earliest([.init(key: "z", due: date), .init(key: "a", due: date), .init(key: "later", due: date.addingTimeInterval(1))], limit: 2) == ["a", "z"])
}
@Test("Markdown 支持标题、英汉对照和列表，忽略代码与重复表达")
func markdownImport() {
    let text = "# Café\n\n**Hello!** | 你好！\n\n- Tea, please. | 请给我茶。\n\nHello! | 重复\n\n```swift\nlet bad = true\n```\n\nGood morning.\n\n早上好。"
    let values = MarkdownLessons.parse(text)
    #expect(values.map(\.english) == ["Hello!", "Tea, please.", "Good morning."])
    #expect(values.last?.chinese == "早上好。")
    #expect(values.first?.section == "Café")
}
private actor Values<Value: Sendable> {
    var values = [Value]()
    func add(_ value: Value) { values.append(value) }
}
@Test("搜索防抖只输出稳定后的最终输入")
func searchDebounce() async throws {
    let pair = AsyncStream<String>.makeStream()
    let values = Values<String>()
    let consumer = Task { await AsyncUpdates.debounced(pair.stream, interval: .milliseconds(20)) { await values.add($0) } }
    pair.continuation.yield("c"); pair.continuation.yield("co"); pair.continuation.yield("coffee")
    try await Task.sleep(for: .milliseconds(80))
    pair.continuation.finish(); await consumer.value
    #expect(await values.values == ["coffee"])
}
@Test("进度流有界消费，终止后能退出")
func progressThrottle() async {
    let pair = AsyncStream<Int>.makeStream(bufferingPolicy: .bufferingNewest(1))
    let values = Values<Int>()
    let consumer = Task { await AsyncUpdates.throttled(pair.stream, interval: .milliseconds(5)) { await values.add($0) } }
    for value in 0..<1000 { pair.continuation.yield(value) }
    pair.continuation.finish(); await consumer.value
    let result = await values.values
    #expect(result.last == 999)
    #expect(result.count < 1000)
}
