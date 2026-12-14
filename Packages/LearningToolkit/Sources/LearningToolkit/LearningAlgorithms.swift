import Foundation
import Algorithms
import OrderedCollections
import HeapModule

/// 将官方集合/算法封装成稳定接口，App 不直接依赖包内部类型。
public enum LearningAlgorithms {
    public static func unique(_ values: [String]) -> [String] { Array(OrderedSet(values)) }
    public static func batches<Element>(_ values: [Element], size: Int) -> [[Element]] {
        guard size > 0 else { return [] }
        return values.chunks(ofCount: size).map(Array.init)
    }
    public static func earliest(_ candidates: [ReviewCandidate], limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        var heap = Heap(candidates)
        var result = [String]()
        while result.count < limit, let item = heap.popMin() { result.append(item.key) }
        return result
    }
}
public struct ReviewCandidate: Comparable, Sendable {
    public let key: String
    public let due: Date
    public init(key: String, due: Date) { self.key = key; self.due = due }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.due == rhs.due ? lhs.key < rhs.key : lhs.due < rhs.due }
}
