import SwiftUI

/// 网络诊断展示。站点检测与结果状态由 NetworkSettingsViewModel 管理。
struct NetworkSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var viewModel = NetworkSettingsViewModel()
    var body: some View {
        NavigationStack {
            List {
                Section("连接状态") {
                    Label(viewModel.network.summary, systemImage: viewModel.network.isOffline ? "wifi.slash" : "viewModel.network")
                    Text("网络连接状态不代表课程网站一定可访问，可运行下方检测。").font(.footnote).foregroundStyle(.secondary)
                    Button("打开系统 App 设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    Text("如蜂窝网络无法访问，请在系统设置中检查本 App 的网络权限。Wi-Fi 或蜂窝网络由系统管理。").font(.footnote).foregroundStyle(.secondary)
                }
                Section("课程网站连接检测") {
                    ForEach(Course.all) { course in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(course.title)
                            Text(viewModel.results[course.id] ?? "尚未检测").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Button(viewModel.testing ? "检测中…" : "检测课程连接") { viewModel.testing = true }
                        .disabled(viewModel.testing)
                    if viewModel.testing { ProgressView() }
                }
                Section { NavigationLink("开源组件与许可", destination: OpenSourceNoticesView()) }
                Section("联网说明") {
                    Text("网页课程直接连接官方 HTTPS 网站，无需账号或自建服务器。学习记录仍保存在本机。")
                    Text("检测只检查页面连接，不代表视频、登录或所有子资源可用。403 表示网站拒绝请求，不能通过 App 网络设置保证消除。")
                    Text("图片识别和内置课程可离线使用；云端照片及未安装的系统语音资源可能需要下载。")
                }.font(.footnote)
            }.modifier(PaperListStyle()).navigationTitle("网络与连接")
                .toolbar { Button("完成") { dismiss() } }
                .task(id: viewModel.testing) { await viewModel.testConnections() }
        }
    }
}
