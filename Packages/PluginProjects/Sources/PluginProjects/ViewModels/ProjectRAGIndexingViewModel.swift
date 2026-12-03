import Foundation

/// 设置-项目页的全局后台索引开关状态。
///
/// 语义是进程级：暂停后所有项目都不再自动建立或更新索引。
@MainActor
final class ProjectRAGIndexingViewModel: ObservableObject {
    @Published private(set) var isPaused = false
    @Published private(set) var isAvailable: Bool

    private let capability: ProjectRAGIndexingCapability

    init(capability: ProjectRAGIndexingCapability) {
        self.capability = capability
        self.isAvailable = capability.isAvailable
    }

    func load() async {
        isAvailable = capability.isAvailable
        guard isAvailable else { return }
        isPaused = await capability.isPaused()
    }

    func setPaused(_ paused: Bool) async {
        await capability.setPaused(paused)
        isPaused = await capability.isPaused()
    }
}
