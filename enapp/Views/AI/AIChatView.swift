import SwiftUI
import UniformTypeIdentifiers

/// 文字与语音共用输入框，识别后可核对再发送。
struct AIChatView: View {
    @Bindable var viewModel: AIChatViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmClear = false
    @State private var confirmDelete = false
    var body: some View {
        NavigationStack {
            Group {
                if !viewModel.ready || viewModel.managingModel { modelSetup }
                else { conversation }
            }
            .background(Color.learningPaper)
            .navigationTitle("AI 助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { viewModel.cancel(); dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Toggle("自动朗读回复", isOn: $viewModel.autoSpeak)
                        Picker("语音输入语言", selection: $viewModel.speechLanguage) {
                            ForEach(AISpeechLanguage.allCases) { Text($0.title).tag($0) }
                        }.disabled(!viewModel.canChangeConfiguration)
                        Button("模型管理", systemImage: "internaldrive") { viewModel.managingModel = true }
                        Button("新对话", systemImage: "plus.bubble") { confirmClear = true }.disabled(viewModel.busy)
                    } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("对话设置") }
                }
            }
            .alert("提示", isPresented: Binding(get: { viewModel.failure != nil }, set: { if !$0 { viewModel.failure = nil } })) {
                Button("知道了", role: .cancel) { viewModel.failure = nil }
            } message: { Text(viewModel.failure ?? "") }
            .confirmationDialog("清空当前对话并开始新对话？", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("新对话", role: .destructive) { viewModel.newConversation() }
            }
            .confirmationDialog("删除本机模型？下次使用需要重新下载。", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除模型", role: .destructive) { viewModel.deleteModel() }
            }
            .fileImporter(isPresented: $viewModel.importing, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let folder): viewModel.importFolder(folder)
                case .failure(let error): viewModel.failure = error.localizedDescription
                }
            }
        }
        .onDisappear { viewModel.leave() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { viewModel.cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in viewModel.cancel() }
    }
    private var deviceSection: some View {
        Section("设备") {
            if !viewModel.modelFitsDevice {
                Text("当前设备内存不足以使用 Qwen3.5-2B，请选择轻量模型。")
                Button("切换到 Qwen3-0.6B") { viewModel.selectModel(.qwen06) }
                    .disabled(!viewModel.canChangeConfiguration)
            }
            switch viewModel.tier {
            case .recommended:
                Label("支持本地对话", systemImage: "checkmark.circle").foregroundStyle(Color.learningGreen)
            case .experimental:
                Label("设备试用模式", systemImage: "flask")
                Toggle("启用设备试用", isOn: $viewModel.experimentalEnabled).disabled(viewModel.busy)
                Text("使用更短的上下文和回复。速度与稳定性需真机验证，内存不足或温度较高时会停止。")
                    .font(.footnote).foregroundStyle(.secondary)
            case .unsupported:
                Text("当前设备暂不支持本地推理。请使用 iPhone 12 或更新的真机；模拟器可查看界面。")
            }
        }
    }
    private var modelSetup: some View {
        List {
            Section {
                Label("Qwen 本地助手", systemImage: "bubble.left.and.bubble.right.fill").font(.headline)
                Text("支持中英文及一般问答。选择并下载模型后可离线使用，文字和录音不上传。语音录入需要所选语言的系统识别资源与麦克风权限。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            deviceSection
            Section("本地模型 · 4bit") {
                Picker("模型", selection: Binding(get: { viewModel.selectedModel }, set: { viewModel.selectModel($0) })) {
                    ForEach(AIModelID.allCases) { model in
                        Text("\(model.name) · \(model.sizeDescription)\(QwenModelStore.hasReceipt(for: model) ? " · 已下载" : "")").tag(model)
                    }
                }.disabled(!viewModel.canChangeConfiguration)
                Text(viewModel.selectedModel.deviceDescription).font(.footnote).foregroundStyle(.secondary)
                if viewModel.ready {
                    Label("模型已下载", systemImage: "checkmark.circle.fill").foregroundStyle(Color.learningGreen)
                    Button("进入对话") { viewModel.managingModel = false }.disabled(!viewModel.allowed || viewModel.busy)
                } else {
                    Picker("下载来源", selection: $viewModel.source) {
                        ForEach(AIModelSource.allCases) { Text($0.rawValue).tag($0) }
                    }.disabled(viewModel.busy)
                    Text("国内镜像由第三方提供，仅用于获取模型文件；App 按固定 SHA-256 校验，不向下载源发送对话。网络不可达时可切换来源，或导入模型文件夹。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("下载模型 · \(viewModel.selectedModel.sizeDescription)", systemImage: "arrow.down.circle") { viewModel.download() }
                        .disabled(viewModel.busy || !viewModel.allowed)
                    Button("从文件夹导入模型", systemImage: "folder") { viewModel.importing = true }
                        .disabled(viewModel.busy || !viewModel.allowed)
                }
                if viewModel.downloading {
                    ProgressView(value: viewModel.progress)
                    Text("\(Int(viewModel.progress * 100))% · \(viewModel.status)").font(.caption)
                    Button("取消", role: .cancel) { viewModel.cancel() }
                } else if !viewModel.status.isEmpty { Text(viewModel.status).font(.caption).foregroundStyle(.secondary) }
            }
            Section("来源与许可") {
                Link("Qwen 官方模型 · Apache 2.0", destination: viewModel.selectedModel.originalURL)
                Link("MLX 社区转换版 · 固定版本文件", destination: viewModel.fixedModelURL())
                NavigationLink("开源组件与许可") { OpenSourceNoticesView() }
                Text("本地模型可以回答一般问题，但可能出错，也不能联网获取实时信息。语音转写不等于发音评分。模型和分词器需要全部下载，不可使用同名 GGUF 或原始大模型文件替代。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if viewModel.ready { Section { Button("删除本机模型", role: .destructive) { confirmDelete = true }.disabled(viewModel.busy) } }
        }.modifier(PaperListStyle())
    }
    private var conversation: some View {
        VStack(spacing: 0) {
            Picker("对话模式", selection: $viewModel.mode) {
                ForEach(AIConversationMode.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal).padding(.top, 8)
                .disabled(!viewModel.canChangeConfiguration)
            HStack {
                if viewModel.mode == .english {
                    Picker("练习场景", selection: $viewModel.scene) {
                        ForEach(viewModel.scenes, id: \.self) { Text($0).tag($0) }
                    }.disabled(!viewModel.canChangeConfiguration)
                } else { Text("中英文 · 本机回答").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Text(viewModel.selectedModel.name).font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal).padding(.vertical, 8)
            if !viewModel.allowed {
                Toggle("启用设备试用", isOn: $viewModel.experimentalEnabled).padding(.horizontal)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if viewModel.messages.isEmpty {
                            ContentUnavailableView("想聊些什么？", systemImage: "bubble.left.and.bubble.right",
                                                   description: Text("可以用中文或英文提问，聊学习、生活、写作等话题。右上角可切换语音输入语言。"))
                        }
                        ForEach(viewModel.messages) { message in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(message.role == "user" ? "我" : "哈喽助手").font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    if message.role == "assistant", !message.text.isEmpty {
                                        Button("朗读", systemImage: "speaker.wave.2") { viewModel.speech.cancel(); viewModel.speaker.say(message.text) }
                                            .labelStyle(.iconOnly).disabled(viewModel.busy)
                                    }
                                }
                                if message.text.isEmpty { ProgressView("正在思考…") }
                                else { Text(message.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                            }.padding(14)
                                .background(message.role == "user" ? Color.learningGreen.opacity(0.12) : Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                        }
                        Color.clear.frame(height: 1).id("latest")
                    }.padding()
                }.scrollDismissesKeyboard(.immediately)
                    .onChange(of: viewModel.messages.last?.text) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
                    .onChange(of: viewModel.messages.count) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
                    .onAppear { proxy.scrollTo("latest", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !viewModel.status.isEmpty { Text(viewModel.status).font(.caption).foregroundStyle(.secondary) }
            if let message = viewModel.speech.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            if viewModel.waitingToSendVoice { ProgressView("识别完成后自动发送…") }
            else if viewModel.speech.finalizing { ProgressView("正在整理识别文字…") }
            if viewModel.speech.recording { Text("点发送即可结束录音并发送").font(.caption).foregroundStyle(.secondary) }
            if !viewModel.speech.transcript.isEmpty {
                Text(viewModel.speech.transcript).font(.subheadline).lineLimit(3)
            }
            HStack(alignment: .bottom, spacing: 12) {
                Button { Task { await viewModel.toggleRecording() } } label: {
                    Image(systemName: viewModel.speech.recording ? "stop.circle.fill" : "mic.circle.fill").font(.title)
                }.disabled(viewModel.busy || !viewModel.allowed || viewModel.speech.preparing || viewModel.speech.finalizing)
                    .accessibilityLabel(viewModel.speech.recording ? "停止录音" : "语音输入")
                TextField("输入问题，或点麦克风说话…", text: $viewModel.input, axis: .vertical)
                    .lineLimit(1...4).textInputAutocapitalization(.sentences)
                    .disabled(viewModel.speech.recording || viewModel.speech.preparing || viewModel.speech.finalizing)
                    .onChange(of: viewModel.input) { _, text in if text.count > 500 { viewModel.input = String(text.prefix(500)) } }
                if viewModel.busy {
                    Button("停止", systemImage: "stop.circle") { viewModel.cancel() }.labelStyle(.iconOnly)
                } else {
                    Button(viewModel.speech.recording ? "结束录音并发送" : "发送", systemImage: "arrow.up.circle.fill") { viewModel.send() }.labelStyle(.iconOnly).font(.title2)
                        .disabled(!viewModel.canSend)
                }
            }
        }.padding(14).background(.bar)
    }
}
