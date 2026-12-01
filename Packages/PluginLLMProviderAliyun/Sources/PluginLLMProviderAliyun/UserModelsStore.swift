import Foundation
import os
import KitLLM
import LumiLoggingKit
import ProviderStorage

/// 阿里云供应商用户自定义模型列表存储（CodingPlan / TokenPlan 各一份）。
///
/// 落盘位置：`<pluginID>/<fileName>`，与远程模型快照彼此独立，
/// 不会被任何模型刷新流程覆盖。两个套餐共用同一插件目录，因此必须靠
/// 文件名隔离，否则任一边保存自定义模型都会覆盖另一边。
///
/// 失败策略：
/// - 磁盘内容损坏时只记日志并返回空列表，不删除文件（下次成功写入自然覆盖）；
/// - 写操作先落盘再更新内存，落盘失败时内存保持不变；
/// - 原子写（临时文件 + `replaceItemAt`），避免进程中断留下半截 JSON。
final class AliyunUserModelsStore: SuperLog, @unchecked Sendable {
    nonisolated private static let logger = Logger(
        subsystem: "com.coffic.lumi.plugin.llm-provider.aliyun",
        category: "user-models"
    )
    nonisolated static let emoji = "☁️"

    /// CodingPlan 的用户模型文件名。
    static let defaultFileName = "custom-models.json"
    /// TokenPlan 的用户模型文件名（与 CodingPlan 隔离）。
    static let tokenPlanFileName = "custom-models-tokenplan.json"

    private struct FilePayload: Codable {
        var schemaVersion: Int = 1
        var models: [StoredModel] = []
    }

    private struct StoredModel: Codable {
        let id: String
        let displayName: String
        let contextWindowSize: Int?
        let supportsVision: Bool
        let supportsTools: Bool
    }

    enum StoreError: LocalizedError {
        case invalidModelID

        var errorDescription: String? {
            switch self {
            case .invalidModelID: return "Model ID must not be empty"
            }
        }
    }

    private let lock = NSLock()
    private let fileName: String
    private var fileURL: URL?
    private var memory: FilePayload?

    /// 未绑定目录的纯内存实例（供测试与 storage 缺失时降级）。
    init(fileName: String = AliyunUserModelsStore.defaultFileName) {
        self.fileName = fileName
    }

    /// 绑定到指定目录的实例。
    init(directory: URL, fileName: String = AliyunUserModelsStore.defaultFileName) {
        self.fileName = fileName
        fileURL = directory.appendingPathComponent(fileName, isDirectory: false)
    }

    /// 用内核存储能力完成绑定（`onBoot` 中调用一次）。
    @MainActor
    func configure(storage: (any StorageProviding)?) {
        guard let storage else {
            Self.logger.warning("\(Self.t)StorageProviding unavailable; user models stay in-memory only")
            return
        }
        let root = storage.pluginDataDirectory(for: AliyunProviderPlugin.staticPluginID)
        fileURL = root.appendingPathComponent(fileName, isDirectory: false)
    }

    // MARK: - Reads

    var ids: Set<String> {
        Set(models().map(\.id))
    }

    func models() -> [LLMModelInfo] {
        lock.lock(); defer { lock.unlock() }
        let payload = self.payload()
        return payload.models.map { stored in
            LLMModelInfo(
                id: stored.id,
                displayName: stored.displayName,
                contextWindowSize: stored.contextWindowSize,
                supportsVision: stored.supportsVision,
                supportsTools: stored.supportsTools
            )
        }
    }

    // MARK: - Writes

    func add(_ model: LLMModelInfo) throws {
        guard !model.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StoreError.invalidModelID
        }
        lock.lock(); defer { lock.unlock() }
        var payload = self.payload()
        payload.models.removeAll { $0.id == model.id }
        payload.models.append(StoredModel(
            id: model.id,
            displayName: model.displayName,
            contextWindowSize: model.contextWindowSize,
            supportsVision: model.supportsVision,
            supportsTools: model.supportsTools
        ))
        try persist(payload)
    }

    func remove(id: String) throws {
        lock.lock(); defer { lock.unlock() }
        var payload = self.payload()
        let originalCount = payload.models.count
        payload.models.removeAll { $0.id == id }
        guard payload.models.count != originalCount else { return }
        try persist(payload)
    }

    func reset() throws {
        lock.lock(); defer { lock.unlock() }
        guard let fileURL else {
            memory = FilePayload()
            return
        }
        do {
            try FileManager.default.removeItem(at: fileURL)
            memory = FilePayload()
        } catch let error as NSError where error.code == NSFileNoSuchFileError {
            memory = FilePayload()
        }
    }

    // MARK: - Private

    /// 必须在锁内调用。
    private func payload() -> FilePayload {
        if let memory { return memory }
        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(FilePayload.self, from: data) {
            memory = decoded
            return decoded
        }
        return FilePayload()
    }

    /// 必须在锁内调用；先写盘成功再更新内存。
    private func persist(_ payload: FilePayload) throws {
        guard let fileURL else {
            memory = payload
            return
        }
        var payload = payload
        payload.schemaVersion = 1
        let data = try JSONEncoder().encode(payload)
        let directory = fileURL.deletingLastPathComponent()
        let temporaryURL = directory.appendingPathComponent("\(fileName).tmp", isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: temporaryURL, options: .atomic)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temporaryURL)
            } else {
                try FileManager.default.moveItem(at: temporaryURL, to: fileURL)
            }
            memory = payload
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            Self.logger.error("\(Self.t)persist user models failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }
}
