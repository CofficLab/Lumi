import Combine
import Foundation
import ProviderConversation
import ProviderConversationState
import ProviderProject
import SwiftUI

/// 对话列表 + 标题栏唯一的数据来源与交互入口。
///
/// 列表分页、加载态、选中态、注意力标记、标题与项目可见性全部收敛到这里。
/// 外部会话/注意力事件由本 VM 内部订阅（等价于插件层 Observer 的职责），
/// View 只读取状态并触发用户意图，不再创建或持有任何外部 Observer。
@MainActor
final class ConversationListViewModel: ObservableObject {
    enum Scope {
        /// 全部项目的对话。
        case all
        /// 当前项目下的对话。
        case currentProject
    }

    private static let pageSize = 40

    @Published private(set) var conversations: [ConversationSummary] = []
    @Published private(set) var isLoading = true
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = true
    @Published private(set) var selectedConversationID: UUID?
    @Published private(set) var immediateSelectionID: UUID?
    /// 当前项目路径解析结果（用于 `.task(id:)` 感知项目切换）。
    @Published private(set) var resolvedProjectPath: String?
    @Published private(set) var hasMultipleProjects = false
    /// 当前作用域内的对话总数（顶层对话，不含子 Agent 会话）。
    ///
    /// 用于标题栏右侧的条数徽标：与列表内容口径一致——
    /// 「所有项目」统计全库顶层对话，「当前项目」统计该项目的顶层对话。
    @Published private(set) var conversationCount = 0
    /// 最近一次分页读取是否失败。
    ///
    /// 与「列表为空」区分开：读取失败时列表保留上一份成功快照（或保持空），
    /// 由该标记驱动错误/重试界面，避免把瞬态存储故障显示成空库。
    @Published private(set) var hasLoadError = false

    let scope: Scope

    /// 文案解析缝隙：默认走插件目录；测试可注入显式 locale 以脱离机器语言。
    private let localizedString: (String) -> String

    private let context: ConversationListContext
    private let attentionStore: ConversationAttentionStore
    private var orderKeeper = ConversationStableOrder()
    private var paginationCursor: ConversationPageCursor?
    private var isReloading = false
    private var reloadPending = false
    private var listGeneration: UInt64 = 0
    private var contextObserverHandle: (any ConversationListContext.ObserverHandle)?
    private var attentionObserverHandle: (any ConversationAttentionStore.ObserverHandle)?
    private var projectObserverHandle: (any ProjectProvidingObserverHandle)?
    private let eventReloadThrottleInterval: TimeInterval
    private var lastEventReloadStartedAt: Date = .distantPast
    private var eventReloadFlushTask: Task<Void, Never>?

    init(
        context: ConversationListContext,
        attentionStore: ConversationAttentionStore,
        scope: Scope,
        localizedString: @escaping (String) -> String = { pluginLocalization.string($0) },
        eventReloadThrottleInterval: TimeInterval = 0.4
    ) {
        self.context = context
        self.attentionStore = attentionStore
        self.scope = scope
        self.localizedString = localizedString
        self.eventReloadThrottleInterval = max(0, eventReloadThrottleInterval)
        self.selectedConversationID = context.selectedConversationID
        self.immediateSelectionID = context.selectedConversationID
        self.resolvedProjectPath = effectiveProjectPath

        contextObserverHandle = context.addObserver { [weak self] event in
            switch event {
            case let .selectedConversationChanged(id):
                self?.selectedConversationID = id
                self?.immediateSelectionID = id
                // 外部入口（项目空态「上次聊到」、建议消费等）选中会话时，
                // 列表此刻正把它显示为选中；不同步 markRead 的话绿点残留
                // 会被理解成「还没看」（#637）。
                if let id {
                    self?.attentionStore.markRead(conversationID: id)
                }
            case let .conversationAutomationChanged(id):
                self?.updateAutomationLevel(for: id)
            case let .conversationStateChanged(id):
                self?.refreshConversationState(for: id)
            case .conversationsChanged:
                self?.scheduleReload()
            }
        }
        attentionObserverHandle = attentionStore.addObserver { [weak self] _ in
            self?.objectWillChange.send()
        }
        // 「当前项目」作用域可能有多个 ViewModel 实例（rail 与工具栏弹层各自
        // 持有，#208）：项目切换必须在本层自订阅并重载，不能依赖外部观察者
        // 只刷新其中一个实例。`.all` 作用域不按项目过滤，无需订阅。
        if case .currentProject = scope {
            projectObserverHandle = context.project?.addObserver { [weak self] event in
                guard case .currentProjectChanged = event else { return }
                self?.scheduleReload()
            }
        }
    }

    /// 插件卸载时调用，释放外部观察订阅。
    func cancel() {
        contextObserverHandle?.cancel()
        contextObserverHandle = nil
        attentionObserverHandle?.cancel()
        attentionObserverHandle = nil
        projectObserverHandle?.cancel()
        projectObserverHandle = nil
        eventReloadFlushTask?.cancel()
        eventReloadFlushTask = nil
    }

    // MARK: - Derived

    var headerVisible: Bool {
        switch scope {
        case .currentProject:
            return true
        case .all:
            return hasMultipleProjects
        }
    }

    var headerTitle: String {
        switch scope {
        case .currentProject:
            let projectName = context.currentProjectName ?? "—"
            return String(format: localizedString("Project conversations (%@)"), projectName)
        case .all:
            return localizedString("Conversations from all projects")
        }
    }

    /// The project path to filter by, or nil if showing all conversations.
    private var effectiveProjectPath: String? {
        switch scope {
        case .all:
            return nil
        case .currentProject:
            return context.currentProjectPath
        }
    }

    // MARK: - 统计面板

    /// 统计面板需要的最小会话能力（每日计数 + 按时间批量清理）。
    var statsCapability: any ConversationStatsCapability {
        context.statsCapability
    }

    /// 统计面板的作用域：全库为 `nil`，当前项目为该项目的路径。
    var statsProjectPath: String? {
        effectiveProjectPath
    }

    func needsAttention(for conversationID: UUID) -> Bool {
        attentionStore.needsAttention(for: conversationID)
    }

    /// 单行渲染所需的会话运行状态快照（纯 UI 输入，非外部 Observer）。
    func conversationState(for conversationID: UUID) -> ConversationStateSnapshot? {
        context.conversationState?.state(for: conversationID)
    }

    // MARK: - 用户意图

    func selectConversation(id: UUID) {
        // 先同步写入乐观选中，立刻高亮，不等管理器链路。选中不改变列表顺序。
        immediateSelectionID = id
        selectedConversationID = id
        Task { @MainActor in
            context.conversations.selectConversation(id: id)
            attentionStore.markRead(conversationID: id)
        }
    }

    func deleteConversation(id: UUID) {
        context.conversations.deleteConversation(id: id)
    }

    /// 停止指定会话正在运行 / 挂起的回合。
    ///
    /// - Important: 停的是**被右键的那一条**对话，不是当前选中对话。
    ///   用户浏览历史会话时右键历史行，停的必须是那个历史会话。
    func stopConversation(id: UUID) {
        context.stopCapability.stop(conversationID: id)
    }

    /// 指定会话当前是否可以被停止（回合 running / suspended）。
    func canStopConversation(id: UUID) -> Bool {
        context.stopCapability.canStop(conversationID: id)
    }

    // MARK: - 数据加载

    func loadInitialIfNeeded() async {
        // 失败后允许视图重新出现时再次尝试；成功加载出的空库不再重复查询。
        if conversations.isEmpty, isLoading || hasLoadError {
            await reload()
        }
    }

    func loadNextPage() async {
        guard !isLoadingMore, hasMore, !isReloading else { return }

        isLoadingMore = true
        defer { isLoadingMore = false }

        let path = effectiveProjectPath
        let expectedCount = conversations.count
        let generation = listGeneration
        do {
            let page = try await fetchPage(
                path: path,
                beforeUpdatedAt: paginationCursor?.lastMessageAt,
                beforeID: paginationCursor?.id
            )

            // 翻页期间切了项目或列表被刷新，旧页不能追加到新列表上。
            guard effectiveProjectPath == path, conversations.count == expectedCount,
                  listGeneration == generation else { return }

            hasLoadError = false
            let merged = orderKeeper.appendNextPage(page, to: conversations)
            if merged != conversations {
                conversations = merged
            }
            if let last = page.last {
                paginationCursor = ConversationPageCursor(
                    lastMessageAt: last.lastMessageAt,
                    id: last.id
                )
            }
            hasMore = page.count == Self.pageSize
        } catch {
            // 失败不改游标与 hasMore：再次滚动到列表底部时会重试，而不是永久失去分页能力。
            guard effectiveProjectPath == path, conversations.count == expectedCount,
                  listGeneration == generation else { return }
            hasLoadError = true
        }
    }

    func reload() async {
        if isReloading {
            reloadPending = true
            return
        }

        isReloading = true
        defer {
            isReloading = false
            isLoading = false
            if reloadPending {
                reloadPending = false
                Task { @MainActor in
                    await reload()
                }
            }
        }

        // 首次加载时显示 loading；已有内容时保持旧列表可见。
        let targetCount = max(conversations.count, Self.pageSize)
        if conversations.isEmpty {
            isLoading = true
        }

        // 项目切换时重新解析项目路径。
        let path = effectiveProjectPath
        resolvedProjectPath = path

        var snapshot: [ConversationSummary] = []
        var cursor: ConversationPageCursor?
        var reachedEnd = false

        // 目标条数在每轮读取前重新计算：刷新期间 `loadNextPage()` 可能已追加新页，
        // 用启动时的旧目标发布快照会把刚加载的行删掉。
        do {
            while snapshot.count < max(targetCount, conversations.count) {
                let page = try await fetchPage(
                    path: path,
                    beforeUpdatedAt: cursor?.lastMessageAt,
                    beforeID: cursor?.id
                )
                guard !page.isEmpty else {
                    reachedEnd = true
                    break
                }

                snapshot.append(contentsOf: page)
                guard page.count == Self.pageSize else {
                    reachedEnd = true
                    break
                }
                guard let last = page.last else { break }
                cursor = ConversationPageCursor(lastMessageAt: last.lastMessageAt, id: last.id)
            }
        } catch {
            // 加载期间切了项目：旧项目的失败同样不能写到新项目上。
            guard effectiveProjectPath == path else { return }
            // 保留已有列表、游标与 hasMore，只暴露错误状态；瞬态读取失败
            // 不能把已知良好的会话显示成空库。
            hasLoadError = true
            return
        }

        // 加载期间切了项目：整份快照都属于旧项目，直接丢弃。
        guard effectiveProjectPath == path else { return }
        hasLoadError = false

        // 稳定顺序：已显示行相对位置不动，只有新建对话插到顶部。
        let merged = orderKeeper.mergeReload(
            snapshot: snapshot,
            current: conversations,
            scopePath: path
        )
        // 没有实际变化时不触发 SwiftUI 列表替换。
        if merged != conversations {
            listGeneration &+= 1
            conversations = merged
        }
        // Keyset 分页游标必须取存储层顺序（snapshot）末尾，不能用冻结显示顺序的末尾。
        paginationCursor = snapshot.last.map {
            ConversationPageCursor(lastMessageAt: $0.lastMessageAt, id: $0.id)
        }
        hasMore = !reachedEnd

        await refreshProjectVisibilityIfNeeded(path: path)
        await refreshConversationCount(path: path)
    }

    // MARK: - Private

    /// 事件触发的刷新做「立即首刷 + 窗口内合并尾刷」节流：
    /// 单个结构事件延迟与原先一致；`.markedActive` / `.updated` 突发时，
    /// 不会背靠背连续全量重读列表，而是每个节流窗口最多合并为一次尾刷。
    private func scheduleReload() {
        if isReloading {
            reloadPending = true
            return
        }

        let now = Date()
        let elapsed = now.timeIntervalSince(lastEventReloadStartedAt)
        if eventReloadFlushTask == nil, elapsed >= eventReloadThrottleInterval {
            lastEventReloadStartedAt = now
            Task { @MainActor [weak self] in
                await self?.reload()
            }
            return
        }

        guard eventReloadFlushTask == nil else { return }
        let delay = max(0.01, eventReloadThrottleInterval - elapsed)
        eventReloadFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.eventReloadFlushTask = nil
            if self.isReloading {
                self.reloadPending = true
            } else {
                self.lastEventReloadStartedAt = Date()
                await self.reload()
            }
        }
    }

    private func updateAutomationLevel(for conversationID: UUID) {
        guard let index = conversations.firstIndex(where: { $0.id == conversationID }) else { return }
        var updated = conversations[index]
        updated.automationLevel = context.conversations.automationLevel(for: conversationID)
        conversations[index] = updated
    }

    /// 运行时状态变化只让对应可见行重新读取 `conversationState(for:)`，
    /// 不触碰分页摘要数据，也不为隐藏/未初始化的列表启动任何加载（#1258）。
    private func refreshConversationState(for conversationID: UUID) {
        guard conversations.contains(where: { $0.id == conversationID }) else { return }
        objectWillChange.send()
    }

    private func fetchPage(
        path: String?,
        beforeUpdatedAt: Date?,
        beforeID: UUID?
    ) async throws -> [ConversationSummary] {
        if let path {
            return try await context.conversations.loadConversationPage(
                limit: Self.pageSize,
                beforeUpdatedAt: beforeUpdatedAt,
                beforeID: beforeID,
                includingChildConversations: false,
                projectPath: path
            )
        }
        return try await context.conversations.loadConversationPage(
            limit: Self.pageSize,
            beforeUpdatedAt: beforeUpdatedAt,
            beforeID: beforeID,
            includingChildConversations: false
        )
    }

    /// 仅「所有项目」列表需要判断是否展示跨项目提示标题。
    private func refreshProjectVisibilityIfNeeded(path: String?) async {
        guard case .all = scope else { return }
        let projectCount = await context.conversations.conversationProjectCount()
        guard effectiveProjectPath == path else { return }
        hasMultipleProjects = projectCount > 1
    }

    /// 刷新标题栏徽标用的对话条数。
    ///
    /// 统计口径与列表内容保持一致（顶层对话，不含子 Agent 会话）：
    /// - `.all`：全库顶层对话数；
    /// - `.currentProject`：当前项目下的顶层对话数。
    ///
    /// 项目切换期间查询结果可能已经过期，用 `path` 做一次失效检查，
    /// 避免把上一个项目的条数写到当前项目的标题栏上。
    private func refreshConversationCount(path: String?) async {
        let count = await context.conversations.conversationCount(projectPath: path)
        guard effectiveProjectPath == path else { return }
        conversationCount = count
    }
}
