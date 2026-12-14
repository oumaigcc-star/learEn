import Foundation
import Observation
import Network

@MainActor @Observable final class NetworkStatus {
    private let monitor = NWPathMonitor()
    var summary = "正在检查网络…"
    var isOffline = false
    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            let summary: String
            if offline { summary = "当前没有可用网络" }
            else if path.usesInterfaceType(.wifi) { summary = "Wi-Fi 已连接" }
            else if path.usesInterfaceType(.cellular) { summary = "蜂窝网络已连接" }
            else { summary = "网络已连接" }
            Task { @MainActor [weak self] in
                self?.isOffline = offline
                self?.summary = summary
            }
        }
        monitor.start(queue: DispatchQueue(label: "enapp.network-status"))
    }
    deinit { monitor.cancel() }
}

