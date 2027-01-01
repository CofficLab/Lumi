@testable import DatabaseManagerPlugin
import Foundation
import KitKeychain
import Security
import Testing

/// 启动与打开数据库面板的初始配置加载路径：
/// 不在主线程同步读 Keychain、不弹授权框、晚到的旧加载结果不覆盖用户刚做的修改，
/// 默认禁用插件未启用时不提前构造 `DatabaseViewModel`。
@MainActor
@Suite(.serialized)
struct DatabaseInitialLoadOffMainTests {
    private let configsKey = "DatabaseManager.savedConfigs"

    private final class GateState: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        private var reads: [(allowInteraction: Bool, onMainThread: Bool)] = []
        private var gateEnabled = false

        let readStarted = DispatchSemaphore(value: 0)
        let releaseGate = DispatchSemaphore(value: 0)

        func setItem(_ value: String, forKey key: String) {
            lock.lock()
            items[key] = Data(value.utf8)
            lock.unlock()
        }

        func setGate(enabled: Bool) {
            lock.lock()
            gateEnabled = enabled
            lock.unlock()
        }

        func waitForReadStarted(timeout: TimeInterval) -> Bool {
            readStarted.wait(timeout: .now() + timeout) == .success
        }

        func snapshotReads() -> [(allowInteraction: Bool, onMainThread: Bool)] {
            lock.lock()
            defer { lock.unlock() }
            return reads
        }

        func read(account: String, allowInteraction: Bool) -> KeychainResult {
            lock.lock()
            reads.append((allowInteraction, Thread.isMainThread))
            let shouldGate = gateEnabled
            let item = items[account]
            lock.unlock()

            if shouldGate {
                readStarted.signal()
                _ = releaseGate.wait(timeout: .now() + 10)
            }
            if let item {
                return KeychainResult(status: errSecSuccess, data: item)
            }
            return KeychainResult(status: errSecItemNotFound, data: nil)
        }

        func write(_ data: Data, account: String) -> KeychainResult {
            lock.lock()
            items[account] = data
            lock.unlock()
            return KeychainResult(status: errSecSuccess, data: nil)
        }

        func delete(account: String) -> KeychainResult {
            lock.lock()
            items.removeValue(forKey: account)
            lock.unlock()
            return KeychainResult(status: errSecSuccess, data: nil)
        }
    }

    private struct GateKeychainBackend: KeychainBackend {
        let state: GateState

        func read(service: String, account: String, allowInteraction: Bool) -> KeychainResult {
            state.read(account: account, allowInteraction: allowInteraction)
        }

        func write(_ data: Data, service: String, account: String) -> KeychainResult {
            state.write(data, account: account)
        }

        func delete(service: String, account: String) -> KeychainResult {
            state.delete(account: account)
        }
    }

    private func passwordKey(_ id: UUID) -> String { "connection.\(id.uuidString)" }

    private func makeConfig(name: String, password: String?) -> DatabaseConfig {
        DatabaseConfig(
            name: name, type: .postgresql, host: "localhost", port: 5432,
            database: "db", username: "u", password: password
        )
    }

    private func seedSavedConfigs(_ configs: [DatabaseConfig], in defaults: UserDefaults) throws {
        var sanitized = configs
        for index in sanitized.indices {
            sanitized[index].password = nil
        }
        defaults.set(try JSONEncoder().encode(sanitized), forKey: configsKey)
    }

    private func makeKeychain(state: GateState, defaults: UserDefaults) -> KeychainStore {
        KeychainStore(
            service: "lumi-db-offmain-\(UUID().uuidString)",
            backend: GateKeychainBackend(state: state),
            legacyUserDefaults: defaults
        )
    }

    @Test("初始加载立即返回，后台免交互读 Keychain 且不占主线程", .timeLimit(.minutes(1)))
    func initialLoadReturnsImmediatelyAndReadsKeychainOffMainWithoutPrompt() async throws {
        let suiteName = "lumi-db-offmain-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let saved = makeConfig(name: "saved-pg", password: nil)
        try seedSavedConfigs([saved], in: defaults)

        let gate = GateState()
        gate.setItem("saved-secret", forKey: passwordKey(saved.id))
        gate.setGate(enabled: true)

        let store = makeKeychain(state: gate, defaults: defaults)
        let clock = ContinuousClock()
        let start = clock.now
        let viewModel = DatabaseViewModel(
            loadSavedConfigs: true,
            keychain: store,
            defaults: defaults
        )
        let elapsed = clock.now - start

        #expect(elapsed < .milliseconds(500), "init 不得同步等待 Keychain 读取（实际 \(elapsed)）")
        #expect(viewModel.configs.count == 1)
        #expect(viewModel.configs.first?.name == "Demo SQLite")

        let readStartedOK = await Task.detached(priority: .userInitiated) {
            gate.waitForReadStarted(timeout: 5)
        }.value
        #expect(readStartedOK, "后台任务应已开始读取 Keychain")
        gate.releaseGate.signal()
        await viewModel.waitForInitialConfigLoad()

        #expect(viewModel.configs.count == 1)
        #expect(viewModel.configs.first?.id == saved.id)
        #expect(viewModel.configs.first?.password == "saved-secret")
        let reads = gate.snapshotReads()
        #expect(!reads.isEmpty)
        #expect(reads.allSatisfy { !$0.allowInteraction && !$0.onMainThread })
    }

    @Test("初始加载未完成时新增配置，晚到的旧加载结果不得覆盖用户修改", .timeLimit(.minutes(1)))
    func staleInitialLoadDoesNotOverwriteUserConfigAddedWhileLoading() async throws {
        let suiteName = "lumi-db-stale-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let saved = makeConfig(name: "stale-saved", password: nil)
        try seedSavedConfigs([saved], in: defaults)

        let gate = GateState()
        gate.setItem("stale-secret", forKey: passwordKey(saved.id))
        gate.setGate(enabled: true)

        let viewModel = DatabaseViewModel(
            loadSavedConfigs: true,
            keychain: makeKeychain(state: gate, defaults: defaults),
            defaults: defaults
        )
        let readStartedOK = await Task.detached(priority: .userInitiated) {
            gate.waitForReadStarted(timeout: 5)
        }.value
        #expect(readStartedOK)

        let userAdded = makeConfig(name: "user-added", password: nil)
        try viewModel.addConfig(userAdded)
        #expect(viewModel.configs.contains(where: { $0.id == userAdded.id }))

        gate.releaseGate.signal()
        await viewModel.waitForInitialConfigLoad()

        #expect(viewModel.configs.contains(where: { $0.id == userAdded.id }), "晚到的初始加载不得抹掉用户新增的配置")
        #expect(!viewModel.configs.contains(where: { $0.id == saved.id }), "被丢弃的旧快照不得把旧配置写回列表")
        #expect(viewModel.configs.count == 2)
    }

    @Test("allowInteraction=false 走免弹窗读取且只写指定 UserDefaults", .timeLimit(.minutes(1)))
    func loadConfigsWithoutInteractionAvoidsPromptAndIsolatesDefaults() async throws {
        let suiteName = "lumi-db-isolate-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let first = makeConfig(name: "c1", password: nil)
        let second = makeConfig(name: "c2", password: nil)
        try seedSavedConfigs([first, second], in: defaults)

        let gate = GateState()
        gate.setItem("p1", forKey: passwordKey(first.id))
        gate.setItem("p2", forKey: passwordKey(second.id))
        let standardBefore = UserDefaults.standard.data(forKey: configsKey)
        let store = makeKeychain(state: gate, defaults: defaults)

        let noPrompt = DatabaseConnectionStore.loadConfigs(
            keychain: store,
            allowInteraction: false,
            defaults: defaults
        )
        let withPrompt = DatabaseConnectionStore.loadConfigs(
            keychain: store,
            allowInteraction: true,
            defaults: defaults
        )

        #expect(noPrompt.map(\.password) == ["p1", "p2"])
        #expect(withPrompt.map(\.password) == ["p1", "p2"])
        let reads = gate.snapshotReads()
        #expect(reads.count == 4)
        #expect(reads.prefix(2).allSatisfy { !$0.allowInteraction })
        #expect(reads.suffix(2).allSatisfy { $0.allowInteraction })
        #expect(UserDefaults.standard.data(forKey: configsKey) == standardBefore)
    }

    @Test("默认禁用插件实例化时不提前创建 DatabaseViewModel", .timeLimit(.minutes(1)))
    func disabledPluginConstructionDoesNotCreateViewModelEagerly() {
        let plugin = DatabaseManagerPlugin()
        #expect(plugin.metadata.policy == .disabledByDefault)
        #expect(!plugin.hasCreatedViewModelForTesting)
    }
}
