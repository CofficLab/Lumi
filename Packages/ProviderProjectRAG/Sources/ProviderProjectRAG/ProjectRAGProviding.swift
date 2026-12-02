import Foundation

/// Project RAG 的中立检索能力。
///
/// 内核和其他插件只依赖这个协议；索引实现、数据库和 embedding provider
/// 由具体插件负责。
@MainActor
public protocol ProjectRAGProviding: AnyObject, Sendable {
    var isInitialized: Bool { get }
    var currentProjectPath: String? { get }

    /// 判断指定项目是否正在索引，供首次查询避免重复启动前台索引。
    func isIndexing(projectPath: String) -> Bool

    @discardableResult
    func addProjectRAGObserver(_ callback: @escaping (ProjectRAGEvent) -> Void) -> any ProjectRAGObserverHandle

    func search(
        query: String,
        projectPath: String?,
        topK: Int
    ) async throws -> ProjectRAGResponse

    func ensureIndexed(projectPath: String, force: Bool, background: Bool) async throws

    func indexStatus(projectPath: String) async throws -> ProjectRAGIndexStatus?
}

// MARK: - 默认实现

public extension ProjectRAGProviding {
    func isIndexing(projectPath: String) -> Bool { false }

    @discardableResult
    func addProjectRAGObserver(_ callback: @escaping (ProjectRAGEvent) -> Void) -> any ProjectRAGObserverHandle {
        NoopProjectRAGObserverHandle()
    }
}

// MARK: - 便捷扩展

public extension ProjectRAGProviding {
    func search(query: String, projectPath: String? = nil, topK: Int = 8) async throws -> ProjectRAGResponse {
        try await search(query: query, projectPath: projectPath, topK: topK)
    }

    func ensureIndexed(projectPath: String) async throws {
        try await ensureIndexed(projectPath: projectPath, force: false, background: false)
    }
}
