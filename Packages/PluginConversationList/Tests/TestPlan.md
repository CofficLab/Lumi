# TestPlan — PluginConversationList

## 包概述

PluginConversationList 的实现包，包含 15 个主要类型；当前测试覆盖 97 条用例。

平台: macOS 14+, iOS 17+
测试文件: 15 个，用例总数: 97

核心组件（源码目录）:
- `Helpers/`
- `Models/`
- `Observers/`
- `Support/`
- `Tools/`
- `ViewModels/`
- `Views/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `ConversationListContext`
- `ConversationListPlugin`
- `ConversationStableOrder`
- `ConversationAttentionStore`
- `ConversationAttentionScanner`
- `ConversationPageCursor`
- `ConversationListContextObserver`
- `ConversationRailTabController`
- `GetRecentConversationsTool`
- `ConversationListToolbarViewModel`
- `ConversationListViewModel`
- `HeaderBarView`
- `ItemView`
- `ListEmptyView`
- `ListErrorView`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **ConversationAttentionStore**（2 条）：由 `attentionStorePublishesOnlyStateChanges`、`attentionIsTrackedIndependentlyForEachConversation` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationListContext**（3 条）：由 `contextPublishesSelectionChangesOnceAndConversationRefreshes`、`contextTracksTheCurrentProjectNameAndPath`、`contextObserverRefreshesForStructureAndStateButIgnoresVerbosity` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationListPlugin**（4 条）：由 `pluginBootRegistersToolbarToolAndDynamicRailTabsThenShutsThemDown`、`pluginDoesNotPartiallyBootWithoutRequiredProviders`、`pluginMarksFinishedTurnsReadOrNeedsAttentionBasedOnSelection`、`pluginMarksAttentionForShortTurnsFinishedBetweenPollsViaLoopEvents` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationListToolbarViewModel**（3 条）：由 `toolbarRefreshesConversationPresenceAndObservesChatVisibility`、`toolbarShowsCurrentProjectScopeOnlyWhenItHasConversationsAndOthersExist`、`toolbarShowsCurrentProjectScopeWhenOnlyProjectlessConversationsDiffer` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationListViewModel**（19 条）：由 `initialLoadAndHeaderReflectConversationAndProjectState`、`currentProjectScopeFiltersReloadAndUpdatesProjectTitle`、`conversationCountReflectsScopeAndUpdatesOnChange`、`reloadFailurePreservesConversationsAndPagination`、`reloadKeepsPagesAppendedWhileItRuns`、`sameCountReloadInvalidatesStaleNextPage`、`stateUpdateRefreshesVisibleRowWithoutReloadingSummaries`、`stateUpdateDoesNotStartLoadForUninitializedSurface` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationRailTabController**（7 条）：由 `railTabsFollowConversationAndCurrentProjectAvailability`、`railProjectTabAppearsWhenOnlyProjectlessConversationsDiffer`、`stoppingRailControllerCancelsRefreshSubscriptions`、`railVisibilityIsWrittenBackToHostOnEveryReconcile`、`railTabTitlesUsePluginLocalization`、`railTabTitleKeysHaveTranslations`、`cancelledRefreshDoesNotRemoveNewerRailTabs` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ConversationRowAccessibility**（4 条）：由 `rowAccessibilityLabelAlwaysStartsWithTitle`、`rowAccessibilityLabelIncludesAutomationLevel`、`rowAccessibilityLabelFallsBackWhenTitleMissing`、`rowAccessibilityLabelSkipsEmptyProviderAndModel` 锁定行朗读文案的组成与回退规则。
- **ConversationRowEmptyTitle**（4 条）：由 `rowLabelFallsBackForEmptyStringTitle`、`rowLabelFallsBackForWhitespaceOnlyTitle`、`emptyStringAndNilTitlesConverge`、`nonEmptyTitleIsPreserved` 锁定空标题回退文案的一致性。
- **ConversationStatsViewModel**（9 条）：由 `loadsDailySeries`、`scopesToCurrentProject`、`cleansUpOlderConversations`、`ignoresConcurrentCleanup`、`staleLoadDoesNotOverwritePostCleanupStats` 等用例锁定统计区间、清理边界与并发守卫。
- **ConversationStableOrder**（8 条）：由 `initialBaselineKeepsSnapshotOrder`、`existingItemsKeepRelativeOrderWhileUpdatingFields`、`newlyCreatedItemsInsertAtTopNewestFirst`、`nextPageItemsAreKnownAndNeverPromotedOnReload`、`deletedItemsDropOutWithoutMovingOthersAndScopeSwitchRebuildsBaseline`、`unseenOlderItemEnteringWindowAfterDeletionGoesToBottomNotTop` 等用例锁定「位置冻结、仅新建插入顶部、创建时间水位线区分旧历史项、翻页不顶置、切作用域重建基准」。
- **ConversationStopCapability**（6 条）：由 `canStopForRunningAndSuspended`、`cannotStopForTerminalStates`、`noAgentLoopMeansNoStop`、`stopCancelsTheGivenConversation`、`stopTargetsTheGivenConversation`、`noCapabilityMeansNotStoppable` 锁定会话行右键停止的可停止判定与目标会话接线；改动该模块时优先跑对应测试文件。
- **GetRecentConversationsTool**（5 条）：由 `emptyConversationListReturnsHelpfulStatus`、`recentConversationTableEscapesTitlesAndMarksCurrentProject`、`recentConversationTableEscapesProjectNamesAndKeepsFiveColumns`、`recentConversationLimitDefaultsAndClampsToOneThroughTwenty` 等用例锁定；改动该模块时优先跑对应测试文件。
- **RelativeTime**（4 条）：由 `relativeTimeFormatsPastMinutesHoursAndDays`、`relativeTimeTreatsRecentAndFutureDatesAsJustNow`、`conversationPageCursorKeepsItsTimestampAndIdentifier` 等用例锁定；改动该模块时优先跑对应测试文件。
- **PluginLocalizationIntegrity**（5 条）：由 `userFacingKeysAreFullyLocalized`、`pinnedTranslationsMatchCatalog`、`everyCatalogEntryCoversRequiredLanguages`、`placeholdersAreConsistentAcrossLanguages`、`compiledBundlesContainPinnedStrings` 锁定上屏文案进入目录与编译产物，硬编码中文不得回潮（**#1299**）。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | ConversationAttentionStore | attentionStorePublishesOnlyStateChanges | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `attentionStorePublishesOnlyStateChanges` |
| 2 | ConversationAttentionStore | attentionIsTrackedIndependentlyForEachConversation | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `attentionIsTrackedIndependentlyForEachConversation` |
| 3 | ConversationListContext | contextPublishesSelectionChangesOnceAndConversationRefreshes | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `contextPublishesSelectionChangesOnceAndConversationRefreshes` |
| 4 | ConversationListContext | contextTracksTheCurrentProjectNameAndPath | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `contextTracksTheCurrentProjectNameAndPath` |
| 5 | ConversationListContext | contextObserverRefreshesForStructureAndStateButIgnoresVerbosity | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `contextObserverRefreshesForStructureAndStateButIgnoresVerbosity` |
| 6 | ConversationListPlugin | pluginBootRegistersToolbarToolAndDynamicRailTabsThenShutsThemDown | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `pluginBootRegistersToolbarToolAndDynamicRailTabsThenShutsThemDown` |
| 7 | ConversationListPlugin | pluginDoesNotPartiallyBootWithoutRequiredProviders | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `pluginDoesNotPartiallyBootWithoutRequiredProviders` |
| 8 | ConversationListPlugin | pluginMarksFinishedTurnsReadOrNeedsAttentionBasedOnSelection | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `pluginMarksFinishedTurnsReadOrNeedsAttentionBasedOnSelection` |
| 9 | ConversationListToolbarViewModel | toolbarRefreshesConversationPresenceAndObservesChatVisibility | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolbarRefreshesConversationPresenceAndObservesChatVisibility` |
| 10 | ConversationListToolbarViewModel | toolbarShowsCurrentProjectScopeOnlyWhenItHasConversationsAndOthersExist | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolbarShowsCurrentProjectScopeOnlyWhenItHasConversationsAndOthersExist` |
| 11 | ConversationListViewModel | initialLoadAndHeaderReflectConversationAndProjectState | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `initialLoadAndHeaderReflectConversationAndProjectState` |
| 12 | ConversationListViewModel | currentProjectScopeFiltersReloadAndUpdatesProjectTitle | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `currentProjectScopeFiltersReloadAndUpdatesProjectTitle` |
| 13 | ConversationListViewModel | nextPageAppendsOnlyTheRemainingConversations | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nextPageAppendsOnlyTheRemainingConversations` |
| 14 | ConversationListViewModel | selectionClearsAttentionAndDeleteUsesConversationProvider | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `selectionClearsAttentionAndDeleteUsesConversationProvider` |
| 15 | ConversationListViewModel | automationLevelChangeUpdatesOnlyTheAffectedConversationRow | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `automationLevelChangeUpdatesOnlyTheAffectedConversationRow` |
| 16 | ConversationRailTabController | railTabsFollowConversationAndCurrentProjectAvailability | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `railTabsFollowConversationAndCurrentProjectAvailability` |
| 17 | ConversationRailTabController | stoppingRailControllerCancelsRefreshSubscriptions | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `stoppingRailControllerCancelsRefreshSubscriptions` |
| 18 | ConversationStableOrder | initialBaselineKeepsSnapshotOrder | — | 首次 mergeReload | 顺序与 snapshot 一致 | P1 | ✅ 已覆盖 | `initialBaselineKeepsSnapshotOrder` |
| 19 | ConversationStableOrder | existingItemsKeepRelativeOrderWhileUpdatingFields | 快照顺序因新消息颠倒且标题变更 | mergeReload | ID 相对顺序不变，标题与 lastMessageAt 更新 | P0 | ✅ 已覆盖 | `existingItemsKeepRelativeOrderWhileUpdatingFields` |
| 20 | ConversationStableOrder | newlyCreatedItemsInsertAtTopNewestFirst | 已有列表后新建 D、再新建 E | mergeReload | D、E 依次插到最前，原有相对顺序不变 | P0 | ✅ 已覆盖 | `newlyCreatedItemsInsertAtTopNewestFirst` |
| 21 | ConversationStableOrder | nextPageItemsAreKnownAndNeverPromotedOnReload | 翻页追加第二页后第二页成员 lastMessageAt 变最新 | mergeReload | 翻页成员保持原位不被顶到第一 | P0 | ✅ 已覆盖 | `nextPageItemsAreKnownAndNeverPromotedOnReload` |
| 22 | ConversationStableOrder | appendNextPageDeduplicatesAgainstCurrent | 新页含已显示项与重复项 | appendNextPage | 去重后按页顺序追加到底部 | P1 | ✅ 已覆盖 | `appendNextPageDeduplicatesAgainstCurrent` |
| 23 | ConversationStableOrder | deletedItemsDropOutWithoutMovingOthersAndScopeSwitchRebuildsBaseline | 删除一项后切换 scopePath | mergeReload | 删除不移位其余行；切作用域按 snapshot 重建基准 | P1 | ✅ 已覆盖 | `deletedItemsDropOutWithoutMovingOthersAndScopeSwitchRebuildsBaseline` |
| 24 | GetRecentConversationsTool | emptyConversationListReturnsHelpfulStatus | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `emptyConversationListReturnsHelpfulStatus` |
| 25 | GetRecentConversationsTool | recentConversationTableEscapesTitlesAndMarksCurrentProject | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `recentConversationTableEscapesTitlesAndMarksCurrentProject` |
| 26 | GetRecentConversationsTool | recentConversationLimitDefaultsAndClampsToOneThroughTwenty | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `recentConversationLimitDefaultsAndClampsToOneThroughTwenty` |
| 27 | GetRecentConversationsTool | recentConversationToolMetadataSupportsBothLanguages | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `recentConversationToolMetadataSupportsBothLanguages` |
| 28 | GetRecentConversationsTool | recentConversationTableEscapesProjectNamesAndKeepsFiveColumns | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `recentConversationTableEscapesProjectNamesAndKeepsFiveColumns` |
| 29 | RelativeTime | relativeTimeFormatsPastMinutesHoursAndDays | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `relativeTimeFormatsPastMinutesHoursAndDays` |
| 30 | RelativeTime | relativeTimeTreatsRecentAndFutureDatesAsJustNow | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `relativeTimeTreatsRecentAndFutureDatesAsJustNow` |
| 31 | RelativeTime | conversationPageCursorKeepsItsTimestampAndIdentifier | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `conversationPageCursorKeepsItsTimestampAndIdentifier` |
| 32 | ConversationList | 切项目后丢弃旧项目的 reload 快照 | 项目 One 的分页延迟 400ms | reload 期间切到项目 Two | 列表不出现 One 的会话，最终为 Two 的会话 | P1 | ✅ 已覆盖 | `reloadDiscardsSnapshotFromPreviousProject` |
| 33 | ConversationList | 切项目后旧翻页结果不追加到新列表 | 项目 One 有 60 条会话，翻页延迟 400ms | 翻页途中切到 Two 并刷新 | 列表只剩 Two 的会话 | P1 | ✅ 已覆盖 | `loadNextPageDoesNotAppendStalePageAfterProjectSwitch` |
| 34 | ConversationListViewModel | 条数按作用域统计并随会话增删刷新 | 项目 One、Two 各一条会话，挂上下文观察器 | 分别用 `.all` 与 `.currentProject` 加载，再新建一条 Two 会话 | 全库条数为 2，当前项目为 1，新建后当前项目变为 2 | P1 | ✅ 已覆盖 | `conversationCountReflectsScopeAndUpdatesOnChange` |
| 35 | ConversationRailTabController | 每次 reconcile 都把 Rail 可见性写回宿主 | 宿主初始可见性被 Chat 写成 true，且当前无会话 | 启动控制器 → 新建会话 → 删除最后一条会话 | 无 tab 时写回 false，有 tab 时写回 true，清空后回落 false | P1 | ✅ 已覆盖 | `railVisibilityIsWrittenBackToHostOnEveryReconcile` |
| 36 | ConversationRowAccessibility | 行朗读文案始终以标题开头 | 会话带标题、提供方与模型 | 调用 `rowLabel(for:)` | 文案以标题开头，稳定标识符为 `lumi.conversation-list*` | P1 | ✅ 已覆盖 | `rowAccessibilityLabelAlwaysStartsWithTitle` |
| 37 | ConversationRowAccessibility | 行朗读文案包含自动化等级 | 遍历全部 `AutomationLevel` | 调用 `rowLabel(for:)` | 每个等级对应的文案都包含其等级描述 | P1 | ✅ 已覆盖 | `rowAccessibilityLabelIncludesAutomationLevel` |
| 38 | ConversationRowAccessibility | 标题缺失时行文案回退到占位文案 | 会话无标题、无自动化等级 | 调用 `rowLabel(for:)` | 返回非空占位文案，不出现空串 | P2 | ✅ 已覆盖 | `rowAccessibilityLabelFallsBackWhenTitleMissing` |
| 39 | ConversationRowAccessibility | 空提供方与空模型不进入行文案 | 提供方与模型均为空串 | 调用 `rowLabel(for:)` | 文案不包含空段或多余分隔符 | P2 | ✅ 已覆盖 | `rowAccessibilityLabelSkipsEmptyProviderAndModel` |
| 40 | ConversationRowEmptyTitle | 空字符串标题回退为占位文案，不得返回空串 | 标题为 `""` | 调用 `rowLabel(for:)` | 返回占位文案 | P2 | ✅ 已覆盖 | `rowLabelFallsBackForEmptyStringTitle` |
| 41 | ConversationRowEmptyTitle | 纯空白标题回退为占位文案 | 标题为 `"   "` | 调用 `rowLabel(for:)` | 返回占位文案 | P2 | ✅ 已覆盖 | `rowLabelFallsBackForWhitespaceOnlyTitle` |
| 42 | ConversationRowEmptyTitle | 空串标题与 nil 标题回退到同一占位文案 | 一条空串标题、一条 nil 标题 | 分别调用 `rowLabel(for:)` | 两次结果完全相同 | P2 | ✅ 已覆盖 | `emptyStringAndNilTitlesConverge` |
| 43 | ConversationRowEmptyTitle | 有标题时保持原样 | 标题为普通文本 | 调用 `rowLabel(for:)` | 文案以原标题开头，不被替换 | P2 | ✅ 已覆盖 | `nonEmptyTitleIsPreserved` |
| 44 | ConversationStatsViewModel | 加载每日计数序列并暴露区间总数与峰值 | 存根返回多个日期点 | 调用加载 | `series` 与总数、峰值按存根数据填充 | P1 | ✅ 已覆盖 | `loadsDailySeries` |
| 45 | ConversationStatsViewModel | 统计作用域跟随当前项目 | 指定 projectPath | 加载统计 | 请求带上的项目路径与 ViewModel 一致 | P1 | ✅ 已覆盖 | `scopesToCurrentProject` |
| 46 | ConversationStatsViewModel | 清理按创建时间分界点执行并刷新序列 | 存根返回待删除 id 列表 | 调用清理 | 删除条数与分界点正确，序列重新加载 | P1 | ✅ 已覆盖 | `cleansUpOlderConversations` |
| 47 | ConversationStatsViewModel | 30 天窗口的分界点早于 7 天窗口 | — | 分别按 7 天与 30 天计算分界点 | 30 天分界点明显更早 | P1 | ✅ 已覆盖 | `thirtyDayWindowCutsOffEarlier` |
| 48 | ConversationStatsViewModel | 可清理数量由存储层查询给出 | 存根返回 12 | 加载统计 | `deletableCount` 为 12 | P1 | ✅ 已覆盖 | `reportsDeletableCount` |
| 49 | ConversationStatsViewModel | 加载时一并取回各窗口的待删除条数 | 存根返回 5 | 加载统计 | 7 天与 30 天窗口的待删除条数都被填充 | P1 | ✅ 已覆盖 | `loadsDeletableCountsForAllWindows` |
| 50 | ConversationStatsViewModel | 清理后刷新待删除条数 | 初始 9，清理后存根变为新值 | 调用清理 | 待删除条数更新为清理后的值 | P1 | ✅ 已覆盖 | `refreshesDeletableCountsAfterCleanup` |
| 51 | ConversationStatsViewModel | 清理期间重复触发只执行一次 | 清理过程被挂起 | 连续触发两次清理 | 存储层只收到一次清理调用 | P1 | ✅ 已覆盖 | `ignoresConcurrentCleanup` |
| 52 | ConversationAttentionScanner | 被挤出缓存的会话完成时仍产生完成边缘（**#993**） | 缓存为空，上一轮跟踪到 A 在运行，A 已结束 | 执行一轮扫描 | `finished` 含 A，`stillRunning` 为空 | P1 | ✅ 已覆盖 | `evictedConversationStillReportsCompletion` |
| 53 | ConversationAttentionScanner | 被挤出缓存但仍在运行的会话必须继续被跟踪（**#993**） | 缓存为空，上一轮跟踪到 A 在运行，A 仍在运行 | 执行一轮扫描 | `stillRunning` 含 A，`finished` 为空 | P0 | ✅ 已覆盖 | `evictedRunningConversationStaysTracked` |
| 54 | ConversationAttentionScanner | 从未观测为运行的会话结束时不得生成未读提示 | 缓存含 A，跟踪表为空，A 已结束 | 执行一轮扫描 | `finished` 与 `stillRunning` 均为空 | P0 | ✅ 已覆盖 | `neverRunningConversationDoesNotFinish` |
| 55 | ConversationAttentionScanner | 缓存内的会话完成后停止跟踪 | 缓存与跟踪表均含 A，A 已结束 | 执行一轮扫描 | `finished` 含 A，`stillRunning` 为空 | P1 | ✅ 已覆盖 | `cachedConversationFinishesOnce` |
| 56 | ConversationListPlugin | 会话删除后必须停止跟踪并清掉残留未读提示 | 已存在未读提示 | 删除会话 | `needsAttention` 变为 false | P0 | ✅ 已覆盖 | `pluginStopsTrackingAndClearsAttentionWhenConversationIsDeleted` |
| 57 | GetRecentConversationsTool | 标题中的反斜杠加管道符仍留在单个单元格（**#994**） | 标题为字面 `A\|B` | 执行工具并解析数据行 | 输出 `A\\\|B`，数据行未转义管道符恰为 6 个 | P1 | ✅ 已覆盖 | `recentConversationTitleWithBackslashAndPipeStaysInSingleCell` |
| 58 | ConversationListToolbarViewModel | 单项目加无项目会话时仍显示当前项目筛选（**#931**） | 未打开项目时创建会话 G，打开唯一项目 P 并创建会话 C | 刷新分段可见性 | 两个范围条数不同，`showsCurrentProjectScope` 为 true 且可选中当前项目 | P1 | ✅ 已覆盖 | `toolbarShowsCurrentProjectScopeWhenOnlyProjectlessConversationsDiffer` |
| 59 | ConversationRailTabController | 单项目加无项目会话时仍注册项目标签（**#931**） | 未打开项目时创建会话 G，打开唯一项目 P 并创建会话 C | 启动控制器 | 「项目」标签出现，且项目列表只包含 C | P1 | ✅ 已覆盖 | `railProjectTabAppearsWhenOnlyProjectlessConversationsDiffer` |
| 60 | ConversationListViewModel | 刷新读取失败保留已知良好列表与分页（**#932**） | 已加载 40 条，下一次分页读取抛错 | 触发 reload 与 loadNextPage，随后恢复存储再翻页 | 列表与游标不变、hasLoadError 为 true、hasMore 仍为 true；恢复后追加到 60 条 | P0 | ✅ 已覆盖 | `reloadFailurePreservesConversationsAndPagination` |
| 61 | ConversationListViewModel | 首次加载失败后视图重现仍可重试（**#932**） | 首次分页读取抛错 | 再次调用 loadInitialIfNeeded | 仍为空列表且 hasLoadError；恢复后成功加载并清除错误 | P1 | ✅ 已覆盖 | `initialLoadFailureRemainsRetryable` |
| 62 | ConversationListViewModel | 刷新与下一页交错时不删除已追加页面（**#933**） | 已加载 40 条，下一页 100ms 返回、刷新首屏 400ms 返回 | 分页完成后改标题并等待刷新发布 | 列表保留 80 条、hasMore 仍为 true，随后可加载到 100 条 | P0 | ✅ 已覆盖 | `reloadKeepsPagesAppendedWhileItRuns` |
| 63 | ConversationRailTabController | Chat 侧栏标签标题走本地化，tooltip 不再硬编码中文（**#923**） | 同时存在 Chats 与项目标签 | 启动控制器并注入标题解析器 | 两个标签标题均来自解析器，而非中文字面量 | P1 | ✅ 已覆盖 | `railTabTitlesUsePluginLocalization` |
| 64 | ConversationRailTabController | 标签标题依赖的 Chats/Projects key 具备多语言翻译（**#923**） | 插件编译后的字符串表 | 读取各语言 Localizable.strings | 英文为 Chats/Projects，简中为 对话/项目，繁中为 專案 | P1 | ✅ 已覆盖 | `railTabTitleKeysHaveTranslations` |
| 65 | ConversationListViewModel | 切到条数更多的新项目后 reload 保持 hasMore 打开（**#896**） | 项目 A 已加载全部 41 条，项目 B 有 81 条 | 切到 B 并 reload，随后 loadNextPage | reload 后显示 80 条且 hasMore 为 true，翻页后补齐 81 条并关闭 hasMore | P1 | ✅ 已覆盖 | `projectSwitchReloadKeepsPagingUntilNewProjectIsExhausted` |
| 66 | PluginLocalizationIntegrity | #1299 的全部上屏文案都有 4 种规范语言翻译（**#1299**） | 插件 xcstrings 目录 | 读目录逐条检查 9 个上屏 key | 均覆盖 en/zh-Hans/zh-HK/zh-TW | P1 | ✅ 已覆盖 | `userFacingKeysAreFullyLocalized` |
| 67 | PluginLocalizationIntegrity | 英文原文与简体中文译文与约定文案一致（**#1299**） | 插件 xcstrings 目录 | 逐条核对 8 个 key 的 en 与 zh-Hans | en 为 key 本身，zh-Hans 为约定译文 | P1 | ✅ 已覆盖 | `pinnedTranslationsMatchCatalog` |
| 68 | PluginLocalizationIntegrity | 所有已登记条目都含 4 种规范语言 | 插件 xcstrings 目录 | 遍历全部条目 | 无缺失语言 | P1 | ✅ 已覆盖 | `everyCatalogEntryCoversRequiredLanguages` |
| 69 | PluginLocalizationIntegrity | 带占位符的文案四种语言占位符一致 | 插件 xcstrings 目录 | 统计各语言占位符数量并与 en 对比 | 数量一致 | P1 | ✅ 已覆盖 | `placeholdersAreConsistentAcrossLanguages` |
| 70 | PluginLocalizationIntegrity | 编译产物各语言都含 #1299 文案（**#1299**） | 编译后的 .lproj 字符串表 | 读取 en/zh-Hans/zh-Hant 字符串表 | 8 个 key 均在且译文正确 | P1 | ✅ 已覆盖 | `compiledBundlesContainPinnedStrings` |
| 71 | ConversationListViewModel | 同条数 reload 替换首屏后旧翻页不得追加（**#1168**） | 已加载 40 条，下一页延迟 300ms 返回 | 翻页途中新增会话并 reload，等待旧页返回 | 列表保持 40 条且首条为新会话，hasMore 仍为 true | P0 | ✅ 已覆盖 | `sameCountReloadInvalidatesStaleNextPage` |
| 72 | ConversationStopCapability | running 与 suspended 都判定为可停止 | 存根 AgentLoop 可设置回合状态 | 分别置为 running 与 suspended 后查询 canStop | 两种状态均返回 true | P1 | ✅ 已覆盖 | `canStopForRunningAndSuspended` |
| 73 | ConversationStopCapability | 其余回合状态都判定为不可停止 | 遍历 idle/completed/failed/cancelled | 逐状态查询 canStop | 均返回 false | P1 | ✅ 已覆盖 | `cannotStopForTerminalStates` |
| 74 | ConversationStopCapability | 缺少 AgentLoop 时不可停止且停止是安全空操作 | 适配器注入 nil AgentLoop | 查询 canStop 并调用 stop | canStop 为 false，stop 不崩溃 | P1 | ✅ 已覆盖 | `noAgentLoopMeansNoStop` |
| 75 | ConversationStopCapability | 停止动作只取消指定会话的回合 | 目标会话 running，另有其它会话 | 调用 stop(conversationID:) | 只有目标会话被取消 | P1 | ✅ 已覆盖 | `stopCancelsTheGivenConversation` |
| 76 | ConversationStopCapability | ViewModel 停止的是被操作会话而非选中会话 | 选中 Selected、目标 Target 在运行 | 查询 canStop 并调用 stopConversation | 仅 Target 可停止且仅 Target 被取消 | P1 | ✅ 已覆盖 | `stopTargetsTheGivenConversation` |
| 77 | ConversationStopCapability | 未接入停止能力时不误报可停止 | 上下文无 AgentLoop 与停止能力 | 查询 canStopConversation | 返回 false | P1 | ✅ 已覆盖 | `noCapabilityMeansNotStoppable` |
| 78 | ConversationStatsViewModel | 清理后晚到的初始加载不得覆盖新统计（**#1169**） | 初始序列查询被门闩挂起，清理已完成并发布了新序列与计数 | 释放门闩让旧加载返回 | 图表与待删除条数保持清理后的值，isLoading 回落 | P0 | ✅ 已覆盖 | `staleLoadDoesNotOverwritePostCleanupStats` |
| 79 | ConversationRailTabController | 被取消的旧刷新不得移除新注册的标签（**#1170**） | 首次刷新的全库计数被门闩挂起（快照 0） | 创建首条会话让新刷新注册 Chats 标签，再释放旧刷新 | Chats 标签保持注册 | P0 | ✅ 已覆盖 | `cancelledRefreshDoesNotRemoveNewerRailTabs` |
| 80 | ConversationListViewModel | 运行时状态更新只刷新可见行，不得重读分页摘要（**#1258**） | 已加载两条会话，挂状态提供者与上下文观察器 | 发射 `.updated(id)` 状态事件 | 分页请求数不变、摘要列表数据不变，仅发布一次行刷新 | P0 | ✅ 已覆盖 | `stateUpdateRefreshesVisibleRowWithoutReloadingSummaries` |
| 81 | ConversationListViewModel | 隐藏/未初始化列表面不得因状态事件启动加载（**#1258**） | 从未加载的隐藏 ViewModel，挂状态提供者与观察器 | 发射 `.updated(id)` 并等待 100ms | 分页请求数保持 0，不发布任何刷新 | P0 | ✅ 已覆盖 | `stateUpdateDoesNotStartLoadForUninitializedSurface` |
| 82 | ConversationListViewModel | 选中与收到新消息都不改变已显示行位置，不受时间窗口限制 | Viewed(lastMessageAt 较旧) 与 Active 两行已加载 | selectConversation(Viewed)，再让 Older 收到新消息后 reload | 两行顺序始终 [newer, older]，Older 行字段更新 | P0 | ✅ 已覆盖 | `receivingMessagesAndSelectingDoNotReorderVisibleConversations` |
| 83 | ConversationListViewModel | 第 4 个新建对话插到第一，其余相对顺序锁定，直到第 5 个新建 | A/B/C 已加载 | 插入 D 后 reload，再让 C 收到新消息 reload，再插入 E 后 reload | [D,A,B,C] → C 活跃不变 → [E,D,A,B,C] | P0 | ✅ 已覆盖 | `newConversationInsertsAtTopWithoutMovingExistingConversations` |
| 84 | ConversationListViewModel | 翻页加载的旧对话收到新消息不被顶到第一 | 45 条对话先加载 40 再翻页加载 5 | 让第 45 条 lastMessageAt 变最新后 reload | 列表顺序与翻页后完全一致，行字段更新 | P0 | ✅ 已覆盖 | `loadedNextPageItemsAreNotPromotedOnLaterReload` |
| 85 | RelativeTime | 相对时间必须由注入的 now 驱动，列表 tick 才能让文本空闲时前进（**回归 #638**） | 基准时刻固定为 epoch | 以注入 now 分别偏移 0/5m/2h/3d/未来 | 各偏移得到对应文案，忽略注入 now 则转红 | P1 | ✅ 已覆盖 | `relativeTimeIsDrivenByTheInjectedNow` |
| 86 | ConversationListViewModel | 外部入口选中会话同步时必须清掉关注点（**回归 #637**） | A 已标记 needsAttention | 直接调管理器 `selectConversation(A)`（非列表行点击） | 关注点被清掉、选中态同步为 A；移除 markRead 同步则转红 | P0 | ✅ 已覆盖 | `externalSelectionChangeMarksConversationAsRead` |
| 87 | ConversationListPlugin | 生命周期短于轮询间隔的回合也必须产生关注标记（**回归 #538**） | 插件 onReady 后未等轮询扫描 | 只发 AgentLoop `.started`/`.completed` 事件（不触碰轮询用的 runningIDs） | 后台会话立即标记 needsAttention；选中会话终态事件标记已读；移除事件观察者注册则转红 | P0 | ✅ 已覆盖 | `pluginMarksAttentionForShortTurnsFinishedBetweenPollsViaLoopEvents` |
| 88 | ConversationList | currentProjectScopeAutoReloadShowsNewProjectConversations | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `currentProjectScopeAutoReloadShowsNewProjectConversations` |
| 89 | ConversationList | currentProjectScopeAutoReloadsOnProjectSwitch | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `currentProjectScopeAutoReloadsOnProjectSwitch` |
| 90 | ConversationStableOrder | 删除后新进入首屏窗口的旧历史项排到底部不顶第一 | 40 条首屏已加载，删除中间一项后第 41 位旧项进入快照 | mergeReload | 已删项移除、其余相对顺序不变，旧历史项在末尾 | P1 | ✅ 已覆盖 | `unseenOlderItemEnteringWindowAfterDeletionGoesToBottomNotTop` |
| 91 | ConversationStableOrder | 新建项插顶而未见的更早创建项留底 | 已有 A、B 两行已加载 | 同次快照含新项与创建时间早于水位线的未见项 | [新项, A, B, 更早未见项] | P1 | ✅ 已覆盖 | `newItemInsertsAtTopWhileUnseenOlderItemStaysAtBottom` |
| 92 | ConversationListViewModel | 删除会话只移除该行，其余相对位置不变且不得残留幽灵行 | A/B/C 已加载且 B 收到新消息不浮动 | 从管理器移除 A 后 reload | 列表变为 [B, C] | P0 | ✅ 已覆盖 | `deletingConversationRemovesRowWithoutMovingOthers` |
| 93 | ConversationListViewModel | 新建项挤出首屏底部行后翻页不得丢失或重复 | 45 条对话首屏 40 条，新建 1 条把第 40 条挤出首屏 | reload 后再 loadNextPage | 首屏为 [新项 + 前 39 条]，翻页后共 46 条且无重复、含被挤出项 | P0 | ✅ 已覆盖 | `pushedOutBottomRowLoadsOnNextPageWithoutLossOrDuplication` |
| 94 | ConversationListFooterMode | 分页页脚只在真正翻页时转圈，空闲用触发器、失败给重试入口 | 任意 hasMore/isLoadingMore/hasLoadError 组合 | 调用 mode 纯函数 | 仅 isLoadingMore 时返回 loading，失败且 hasMore 返回 retry | P1 | ✅ 已覆盖 | `footerModeNeverShowsSpinnerWhenIdleOrFailed` |
| 95 | ConversationListFooterMode | 翻页失败后页脚状态与真实加载/重试状态机一致 | 45 条会话首屏 40 条，注入分页读取失败 | loadNextPage 失败后清除故障再重试 | 失败时映射 retry 而非转圈，恢复后 45 条全加载且 hasMore 关闭 | P1 | ✅ 已覆盖 | `footerModeTracksRealLoadNextPageFailureAndRetry` |
| 96 | ConversationListViewModel | 连续结构变更突发不得背靠背全量重读列表 | 首屏 5 条已加载，节流窗口 0.25s | 同步连发 30 次 conversationsChanged，随后改标题 | 窗口内合并为少量分页请求且首刷不吞，孤立改标题及时反映 | P0 | ✅ 已覆盖 | `eventReloadBurstCoalescesIntoFewReloadsInsteadOfOnePerEvent` |
| 97 | ConversationListViewModel | 列表取消订阅后挂起的尾刷不得再发起分页读取 | 首刷完成且进入节流窗口，排入尾刷任务 | 立即调用 cancel 并等待超过节流窗口 | 分页请求计数保持不变，无残留尾刷执行 | P0 | ✅ 已覆盖 | `cancelStopsPendingTrailingReload` |

> 说明：全部 **97 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。
>
> 变异验证（#637）：移除 `.selectedConversationChanged` 分支里的 `attentionStore.markRead` → `externalSelectionChangeMarksConversationAsRead` 转红（外部选中后绿点残留），列表行点击的 markRead 既有用例仍绿。变异确认转红后还原，最终 81 条全绿。
> 变异验证（#538）：把 `agentLoopObserver` 注册改成 nil（不订阅 AgentLoop 事件）→ `pluginMarksAttentionForShortTurnsFinishedBetweenPollsViaLoopEvents` 转红（两次轮询之间完成的短回合不再产生关注标记），轮询路径既有用例仍绿。变异确认转红后还原，最终 82 条全绿。

> 变异验证（稳定顺序）：① `mergeReload` 直接返回 `snapshot`（不冻结位置）→ `receivingMessagesAndSelectingDoNotReorderVisibleConversations` 等 3 条转红；② `appendNextPage` 误用历史 `knownIDs` 去重而非当前显示列表 → `pushedOutBottomRowLoadsOnNextPageWithoutLossOrDuplication` 转红（被挤出首屏的行翻页丢失，46 变 45）；③ 去掉 `createdAtWatermark` 判断把所有未见项当新建 → `unseenOlderItemEnteringWindowAfterDeletionGoesToBottomNotTop`、`newItemInsertsAtTopWhileUnseenOlderItemStaysAtBottom` 转红；④ `appendNextPage` 不登记 `knownIDs` → `nextPageItemsAreKnownAndNeverPromotedOnReload`、`loadedNextPageItemsAreNotPromotedOnLaterReload` 转红。四处变异确认转红后均已还原，最终 93 条全绿。

## 覆盖率统计

- P0: 已覆盖 22 / 22
- P1: 已覆盖 64 / 64
- P2: 已覆盖 11 / 11
- **合计: 97 / 97**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 核心位置/数据安全与失效类行为（20 条）
- **P1**: 其余功能性用例（64 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（11 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 97 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginConversationList
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
