import Foundation
import Observation

/// 多页面共享偏好；保持旧版 UserDefaults 键，重构后无需重新设置。
@MainActor @Observable final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults
    var darkMode: Bool { didSet { defaults.set(darkMode, forKey: "darkMode") } }
    var dailyMinutes: Int { didSet { defaults.set(dailyMinutes, forKey: "dailyMinutes") } }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        darkMode = defaults.bool(forKey: "darkMode")
        let minutes = defaults.integer(forKey: "dailyMinutes")
        dailyMinutes = [10, 20, 30].contains(minutes) ? minutes : 20
    }
}
