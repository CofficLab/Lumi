import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 下载链路的纯决策：端点、磁盘空间、进度比例与错误翻译。
///
/// 这些判定决定用户看到的是「下载到一半卡住」还是「磁盘空间不足，还差 3 GB」，
/// 因此每条边界都要有确定的行为。
@Suite("MLX 下载策略")
struct MLXDownloadPolicyTests {

    // MARK: - 端点

    @Test("文件树地址指向官方站点")
    func treeURLUsesOfficialHost() throws {
        let url = try MLXEndpoint.official.treeURL(modelID: "mlx-community/Qwen3-0.6B-4bit")
        #expect(url.absoluteString == "https://huggingface.co/api/models/mlx-community/Qwen3-0.6B-4bit/tree/main?recursive=true")
    }

    @Test("文件树地址可切换到镜像站点")
    func treeURLUsesMirrorHost() throws {
        let url = try MLXEndpoint.mirror.treeURL(modelID: "mlx-community/Qwen3-0.6B-4bit")
        #expect(url.absoluteString.hasPrefix("https://hf-mirror.com/api/models/"))
    }

    @Test("文件地址保留子目录层级")
    func fileURLKeepsNestedPath() throws {
        let url = try MLXEndpoint.official.fileURL(
            modelID: "mlx-community/Qwen3-0.6B-4bit",
            path: "nested/weights.safetensors"
        )
        #expect(url.absoluteString == "https://huggingface.co/mlx-community/Qwen3-0.6B-4bit/resolve/main/nested/weights.safetensors?download=true")
    }

    @Test("非法模型 ID 抛错而不是崩溃", arguments: [
        "no-slash",
        "too/many/parts",
        "/missing-owner",
        "missing-name/",
        "",
    ])
    func invalidModelIDThrows(modelID: String) {
        #expect(throws: MLXDownloadError.self) {
            try MLXEndpoint.official.treeURL(modelID: modelID)
        }
    }

    @Test("端点尝试顺序为官方优先、镜像兜底")
    func endpointOrderPrefersOfficial() {
        #expect(MLXEndpoint.all == [.official, .mirror])
    }

    // MARK: - 磁盘空间

    @Test("空间充足时放行")
    func sufficientSpacePasses() {
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: 10 * 1_073_741_824,
            alreadyOnDiskBytes: 0,
            availableBytes: 20 * 1_073_741_824
        )
        #expect(verdict.requiredBytes == 10 * 1_073_741_824)
        #expect(verdict.isSufficient)
    }

    @Test("写满卷会被拒绝：必须给系统留出保留量")
    func exhaustsVolumeIsRejected() {
        let total: Int64 = 10 * 1_073_741_824
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: total,
            alreadyOnDiskBytes: 0,
            availableBytes: total + MLXDiskSpacePolicy.reserveBytes - 1
        )
        #expect(!verdict.isSufficient)
    }

    @Test("刚好满足保留量时放行")
    func exactReserveBoundaryPasses() {
        let total: Int64 = 10 * 1_073_741_824
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: total,
            alreadyOnDiskBytes: 0,
            availableBytes: total + MLXDiskSpacePolicy.reserveBytes
        )
        #expect(verdict.isSufficient)
    }

    @Test("续传时只按尚未写入的部分判定")
    func resumeOnlyCountsRemainingBytes() {
        let total: Int64 = 10 * 1_073_741_824
        let already: Int64 = 6 * 1_073_741_824
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: total,
            alreadyOnDiskBytes: already,
            availableBytes: 6 * 1_073_741_824
        )
        #expect(verdict.requiredBytes == 4 * 1_073_741_824)
        #expect(verdict.isSufficient)
    }

    @Test("已落盘部分超过声明体积时缺口按 0 计")
    func negativeRequirementClampsToZero() {
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: 1_000,
            alreadyOnDiskBytes: 5_000,
            availableBytes: 0
        )
        #expect(verdict.requiredBytes == 0)
    }

    // MARK: - 进度

    @Test("下载中最多显示 99%，写完不等于可用")
    func inProgressIsCapped() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: 1_000,
            totalBytes: 1_000,
            completedFiles: 10,
            totalFiles: 10,
            floor: nil
        )
        #expect(fraction == MLXProgressPolicy.inProgressCap)
    }

    @Test("按字节比例计算")
    func fractionFollowsBytes() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: 250,
            totalBytes: 1_000,
            completedFiles: 1,
            totalFiles: 4,
            floor: nil
        )
        #expect(fraction == 0.25)
    }

    @Test("体积未知时退回按文件数计算")
    func fallsBackToFileCount() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: 0,
            totalBytes: 0,
            completedFiles: 3,
            totalFiles: 4,
            floor: nil
        )
        #expect(fraction == 0.75)
    }

    @Test("续传不会让进度条回退")
    func floorPreventsRegression() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: 100,
            totalBytes: 1_000,
            completedFiles: 1,
            totalFiles: 10,
            floor: 0.6
        )
        #expect(fraction == 0.6)
    }

    @Test("没有任何进度信息时为 0")
    func emptyProgressIsZero() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: 0,
            totalBytes: 0,
            completedFiles: 0,
            totalFiles: 0,
            floor: nil
        )
        #expect(fraction == 0)
    }

    @Test("负字节数不会产生负进度")
    func negativeBytesClampToZero() {
        let fraction = MLXProgressPolicy.fraction(
            downloadedBytes: -500,
            totalBytes: 1_000,
            completedFiles: 0,
            totalFiles: 4,
            floor: nil
        )
        #expect(fraction == 0)
    }

    // MARK: - 错误翻译

    @Test("断网被翻译成可行动的中文提示")
    func offlineIsTranslated() throws {
        let error = URLError(.notConnectedToInternet)
        let mapped = try #require(MLXDownloadError.mapped(from: error))
        guard case .networkUnreachable = mapped else {
            Issue.record("期望 networkUnreachable，实际 \(mapped)")
            return
        }
        #expect(mapped.localizedDescription.contains("Hugging Face"))
    }

    @Test("域名解析失败被翻译成网络错误")
    func dnsFailureIsTranslated() throws {
        let mapped = try #require(MLXDownloadError.mapped(from: URLError(.cannotFindHost)))
        guard case .networkUnreachable = mapped else {
            Issue.record("期望 networkUnreachable，实际 \(mapped)")
            return
        }
    }

    @Test("写入空间耗尽被翻译成磁盘不足")
    func outOfSpaceIsTranslated() throws {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let mapped = try #require(MLXDownloadError.mapped(from: error))
        guard case .insufficientDiskSpace = mapped else {
            Issue.record("期望 insufficientDiskSpace，实际 \(mapped)")
            return
        }
    }

    @Test("下载错误自身原样返回")
    func downloadErrorPassesThrough() throws {
        let original = MLXDownloadError.httpError(404)
        #expect(MLXDownloadError.mapped(from: original) == original)
    }

    @Test("无法识别的错误返回 nil，由调用方回退原始描述")
    func unknownErrorReturnsNil() {
        struct Opaque: Error {}
        #expect(MLXDownloadError.mapped(from: Opaque()) == nil)
    }

    // MARK: - 错误文案

    @Test("磁盘不足文案同时给出缺口与可用量")
    func insufficientSpaceMessageIsActionable() {
        let message = MLXDownloadError.insufficientDiskSpace(
            requiredBytes: 3 * 1_073_741_824,
            availableBytes: 1 * 1_073_741_824
        ).localizedDescription
        #expect(message.contains("磁盘空间不足"))
        #expect(message.contains("清理磁盘"))
    }

    @Test("写入中途耗尽空间时不谎报缺口")
    func runtimeOutOfSpaceOmitsNumbers() {
        let message = MLXDownloadError.insufficientDiskSpace(
            requiredBytes: 0,
            availableBytes: 0
        ).localizedDescription
        #expect(message.contains("磁盘空间不足"))
        #expect(!message.contains("还需要"))
    }

    @Test("网络错误文案指向可行动的排查方向")
    func networkMessagePointsToRemedies() {
        let message = MLXDownloadError.networkUnreachable("连接超时").localizedDescription
        #expect(message.contains("连接超时"))
        #expect(message.contains("网络"))
    }
}
