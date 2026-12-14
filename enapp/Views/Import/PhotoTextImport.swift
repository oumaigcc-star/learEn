import SwiftUI
import PhotosUI
import Vision
import ImageIO
import AVFoundation

/// PhotosPicker only grants access to the image selected by the user.
/// 系统相册与相机的展示适配层；权限和 OCR 流程由 ViewModel 协调。
struct PhotoTextImportSection: View {
    @Binding var english: String
    @Binding var chinese: String
    @State private var viewModel = PhotoTextImportViewModel()
    @Environment(\.openURL) private var openURL

    var body: some View {
        let recognizing = viewModel.isRecognizing
        Section("图片识别录入") {
            Button("拍照识别", systemImage: "camera") {
                Task { await viewModel.openCamera() }
            }.disabled(viewModel.isRecognizing || viewModel.requestingCamera)
            PhotosPicker(selection: $viewModel.selection, matching: .images, photoLibrary: .shared()) {
                Label(recognizing ? "正在识别…" : "选择图片识别文字", systemImage: "photo.badge.plus")
            }.disabled(viewModel.isRecognizing)
            if viewModel.isRecognizing { ProgressView("正在本机提取中英文文字") }
            if let imageData = viewModel.imageData, let image = UIImage(data: imageData) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 150)
                    .frame(maxWidth: .infinity).accessibilityLabel("选中的文字图片")
            }
            if let message = viewModel.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            if !viewModel.recognized.isEmpty {
                Text("识别结果 · 请核对后录入").font(.subheadline.bold())
                TextEditor(text: $viewModel.recognized).frame(minHeight: 110).autocorrectionDisabled()
                    .accessibilityLabel("可编辑的图片识别结果")
                Button("录入英文") {
                    if english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { english = viewModel.trimmed }
                    else { viewModel.confirmReplacement = true }
                }
                Button("追加到英文末尾") { english = viewModel.append(viewModel.trimmed, to: english) }
                Button("追加到中文提示") { chinese = viewModel.append(viewModel.trimmed, to: chinese) }
            }
            Text("使用苹果 Vision 在本机识别，不上传图片。若照片在 iCloud 中，选取时可能需要联网下载。识别后可修改或删去不需要的行。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .fullScreenCover(isPresented: $viewModel.showCamera) {
            CameraCapture { data in
                guard let data else { viewModel.message = "无法读取照片，请重新拍摄。"; return }
                viewModel.capturedData = data
            }.ignoresSafeArea()
        }
        .alert("需要相机权限", isPresented: $viewModel.cameraDenied) {
            Button("前往设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许相机权限，或使用相册选图识别。")
        }
        .task(id: viewModel.capturedData) {
            guard let capturedData = viewModel.capturedData else { return }
            await viewModel.recognize(capturedData)
        }
        .confirmationDialog("英文栏已有内容，是否替换？", isPresented: $viewModel.confirmReplacement, titleVisibility: .visible) {
            Button("替换英文内容", role: .destructive) { english = viewModel.trimmed }
            Button("追加到末尾") { english = viewModel.append(viewModel.trimmed, to: english) }
            Button("取消", role: .cancel) {}
        }
        .task(id: viewModel.selection) { await viewModel.loadSelection() }
    }
}
