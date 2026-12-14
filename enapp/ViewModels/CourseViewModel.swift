import Foundation
import Observation

/// 网页展示状态；学习标记沿用旧键，不与课程站点的账号进度混淆。
@MainActor @Observable final class CourseViewModel {
    @ObservationIgnored private let defaults: UserDefaults
    private let completedKey: String
    var completed: Bool { didSet { defaults.set(completed, forKey: completedKey) } }
    var adding = false
    var loading = true
    var error: String?
    var retryID = UUID()
    init(course: Course, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        completedKey = "course-\(course.id)-visited"
        completed = defaults.bool(forKey: completedKey)
    }
    func reload() { error = nil; loading = true; retryID = UUID() }
}
