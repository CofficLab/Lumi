import Foundation
import Security
import XCTest
@testable import KitKeychain

final class KeychainStoreCoverageTests: XCTestCase {
    private var legacyKey: String!

    /// 隔离的偏好域：legacy 迁移用例会读写它。
    ///
    /// - Important: 不能用 `UserDefaults.standard`——那是**用户级全局状态**。
    ///   读写它既会污染开发者本机的真实偏好，也会让断言受历史残留影响。
    ///   这里用带 UUID 的 suite，保证每个用例互不可见。
    private var isolatedDefaults: UserDefaults!
    private var isolatedSuiteName: String!

    override func setUp() {
        super.setUp()
        legacyKey = "legacy-\(UUID().uuidString)"
        isolatedSuiteName = "com.coffic.lumi.test.kit-keychain.\(UUID().uuidString)"
        // suiteName: 内部生成的固定格式字符串，失败只可能是系统异常。
        guard let defaults = UserDefaults(suiteName: isolatedSuiteName) else {
            preconditionFailure("无法创建隔离的 UserDefaults（suite: \(isolatedSuiteName)）")
        }
        isolatedDefaults = defaults
        defaults.removePersistentDomain(forName: isolatedSuiteName)
    }

    override func tearDown() {
        if let suiteName = isolatedSuiteName {
            isolatedDefaults?.removePersistentDomain(forName: suiteName)
        }
        isolatedDefaults = nil
        isolatedSuiteName = nil
        super.tearDown()
    }

    // MARK: - Retry backoff

    func testTransientRetryDelayDoublesExponentially() {
        XCTAssertEqual(KeychainStore.transientRetryDelayNanoseconds(for: 0), 50_000_000)
        XCTAssertEqual(KeychainStore.transientRetryDelayNanoseconds(for: 1), 100_000_000)
        XCTAssertEqual(KeychainStore.transientRetryDelayNanoseconds(for: 2), 200_000_000)
        XCTAssertEqual(KeychainStore.transientRetryDelayNanoseconds(for: 3), 400_000_000)
    }

    func testTransientFailureSleepsBetweenRetriesWithBackoff() {
        let backend = StubKeychainBackend(readResult: KeychainResult(status: errSecNotAvailable, data: nil))
        var delays: [UInt64] = []
        let store = KeychainStore(service: "test", backend: backend) { nanoseconds in
            delays.append(nanoseconds)
        }

        XCTAssertThrowsError(try store.stringReportingErrors(forKey: "account"))
        // maxTransientAttempts = 4，最后一次尝试前不再 sleep
        XCTAssertEqual(delays, [
            50_000_000, 100_000_000, 200_000_000
        ])
    }

    // MARK: - classifyKeychainResult

    func testClassifySuccessWithData() {
        guard case .found(let data) = classifyKeychainResult(status: errSecSuccess, data: Data("x".utf8)) else {
            return XCTFail("expected .found")
        }
        XCTAssertEqual(data, Data("x".utf8))
    }

    func testClassifySuccessWithoutDataIsUnexpected() {
        guard case .unexpected(let status) = classifyKeychainResult(status: errSecSuccess, data: nil) else {
            return XCTFail("expected .unexpected")
        }
        XCTAssertEqual(status, errSecSuccess)
    }

    func testClassifyMissing() {
        guard case .missing = classifyKeychainResult(status: errSecItemNotFound, data: nil) else {
            return XCTFail("expected .missing")
        }
    }

    func testClassifyTransientStatuses() {
        for status in [errSecInteractionNotAllowed, errSecNotAvailable, errSecDuplicateCallback] {
            guard case .transientFailure(let observed) = classifyKeychainResult(status: status, data: nil) else {
                return XCTFail("expected .transientFailure for \(status)")
            }
            XCTAssertEqual(observed, status)
        }
    }

    func testClassifyUnexpectedStatus() {
        guard case .unexpected(let status) = classifyKeychainResult(status: errSecAuthFailed, data: nil) else {
            return XCTFail("expected .unexpected")
        }
        XCTAssertEqual(status, errSecAuthFailed)
    }

    // MARK: - Empty-key guards

    func testEmptyKeyShortCircuitsAllOperations() throws {
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertNil(try store.stringReportingErrors(forKey: ""))
        XCTAssertNoThrow(try store.setReportingErrors("value", forKey: ""))
        XCTAssertNoThrow(try store.removeReportingErrors(forKey: ""))
        XCTAssertNil(try store.loadMigratingLegacyUserDefaultsReportingErrors(forKey: ""))
        XCTAssertEqual(backend.readCount, 0)
        XCTAssertEqual(backend.writeCount, 0)
        XCTAssertEqual(backend.deleteCount, 0)
    }

    // MARK: - Write behavior

    func testWritePreservesWhitespaceByteForByte() throws {
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        try store.setReportingErrors("  secret \n", forKey: "account")

        // 密码等不透明秘密的前后空白是合法组成部分，必须原样写入（#399）。
        XCTAssertEqual(backend.writtenData, [Data("  secret \n".utf8)])
        XCTAssertEqual(backend.deleteCount, 0)
    }

    func testWriteWhitespaceOnlyValueIsPreserved() throws {
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        try store.setReportingErrors("   \n ", forKey: "account")

        // 全空白密码也是非空输入，不得被当作删除（#399）。
        XCTAssertEqual(backend.deleteCount, 0)
        XCTAssertEqual(backend.writtenData, [Data("   \n ".utf8)])
    }

    func testWriteEmptyStringRemovesKey() throws {
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        try store.setReportingErrors("", forKey: "account")

        // 真正的空字符串仍触发删除，保留「清空即移除」契约。
        XCTAssertEqual(backend.deleteCount, 1)
        XCTAssertEqual(backend.writtenData, [])
    }

    func testWriteThenReadRoundTripsWhitespacePasswordByteForByte() throws {
        let backend = InMemoryKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        try store.setReportingErrors(" secret ", forKey: "account")

        // 连接测试用原始密码，保存后读回也必须是同一字节序列（#399）。
        XCTAssertEqual(try store.stringReportingErrors(forKey: "account"), " secret ")
    }

    func testWriteThenReadRoundTripsAllWhitespacePassword() throws {
        let backend = InMemoryKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        try store.setReportingErrors("   \n ", forKey: "account")

        XCTAssertEqual(try store.stringReportingErrors(forKey: "account"), "   \n ")
    }

    func testWriteFailureDoesNotDeleteExistingValueFirst() {
        let backend = RecordingKeychainBackend(writeResult: errSecAuthFailed)
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertThrowsError(try store.setReportingErrors("replacement", forKey: "account"))
        XCTAssertEqual(backend.writeCount, 1)
        XCTAssertEqual(backend.deleteCount, 0)
    }

    func testRemoveThrowsDeleteFailure() {
        let backend = StubKeychainBackend(
            readResult: KeychainResult(status: errSecItemNotFound, data: nil),
            deleteResult: KeychainResult(status: errSecAuthFailed, data: nil)
        )
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertThrowsError(try store.removeReportingErrors(forKey: "account")) { error in
            XCTAssertEqual(error as? KeychainStoreError, .deleteFailed(errSecAuthFailed))
            XCTAssertTrue(error.localizedDescription.contains("OSStatus \(errSecAuthFailed)"))
        }
    }

    // MARK: - Non-throwing wrappers swallow errors

    func testNonThrowingWrappersSwallowFailures() {
        let backend = StubKeychainBackend(
            readResult: KeychainResult(status: errSecAuthFailed, data: nil),
            writeResult: KeychainResult(status: errSecAuthFailed, data: nil),
            deleteResult: KeychainResult(status: errSecAuthFailed, data: nil)
        )
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertNil(store.string(forKey: "account"))
        store.set("secret", forKey: "account")
        store.remove(forKey: "account")
        XCTAssertNil(store.loadMigratingLegacyUserDefaults(forKey: "account"))
    }

    // MARK: - Observed status callback

    func testObservedStatusReceivesFinalStatus() throws {
        let backend = StubKeychainBackend(readResult: KeychainResult(status: errSecItemNotFound, data: nil))
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        var observed: [OSStatus] = []
        XCTAssertNil(try store.stringReportingErrors(forKey: "account") { status in
            observed.append(status)
        })
        XCTAssertEqual(observed, [errSecItemNotFound])
    }

    func testObservedStatusReceivesLastTransientStatus() {
        let backend = StubKeychainBackend(readResult: KeychainResult(status: errSecNotAvailable, data: nil))
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        var observed: [OSStatus] = []
        XCTAssertThrowsError(try store.stringReportingErrors(forKey: "account") { status in
            observed.append(status)
        })
        XCTAssertEqual(observed, [errSecNotAvailable])
    }

    // MARK: - Legacy UserDefaults migration

    func testLegacyMigrationMovesValueToKeychain() throws {
        isolatedDefaults.set("legacy-token", forKey: legacyKey)
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        let value = try store.loadMigratingLegacyUserDefaultsReportingErrors(forKey: legacyKey)

        XCTAssertEqual(value, "legacy-token")
        XCTAssertEqual(backend.writtenData, [Data("legacy-token".utf8)])
        XCTAssertNil(isolatedDefaults.string(forKey: legacyKey))
    }

    func testKeychainValueWinsOverLegacy() throws {
        isolatedDefaults.set("legacy-token", forKey: legacyKey)
        let backend = RecordingKeychainBackend(
            readData: Data("keychain-token".utf8)
        )
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        let value = try store.loadMigratingLegacyUserDefaultsReportingErrors(forKey: legacyKey)

        XCTAssertEqual(value, "keychain-token")
        XCTAssertEqual(backend.writtenData, [])
        // 遗留值保持原样（不迁移也不清除）
        XCTAssertEqual(isolatedDefaults.string(forKey: legacyKey), "legacy-token")
    }

    func testWhitespaceOnlyKeychainValueFallsBackToLegacy() throws {
        isolatedDefaults.set("legacy-token", forKey: legacyKey)
        let backend = RecordingKeychainBackend(readData: Data("   ".utf8))
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        let value = try store.loadMigratingLegacyUserDefaultsReportingErrors(forKey: legacyKey)

        XCTAssertEqual(value, "legacy-token")
        XCTAssertEqual(backend.writtenData, [Data("legacy-token".utf8)])
    }

    func testMigrationReturnsNilWhenBothSourcesEmpty() throws {
        let backend = RecordingKeychainBackend()
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertNil(try store.loadMigratingLegacyUserDefaultsReportingErrors(forKey: legacyKey))
    }

    // MARK: - Error descriptions

    func testErrorDescriptions() {
        XCTAssertTrue(KeychainStoreError.writeFailed(errSecAuthFailed).localizedDescription.contains("Keychain write failed"))
        XCTAssertTrue(KeychainStoreError.deleteFailed(errSecAuthFailed).localizedDescription.contains("Keychain delete failed"))
        XCTAssertFalse(KeychainStoreError.missingDataForSuccessfulRead.localizedDescription.isEmpty)
        XCTAssertFalse(KeychainStoreError.invalidStringData.localizedDescription.isEmpty)
    }

    func testReadFailedDescriptionIncludesStatus() {
        let text = KeychainStoreError.readFailed(errSecItemNotFound).localizedDescription
        XCTAssertTrue(text.contains("Keychain read failed"))
        XCTAssertTrue(text.contains("\(errSecItemNotFound)"))
    }

    func testFailedDescriptionFallsBackForUnknownStatus() {
        // 极端 OSStatus 也要产出非空、含状态码的描述（未知状态由系统文案兜底）。
        let text = KeychainStoreError.writeFailed(OSStatus(999_999)).localizedDescription
        XCTAssertTrue(text.contains("Keychain write failed"))
        XCTAssertTrue(text.contains("999999"))
    }

    func testMissingEntitlementDescriptionIsActionable() {
        // -34018 的系统文案只是状态码复读，必须给出可操作说明。
        let text = KeychainStoreError.readFailed(errSecMissingEntitlement).localizedDescription
        XCTAssertTrue(text.contains("Keychain read failed"))
        XCTAssertTrue(text.contains("errSecMissingEntitlement"))
        XCTAssertTrue(text.contains("restarting the app"))
    }
}

/// 可记录调用的后端
private final class RecordingKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private let readData: Data?
    private var storedWrittenData: [Data] = []
    private var storedDeleteCount = 0
    private var storedWriteCount = 0
    private var storedReadCount = 0
    private var storedInteractionFlags: [Bool] = []

    private let writeResult: OSStatus
    private let readStatus: OSStatus?

    init(readData: Data? = nil, writeResult: OSStatus = errSecSuccess, readStatus: OSStatus? = nil) {
        self.readData = readData
        self.writeResult = writeResult
        self.readStatus = readStatus
    }

    var writtenData: [Data] { lock.withLock { storedWrittenData } }
    var deleteCount: Int { lock.withLock { storedDeleteCount } }
    var writeCount: Int { lock.withLock { storedWriteCount } }
    var readCount: Int { lock.withLock { storedReadCount } }
    var interactionFlags: [Bool] { lock.withLock { storedInteractionFlags } }

    func read(service: String, account: String, allowInteraction: Bool) -> KeychainResult {
        lock.withLock {
            storedReadCount += 1
            storedInteractionFlags.append(allowInteraction)
        }
        if let readStatus {
            return KeychainResult(status: readStatus, data: nil)
        }
        if let readData {
            return KeychainResult(status: errSecSuccess, data: readData)
        }
        return KeychainResult(status: errSecItemNotFound, data: nil)
    }

    func write(_ data: Data, service: String, account: String) -> KeychainResult {
        lock.withLock {
            storedWriteCount += 1
            storedWrittenData.append(data)
        }
        return KeychainResult(status: writeResult, data: data)
    }

    func delete(service: String, account: String) -> KeychainResult {
        lock.withLock { storedDeleteCount += 1 }
        return KeychainResult(status: errSecSuccess, data: nil)
    }
}

/// 真正按 (service, account) 存储并回读的后端，用于验证写读往返的字节保真（#399）。
private final class InMemoryKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]

    private func storageKey(_ service: String, _ account: String) -> String {
        "\(service)\u{0}\(account)"
    }

    func read(service: String, account: String, allowInteraction: Bool) -> KeychainResult {
        lock.withLock {
            if let data = items[storageKey(service, account)] {
                return KeychainResult(status: errSecSuccess, data: data)
            }
            return KeychainResult(status: errSecItemNotFound, data: nil)
        }
    }

    func write(_ data: Data, service: String, account: String) -> KeychainResult {
        lock.withLock { items[storageKey(service, account)] = data }
        return KeychainResult(status: errSecSuccess, data: data)
    }

    func delete(service: String, account: String) -> KeychainResult {
        lock.withLock { items.removeValue(forKey: storageKey(service, account)) }
        return KeychainResult(status: errSecSuccess, data: nil)
    }
}

/// 无提示读取（headless / 后台进程）相关测试。
///
/// 背景：未签名或缺少 Data Protection entitlement 的进程读取 file-based
/// Keychain 时会触发系统授权对话框。若在无界面进程（如 headless agent）中触发，
/// 读取会永久阻塞在无人应答的对话框上。无提示模式通过传
/// `kSecUseAuthenticationUIFail` 把该情况转为立即失败。
final class KeychainNoPromptReadTests: XCTestCase {
    /// 隔离的偏好域，避免 legacy 迁移路径碰到 `UserDefaults.standard`。
    private var isolatedDefaults: UserDefaults!
    private var isolatedSuiteName: String!

    override func setUp() {
        super.setUp()
        isolatedSuiteName = "com.coffic.lumi.test.kit-keychain.\(UUID().uuidString)"
        // suiteName: 内部生成的固定格式字符串，失败只可能是系统异常。
        guard let defaults = UserDefaults(suiteName: isolatedSuiteName) else {
            preconditionFailure("无法创建隔离的 UserDefaults（suite: \(isolatedSuiteName)）")
        }
        isolatedDefaults = defaults
        defaults.removePersistentDomain(forName: isolatedSuiteName)
    }

    override func tearDown() {
        if let suiteName = isolatedSuiteName {
            isolatedDefaults?.removePersistentDomain(forName: suiteName)
        }
        isolatedDefaults = nil
        isolatedSuiteName = nil
        super.tearDown()
    }

    func testPromptFreeReadPassesAllowInteractionFalse() throws {
        let backend = RecordingKeychainBackend(readData: Data("secret".utf8))
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertEqual(try store.stringWithoutPromptReportingErrors(forKey: "account"), "secret")
        XCTAssertEqual(backend.interactionFlags, [false])
    }

    func testDefaultReadStillAllowsInteraction() throws {
        let backend = RecordingKeychainBackend(readData: Data("secret".utf8))
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )

        XCTAssertEqual(try store.stringReportingErrors(forKey: "account"), "secret")
        // 既有调用点行为不变：默认仍允许系统交互。
        XCTAssertEqual(backend.interactionFlags, [true])
    }

    func testPromptFreeReadFoldsInteractionDeniedIntoNil() {
        // 无提示模式下需要授权的条目会返回 errSecInteractionNotAllowed。
        let backend = RecordingKeychainBackend(
            readData: nil,
            writeResult: errSecSuccess,
            readStatus: errSecInteractionNotAllowed
        )
        let store = KeychainStore(
            service: "test",
            backend: backend,
            legacyUserDefaults: isolatedDefaults,
            sleeper: { _ in }
        )
        // 折叠为 nil（视为不可读），不抛出、不阻塞。
        XCTAssertNil(store.stringWithoutPrompt(forKey: "account"))
    }
}
