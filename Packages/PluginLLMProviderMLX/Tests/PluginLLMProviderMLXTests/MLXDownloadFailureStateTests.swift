import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 失败态必须告诉界面是哪一行出的错。
///
/// ## 为什么要有这条测试
///
/// 失败时 `downloadingModelID` 会被清空，若发布出去的状态不带模型 id，
/// 下载面板只能把失败原因显示成「不知道属于谁」，用户看到的是所有行都
/// 回到普通「下载」按钮，失败的模型与从未下载的模型无法区分。
///
/// 正确行为：`.failed` 状态保留出错的模型 id；开始新的下载或取消后清空。
@MainActor
@Suite("MLX 下载失败态携带模型 id", .serialized)
struct MLXDownloadFailureStateTests {

    private func withInjectedDirectories(_ body: () async -> Void) async {
        let root = MLXProviderTestDoubles.makeTemporaryDirectory("download-failure")
        MLXModelPaths.configure(rootDirectory: root)
        MLXProviderRuntime.configure(settingsDirectory: root)
        defer {
            MLXProviderRuntime.reset()
            MLXModelPaths.configure(rootDirectory: root)
        }
        await body()
    }

    @Test("下载失败后状态仍指向出错的模型")
    func failedStateKeepsModelID() async {
        await withInjectedDirectories {
            let manager = MLXDownloadManager.shared
            manager.cancel()
            defer { manager.cancel() }

            await manager.download(modelID: "mlx-community/not-in-catalog")

            let state = manager.downloadState
            #expect(state.modelID == "mlx-community/not-in-catalog")
            if case .failed = state.status {} else {
                Issue.record("未知模型应进入失败态，实际 \(state.status)")
            }
        }
    }

    @Test("取消后失败态被清空，不再指向任何模型")
    func cancelClearsFailedModelID() async {
        await withInjectedDirectories {
            let manager = MLXDownloadManager.shared
            manager.cancel()
            defer { manager.cancel() }

            await manager.download(modelID: "mlx-community/not-in-catalog")
            #expect(manager.downloadState.modelID == "mlx-community/not-in-catalog")

            manager.cancel()

            let state = manager.downloadState
            #expect(state.modelID == nil)
            #expect(state.status == .idle)
        }
    }
}
