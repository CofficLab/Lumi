import Foundation
import ProviderProjectRAG

/// 单个项目的 RAG 索引状态 ViewModel。
///
/// 用于设置-项目页展示项目的索引详情。
@MainActor
final class ProjectRAGIndexStatusViewModel: ObservableObject {
    @Published private(set) var indexStatus: ProjectRAGIndexStatus?
    @Published private(set) var isIndexing = false
    @Published private(set) var isLoading = false

    private let projectPath: String
    private let capability: ProjectRAGIndexingCapability
    private var refreshTask: Task<Void, Never>?

    init(projectPath: String, capability: ProjectRAGIndexingCapability) {
        self.projectPath = projectPath
        self.capability = capability
    }

    /// 加载索引状态。
    func load() async {
        isLoading = true
        defer { isLoading = false }

        indexStatus = await capability.indexStatus(projectPath: projectPath)
        isIndexing = capability.isIndexing(projectPath: projectPath)
    }

    /// 刷新索引状态。
    func refresh() {
        refreshTask?.cancel()
        refreshTask = Task {
            await load()
        }
    }

    /// 触发重新索引。
    func rebuildIndex() async {
        await capability.ensureIndexed(projectPath: projectPath, force: true)
        // 等待一段时间后刷新状态
        try? await Task.sleep(for: .milliseconds(500))
        await load()
    }

    /// 索引状态的计算属性。
    var displayStatus: IndexDisplayStatus {
        if isIndexing {
            return .indexing
        }
        guard let status = indexStatus else {
            return .notIndexed
        }
        if status.isStale {
            return .stale
        }
        return .indexed
    }

    /// 索引显示状态。
    enum IndexDisplayStatus {
        case indexed
        case indexing
        case stale
        case notIndexed

        var icon: String {
            switch self {
            case .indexed: return "checkmark.circle.fill"
            case .indexing: return "arrow.triangle.2.circlepath"
            case .stale: return "exclamationmark.triangle.fill"
            case .notIndexed: return "minus.circle"
            }
        }

        var color: String {
            switch self {
            case .indexed: return "green"
            case .indexing: return "blue"
            case .stale: return "orange"
            case .notIndexed: return "secondary"
            }
        }
    }
}
