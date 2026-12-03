import Foundation
import ProviderProjectRAG

/// 后台索引开关能力，供设置-项目页消费。
///
/// Provider 必须惰性解析：Projects 插件（order=5）先于 RAG 插件（order=70）
/// 启动，onBoot 阶段拿不到 Provider。
@MainActor
final class ProjectRAGIndexingCapability {
    private let providerResolver: @MainActor () -> (any ProjectRAGProviding)?

    init(providerResolver: @escaping @MainActor () -> (any ProjectRAGProviding)?) {
        self.providerResolver = providerResolver
    }

    /// RAG 能力是否可用（插件未启用时为 false，页面不展示开关）。
    var isAvailable: Bool {
        providerResolver() != nil
    }

    func isPaused() async -> Bool {
        guard let provider = providerResolver() else { return false }
        return await provider.isIndexingPaused()
    }

    func setPaused(_ paused: Bool) async {
        guard let provider = providerResolver() else { return }
        await provider.setIndexingPaused(paused)
    }

    /// 查询指定项目的索引状态。
    func indexStatus(projectPath: String) async -> ProjectRAGIndexStatus? {
        guard let provider = providerResolver() else { return nil }
        return try? await provider.indexStatus(projectPath: projectPath)
    }

    /// 判断指定项目是否正在索引。
    func isIndexing(projectPath: String) -> Bool {
        guard let provider = providerResolver() else { return false }
        return provider.isIndexing(projectPath: projectPath)
    }

    /// 触发指定项目的索引。
    func ensureIndexed(projectPath: String, force: Bool = false) async {
        guard let provider = providerResolver() else { return }
        try? await provider.ensureIndexed(projectPath: projectPath, force: force, background: true)
    }
}
