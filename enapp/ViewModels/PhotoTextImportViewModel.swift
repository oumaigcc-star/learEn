import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import AVFoundation

/// 协调相机权限、系统选图和后台 OCR；View 只绑定字段并呈现系统选择器。
@MainActor @Observable final class PhotoTextImportViewModel {
    var selection: PhotosPickerItem?
    var recognized = ""
    var isRecognizing = false
    var message: String?
    var confirmReplacement = false
    var imageData: Data?
    var capturedData: Data?
    var showCamera = false
    var cameraDenied = false
    var requestingCamera = false
    func loadSelection() async {
            guard let selection else { return }
            isRecognizing = true; message = nil; recognized = ""; imageData = nil
            defer { isRecognizing = false }
            do {
                guard let data = try await selection.loadTransferable(type: Data.self) else {
                    message = "无法读取这张图片，请重新选择。"; return
                }
                try Task.checkCancellation()
                await recognize(data)
            } catch is CancellationError {
                // 页面已取消：不再把后台结果写回输入表单。
            } catch {
                message = "图片读取或识别失败，请重试。\(error.localizedDescription)"
            }
    }
    func openCamera() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            message = "当前设备没有可用相机，请从相册选择图片。"; return
        }
        requestingCamera = true
        defer { requestingCamera = false }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: showCamera = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { showCamera = true }
            else { cameraDenied = true }
        case .denied: cameraDenied = true
        case .restricted: message = "相机被系统限制，请使用相册选图识别。"
        @unknown default: message = "相机暂不可用，请使用相册选图识别。"
        }
    }
    func recognize(_ data: Data) async {
        isRecognizing = true; message = nil; recognized = ""; imageData = data
        defer { isRecognizing = false }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try PhotoTextRecognizer.recognize(data)
            }.value
            try Task.checkCancellation()
            recognized = result
            message = result.isEmpty ? "没有发现清晰文字，请靠近文字并保持画面清晰后重试。" : "识别完成，请核对拼写和换行，再选择录入位置。"
        } catch is CancellationError {
            // 离开页面后忽略结果，避免迟到回调覆盖新输入。
        } catch {
            message = "图片识别失败，请重试。\(error.localizedDescription)"
        }
    }
    var trimmed: String { recognized.trimmingCharacters(in: .whitespacesAndNewlines) }
    func append(_ text: String, to current: String) -> String {
        current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? text : current + "\n" + text
    }
}

