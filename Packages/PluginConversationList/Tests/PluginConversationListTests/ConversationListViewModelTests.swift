import Combine
import Foundation
import ProviderConversation
import ProviderConversationState
import ProviderProject
import Testing
@testable import PluginConversationList

/// 直接读编译后的 en.lproj 字符串表：与机器语言无关，
/// 让 header 文案断言在任何语言的机器上都确定（回归 #1299）。
private func englishTableLocalizedString(_ key: String) -> String {
    let bundle = pluginLocalization.bundle
    guard let lprojPath = bundle.path(forResource: "en", ofType: "lproj"),
          let table = NSDictionary(
              contentsOfFile: (lprojPath as NSString).appendingPathComponent("Localizable.strings")
          ) as? [String: String] else {
        return key
    }
    return table[key] ?? key
}

@Test @MainActor func initialLoadAndHeaderReflectConversationAndProjectState() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")
    _ = try conversations.createConversation(title: "One", projectPath: "/workspace/One", providerID: nil, modelName: nil)
    try await project.openProject(at: "/workspace/Two")
    _ = try conversations.createConversation(title: "Two", projectPath: "/workspace/Two", providerID: nil, modelName: nil)

    let context = makeListContext(conversations: conversations, project: project)
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all,
        localizedString: englishTableLocalizedString
    )
    #expect(viewModel.isLoading)
    #expect(viewModel.headerVisible == false)
    #expect(viewModel.headerTitle == "Conversations from all projects")

    await viewModel.loadInitialIfNeeded()
    await viewModel.loadInitialIfNeeded()

    #expect(!viewModel.isLoading)
    #expect(viewModel.conversations.count == 2)
    #expect(viewModel.hasMultipleProjects)
    #expect(viewModel.headerVisible)
    #expect(viewModel.selectedConversationID == conversations.selectedConversationID)
}

@Test @MainActor func currentProjectScopeFiltersReloadAndUpdatesProjectTitle() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")
    _ = try conversations.createConversation(title: "One", projectPath: "/workspace/One", providerID: nil, modelName: nil)
    try await project.openProject(at: "/workspace/Two")
    let selectedID = try conversations.createConversation(title: "Two", projectPath: "/workspace/Two", providerID: nil, modelName: nil)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject,
        localizedString: englishTableLocalizedString
    )

    await viewModel.loadInitialIfNeeded()

    #expect(viewModel.conversations.map(\.id) == [selectedID])
    #expect(viewModel.resolvedProjectPath == "/workspace/Two")
    #expect(viewModel.headerVisible)
    #expect(viewModel.headerTitle == "Project conversations (Two)")
    #expect(!viewModel.hasMultipleProjects)
    // 徽标条数只统计当前项目的对话，不含其它项目的。
    #expect(viewModel.conversationCount == 1)
}

/// 回归 #208：工具栏弹层与 rail 各持有独立的「当前项目」ViewModel 实例，
/// 项目切换必须由 ViewModel 自订阅重载，不能依赖外部观察者只刷新侧栏实例。
@Test @MainActor func currentProjectScopeAutoReloadsOnProjectSwitch() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/A")
    _ = try conversations.createConversation(title: "A-1", projectPath: "/workspace/A", providerID: nil, modelName: nil)
    _ = try conversations.createConversation(title: "A-2", projectPath: "/workspace/A", providerID: nil, modelName: nil)

    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject,
        localizedString: englishTableLocalizedString
    )
    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.count == 2)
    #expect(viewModel.resolvedProjectPath == "/workspace/A")

    // 切换项目且不手动 reload：ViewModel 必须自行感知并加载新项目对话。
    try await project.openProject(at: "/workspace/B")
    let autoReloaded = await waitUntil {
        viewModel.resolvedProjectPath == "/workspace/B"
            && viewModel.conversations.isEmpty
            && viewModel.conversationCount == 0
    }
    #expect(autoReloaded, "切换项目后 ViewModel 应自动重载为新项目的（空）对话列表")
    viewModel.cancel()
}

/// #208 补充：新项目已有对话时，自动重载必须展示新项目的对话而非旧列表。
@Test @MainActor func currentProjectScopeAutoReloadShowsNewProjectConversations() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/A")
    _ = try conversations.createConversation(title: "A-1", projectPath: "/workspace/A", providerID: nil, modelName: nil)

    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject,
        localizedString: englishTableLocalizedString
    )
    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.count == 1)

    _ = try conversations.createConversation(title: "B-1", projectPath: "/workspace/B", providerID: nil, modelName: nil)
    try await project.openProject(at: "/workspace/B")
    let autoReloaded = await waitUntil {
        viewModel.resolvedProjectPath == "/workspace/B"
            && viewModel.conversations.map(\.title) == ["B-1"]
            && viewModel.conversationCount == 1
    }
    #expect(autoReloaded, "切换项目后 ViewModel 应展示新项目的对话")
    viewModel.cancel()
}

/// 回归 #637：外部入口（项目空态「上次聊到」等）选中会话时，列表同步
/// 选中态必须同步清掉关注点，否则绿点残留会被理解成「还没看」。
@Test @MainActor func externalSelectionChangeMarksConversationAsRead() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")
    let attentionID = try conversations.createConversation(title: "A", projectPath: "/workspace/One", providerID: nil, modelName: nil)
    _ = try conversations.createConversation(title: "B", projectPath: "/workspace/One", providerID: nil, modelName: nil)

    let context = makeListContext(conversations: conversations, project: project)
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: nil,
        context: context
    )
    let attentionStore = ConversationAttentionStore()
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: attentionStore,
        scope: .all,
        localizedString: englishTableLocalizedString
    )
    await viewModel.loadInitialIfNeeded()

    attentionStore.markNeedsAttention(conversationID: attentionID)
    #expect(viewModel.needsAttention(for: attentionID))

    // 外部入口直接调管理器选中会话（不经过列表行点击）。
    conversations.selectConversation(id: attentionID)

    let cleared = await waitUntil { !viewModel.needsAttention(for: attentionID) }
    #expect(cleared, "外部选中同步后关注点必须被清掉")
    #expect(viewModel.selectedConversationID == attentionID)
}

@Test @MainActor func conversationCountReflectsScopeAndUpdatesOnChange() async throws {
    let conversations = DefaultConversationManager()
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")
    _ = try conversations.createConversation(title: "One", projectPath: "/workspace/One", providerID: nil, modelName: nil)
    try await project.openProject(at: "/workspace/Two")
    _ = try conversations.createConversation(title: "Two", projectPath: "/workspace/Two", providerID: nil, modelName: nil)

    let context = makeListContext(conversations: conversations, project: project)
    // 观察器把「对话增删」转成上下文事件，ViewModel 收到后自动刷新条数。
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: nil,
        context: context
    )

    let allViewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await allViewModel.loadInitialIfNeeded()
    // 「所有项目」统计全库顶层对话。
    #expect(allViewModel.conversationCount == 2)

    let currentViewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )
    await currentViewModel.loadInitialIfNeeded()
    // 「当前项目」只统计当前项目下的对话。
    #expect(currentViewModel.conversationCount == 1)

    // 新建对话后条数随之更新。
    _ = try conversations.createConversation(title: "Three", projectPath: "/workspace/Two", providerID: nil, modelName: nil)
    let didUpdate = await waitUntil {
        currentViewModel.conversationCount == 2
    }
    #expect(didUpdate)

    currentViewModel.cancel()
    allViewModel.cancel()
    contextObserver.cancel()
}

@Test @MainActor func nextPageAppendsOnlyTheRemainingConversations() async throws {
    let conversations = DefaultConversationManager()
    var expectedIDs: Set<UUID> = []
    for index in 0..<41 {
        expectedIDs.insert(try conversations.createConversation(
            title: "Conversation \(index)",
            projectPath: nil,
            providerID: nil,
            modelName: nil
        ))
    }
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )

    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.hasMore)

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 41)
    #expect(Set(viewModel.conversations.map(\.id)) == expectedIDs)
    #expect(!viewModel.hasMore)

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 41)
}

/// #932：瞬态读取失败不能把已加载的会话显示成空库，也不能永久关闭分页。
@Test @MainActor func reloadFailurePreservesConversationsAndPagination() async throws {
    let base = Date()
    let many = (0..<60).map { index in
        ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.hasMore)
    let knownGoodIDs = viewModel.conversations.map(\.id)

    conversations.setPageLoadError(TestPageLoadError())
    await viewModel.reload()

    #expect(viewModel.conversations.map(\.id) == knownGoodIDs, "读取失败不能清空已知良好的列表")
    #expect(viewModel.hasMore, "读取失败不能关闭后续分页")
    #expect(viewModel.hasLoadError)

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.map(\.id) == knownGoodIDs, "翻页失败不能改动已有列表")
    #expect(viewModel.hasMore, "翻页失败后仍应允许重试")

    conversations.setPageLoadError(nil)
    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 60)
    #expect(!viewModel.hasLoadError)
    viewModel.cancel()
}

/// #932：首次加载失败必须保持可重试，不能因为 `isLoading` 已复位而永远跳过加载。
@Test @MainActor func initialLoadFailureRemainsRetryable() async throws {
    let conversation = ConversationSummary(
        id: UUID(), title: "Only", createdAt: Date(), updatedAt: Date(), projectPath: nil
    )
    let conversations = DelayedConversationManager(summaries: [conversation])
    conversations.setPageLoadError(TestPageLoadError())
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )

    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.isEmpty)
    #expect(!viewModel.isLoading)
    #expect(viewModel.hasLoadError)

    // 视图重新出现会再次调用 `loadInitialIfNeeded`：失败后必须重新尝试。
    conversations.setPageLoadError(nil)
    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.map(\.id) == [conversation.id])
    #expect(!viewModel.hasLoadError)
    viewModel.cancel()
}

/// #933：下一页在刷新期间先完成时，刷新不能用启动时的旧目标快照把它删掉。
@Test @MainActor func reloadKeepsPagesAppendedWhileItRuns() async throws {
    let base = Date()
    let many = (0..<100).map { index in
        ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.hasMore)

    // 下一页 100ms 返回、刷新首屏 400ms 返回；等刷新也已发出首屏请求再放行下一页，
    // 确保刷新捕获的目标仍是 40 条，而分页在刷新等待期间完成。
    conversations.setPageDelays(firstPage: .milliseconds(400), nextPage: .milliseconds(100))
    let nextPage = Task { await viewModel.loadNextPage() }
    #expect(await waitUntil { conversations.pageRequestCount == 2 })
    let refresh = Task { await viewModel.reload() }
    #expect(await waitUntil { conversations.pageRequestCount == 3 })
    await nextPage.value
    // 分页完成后、刷新首屏返回前改标题：强制刷新发布替换后的快照。
    conversations.retitle("Renamed", at: 0)
    await refresh.value

    #expect(viewModel.conversations.count == 80)
    #expect(Set(viewModel.conversations.map(\.id)) == Set(many.prefix(80).map(\.id)))
    #expect(viewModel.conversations.first?.title == "Renamed")
    #expect(viewModel.hasMore, "刷新后仍有未加载页面")

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 100, "游标不能回退到第 40 条后重复读取")
    #expect(Set(viewModel.conversations.map(\.id)) == Set(many.map(\.id)))
    #expect(!viewModel.hasMore)
    viewModel.cancel()
}

@Test @MainActor func selectionClearsAttentionAndDeleteUsesConversationProvider() async throws {
    let conversations = DefaultConversationManager()
    let firstID = try conversations.createConversation(title: "First", projectPath: nil, providerID: nil, modelName: nil)
    let selectedID = try conversations.createConversation(title: "Selected", projectPath: nil, providerID: nil, modelName: nil)
    let context = makeListContext(conversations: conversations)
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: nil,
        context: context
    )
    let attentionStore = ConversationAttentionStore()
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: attentionStore,
        scope: .all
    )
    attentionStore.markNeedsAttention(conversationID: firstID)
    attentionStore.markNeedsAttention(conversationID: selectedID)
    #expect(viewModel.needsAttention(for: firstID))
    #expect(viewModel.needsAttention(for: selectedID))
    #expect(viewModel.conversationState(for: selectedID) == nil)

    viewModel.selectConversation(id: firstID)
    #expect(viewModel.immediateSelectionID == firstID)
    let didSelect = await waitUntil {
        viewModel.selectedConversationID == firstID && !viewModel.needsAttention(for: firstID)
    }
    #expect(didSelect)
    #expect(!viewModel.needsAttention(for: firstID))
    #expect(viewModel.needsAttention(for: selectedID))

    viewModel.deleteConversation(id: firstID)
    #expect(await conversations.conversationCount(projectPath: nil) == 1)
    viewModel.cancel()
    contextObserver.cancel()
}

@Test @MainActor func automationLevelChangeUpdatesOnlyTheAffectedConversationRow() async throws {
    let conversations = DefaultConversationManager()
    let firstID = try conversations.createConversation(title: "First", projectPath: nil, providerID: nil, modelName: nil)
    let secondID = try conversations.createConversation(title: "Second", projectPath: nil, providerID: nil, modelName: nil)
    let context = makeListContext(conversations: conversations)
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: nil,
        context: context
    )
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()

    // - Important: 「未受影响」的基准必须是**创建时的实际值**，不能假定为 nil。
    //   `createConversation` 会把 `globalAutomationLevel`（默认 `.build`）
    //   写入每个新会话，因此 `automationLevel` 实际恒非 nil。曾经这里断言
    //   `== nil`，于是该用例长期失败 —— 但失败的不是产品，而是断言基准错了：
    //   它把「默认值」误当成了「缺省值」。
    let untouchedBaseline = viewModel.conversations
        .first(where: { $0.id == secondID })?.automationLevel
    #expect(
        untouchedBaseline == .build,
        "新会话应继承全局自动化等级 .build，实际 \(String(describing: untouchedBaseline))"
    )

    conversations.setAutomationLevel(.autonomous, for: firstID)

    #expect(viewModel.conversations.first(where: { $0.id == firstID })?.automationLevel == .autonomous)
    // 未被修改的会话必须**保持原值**，而不是变成 nil 或跟着变。
    #expect(
        viewModel.conversations.first(where: { $0.id == secondID })?.automationLevel == untouchedBaseline,
        "第二个会话不应被这次修改影响"
    )
    viewModel.cancel()
    contextObserver.cancel()
}

/// #1258：运行时状态更新只刷新对应可见行，不得触发分页摘要列表的全量 reload。
@Test @MainActor func stateUpdateRefreshesVisibleRowWithoutReloadingSummaries() async throws {
    let base = Date()
    let first = ConversationSummary(id: UUID(), title: "First", createdAt: base, updatedAt: base, projectPath: nil)
    let second = ConversationSummary(
        id: UUID(), title: "Second", createdAt: base, updatedAt: base.addingTimeInterval(-60), projectPath: nil
    )
    let conversations = DelayedConversationManager(summaries: [first, second])
    let state = StubConversationStateProvider()
    let context = makeListContext(conversations: conversations, conversationState: state)
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: state,
        context: context
    )
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()
    let baselineRequests = conversations.pageRequestCount
    let baselineSummaries = viewModel.conversations

    var publishCount = 0
    let cancellable = viewModel.objectWillChange.sink { _ in publishCount += 1 }
    state.emit(.updated(first.id))
    cancellable.cancel()

    #expect(conversations.pageRequestCount == baselineRequests, "状态更新不得重新读取分页摘要")
    #expect(publishCount > 0, "状态更新应让可见行重新渲染")
    #expect(viewModel.conversations == baselineSummaries, "状态更新不得改动摘要列表数据")
    viewModel.cancel()
    contextObserver.cancel()
}

/// #1258：隐藏/未初始化的列表面不得因状态事件启动任何加载。
@Test @MainActor func stateUpdateDoesNotStartLoadForUninitializedSurface() async throws {
    let summary = ConversationSummary(id: UUID(), title: "Only", createdAt: Date(), updatedAt: Date(), projectPath: nil)
    let conversations = DelayedConversationManager(summaries: [summary])
    let state = StubConversationStateProvider()
    let context = makeListContext(conversations: conversations, conversationState: state)
    let contextObserver = ConversationListContextObserver(
        conversations: conversations,
        conversationState: state,
        context: context
    )
    // 从未调用 loadInitialIfNeeded/reload 的隐藏面（如未弹出的 popover）。
    let hiddenViewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    #expect(conversations.pageRequestCount == 0)

    var publishCount = 0
    let cancellable = hiddenViewModel.objectWillChange.sink { _ in publishCount += 1 }
    state.emit(.updated(summary.id))
    try await Task.sleep(for: .milliseconds(100))
    cancellable.cancel()

    #expect(conversations.pageRequestCount == 0, "隐藏面不得因状态事件启动加载")
    #expect(publishCount == 0, "隐藏面没有可见行，无需发布刷新")
    hiddenViewModel.cancel()
    contextObserver.cancel()
}

/// 旧项目的 reload 结果不能写进切换后的项目列表。
@Test @MainActor func reloadDiscardsSnapshotFromPreviousProject() async throws {
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")

    let oldA = ConversationSummary(
        id: UUID(), title: "A", createdAt: Date(), updatedAt: Date(), projectPath: "/workspace/One"
    )
    let newB = ConversationSummary(
        id: UUID(), title: "B", createdAt: Date(), updatedAt: Date(), projectPath: "/workspace/Two"
    )
    let conversations = DelayedConversationManager(summaries: [oldA, newB])
    conversations.setDelay(.milliseconds(400), forProjectPath: "/workspace/One")

    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )

    let stale = Task { await viewModel.reload() }
    try await Task.sleep(for: .milliseconds(50))
    try await project.openProject(at: "/workspace/Two")
    await viewModel.reload()
    await stale.value

    #expect(
        !viewModel.conversations.contains { $0.id == oldA.id },
        "旧项目的快照不能写进新项目列表"
    )
    #expect(await waitUntil { viewModel.conversations.map(\.id) == [newB.id] })
}

/// 翻页结果晚到时，列表已被切项目刷新替换，不能把旧页追加到新列表。
@Test @MainActor func loadNextPageDoesNotAppendStalePageAfterProjectSwitch() async throws {
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")

    let base = Date()
    let many = (0..<60).map { index in
        ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: "/workspace/One"
        )
    }
    let other = ConversationSummary(
        id: UUID(), title: "Other", createdAt: base, updatedAt: base, projectPath: "/workspace/Two"
    )
    let conversations = DelayedConversationManager(summaries: many + [other])

    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )
    await viewModel.reload()
    #expect(await waitUntil { viewModel.conversations.count == 40 })
    #expect(viewModel.hasMore)

    conversations.setDelay(.milliseconds(400), forProjectPath: "/workspace/One")
    let more = Task { await viewModel.loadNextPage() }
    try await Task.sleep(for: .milliseconds(50))
    try await project.openProject(at: "/workspace/Two")
    await viewModel.reload()

    await more.value
    #expect(await waitUntil { viewModel.conversations.map(\.id) == [other.id] })
}

/// #1168：同项目 reload 替换了首屏但条数不变时，旧翻页请求不得追加。
@Test @MainActor func sameCountReloadInvalidatesStaleNextPage() async throws {
    let base = Date()
    let many = (0..<60).map { index in
        ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.hasMore)

    // 下一页 300ms 返回；刷新首屏 50ms 返回。
    conversations.setPageDelays(firstPage: .milliseconds(50), nextPage: .milliseconds(300))
    let nextPage = Task { await viewModel.loadNextPage() }
    #expect(await waitUntil { conversations.pageRequestCount == 2 })

    // 插入一条更新的对话，使 reload 的首屏内容变化但条数仍为 40。
    _ = try conversations.createConversation(
        title: "New", projectPath: nil, providerID: nil, modelName: nil
    )
    let refresh = Task { await viewModel.reload() }
    await refresh.value

    // 旧翻页请求返回后必须被丢弃，不得追加到已替换的列表上。
    await nextPage.value
    #expect(viewModel.conversations.count == 40, "旧页不得追加到同条数的新快照上")
    #expect(viewModel.hasMore, "丢弃旧页后仍应保留分页能力")
    #expect(viewModel.conversations.first?.title == "New")
    viewModel.cancel()
}

/// #896：切到条数更多的新项目后，reload 不能拿旧列表条数给新项目判「没有下一页」。
@Test @MainActor func projectSwitchReloadKeepsPagingUntilNewProjectIsExhausted() async throws {
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/A")

    let base = Date()
    let projectA = (0..<41).map { index in
        ConversationSummary(
            id: UUID(),
            title: "A\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: "/workspace/A"
        )
    }
    let projectB = (0..<81).map { index in
        ConversationSummary(
            id: UUID(),
            title: "B\(index)",
            createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: "/workspace/B"
        )
    }
    let conversations = DelayedConversationManager(summaries: projectA + projectB)

    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )

    // 先把 A 的 41 条全部加载完：此时旧列表条数 41 不是页大小的整数倍。
    await viewModel.reload()
    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 41)
    #expect(!viewModel.hasMore)

    try await project.openProject(at: "/workspace/B")
    await viewModel.reload()

    // 越过旧目标 41 条后，B 仍有第 81 条未加载，hasMore 必须保持打开。
    #expect(viewModel.conversations.count == 80)
    #expect(viewModel.hasMore, "刷新不能按旧列表条数猜测新项目已没有下一页")
    #expect(viewModel.conversationCount == 81)

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 81)
    #expect(Set(viewModel.conversations.map(\.id)) == Set(projectB.map(\.id)))
    #expect(!viewModel.hasMore)
    viewModel.cancel()
}

/// 稳定顺序：选中会话与收到新消息都不再改变已显示行的位置，不受任何时间窗口限制。
@Test @MainActor func receivingMessagesAndSelectingDoNotReorderVisibleConversations() async throws {
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")

    let base = Date()
    let older = ConversationSummary(
        id: UUID(), title: "Older", createdAt: base, updatedAt: base,
        lastMessageAt: base, projectPath: "/workspace/One"
    )
    let newer = ConversationSummary(
        id: UUID(), title: "Newer", createdAt: base, updatedAt: base.addingTimeInterval(90),
        lastMessageAt: base.addingTimeInterval(90), projectPath: "/workspace/One"
    )
    let conversations = DelayedConversationManager(summaries: [older, newer])
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )
    defer { viewModel.cancel() }

    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.map(\.id) == [newer.id, older.id])

    // 点击底部对话：高亮切换，但位置不动。
    viewModel.selectConversation(id: older.id)
    #expect(viewModel.immediateSelectionID == older.id)
    #expect(viewModel.conversations.map(\.id) == [newer.id, older.id])

    // Older 收到新消息后 lastMessageAt 变成最新，位置仍不浮动，行内容照常更新。
    conversations.bumpLastMessage(at: 0, to: base.addingTimeInterval(300))
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [newer.id, older.id])
    #expect(viewModel.conversations[1].lastMessageAt == base.addingTimeInterval(300))
    #expect(viewModel.conversations[1].updatedAt == base.addingTimeInterval(300))
}

/// 稳定顺序：第 4 个新建对话插到最前，原有 1/2/3 相对顺序不变；
/// 之后已有对话再活跃也不动，直到第 5 个新建对话再插到第一。
@Test @MainActor func newConversationInsertsAtTopWithoutMovingExistingConversations() async throws {
    let project = DefaultProjectProvider()
    try await project.openProject(at: "/workspace/One")

    let base = Date()
    let a = ConversationSummary(
        id: UUID(), title: "A", createdAt: base, updatedAt: base,
        lastMessageAt: base, projectPath: "/workspace/One"
    )
    let b = ConversationSummary(
        id: UUID(), title: "B", createdAt: base, updatedAt: base.addingTimeInterval(-60),
        lastMessageAt: base.addingTimeInterval(-60), projectPath: "/workspace/One"
    )
    let c = ConversationSummary(
        id: UUID(), title: "C", createdAt: base, updatedAt: base.addingTimeInterval(-120),
        lastMessageAt: base.addingTimeInterval(-120), projectPath: "/workspace/One"
    )
    let conversations = DelayedConversationManager(summaries: [a, b, c])
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations, project: project),
        attentionStore: ConversationAttentionStore(),
        scope: .currentProject
    )
    defer { viewModel.cancel() }

    await viewModel.loadInitialIfNeeded()
    #expect(viewModel.conversations.map(\.id) == [a.id, b.id, c.id])

    let d = ConversationSummary(
        id: UUID(), title: "D", createdAt: base.addingTimeInterval(400),
        updatedAt: base.addingTimeInterval(400),
        lastMessageAt: base.addingTimeInterval(400), projectPath: "/workspace/One"
    )
    conversations.insertSummary(d)
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [d.id, a.id, b.id, c.id])

    // C 收到新消息（c 在底层 summaries 中的下标为 2），已有行相对顺序不变。
    conversations.bumpLastMessage(at: 2, to: base.addingTimeInterval(500))
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [d.id, a.id, b.id, c.id])

    let e = ConversationSummary(
        id: UUID(), title: "E", createdAt: base.addingTimeInterval(600),
        updatedAt: base.addingTimeInterval(600),
        lastMessageAt: base.addingTimeInterval(600), projectPath: "/workspace/One"
    )
    conversations.insertSummary(e)
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [e.id, d.id, a.id, b.id, c.id])
}

/// 翻页加载进来的旧对话 ID 必须记入已知集合：它后来收到新消息也不能被当成新建对话顶到第一。
@Test @MainActor func loadedNextPageItemsAreNotPromotedOnLaterReload() async throws {
    let base = Date()
    let many = (0..<45).map { index in
        // 第二页项创建时间晚于首屏最大 createdAt（创建后安静排在后面），翻页加载后同样不能顶到第一。
        let createdAt = index < 40 ? base : base.addingTimeInterval(50)
        return ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: createdAt,
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            lastMessageAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    defer { viewModel.cancel() }

    await viewModel.reload()
    await viewModel.loadNextPage()
    let baselineIDs = many.map(\.id)
    #expect(viewModel.conversations.map(\.id) == baselineIDs)

    conversations.bumpLastMessage(at: 44, to: base.addingTimeInterval(10_000))
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == baselineIDs)
    #expect(viewModel.conversations.last?.lastMessageAt == base.addingTimeInterval(10_000))
}

/// 稳定顺序下删除只移除目标行，其余行保持相对位置且不残留幽灵行。
@Test @MainActor func deletingConversationRemovesRowWithoutMovingOthers() async throws {
    let base = Date()
    let a = ConversationSummary(
        id: UUID(), title: "A", createdAt: base, updatedAt: base, lastMessageAt: base, projectPath: nil
    )
    let b = ConversationSummary(
        id: UUID(), title: "B", createdAt: base.addingTimeInterval(-60),
        updatedAt: base.addingTimeInterval(-60), lastMessageAt: base.addingTimeInterval(-60), projectPath: nil
    )
    let c = ConversationSummary(
        id: UUID(), title: "C", createdAt: base.addingTimeInterval(-120),
        updatedAt: base.addingTimeInterval(-120), lastMessageAt: base.addingTimeInterval(-120), projectPath: nil
    )
    let conversations = DelayedConversationManager(summaries: [a, b, c])
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    defer { viewModel.cancel() }

    await viewModel.reload()
    conversations.bumpLastMessage(at: 1, to: base.addingTimeInterval(500))
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [a.id, b.id, c.id])

    conversations.removeSummary(at: 0)
    await viewModel.reload()
    #expect(viewModel.conversations.map(\.id) == [b.id, c.id])
}

/// 新建对话把原首屏最后一行挤出当次分页窗口后，后续翻页仍能按原顺序把它加载回来，不丢不重。
@Test @MainActor func pushedOutBottomRowLoadsOnNextPageWithoutLossOrDuplication() async throws {
    let base = Date()
    let many = (0..<45).map { index in
        ConversationSummary(
            id: UUID(),
            title: "C\(index)",
            createdAt: base.addingTimeInterval(-Double(index)),
            updatedAt: base.addingTimeInterval(-Double(index) * 60),
            lastMessageAt: base.addingTimeInterval(-Double(index) * 60),
            projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    defer { viewModel.cancel() }

    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.hasMore)

    let newChat = ConversationSummary(
        id: UUID(), title: "New", createdAt: base.addingTimeInterval(1_000),
        updatedAt: base.addingTimeInterval(1_000), lastMessageAt: base.addingTimeInterval(1_000), projectPath: nil
    )
    conversations.insertSummary(newChat)
    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(viewModel.conversations.first?.id == newChat.id)
    #expect(Array(viewModel.conversations.dropFirst().map(\.id)) == many.prefix(39).map(\.id))

    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 46)
    #expect(Set(viewModel.conversations.map(\.id)).count == 46)
    #expect(viewModel.conversations.last?.id == many[44].id)
    #expect(!viewModel.hasMore)
}

@MainActor
private func makeListContext(
    conversations: any ConversationManaging,
    project: (any ProjectProviding)? = nil,
    conversationState: (any ConversationStateProviding)? = nil
) -> ConversationListContext {
    ConversationListContext(
        conversations: conversations,
        project: project,
        agentTurn: nil,
        conversationState: conversationState,
        chat: nil
    )
}

@MainActor
private func waitUntil(
    timeout: Duration = .seconds(1),
    condition: @MainActor () -> Bool
) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

/// 只为分页测试提供「按项目路径注入延迟」的会话管理器；
/// 其余成员走 `ConversationManaging` 的默认实现。
@MainActor
private final class DelayedConversationManager: ConversationManaging {
    private var summaries: [ConversationSummary]
    private var delays: [String: Duration] = [:]

    init(summaries: [ConversationSummary]) {
        self.summaries = summaries
    }

    func setDelay(_ delay: Duration?, forProjectPath path: String) {
        delays[path] = delay
    }

    private var pageLoadError: (any Error)?

    func setPageLoadError(_ error: (any Error)?) {
        pageLoadError = error
    }

    private var firstPageDelay: Duration?
    private var nextPageDelay: Duration?
    private(set) var pageRequestCount = 0

    /// 分别控制首屏与后续页的返回时机，用来构造刷新与翻页的交错。
    func setPageDelays(firstPage: Duration?, nextPage: Duration?) {
        firstPageDelay = firstPage
        nextPageDelay = nextPage
    }

    func insertSummary(_ summary: ConversationSummary) {
        summaries.append(summary)
    }

    func removeSummary(at index: Int) {
        summaries.remove(at: index)
    }

    func retitle(_ title: String, at index: Int) {
        summaries[index].title = title
    }

    /// 模拟某条会话收到新消息：同时推进 updatedAt 与 lastMessageAt。
    func bumpLastMessage(at index: Int, to date: Date) {
        summaries[index].updatedAt = date
        summaries[index].lastMessageAt = date
    }

    var conversations: [ConversationSummary] { summaries }
    var selectedConversationID: UUID? { nil }
    var currentTitle: String { "" }
    var dataDirectory: URL { URL(fileURLWithPath: "/tmp/PluginConversationListTests") }

    func selectConversation(id: UUID) {}
    func deselectConversation() {}
    func deleteConversation(id: UUID) {}

    func createConversation(
        title: String?,
        projectPath: String?,
        providerID: String?,
        modelName: String?
    ) throws -> UUID {
        try createConversation(
            title: title,
            projectPath: projectPath,
            providerID: providerID,
            modelName: modelName,
            parentConversationID: nil
        )
    }

    func createConversation(
        title: String?,
        projectPath: String?,
        providerID: String?,
        modelName: String?,
        parentConversationID: UUID?
    ) throws -> UUID {
        let id = UUID()
        summaries.append(ConversationSummary(
            id: id, title: title ?? "New", createdAt: Date(), updatedAt: Date(), projectPath: projectPath
        ))
        return id
    }

    func updateConversationTitle(_ title: String, for conversationID: UUID) -> Bool { false }
    func markConversationActive(id: UUID, messageDate: Date) {}
    func isSending(for conversationID: UUID?) -> Bool { false }
    func providerID(for conversationID: UUID?) -> String? { nil }
    func modelName(for conversationID: UUID?) -> String? { nil }
    func selectProvider(id: String, model: String?, for conversationID: UUID?) {}

    var globalVerbosity: ResponseVerbosity { .standard }
    func verbosity(for conversationID: UUID?) -> ResponseVerbosity { globalVerbosity }
    func setVerbosity(_ level: ResponseVerbosity, for conversationID: UUID?) {}
    func setGlobalVerbosity(_ level: ResponseVerbosity) {}

    var globalReasoningEffort: ReasoningEffort? { nil }
    func reasoningEffort(for conversationID: UUID?) -> ReasoningEffort { .medium }
    func reasoningEffortOptional(for conversationID: UUID?) -> ReasoningEffort? { nil }
    func setReasoningEffort(_ effort: ReasoningEffort, for conversationID: UUID?) {}
    func clearReasoningEffort(for conversationID: UUID?) {}
    func setGlobalReasoningEffort(_ effort: ReasoningEffort?) {}

    var globalAutomationLevel: AutomationLevel { .chat }
    func automationLevel(for conversationID: UUID?) -> AutomationLevel { globalAutomationLevel }
    func setAutomationLevel(_ level: AutomationLevel, for conversationID: UUID?) {}
    func setGlobalAutomationLevel(_ level: AutomationLevel) {}

    var globalLanguage: ConversationLanguage { .chinese }
    func language(for conversationID: UUID?) -> ConversationLanguage { globalLanguage }
    func setLanguage(_ language: ConversationLanguage, for conversationID: UUID?) {}
    func setGlobalLanguage(_ language: ConversationLanguage) {}

    func addSelectedConversationObserver(
        _ observer: @escaping (UUID?) -> Void
    ) -> any SelectedConversationObserverHandle {
        NoopObserverHandle()
    }

    func conversationProjectCount() async -> Int {
        Set(summaries.compactMap(\.projectPath)).count
    }

    func conversationCount(projectPath: String?) async -> Int {
        guard let projectPath else { return summaries.count }
        return summaries.filter { $0.projectPath == projectPath }.count
    }

    func fetchConversationPage(
        limit: Int,
        beforeUpdatedAt: Date?,
        beforeID: UUID?
    ) async -> [ConversationSummary] {
        page(summaries, limit: limit, beforeUpdatedAt: beforeUpdatedAt, beforeID: beforeID)
    }

    func fetchConversationPage(
        limit: Int,
        beforeUpdatedAt: Date?,
        beforeID: UUID?,
        includingChildConversations: Bool,
        projectPath: String
    ) async -> [ConversationSummary] {
        if let delay = delays[projectPath] {
            try? await Task.sleep(for: delay)
        }
        return page(
            summaries.filter { $0.projectPath == projectPath },
            limit: limit,
            beforeUpdatedAt: beforeUpdatedAt,
            beforeID: beforeID
        )
    }

    func loadConversationPage(
        limit: Int,
        beforeUpdatedAt: Date?,
        beforeID: UUID?,
        includingChildConversations: Bool
    ) async throws -> [ConversationSummary] {
        if let pageLoadError { throw pageLoadError }
        pageRequestCount += 1
        let delay = beforeID == nil && beforeUpdatedAt == nil ? firstPageDelay : nextPageDelay
        if let delay {
            try? await Task.sleep(for: delay)
        }
        return await fetchConversationPage(
            limit: limit,
            beforeUpdatedAt: beforeUpdatedAt,
            beforeID: beforeID,
            includingChildConversations: includingChildConversations
        )
    }

    func loadConversationPage(
        limit: Int,
        beforeUpdatedAt: Date?,
        beforeID: UUID?,
        includingChildConversations: Bool,
        projectPath: String
    ) async throws -> [ConversationSummary] {
        if let pageLoadError { throw pageLoadError }
        return await fetchConversationPage(
            limit: limit,
            beforeUpdatedAt: beforeUpdatedAt,
            beforeID: beforeID,
            includingChildConversations: includingChildConversations,
            projectPath: projectPath
        )
    }

    private func page(
        _ items: [ConversationSummary],
        limit: Int,
        beforeUpdatedAt: Date?,
        beforeID: UUID?
    ) -> [ConversationSummary] {
        var list = items.sorted { $0.updatedAt > $1.updatedAt }
        if let beforeID, let index = list.firstIndex(where: { $0.id == beforeID }) {
            list = Array(list.dropFirst(index + 1))
        } else if let beforeUpdatedAt {
            list = list.filter { $0.updatedAt < beforeUpdatedAt }
        }
        return Array(list.prefix(limit))
    }
}

private final class NoopObserverHandle: SelectedConversationObserverHandle {
    func cancel() {}
}

private struct TestPageLoadError: Error {}

/// 可手动发射状态事件的会话状态提供者，用于验证状态事件的列表刷新行为（#1258）。
@MainActor
private final class StubConversationStateProvider: ConversationStateProviding {
    private var snapshots: [UUID: ConversationStateSnapshot] = [:]
    private var observers: [UUID: (ConversationStateEvent) -> Void] = [:]

    var states: [UUID: ConversationStateSnapshot] { snapshots }

    func state(for conversationID: UUID) -> ConversationStateSnapshot {
        snapshots[conversationID] ?? ConversationStateSnapshot(conversationID: conversationID)
    }

    func addConversationStateObserver(
        _ callback: @escaping (ConversationStateEvent) -> Void
    ) -> any ConversationStateObserverHandle {
        let id = UUID()
        observers[id] = callback
        return Handle { [weak self] in self?.observers.removeValue(forKey: id) }
    }

    func emit(_ event: ConversationStateEvent) {
        for callback in Array(observers.values) {
            callback(event)
        }
    }

    private final class Handle: ConversationStateObserverHandle {
        private let cancelAction: () -> Void
        private var isCancelled = false
        init(_ cancelAction: @escaping () -> Void) { self.cancelAction = cancelAction }
        func cancel() {
            guard !isCancelled else { return }
            isCancelled = true
            cancelAction()
        }
    }
}

// MARK: - 分页页脚转圈收敛与事件刷新节流

@Test @MainActor func footerModeNeverShowsSpinnerWhenIdleOrFailed() {
    #expect(ConversationListFooterMode.mode(hasMore: false, isLoadingMore: false, hasLoadError: false) == .hidden)
    #expect(ConversationListFooterMode.mode(hasMore: false, isLoadingMore: true, hasLoadError: false) == .hidden)
    #expect(ConversationListFooterMode.mode(hasMore: true, isLoadingMore: true, hasLoadError: false) == .loading)
    #expect(ConversationListFooterMode.mode(hasMore: true, isLoadingMore: false, hasLoadError: false) == .loadTrigger)
    #expect(ConversationListFooterMode.mode(hasMore: true, isLoadingMore: false, hasLoadError: true) == .retry)
}

@Test @MainActor func footerModeTracksRealLoadNextPageFailureAndRetry() async {
    let base = Date()
    let many = (0..<45).map { index in
        ConversationSummary(
            id: UUID(), title: "C\(index)", createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60), projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: many)
    let viewModel = ConversationListViewModel(
        context: makeListContext(conversations: conversations),
        attentionStore: ConversationAttentionStore(),
        scope: .all
    )
    await viewModel.reload()
    #expect(viewModel.conversations.count == 40)
    #expect(ConversationListFooterMode.mode(
        hasMore: viewModel.hasMore,
        isLoadingMore: viewModel.isLoadingMore,
        hasLoadError: viewModel.hasLoadError
    ) == .loadTrigger)

    conversations.setPageLoadError(TestPageLoadError())
    await viewModel.loadNextPage()
    #expect(viewModel.hasLoadError)
    #expect(!viewModel.isLoadingMore)
    #expect(ConversationListFooterMode.mode(
        hasMore: viewModel.hasMore,
        isLoadingMore: viewModel.isLoadingMore,
        hasLoadError: viewModel.hasLoadError
    ) == .retry)

    conversations.setPageLoadError(nil)
    await viewModel.loadNextPage()
    #expect(viewModel.conversations.count == 45)
    #expect(!viewModel.hasMore)
    #expect(ConversationListFooterMode.mode(
        hasMore: viewModel.hasMore,
        isLoadingMore: viewModel.isLoadingMore,
        hasLoadError: viewModel.hasLoadError
    ) == .hidden)
    viewModel.cancel()
}

@Test @MainActor func eventReloadBurstCoalescesIntoFewReloadsInsteadOfOnePerEvent() async throws {
    let base = Date()
    let initial = (0..<5).map { index in
        ConversationSummary(
            id: UUID(), title: "C\(index)", createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60), projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: initial)
    let context = makeListContext(conversations: conversations)
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all,
        localizedString: englishTableLocalizedString,
        eventReloadThrottleInterval: 0.25
    )
    await viewModel.reload()
    let baseline = conversations.pageRequestCount
    #expect(baseline > 0)

    for _ in 0..<30 {
        context.markConversationsChanged()
    }
    try? await Task.sleep(for: .milliseconds(600))
    let delta = conversations.pageRequestCount - baseline
    #expect(delta >= 1, "节流不得把刷新彻底吞掉")
    #expect(delta <= 4, "30 次连续变更事件不得背靠背全量重读列表，实际请求页数增量 \(delta)")

    conversations.retitle("Renamed", at: 0)
    context.markConversationsChanged()
    let sawRename = await waitUntil {
        viewModel.conversations.contains(where: { $0.title == "Renamed" })
    }
    #expect(sawRename, "节流窗口外的孤立事件仍应及时完成刷新")
    viewModel.cancel()
}

@Test @MainActor func cancelStopsPendingTrailingReload() async throws {
    let base = Date()
    let initial = (0..<3).map { index in
        ConversationSummary(
            id: UUID(), title: "C\(index)", createdAt: base,
            updatedAt: base.addingTimeInterval(-Double(index) * 60), projectPath: nil
        )
    }
    let conversations = DelayedConversationManager(summaries: initial)
    let context = makeListContext(conversations: conversations)
    let viewModel = ConversationListViewModel(
        context: context,
        attentionStore: ConversationAttentionStore(),
        scope: .all,
        localizedString: englishTableLocalizedString,
        eventReloadThrottleInterval: 0.3
    )
    await viewModel.reload()
    context.markConversationsChanged()
    let settled = await waitUntil { conversations.pageRequestCount >= 2 }
    #expect(settled)
    try? await Task.sleep(for: .milliseconds(50))

    let baseline = conversations.pageRequestCount
    context.markConversationsChanged()
    context.markConversationsChanged()
    viewModel.cancel()

    try? await Task.sleep(for: .milliseconds(450))
    #expect(conversations.pageRequestCount == baseline, "cancel 后挂起的尾刷不得再发起分页读取")
}
