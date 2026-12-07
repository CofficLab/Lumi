import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 用户可见的错误文案与进度格式化。
///
/// 这些字符串会直接出现在设置页与聊天界面：写错或漏掉上下文，用户就不知道
/// 下一步该做什么（清理磁盘、换网络、换模型）。
@Suite("MLX 文案与格式化")
struct MLXProviderMessageTests {

    // MARK: - 供应商错误

    @Test("平台不支持时点明硬件前提")
    func unsupportedPlatformNamesRequirement() {
        let message = MLXProviderError.unsupportedPlatform.localizedDescription
        #expect(message.contains("Apple Silicon"))
    }

    @Test("模型未注册时带上模型 ID")
    func modelNotAvailableIncludesID() {
        let message = MLXProviderError.modelNotAvailable("mlx-community/Foo").localizedDescription
        #expect(message.contains("mlx-community/Foo"))
    }

    @Test("模型占用时给出可行的下一步")
    func modelInUseSuggestsNextStep() {
        let message = MLXProviderError.modelInUse("mlx-community/Foo").localizedDescription
        #expect(message.contains("mlx-community/Foo"))
        #expect(message.contains("切换"))
        #expect(message.contains("自动释放"))
    }

    @Test("加载与生成失败保留底层细节")
    func loadAndGenerationFailuresKeepDetail() {
        #expect(MLXProviderError.loadFailed("权重损坏").localizedDescription.contains("权重损坏"))
        #expect(MLXProviderError.generationFailed("显存不足").localizedDescription.contains("显存不足"))
    }

    @Test("下载失败保留底层细节")
    func downloadFailureKeepsDetail() {
        #expect(MLXProviderError.downloadFailed("网络中断").localizedDescription.contains("网络中断"))
    }

    @Test("空提示词有明确文案")
    func emptyPromptHasMessage() {
        #expect(!MLXProviderError.emptyPrompt.localizedDescription.isEmpty)
    }

    // MARK: - 进度格式化

    @Test("百分比按整数展示")
    func percentLabelTruncates() {
        var progress = MLXDownloadProgress()
        progress.fractionCompleted = 0.456
        #expect(progress.percentLabel == "45%")
    }

    @Test("完成时显示 100%")
    func percentLabelAtCompletion() {
        var progress = MLXDownloadProgress()
        progress.fractionCompleted = 1
        #expect(progress.percentLabel == "100%")
    }

    @Test("没有速度时不显示速度")
    func speedLabelEmptyWithoutSpeed() {
        var progress = MLXDownloadProgress()
        progress.speed = nil
        #expect(progress.speedLabel.isEmpty)
    }

    @Test("速度为零或负值时不显示")
    func speedLabelEmptyForNonPositiveSpeed() {
        var progress = MLXDownloadProgress()
        progress.speed = 0
        #expect(progress.speedLabel.isEmpty)
        progress.speed = -1
        #expect(progress.speedLabel.isEmpty)
    }

    @Test("有速度时带单位")
    func speedLabelFormatsBytes() {
        var progress = MLXDownloadProgress()
        progress.speed = 1_048_576
        #expect(progress.speedLabel.hasSuffix("/s"))
        #expect(!progress.speedLabel.isEmpty)
    }

    // MARK: - 下载错误文案

    @Test("缺必需文件时点明缺什么")
    func missingRequiredFilesMessage() {
        #expect(MLXDownloadError.missingRequiredFiles.localizedDescription.contains("配置"))
    }

    @Test("文件不完整时带上文件名")
    func incompleteFileNamesFile() {
        let message = MLXDownloadError.incompleteFile("model.safetensors").localizedDescription
        #expect(message.contains("model.safetensors"))
    }

    @Test("HTTP 错误带上状态码")
    func httpErrorIncludesCode() {
        #expect(MLXDownloadError.httpError(503).localizedDescription.contains("503"))
    }

    @Test("无效模型 ID 带上 ID")
    func invalidModelIDIncludesID() {
        #expect(MLXDownloadError.invalidModelID("bad").localizedDescription.contains("bad"))
    }

    @Test("没有可下载文件时有明确文案")
    func noFilesMessage() {
        #expect(!MLXDownloadError.noFilesAvailable.localizedDescription.isEmpty)
    }
}
