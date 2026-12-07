import Foundation
import Testing
@testable import PluginLLMProviderMLX

/// 旧版下载限速从 `UserDefaults` 迁到插件专属存储。
///
/// 迁移只在插件存储尚无 `settings.plist` 时发生：用户后续在设置页改过的限速
/// 绝不能被旧值覆盖；反过来，旧值必须真的落盘，否则升级后限速会静默变回不限速，
/// 下载重新占满带宽。
@Suite("MLX 旧版下载限速导入", .serialized)
@MainActor
struct MLXProviderPluginLegacySpeedLimitTests {

    private func makeDefaults() -> (UserDefaults, String) {
        let name = "lumi.mlx.legacy-speed-limit.\(UUID().uuidString)"
        return (UserDefaults(suiteName: name)!, name)
    }

    private func makeDirectory() -> URL {
        MLXProviderTestDoubles.makeTemporaryDirectory("legacy-speed-limit")
    }

    @Test("有旧值且插件存储为空时导入限速")
    func importsLegacyValueIntoEmptyStore() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = makeDirectory()
        defaults.set(1_048_576, forKey: MLXDownloadManager.downloadSpeedLimitKey)

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: name
        )

        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == 1_048_576)
    }

    @Test("插件存储已有 settings.plist 时不覆盖用户新值")
    func keepsExistingPluginStoreValue() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = makeDirectory()
        MLXProviderPluginLocalStore(settingsDirectory: directory).setDownloadSpeedLimit(2_097_152)
        defaults.set(1_048_576, forKey: MLXDownloadManager.downloadSpeedLimitKey)

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: name
        )

        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == 2_097_152)
    }

    @Test("没有旧值时不写入插件存储")
    func writesNothingWithoutLegacyValue() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = makeDirectory()

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: name
        )

        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == nil)
    }

    @Test("旧值为零或负值时按不限速处理，不导入", arguments: [0, -1])
    func ignoresNonPositiveLegacyValue(value: Int) {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = makeDirectory()
        defaults.set(value, forKey: MLXDownloadManager.downloadSpeedLimitKey)

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: name
        )

        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == nil)
    }

    @Test("domain 不存在时不导入")
    func ignoresMissingDomain() {
        let (defaults, _) = makeDefaults()
        let directory = makeDirectory()

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: "lumi.mlx.absent.\(UUID().uuidString)"
        )

        #expect(MLXProviderPluginLocalStore(settingsDirectory: directory).downloadSpeedLimit == nil)
    }

    @Test("旧值在 UserDefaults 中保留，便于回退")
    func legacyValueIsKeptForRollback() {
        let (defaults, name) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let directory = makeDirectory()
        defaults.set(1_048_576, forKey: MLXDownloadManager.downloadSpeedLimitKey)

        MLXProviderPlugin().importLegacyDownloadSpeedLimit(
            to: directory,
            defaults: defaults,
            domainName: name
        )

        #expect(defaults.integer(forKey: MLXDownloadManager.downloadSpeedLimitKey) == 1_048_576)
    }
}
