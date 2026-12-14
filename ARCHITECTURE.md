# 项目架构：MVVM + Repository

## 目录

```text
enapp/
├── App/                  # App 入口、Tab 导航、共享偏好、SwiftData 模型注册
├── Models/               # 持久化模型、课程/词库目录、计划算法、跨层 DTO
├── ViewModels/           # 页面状态、输入核对、用户命令与异步流程协调
├── Views/
│   ├── Learning/         # 今日计划、课程、句子练习、交流检查
│   ├── Vocabulary/       # 阶段卡片、词库管理、历史记录、词库下载
│   ├── Courses/          # 网页课程与网络诊断
│   ├── Import/           # 相册、相机与 OCR 的系统界面适配
│   └── Components/       # 公共样式、保存错误提示、WKWebView 桥接
├── Repositories/         # SwiftData 读写、事务、幂等提交、批量导入
├── Services/             # 系统朗读、Vision OCR、网络监控、下载、CSV/ZIP 解析
├── Assets.xcassets/      # 图标、主题颜色及启动图标
└── LaunchScreen.storyboard
```

## 数据流

用户操作 → ViewModel 命令 → Repository / Service → 保存或返回结果 → 可观察状态 / SwiftData 查询 → View 更新。

View 只管理展示：布局、导航、系统选择器、手势位移、动画与 `.task` 生命周期。ViewModel 使用 `@Observable` 和 `@MainActor`，管理表单输入、练习状态、下载阶段和错误。Repository 负责写入与显式提交；Service 不持有 SwiftUI 页面。

为了保持 SwiftData 的自动更新，View 中保留 `@Query` 作为只读订阅适配器，并把查询快照传给 ViewModel 计算摘要、筛选与计划。View 内没有数据库插入、删除、提交，也不直接发起 URLSession、文件解析或批量导入。图片选择和网页桥接属于系统 UI 适配层，不是业务逻辑。

## 核心模块

- **课程与句子**：`LearningViewModels.swift` 接受 View 命令，`LearningRepository` 统一完成收藏、解锁、练习与自评保存。保存失败回滚并提供提示，不提前显示成功。
- **阶段卡片**：`VocabularyViewModel` 计算当前阶段摘要；`WordDeckViewModel` 处理会话计数；`SwipeWordCardViewModel` 保存成功后才允许 View 播放移出动画。`WordCardRecorder` 在同一事务里保存事件、复习时间和阶段完成状态，并保证重复提交幂等。
- **历史与词库管理**：`WordHistoryViewModel` 和 `WordLibraryViewModel` 负责搜索、筛选与分页状态，View 不实现计划算法。
- **下载**：`WordDownloadsViewModel` 管理任务 ID 与下载/解析/导入阶段；网络服务负责 HTTPS、缓存和有限重试；纯解析服务处理 CSV/ZIP；`WordPackImporter` 在独立 ModelActor 中分批提交并报告真实进度。
- **图片录入**：`PhotoTextImportViewModel` 协调相机权限、选图、OCR 和结果核对；`PhotoTextRecognizer` 执行 Vision 识别。打开设置、相册与相机窗口由 View 的系统适配器执行。
- **偏好**：`AppSettings` 通过环境共享明暗模式和每日时长；沿用旧版 UserDefaults 键。网页已学标记也沿用原键。

## 并发与取消

页面使用 `.task` 驱动异步工作，避免 ViewModel 隐藏创建长期任务。解析使用可取消的后台任务，数据库导入使用 ModelActor。所有进度回调回到主线程后检查任务 ID 和当前阶段，旧任务不能覆盖新任务。取消可能保留已提交批次，重试会去重。

## 数据兼容

此次只移动源文件和提取职责，不重命名任何 `@Model` 类型、持久化字段或模型注册，不删除旧存储。`AppSchema` 是模型清单的唯一入口。课程完成、背词阶段、复习时间、下载来源与历史记录继续使用原有模型。

## 注释约定

公开类型用 `///` 说明职责；事务、取消、去重、解锁和边界条件用中文解释原因。避免逐行解释 SwiftUI 修饰符和明显赋值。新增功能先确认状态属于 ViewModel、规则属于 Model，数据操作属于 Repository 或 Service。

## 验证

从项目目录运行：

```sh
bash Tests/run_checks.sh
# 有真实词库和例句包时，追加完整解析/导入回归：
bash Tests/run_checks.sh /path/to/ecdict.csv /path/to/cmn-eng.zip
# 独立 OCR 检查：
python3 Tests/check_ocr.py
```

测试开启断言，并使用临时数据库和独立偏好域，不清空用户数据。检查涵盖课程解锁、复习规则、阶段恢复、卡片防重复提交、历史筛选、共享偏好持久化、旧进度回调隔离以及本地文件导入。相机、系统语音和实际网络条件仍需要真机验收。

## 本地工具包与系统录入

`Packages/LearningToolkit` 封装 Collections、Algorithms、Async Algorithms 与 Markdown，保持 Foundation 层的规则可以独立测试。App 链接静态产物；`LearningToolkitHost` 动态产物仅服务现有命令行回归脚本。Swift Testing 使用工具链内置模块。依赖版本与间接依赖保存在 Package.resolved，许可在 Resources/OpenSourceNotices.txt。

- `TextTranslationViewModel` 管理 Translation 会话请求与取消；`TranslationControl` 负责系统翻译 UI 桥接和覆写确认，并核对翻译期间英中输入是否变化。
- `SpeechDictationService` 管理设备端识别、权限、音频引擎与取消；`TextCaptureViewModel` 协调录入状态，`EnglishTextAnalysis` 通过 Natural Language 分句和提词。识别文本经用户明确操作才写入表单。
- `MarkdownImportViewModel` 管理文件解析、预览选择；`LearningRepository.importMarkdown` 去重并保存卡片及复习模式。导入不改变课程解锁状态。
- `DebouncedSearch` 在视图任务生命周期内管理搜索流，取消后返回页面创建新流；`AsyncProgressPipe` 使用有界缓冲和定时采样减少无效刷新，任务 ID 防止旧回调覆盖新任务。

本节翻译、语音与材料导入的持久化仍经 Repository，不需要服务器或 MLX；AI 对话模块见后文。系统语音与翻译的设备资源及权限流程需要真机验收。

## 本地 AI 对话模块

`AIChatViewModel` 由 ContentView 持有，统一协调悬浮入口、模型下载、语音录入、文字回复和取消，保证一个前台任务。`AIChatView` 仅管理系统文件选择器、滚动与界面展示。`QwenModelStore` actor 负责固定版本下载、分段复用、SHA-256 验证、原子就绪回执和删除；`LocalAIService` actor 仅加载经过验证的本地目录，使用 MLX 的生成任务流，取消后等待底层生成任务结束再释放资源。

每次推理重建有限对话上下文，并在轮次结束释放模型；不训练模型、不维护无限增长 KV 缓存。`AIHardwarePolicy` 是可单测的设备分级规则，运行时另检查 Metal、可用进程内存和温度。iPhone 12 实验档需要用户显式启用，不承诺持续性能。`AIChatArchive` 独立保存最近 100 条对话，不增加或修改 SwiftData 模型。

模型清单 `Resources/QwenModelManifest.json` 固定文件大小和 SHA-256，不从网络接受可执行指令或动态依赖。`AIModelChecks` 验证分级、模型损坏拒绝、导入修复、取消与隔离删除，纳入统一回归脚本。权限与音频的真机体验、模型首字延迟、连续多轮内存及发热需独立验收。

## 多模型与问答模式

`AIModelID` 集中定义显示名称、独立目录、下载清单和内存门槛。QwenModelStore 的实例绑定一个模型，静态回执检查接收相同模型 ID，旧目录名称沿用以保持兼容。ViewModel 在空闲时切换模型，同时重建 store、刷新回执并清除验证缓存；下载、录音和推理中禁止切换配置。

`AIConversationMode` 生成自由问答或英语陪练说明；推理闭包在模型 actor 内构建非 Sendable 的 Chat.Message，跨 actor 仅传递 Sendable 的应用消息 DTO。超过 token 预算时逐步移除最旧上下文。`AISpeechLanguage` 控制设备端识别语言，不改变资料库的默认英语录入行为。
