import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// 下载页只展示进度并绑定命令；.task 负责把页面生命周期传给 ViewModel。
struct WordDownloadsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var receipts: [WordPackReceipt]
    @State private var viewModel = WordDownloadsViewModel()
    var body: some View {
        NavigationStack {
            List {
                Section("下载英汉词库") {
                    Text("从 ECDICT 官方仓库下载，按词频筛选后在本机导入。词库约 66 MB；不同词包共享下载缓存。中文释义来自原词库，例句需单独补充。")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(WordPackKind.allCases) { kind in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(kind.title).font(.headline)
                            if let receipt = receipts.first(where: { $0.packID == kind.id }) {
                                Text("上次解析 \(receipt.count) 条 · \(receipt.date.formatted(date: .abbreviated, time: .omitted))").font(.caption).foregroundStyle(.secondary)
                            }
                            Button("下载并导入", systemImage: "arrow.down.circle") { viewModel.start(kind) }.disabled(viewModel.job != nil)
                        }.padding(.vertical, 4)
                    }
                    Link("ECDICT 来源与说明", destination: URL(string: "https://github.com/skywind3000/ECDICT")!)
                    Button("查看 MIT 许可") { viewModel.showLicense = true }
                }
                Section("补充双语例句") {
                    Text("下载 Tatoeba / ManyThings 英汉句对，自动为本地缺少例句的词匹配句子。保留原作者署名及中文翻译，不覆盖已有例句；并非每个词都能匹配。添加新词包后可再次匹配。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("下载并补充例句", systemImage: "text.badge.plus") { viewModel.start(nil) }.disabled(viewModel.job != nil)
                    if let receipt = receipts.first(where: { $0.packID == "examples" }) {
                        Text("上次补充 \(receipt.count) 个词的例句").font(.caption).foregroundStyle(.secondary)
                    }
                    Link("ManyThings 下载来源", destination: URL(string: "https://www.manythings.org/anki/")!)
                    Link("Tatoeba · CC BY 2.0 FR", destination: URL(string: "https://creativecommons.org/licenses/by/2.0/fr/")!)
                }
                Section("已有文件？") {
                    Picker("导入范围", selection: $viewModel.fileKind) { ForEach(WordPackKind.allCases) { Text($0.title).tag($0) } }.disabled(viewModel.job != nil)
                    Button("导入词库 CSV 或例句 ZIP", systemImage: "folder") { viewModel.fileImport = true }.disabled(viewModel.job != nil)
                    Text("网络无法直连 GitHub 时，可自行下载 ECDICT 的 ecdict.csv，通过系统文件选择器导入。例句支持原始 cmn-eng.zip 文件；不需要解压。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("本地保存") {
                    Text("导入后立即可背诵，原课程词汇继续随课程解锁。重复导入保留原释义、例句和复习记录。词库下载不会提高每日新词上限。")
                    Button("清理下载缓存", role: .destructive) {
                        viewModel.clearCache()
                    }.disabled(viewModel.job != nil)
                }.font(.footnote)
            }.modifier(PaperListStyle()).navigationTitle("下载词库")
                .safeAreaInset(edge: .top, spacing: 0) {
                    if viewModel.job != nil { progressPanel }
                    else if !viewModel.result.isEmpty {
                        HStack(alignment: .top, spacing: 12) {
                            Text(viewModel.result).font(.subheadline).textSelection(.enabled)
                            Spacer(minLength: 0)
                            Button("收起结果", systemImage: "xmark") { viewModel.result = "" }.labelStyle(.iconOnly)
                        }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial)
                    }
                }
                .toolbar { Button("完成") { dismiss() }.disabled(viewModel.job != nil) }
                .interactiveDismissDisabled(viewModel.job != nil)
                .task(id: viewModel.job?.id) {
                    guard let job = viewModel.job else { return }
                    await viewModel.run(job, context: context)
                }
                .fileImporter(isPresented: $viewModel.fileImport, allowedContentTypes: [.commaSeparatedText, .plainText, .zip]) { response in
                    switch response {
                    case .success(let url):
                        viewModel.selectFile(url)
                    case .failure(let error): viewModel.result = "文件选择失败：\(error.localizedDescription)"
                    }
                }
                .sheet(isPresented: $viewModel.showLicense) {
                    NavigationStack {
                        ScrollView { Text(viewModel.licenseText).font(.footnote).textSelection(.enabled).padding() }
                            .navigationTitle("ECDICT · MIT")
                            .toolbar { Button("关闭") { viewModel.showLicense = false } }
                    }
                }
        }
    }
    private var progressPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ForEach(PackPhase.allCases) { step in
                    HStack(spacing: 5) {
                        Image(systemName: step.rawValue < viewModel.phase.rawValue ? "checkmark.circle.fill" : "\(step.rawValue + 1).circle")
                        Text(step == .download && viewModel.job?.file != nil ? "文件" : step.title)
                    }
                    .font(.caption.weight(step == viewModel.phase ? .semibold : .regular))
                    .foregroundStyle(step.rawValue <= viewModel.phase.rawValue ? Color.learningGreen : Color.secondary)
                    if step != .importing { Spacer(); Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary); Spacer() }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(viewModel.status).font(.subheadline.bold())
                Spacer()
                if let progress = viewModel.progress {
                    Text(progress.formatted(.percent.precision(.fractionLength(0))))
                        .font(.system(.headline, design: .monospaced)).monospacedDigit()
                }
            }
            if let progress = viewModel.progress { ProgressView(value: progress).accessibilityLabel("\(viewModel.phase.title)进度") }
            else {
                HStack(spacing: 10) {
                    ProgressView().accessibilityLabel("\(viewModel.phase.title)处理中")
                    TimelineView(.periodic(from: viewModel.waitingSince, by: 1)) { timeline in
                        Text("已等待 \(max(0, Int(timeline.date.timeIntervalSince(viewModel.waitingSince)))) 秒")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
            }
            Text(viewModel.detail.isEmpty ? "等待服务器响应…" : viewModel.detail)
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            HStack {
                Text("显示当前阶段进度").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button("取消", role: .cancel) {
                    viewModel.cancel()
                }.font(.subheadline)
            }
        }.padding().background(.regularMaterial)
    }
}
