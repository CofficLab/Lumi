import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 下载限速的持久化。
///
/// 限速是用户显式设置的偏好：写坏会让下载在下次启动后恢复成不限速（占满带宽），
/// 或者反过来被写成一个非法值。
@Suite("MLX 插件本地存储")
struct MLXProviderPluginLocalStoreTests {

    private func makeStore() -> (MLXProviderPluginLocalStore, URL) {
        let directory = MLXProviderTestDoubles.makeTemporaryDirectory("local-store")
        return (MLXProviderPluginLocalStore(settingsDirectory: directory), directory)
    }

    @Test("未设置时限速为空")
    func unsetLimitIsNil() {
        let (store, _) = makeStore()
        #expect(store.downloadSpeedLimit == nil)
    }

    @Test("写入的限速可以读回")
    func limitRoundTrips() {
        let (store, _) = makeStore()
        store.setDownloadSpeedLimit(1_048_576)
        #expect(store.downloadSpeedLimit == 1_048_576)
    }

    @Test("限速跨实例持久化")
    func limitPersistsAcrossInstances() {
        let (store, directory) = makeStore()
        store.setDownloadSpeedLimit(2_097_152)
        let reopened = MLXProviderPluginLocalStore(settingsDirectory: directory)
        #expect(reopened.downloadSpeedLimit == 2_097_152)
    }

    @Test("零与负值按不限速处理并清除旧值", arguments: [0, -1, -1_048_576])
    func nonPositiveLimitClearsValue(value: Int) {
        let (store, _) = makeStore()
        store.setDownloadSpeedLimit(1_048_576)
        store.setDownloadSpeedLimit(value)
        #expect(store.downloadSpeedLimit == nil)
    }

    @Test("传 nil 清除限速")
    func nilClearsLimit() {
        let (store, _) = makeStore()
        store.setDownloadSpeedLimit(1_048_576)
        store.setDownloadSpeedLimit(nil)
        #expect(store.downloadSpeedLimit == nil)
    }

    @Test("清除后不会残留旧值")
    func clearedValueDoesNotResurface() {
        let (store, directory) = makeStore()
        store.setDownloadSpeedLimit(1_048_576)
        store.setDownloadSpeedLimit(nil)
        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == nil)
    }

    @Test("损坏的设置文件回退为空而不是崩溃")
    func corruptedFileFallsBackToEmpty() throws {
        let (store, directory) = makeStore()
        try Data("not a plist".utf8).write(to: directory.appendingPathComponent("settings.plist"))
        #expect(store.downloadSpeedLimit == nil)
    }

    @Test("损坏的设置文件可以被重新写入覆盖")
    func corruptedFileCanBeOverwritten() throws {
        let (store, directory) = makeStore()
        try Data("not a plist".utf8).write(to: directory.appendingPathComponent("settings.plist"))
        store.setDownloadSpeedLimit(524_288)
        #expect(store.downloadSpeedLimit == 524_288)
    }

    @Test("并发写入后读到的是合法值")
    func concurrentWritesKeepFileValid() async {
        let (store, _) = makeStore()
        let values = [512 * 1024, 1_048_576, 2_097_152, 5_242_880]
        await withTaskGroup(of: Void.self) { group in
            for value in values {
                group.addTask { store.setDownloadSpeedLimit(value) }
            }
        }
        let stored = store.downloadSpeedLimit
        #expect(stored == nil || values.contains(stored ?? -1))
    }
}
