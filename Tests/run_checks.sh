#!/bin/bash
# 项目本地回归入口：纯模型 + 持久化阶段 + 后台导入 + MVVM 命令。
set -euo pipefail
cd "$(dirname "$0")/.."
run_dir=$(mktemp -d /tmp/enapp-checks.XXXXXX)
trap 'rm -rf "$run_dir"' EXIT
toolkit_root="${ENAPP_TOOLKIT_ROOT:-/tmp/enapp-toolkit-native}"
export ENAPP_TOOLKIT_ROOT="$toolkit_root"
swift test --build-system native --package-path Packages/LearningToolkit --scratch-path "$toolkit_root" -j "${ENAPP_CHECK_JOBS:-2}"
swift build --build-system native --package-path Packages/LearningToolkit --scratch-path "$toolkit_root" --product LearningToolkitHost -j "${ENAPP_CHECK_JOBS:-2}"
toolkit_flags=(-I "$toolkit_root/debug/Modules" -I "$toolkit_root/checkouts/swift-numerics/Sources/_NumericsShims/include" -I "$toolkit_root/checkouts/swift-cmark/src/include" -I "$toolkit_root/checkouts/swift-cmark/extensions/include" -I "$toolkit_root/checkouts/swift-markdown/Sources/CAtomic/include" -L "$toolkit_root/debug" -lLearningToolkitHost -Xlinker -rpath -Xlinker "$toolkit_root/debug")
models=(enapp/Models/LearningModels.swift enapp/Models/LessonCatalog.swift enapp/Models/VocabularyModels.swift enapp/Models/WordStages.swift)
imports=(enapp/Models/WordPackTypes.swift enapp/Services/WordPackParser.swift enapp/Services/WordPackDownloadService.swift enapp/Repositories/WordPackImporter.swift)
swiftc -O -assert-config Debug -parse-as-library -module-cache-path /tmp/enapp-swift-cache enapp/Models/AIChatModels.swift enapp/Models/AIModelCatalog.swift enapp/Models/WordPackTypes.swift enapp/Services/WordPackDownloadService.swift enapp/Services/QwenModelStore.swift Tests/AIModelChecks.swift -o "$run_dir/ai-model"
"$run_dir/ai-model"
python3 Tests/check_models.py
python3 Tests/check_words.py
swiftc "${toolkit_flags[@]}" -O -assert-config Debug -parse-as-library -module-cache-path /tmp/enapp-swift-cache "${models[@]}" enapp/Repositories/WordCardRecorder.swift Tests/WordStageChecks.swift -o "$run_dir/stages"
"$run_dir/stages"
swiftc "${toolkit_flags[@]}" -O -assert-config Debug -parse-as-library -module-cache-path /tmp/enapp-swift-cache "${models[@]}" "${imports[@]}" enapp/Models/WordCatalog.swift enapp/Models/Course.swift enapp/Models/WordCardPresentation.swift enapp/Models/WordDownloadState.swift enapp/Services/SpeechService.swift enapp/Services/AsyncProgressPipe.swift enapp/Services/DebouncedSearch.swift enapp/Services/EnglishTextAnalysis.swift enapp/Repositories/ModelContext+Learning.swift enapp/Repositories/LearningRepository.swift enapp/Repositories/WordCardRecorder.swift enapp/ViewModels/LearningViewModels.swift enapp/ViewModels/VocabularyViewModels.swift enapp/ViewModels/WordDownloadsViewModel.swift enapp/ViewModels/CourseViewModel.swift enapp/ViewModels/MarkdownImportViewModel.swift enapp/App/AppSettings.swift Tests/ViewModelChecks.swift -o "$run_dir/viewmodels"
"$run_dir/viewmodels"
# 如有真实资源文件，额外运行完整词库解析测试；不自动发起网络请求。
if [[ $# -ge 2 ]]; then
    swiftc "${toolkit_flags[@]}" -O -assert-config Debug -parse-as-library -module-cache-path /tmp/enapp-swift-cache "${models[@]}" "${imports[@]}" Tests/WordDownloadChecks.swift -o "$run_dir/downloads"
    "$run_dir/downloads" "$1" "$2"
fi
