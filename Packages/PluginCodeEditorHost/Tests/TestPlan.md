# TestPlan — PluginCodeEditorHost

## 包概述

PluginCodeEditorHost 的实现包，包含 14 个主要类型；当前测试覆盖 261 条用例。

平台: macOS 14+, iOS 17+
测试文件: 29 个，用例总数: 262

核心组件（源码目录）:
- `Editor/`
- `Facade/`
- `Host/`
- `Kernel/`
- `LSP/`
- `Proto/`
- `Registries/`
- `Store/`
- `Utilities/`
- `V2/`
- `Workbench/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `EditorHostEnvironment`
- `EditorService`
- `EditorServiceLocalization`
- `LumiEditorServicing`
- `DocumentHighlightCoordinator`
- `DocumentHighlightPrewarmScheduler`
- `EditorCoordinator`
- `EditorFileTreeHighlightResolver`
- `EditorInputRouter`
- `EditorJumpToDefinitionDelegate`
- `ScrollCoordinator`
- `SourceEditorAdapter`
- `TextViewBridge`
- `EditorCommandService`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **DocumentHighlightCoordinator**（1 条）：由 `testActivateRestoresCachedSnapshotToTextStorage` 等用例锁定；改动该模块时优先跑对应测试文件。
- **DocumentHighlightPrewarmScheduler**（2 条）：由 `testOpenTabsAreAllScheduledIncludingInactiveOnes`、`testCloseTabDoesNotCrashScheduler` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorBuffer**（5 条）：由 `testReplaceTextUpdatesSnapshotAndVersion`、`testApplyTransactionReplacesMultipleRangesFromBackToFront`、`testApplyTransactionPreservesProvidedSelections` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorCallHierarchyItem**（2 条）：由 `testFileBadgeAcceptsUnescapedFileURL`、`testFileBadgeFallsBackForNonFileURI` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorConfigStore**（2 条）：由 `testSettingsDirectoryDoesNotDuplicateStorageDirectoryForDefaultRoot`、`testSettingsDirectoryUsesHostPersistenceRootWhenProvided` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorContributionRegistry**（7 条）：由 `installAndWithdraw`、`contextMenuContributionInstallAndWithdraw`、`replaceSwapsAtomically` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorDirtyBodyRetention**（5 条）：由 `testSwitchingBackRestoresUnsavedBody`、`testSavingClearsDirtyBodyAndSwitchBackLoadsDisk`、`testGoBackRestoresUnsavedBody` 等用例锁定 Auto Save 关闭时切换文件的未保存正文保留（**回归 #396**：脏正文随会话同步落快照、加载时优先于磁盘内容、持久化基线保持磁盘内容、与磁盘一致的快照判干净）；改动会话同步或 loadFile 时优先跑对应测试文件。
- **EditorDocumentReloadRevert**（8 条）：由 `testRevertDiscardsUnsavedEditsAndClearsDirtySnapshot`、`testReloadAppliesExternalDiskChangeOverDirtyBuffer`、`testForcedReloadInFlightDoesNotPolluteSwitchedTab` 等用例锁定 V2 reload/revert 的强制重读语义（**回归 #589**：同一 URL 也必须替换 buffer、清脏标记与会话脏正文快照、清除过期外部冲突提示、等待加载完成、非活动/未知文档抛契约错误、在途强制重读不得污染切换后的标签）；改动 loadFile 或 V2 文档能力时优先跑对应测试文件。
- **EditorSessionCloseRestoration**（10 条）：由 `testClosingActiveSessionRestoresReplacementTab`、`testClosingBackgroundSessionKeepsActiveBuffer`、`testCloseOthersRestoresKeptTabWhenActiveIsClosed`、`testCloseDuringInFlightLoadDoesNotResurrectClosedDocument` 等用例锁定关闭路径的替补恢复（**回归 #588**）：`closeSession`/`closeOtherSessions`/`closeTabsToLeft`/`closeTabsToRight` 在活跃 Session 被关掉后必须加载并恢复 store 选出的替补（含其未保存正文，#396），无替补时清空编辑器；活跃 Session 未变（关闭后台 Tab、保留 Tab 已活跃）时不得触发任何加载或覆盖正在编辑的正文；V2 契约 `close`/`closeOthers`/`closeToLeft`/`closeToRight` 必须等待恢复加载收尾后再返回；在途加载期间关闭该 Tab 时，晚到的加载结果不得写回 buffer（#206 代次守卫）。改动 `EditorSessionService` 关闭路径或 `EditorSessionStore.close*` 时优先跑对应测试文件。
- **EditorExtensionRegistry**（2 条）：由 `testHighlightProvidersCachesResultsPerLanguage`、`testRegisterHighlightContributorViaKernelBridge` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorExternalReloadIdentity**（2 条）：由 `externalReloadDiscardedAfterTabSwitch`、`externalReloadAppliedWhenStillSameFile` 锁定外部重读续体的当前标签复核；改动该模块时优先跑对应测试文件。
- **EditorFindMatchPerformance**（11 条）：由 `plainTextMatchesUnchanged`、`wholeWordMatchesUnchanged`、`regexMatchesUnchanged` 等用例锁定查找匹配性能修复不改变结果；改动该模块时优先跑对应测试文件。
- **EditorFindReplaceController**（9 条）：由 `testMatchesPlainTextCaseInsensitive`、`testMatchesWholeWordSkipsSubstrings`、`testMatchesInSelectionOnlyUsesNonEmptySelections` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorJumpToDefinitionDelegate**（14 条）：由 `testSubstringIfValidReturnsTextForValidRange`、`testSubstringIfValidRejectsStaleRanges`、`testLSPFileURLAcceptsUnescapedFileURL` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorKernelPureLogic**（69 条）：由 `testEditorMinimapPolicyVisibleStateUsesUserPreference`、`testEditorMinimapPolicyLargeFileStateIsGated`、`testEditorPeekModeTitlesRemainStable` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorKeybindingStore**（4 条）：由 `testBindingsFileUsesDefaultRootWithoutForceUnwrappingApplicationSupport`、`testBindingsFileUsesHostPersistenceRootWhenProvided`、`testCorruptBindingsFileIsQuarantinedAndRecovered` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorOpenItemCommand**（1 条）：由 `testCallHierarchyItemCommandAcceptsUnescapedFileURL` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorProjectContextLSPRefresh**（24 条）：由 `testBuildServerPathChangeRequiresServerRestart`、`testLegacyReuseLogicIgnoredBuildServerPathChange`、`testBuildServerKindExtractsInitializationOption` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorProvidingV2AdapterCapability**（24 条）：由 `testOpenDocumentLoadsContentAndActivatesSession`、`testAcceptReplacementHunkPreservesFollowingNewline`、`testAcceptPureAdditionInsertsAtActualPosition` 等用例锁定文档打开与 diff 逐块接受（替换补回末行换行、纯新增跳过前导上下文）；改动该模块时优先跑对应测试文件。
- **EditorSelectionSet**（11 条）：由 `testInitialSelection`、`testEmptySelectionsFallbackToInitial`、`testMultipleSelectionsAreSortedByLocation` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorServiceFacade**（14 条）：由 `testOpenFileSessionOnlySignalsPendingContentLoadForActiveSession`、`testOpenFileCreatesAndActivatesSession`、`testOpenFileReusesExistingSessionForSameURL` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorNavigationHistory**（2 条）：由 `testRemoveDropsEveryEntryForClosedSession`、`testRemoveFallsBackToNearestEntryWhenCurrentSessionClosed` 锁定关闭标签后历史清理与索引维护；改动导航历史时优先跑对应测试文件。
- **EditorStateTheme**（2 条）：由 `testThemeObserverCancellationStopsCallbacks`、`testSameThemeNotificationRefreshesThemeAfterContributorRegistration` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorSyntaxThemeResolver**（2 条）：由 `testResolveUsesRegisteredContributorPalette`、`testRegisterOrReplaceThemeContributorOverridesFallback` 等用例锁定；改动该模块时优先跑对应测试文件。
- **EditorTotalLineCount**（4 条）：由 `totalLineCountAfterReplacement`、`totalLineCountAfterNativeEdit`、`totalLineCountAlwaysMatchesDocument` 锁定总行数增量维护；改动该模块时优先跑对应测试文件。
- **EditorViewportRuntime**（14 条）：由 `testViewportRenderControllerComputesBufferedRenderRange`、`testViewportRenderControllerClampsAtDocumentBounds`、`testViewportRenderControllerDebounceDecisionTracksScrollDelta` 等用例锁定；改动该模块时优先跑对应测试文件。
- **LSPCoordinatorJumpToDefinition**（3 条）：由 `testRequestDefinitionReturnsNilBeforeDocumentOpen`、`testRequestDefinitionForwardsURIToServiceLayer`、`testRequestDefinitionWaitsForInFlightOpenTask` 等用例锁定；改动该模块时优先跑对应测试文件。
- **CodeEditorHostSuperPlugin**（2 条）：由 `registersEditorServices`、`removesEditorServices` 等用例锁定；改动该模块时优先跑对应测试文件。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | DocumentHighlightCoordinator | testActivateRestoresCachedSnapshotToTextStorage | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testActivateRestoresCachedSnapshotToTextStorage` |
| 2 | DocumentHighlightPrewarmScheduler | testOpenTabsAreAllScheduledIncludingInactiveOnes | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenTabsAreAllScheduledIncludingInactiveOnes` |
| 3 | DocumentHighlightPrewarmScheduler | testCloseTabDoesNotCrashScheduler | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testCloseTabDoesNotCrashScheduler` |
| 4 | EditorBuffer | testReplaceTextUpdatesSnapshotAndVersion | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testReplaceTextUpdatesSnapshotAndVersion` |
| 5 | EditorBuffer | testApplyTransactionReplacesMultipleRangesFromBackToFront | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testApplyTransactionReplacesMultipleRangesFromBackToFront` |
| 6 | EditorBuffer | testApplyTransactionPreservesProvidedSelections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testApplyTransactionPreservesProvidedSelections` |
| 7 | EditorBuffer | testApplyTransactionReturnsNilForInvalidRange | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testApplyTransactionReturnsNilForInvalidRange` |
| 8 | EditorBuffer | testApplyEmptyTransactionPreservesSnapshotButPassesSelectionsThrough | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testApplyEmptyTransactionPreservesSnapshotButPassesSelectionsThrough` |
| 9 | EditorCallHierarchyItem | testFileBadgeAcceptsUnescapedFileURL | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testFileBadgeAcceptsUnescapedFileURL` |
| 10 | EditorCallHierarchyItem | testFileBadgeFallsBackForNonFileURI | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testFileBadgeFallsBackForNonFileURI` |
| 11 | EditorConfigStore | testSettingsDirectoryDoesNotDuplicateStorageDirectoryForDefaultRoot | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testSettingsDirectoryDoesNotDuplicateStorageDirectoryForDefaultRoot` |
| 12 | EditorConfigStore | testSettingsDirectoryUsesHostPersistenceRootWhenProvided | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSettingsDirectoryUsesHostPersistenceRootWhenProvided` |
| 13 | EditorContributionRegistry | 安装后语言与 grammar 生效，撤回后完全移除 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `installAndWithdraw` |
| 14 | EditorContributionRegistry | 右键菜单贡献经 Provider 契约安装，并随插件撤回 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `contextMenuContributionInstallAndWithdraw` |
| 15 | EditorContributionRegistry | 替换 Bundle：旧语言撤回、新语言生效（原子 swap generation） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `replaceSwapsAtomically` |
| 16 | EditorContributionRegistry | 校验失败不改现有状态（pluginID 伪造 / 版本不兼容 / 重复 id） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `validationFailureKeepsState` |
| 17 | EditorContributionRegistry | availability：语法能力按语言/grammar 判定，其余 Feature 如实 noProvider | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `availabilityResolution` |
| 18 | EditorContributionRegistry | 撤回 Bundle 后贡献与 installedPlugins 同步清除 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `withdrawRemovesContributionsAndSyncsInstalledPlugins` |
| 19 | EditorContributionRegistry | Provider 经宿主桥安装为 SuperEditor 贡献者，撤回后移除 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `featureProviderBridgeInstallsAndWithdraws` |
| 20 | EditorExtensionRegistry | testHighlightProvidersCachesResultsPerLanguage | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testHighlightProvidersCachesResultsPerLanguage` |
| 21 | EditorExtensionRegistry | testRegisterHighlightContributorViaKernelBridge | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRegisterHighlightContributorViaKernelBridge` |
| 22 | EditorFindReplaceController | testMatchesPlainTextCaseInsensitive | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMatchesPlainTextCaseInsensitive` |
| 23 | EditorFindReplaceController | testMatchesWholeWordSkipsSubstrings | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMatchesWholeWordSkipsSubstrings` |
| 24 | EditorFindReplaceController | testMatchesInSelectionOnlyUsesNonEmptySelections | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testMatchesInSelectionOnlyUsesNonEmptySelections` |
| 25 | EditorFindReplaceController | testMatchesInSelectionOnlyUsesAllNonEmptySelectionsInMultiSelectionMode | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testMatchesInSelectionOnlyUsesAllNonEmptySelectionsInMultiSelectionMode` |
| 26 | EditorFindReplaceController | testMatchesInSelectionOnlyFallsBackToPrimarySelectionWhenSelectionsAreEmpty | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testMatchesInSelectionOnlyFallsBackToPrimarySelectionWhenSelectionsAreEmpty` |
| 27 | EditorFindReplaceController | testMatchesPreferSelectedMatchRangeWhenPresent | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMatchesPreferSelectedMatchRangeWhenPresent` |
| 28 | EditorFindReplaceController | testMatchesPickContainingMatchForPrimarySelection | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMatchesPickContainingMatchForPrimarySelection` |
| 29 | EditorFindReplaceController | testMatchesPickNextMatchAfterPrimarySelectionWhenNotInsideMatch | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMatchesPickNextMatchAfterPrimarySelectionWhenNotInsideMatch` |
| 30 | EditorFindReplaceController | testNextAndPreviousMatchIndexWrapAround | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testNextAndPreviousMatchIndexWrapAround` |
| 31 | EditorJumpToDefinitionDelegate | testSubstringIfValidReturnsTextForValidRange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSubstringIfValidReturnsTextForValidRange` |
| 32 | EditorJumpToDefinitionDelegate | testSubstringIfValidRejectsStaleRanges | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testSubstringIfValidRejectsStaleRanges` |
| 33 | EditorJumpToDefinitionDelegate | testLSPFileURLAcceptsUnescapedFileURL | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testLSPFileURLAcceptsUnescapedFileURL` |
| 34 | EditorJumpToDefinitionDelegate | testSameFileComparisonNormalizesUnescapedLSPFileURL | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSameFileComparisonNormalizesUnescapedLSPFileURL` |
| 35 | EditorJumpToDefinitionDelegate | testReferencePreviewLineReadsUTF16File | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testReferencePreviewLineReadsUTF16File` |
| 36 | EditorJumpToDefinitionDelegate | testASTSearchFromRootFindsEarlierSwiftDefinition | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testASTSearchFromRootFindsEarlierSwiftDefinition` |
| 37 | EditorJumpToDefinitionDelegate | testASTSearchFromRootFindsLaterSwiftDefinition | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testASTSearchFromRootFindsLaterSwiftDefinition` |
| 38 | EditorJumpToDefinitionDelegate | testASTSearchFromCursorSubtreeMissesEarlierDefinition | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testASTSearchFromCursorSubtreeMissesEarlierDefinition` |
| 39 | EditorJumpToDefinitionDelegate | testQueryLinksPrefersLSPResultOverLocalFallback | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testQueryLinksPrefersLSPResultOverLocalFallback` |
| 40 | EditorJumpToDefinitionDelegate | testQueryLinksReturnsCrossFileLinkFromLSP | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testQueryLinksReturnsCrossFileLinkFromLSP` |
| 41 | EditorJumpToDefinitionDelegate | testQueryLinksUsesRegexWhenTreeSitterUnavailableEvenInStructuredProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testQueryLinksUsesRegexWhenTreeSitterUnavailableEvenInStructuredProject` |
| 42 | EditorJumpToDefinitionDelegate | testQueryLinksUsesLspClientProviderWhenDirectClientMissing | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testQueryLinksUsesLspClientProviderWhenDirectClientMissing` |
| 43 | EditorJumpToDefinitionDelegate | testQueryLinksReturnsNilWhenAllStrategiesMiss | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testQueryLinksReturnsNilWhenAllStrategiesMiss` |
| 44 | EditorJumpToDefinitionDelegate | testRefreshExtensionProvidersRebindsJumpDelegateLSPClient | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRefreshExtensionProvidersRebindsJumpDelegateLSPClient` |
| 45 | EditorKernelPureLogic | testEditorMinimapPolicyVisibleStateUsesUserPreference | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMinimapPolicyVisibleStateUsesUserPreference` |
| 46 | EditorKernelPureLogic | testEditorMinimapPolicyLargeFileStateIsGated | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMinimapPolicyLargeFileStateIsGated` |
| 47 | EditorKernelPureLogic | testEditorPeekModeTitlesRemainStable | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEditorPeekModeTitlesRemainStable` |
| 48 | EditorKernelPureLogic | testEditorFileStateRelativeFilePathRejectsSiblingProjectWithSharedPrefix | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testEditorFileStateRelativeFilePathRejectsSiblingProjectWithSharedPrefix` |
| 49 | EditorKernelPureLogic | testEditorFileStateRelativeFilePathTrimsCopiedProjectRootPath | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorFileStateRelativeFilePathTrimsCopiedProjectRootPath` |
| 50 | EditorKernelPureLogic | testEditorPeekControllerBuildsDefinitionPresentationFromCurrentBuffer | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorPeekControllerBuildsDefinitionPresentationFromCurrentBuffer` |
| 51 | EditorKernelPureLogic | testEditorPeekControllerReferencesFallBackWhenNoFileCanBeResolved | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorPeekControllerReferencesFallBackWhenNoFileCanBeResolved` |
| 52 | EditorKernelPureLogic | testTextEditApplierAppliesMultipleEditsFromBackToFront | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testTextEditApplierAppliesMultipleEditsFromBackToFront` |
| 53 | EditorKernelPureLogic | testTextEditApplierReturnsNilWhenEditRangeIsInvalid | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testTextEditApplierReturnsNilWhenEditRangeIsInvalid` |
| 54 | EditorKernelPureLogic | testTextEditTransactionBuilderMapsUnicodeLSPPositionsToEditorRanges | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testTextEditTransactionBuilderMapsUnicodeLSPPositionsToEditorRanges` |
| 55 | EditorKernelPureLogic | testTextEditTransactionBuilderRejectsOutOfBoundsLines | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testTextEditTransactionBuilderRejectsOutOfBoundsLines` |
| 56 | EditorKernelPureLogic | testTextViewBridgeRejectsOverflowingNativeRanges | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testTextViewBridgeRejectsOverflowingNativeRanges` |
| 57 | EditorKernelPureLogic | testTextViewBridgeLastCharacterKeepsComposedCharactersIntact | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testTextViewBridgeLastCharacterKeepsComposedCharactersIntact` |
| 58 | EditorKernelPureLogic | testTextViewBridgeLastCharacterRejectsInvalidLocations | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testTextViewBridgeLastCharacterRejectsInvalidLocations` |
| 59 | EditorKernelPureLogic | testEditorCommandSuggestionHelpersClampNonPositiveLimits | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorCommandSuggestionHelpersClampNonPositiveLimits` |
| 60 | EditorKernelPureLogic | testEditorStateSymbolNameForRenameKeepsComposedIdentifierCharacters | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateSymbolNameForRenameKeepsComposedIdentifierCharacters` |
| 61 | EditorKernelPureLogic | testEditorStateSymbolNameForRenameSupportsNonLatinIdentifiers | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateSymbolNameForRenameSupportsNonLatinIdentifiers` |
| 62 | EditorKernelPureLogic | testEditorStateSymbolNameForRenameRejectsNonIdentifierCharacters | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testEditorStateSymbolNameForRenameRejectsNonIdentifierCharacters` |
| 63 | EditorKernelPureLogic | testEditorViewStateControllerIgnoresOverflowingSelectionEnds | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorViewStateControllerIgnoresOverflowingSelectionEnds` |
| 64 | EditorKernelPureLogic | testEditorViewStateControllerDoesNotOverflowFallbackSelectionEnd | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorViewStateControllerDoesNotOverflowFallbackSelectionEnd` |
| 65 | EditorKernelPureLogic | testEditorOverlayControllerRejectsInvalidSelectionEndOffsets | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testEditorOverlayControllerRejectsInvalidSelectionEndOffsets` |
| 66 | EditorKernelPureLogic | testFindReplaceTransactionBuilderReplaceCurrentPreservesUppercaseMatch | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testFindReplaceTransactionBuilderReplaceCurrentPreservesUppercaseMatch` |
| 67 | EditorKernelPureLogic | testFindReplaceTransactionBuilderReplaceAllPreservesTitleCaseAndClearsSelections | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testFindReplaceTransactionBuilderReplaceAllPreservesTitleCaseAndClearsSelections` |
| 68 | EditorKernelPureLogic | testFindReplaceTransactionBuilderReturnsNilWhenNoSelectedMatchExists | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testFindReplaceTransactionBuilderReturnsNilWhenNoSelectedMatchExists` |
| 69 | EditorKernelPureLogic | testFindReplaceTransactionBuilderPreviewReturnsReplacementWithoutCasePreservation | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testFindReplaceTransactionBuilderPreviewReturnsReplacementWithoutCasePreservation` |
| 70 | EditorKernelPureLogic | testEditorConfigContextNormalizesWorkspacePathAndLanguage | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorConfigContextNormalizesWorkspacePathAndLanguage` |
| 71 | EditorKernelPureLogic | testEditorConfigOverrideScopeUsesNormalizedKeys | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorConfigOverrideScopeUsesNormalizedKeys` |
| 72 | EditorKernelPureLogic | testEditorScopedOverrideSnapshotAppliesOnlyProvidedFields | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorScopedOverrideSnapshotAppliesOnlyProvidedFields` |
| 73 | EditorKernelPureLogic | testEditorScopedOverrideSnapshotDictionaryRoundTrips | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorScopedOverrideSnapshotDictionaryRoundTrips` |
| 74 | EditorKernelPureLogic | testEditorQuickOpenControllerParsesScopedQueries | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorQuickOpenControllerParsesScopedQueries` |
| 75 | EditorKernelPureLogic | testEditorQuickOpenControllerDefaultsToFileSearchForPlainQuery | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEditorQuickOpenControllerDefaultsToFileSearchForPlainQuery` |
| 76 | EditorKernelPureLogic | testCursorMotionControllerMoveWordLeftSkipsWhitespaceAndOperators | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerMoveWordLeftSkipsWhitespaceAndOperators` |
| 77 | EditorKernelPureLogic | testCursorMotionControllerMoveWordRightStopsAtEndOfNextWord | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerMoveWordRightStopsAtEndOfNextWord` |
| 78 | EditorKernelPureLogic | testCursorMotionControllerDeleteWordLeftReturnsDeletionRange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerDeleteWordLeftReturnsDeletionRange` |
| 79 | EditorKernelPureLogic | testCursorMotionControllerSmartHomeTogglesBetweenIndentAndLineStart | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerSmartHomeTogglesBetweenIndentAndLineStart` |
| 80 | EditorKernelPureLogic | testCursorMotionControllerMoveToEndOfLineHandlesCRLF | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerMoveToEndOfLineHandlesCRLF` |
| 81 | EditorKernelPureLogic | testCursorMotionControllerParagraphNavigationRespectsBlankLines | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCursorMotionControllerParagraphNavigationRespectsBlankLines` |
| 82 | EditorKernelPureLogic | testMultiCursorEditEngineInsertReplacesSelectionAndPreservesOrder | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultiCursorEditEngineInsertReplacesSelectionAndPreservesOrder` |
| 83 | EditorKernelPureLogic | testMultiCursorEditEngineDeleteBackwardDeletesSelectedTextAndPreviousCharacter | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultiCursorEditEngineDeleteBackwardDeletesSelectedTextAndPreviousCharacter` |
| 84 | EditorKernelPureLogic | testMultiCursorEditEngineIndentExpandsCoveredSelections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultiCursorEditEngineIndentExpandsCoveredSelections` |
| 85 | EditorKernelPureLogic | testMultiCursorEditEngineOutdentRemovesLeadingSpacesAndShiftsSelections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultiCursorEditEngineOutdentRemovesLeadingSpacesAndShiftsSelections` |
| 86 | EditorKernelPureLogic | testMultiCursorStateAddSecondaryRejectsDuplicatesAndInvalidSelections | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testMultiCursorStateAddSecondaryRejectsDuplicatesAndInvalidSelections` |
| 87 | EditorKernelPureLogic | testEditorMultiCursorStateControllerReplacingPrimaryPreservesSecondaryOrder | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorStateControllerReplacingPrimaryPreservesSecondaryOrder` |
| 88 | EditorKernelPureLogic | testEditorMultiCursorMatcherNormalizedRangeClampsToTextBounds | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorMatcherNormalizedRangeClampsToTextBounds` |
| 89 | EditorKernelPureLogic | testEditorMultiCursorMatcherResolvesWordSelectionFromCaret | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorMatcherResolvesWordSelectionFromCaret` |
| 90 | EditorKernelPureLogic | testEditorMultiCursorMatcherRangesUseWholeWordMatchingForIdentifiers | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorMatcherRangesUseWholeWordMatchingForIdentifiers` |
| 91 | EditorKernelPureLogic | testEditorMultiCursorSearchControllerResolvedContextReusesExistingSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorSearchControllerResolvedContextReusesExistingSession` |
| 92 | EditorKernelPureLogic | testEditorMultiCursorSearchControllerNextSelectionSkipsAlreadySelectedMatches | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorSearchControllerNextSelectionSkipsAlreadySelectedMatches` |
| 93 | EditorKernelPureLogic | testEditorMultiCursorControllerSummaryTextReflectsCursorCount | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorMultiCursorControllerSummaryTextReflectsCursorCount` |
| 94 | EditorKernelPureLogic | testEditorFindControllerStateUpdatesKeepPanelVisibleAndPreserveOtherFields | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorFindControllerStateUpdatesKeepPanelVisibleAndPreserveOtherFields` |
| 95 | EditorKernelPureLogic | testEditorFindControllerApplyMethodsUpdateMatchSelectionState | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorFindControllerApplyMethodsUpdateMatchSelectionState` |
| 96 | EditorKernelPureLogic | testEditorFindReplaceStateControllerPreservesOptionsAndResultMetadata | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorFindReplaceStateControllerPreservesOptionsAndResultMetadata` |
| 97 | EditorKernelPureLogic | testMultiCursorTransactionBuilderDeleteBackwardBuildsExpectedReplacements | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultiCursorTransactionBuilderDeleteBackwardBuildsExpectedReplacements` |
| 98 | EditorKernelPureLogic | testEditorTransactionControllerTransactionForInputEditRejectsInvalidRange | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testEditorTransactionControllerTransactionForInputEditRejectsInvalidRange` |
| 99 | EditorKernelPureLogic | testEditorTransactionControllerCompletionEditMovesCursorAfterAdditionalEdits | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorTransactionControllerCompletionEditMovesCursorAfterAdditionalEdits` |
| 100 | EditorKernelPureLogic | testEditorTransactionControllerCommitPayloadMapsSelectionsIntoBothForms | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorTransactionControllerCommitPayloadMapsSelectionsIntoBothForms` |
| 101 | EditorKernelPureLogic | testCommandRouterContextMirrorsLegacyValuesAndEditorStateFlags | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCommandRouterContextMirrorsLegacyValuesAndEditorStateFlags` |
| 102 | EditorKernelPureLogic | testCommandRouterRegistersSuggestionsAndExecutesViaRegistry | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCommandRouterRegistersSuggestionsAndExecutesViaRegistry` |
| 103 | EditorKernelPureLogic | testCommandRouterFallsBackToLegacySuggestionsWhenRegistryMisses | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCommandRouterFallsBackToLegacySuggestionsWhenRegistryMisses` |
| 104 | EditorKernelPureLogic | testEditorInputCommandControllerDeleteWordLeftProducesDeletionTransaction | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorInputCommandControllerDeleteWordLeftProducesDeletionTransaction` |
| 105 | EditorKernelPureLogic | testEditorInputCommandControllerSmartHomeSelectExpandsSelectionFromAnchor | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorInputCommandControllerSmartHomeSelectExpandsSelectionFromAnchor` |
| 106 | EditorKernelPureLogic | testEditorSnippetParserSeedsRepeatedPlaceholdersAndTracksExplicitExit | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEditorSnippetParserSeedsRepeatedPlaceholdersAndTracksExplicitExit` |
| 107 | EditorKernelPureLogic | testEditorSnippetParserUsesImplicitExitAtEndWhenZeroPlaceholderIsMissing | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEditorSnippetParserUsesImplicitExitAtEndWhenZeroPlaceholderIsMissing` |
| 108 | EditorKernelPureLogic | testEditorSnippetParserTreatsEscapedMarkersAsLiteralText | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorSnippetParserTreatsEscapedMarkersAsLiteralText` |
| 109 | EditorKernelPureLogic | testEditorCommandCategoryResolveAndOrderIndexFallBackToOther | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorCommandCategoryResolveAndOrderIndexFallBackToOther` |
| 110 | EditorKernelPureLogic | testEditorCommandPresentationModelBuildsRecentFrequentAndCategorizedSections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorCommandPresentationModelBuildsRecentFrequentAndCategorizedSections` |
| 111 | EditorKernelPureLogic | testEditorCommandPresentationModelFiltersByQueryShortcutAndAllowedCategories | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorCommandPresentationModelFiltersByQueryShortcutAndAllowedCategories` |
| 112 | EditorKernelPureLogic | testCommandSuggestionsSortByCategoryOrderThenCommandOrderThenTitle | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testCommandSuggestionsSortByCategoryOrderThenCommandOrderThenTitle` |
| 113 | EditorKernelPureLogic | testEditorCommandCategoryScopeSetsRemainStable | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEditorCommandCategoryScopeSetsRemainStable` |
| 114 | EditorKeybindingStore | testBindingsFileUsesDefaultRootWithoutForceUnwrappingApplicationSupport | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testBindingsFileUsesDefaultRootWithoutForceUnwrappingApplicationSupport` |
| 115 | EditorKeybindingStore | testBindingsFileUsesHostPersistenceRootWhenProvided | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBindingsFileUsesHostPersistenceRootWhenProvided` |
| 116 | EditorKeybindingStore | testCorruptBindingsFileIsQuarantinedAndRecovered | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testCorruptBindingsFileIsQuarantinedAndRecovered` |
| 117 | EditorKeybindingStore | testSetBindingReportsFailureWhenSettingsDirectoryIsBlocked | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSetBindingReportsFailureWhenSettingsDirectoryIsBlocked` |
| 118 | EditorOpenItemCommand | testCallHierarchyItemCommandAcceptsUnescapedFileURL | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCallHierarchyItemCommandAcceptsUnescapedFileURL` |
| 119 | EditorProjectContextLSPRefresh | testBuildServerPathChangeRequiresServerRestart | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuildServerPathChangeRequiresServerRestart` |
| 120 | EditorProjectContextLSPRefresh | testLegacyReuseLogicIgnoredBuildServerPathChange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testLegacyReuseLogicIgnoredBuildServerPathChange` |
| 121 | EditorProjectContextLSPRefresh | testBuildServerKindExtractsInitializationOption | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuildServerKindExtractsInitializationOption` |
| 122 | EditorProjectContextLSPRefresh | testBuildServerKindChangeRequiresServerRestart | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuildServerKindChangeRequiresServerRestart` |
| 123 | EditorProjectContextLSPRefresh | testBuildServerPathExtractsInitializationOption | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuildServerPathExtractsInitializationOption` |
| 124 | EditorProjectContextLSPRefresh | testSameBuildServerPathCanReuseExistingServer | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSameBuildServerPathCanReuseExistingServer` |
| 125 | EditorProjectContextLSPRefresh | testBuildServerPathUpdateRequiresRestartEvenWhenPreviouslyAvailable | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuildServerPathUpdateRequiresRestartEvenWhenPreviouslyAvailable` |
| 126 | EditorProjectContextLSPRefresh | testStartTaskSignatureIncludesBuildServerPath | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testStartTaskSignatureIncludesBuildServerPath` |
| 127 | EditorProjectContextLSPRefresh | testOpenDocumentRegressionWhenBuildServerPathBecomesAvailable | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenDocumentRegressionWhenBuildServerPathBecomesAvailable` |
| 128 | EditorProjectContextLSPRefresh | testOpenDocumentDoesNotRestartWhenContextUnchanged | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenDocumentDoesNotRestartWhenContextUnchanged` |
| 129 | EditorProjectContextLSPRefresh | testRefreshWhenBuildContextBecomesAvailable | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRefreshWhenBuildContextBecomesAvailable` |
| 130 | EditorProjectContextLSPRefresh | testNoRefreshWhileBuildContextStillResolving | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testNoRefreshWhileBuildContextStillResolving` |
| 131 | EditorProjectContextLSPRefresh | testNoRefreshWithoutOpenFile | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testNoRefreshWithoutOpenFile` |
| 132 | EditorProjectContextLSPRefresh | testNoRefreshForNonStructuredProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testNoRefreshForNonStructuredProject` |
| 133 | EditorProjectContextLSPRefresh | testDefaultEditorHostNotificationDoesNotMatchBridgeContract | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testDefaultEditorHostNotificationDoesNotMatchBridgeContract` |
| 134 | EditorProjectContextLSPRefresh | testSuppressesNoSuchModuleBeforeBuildContextReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSuppressesNoSuchModuleBeforeBuildContextReady` |
| 135 | EditorProjectContextLSPRefresh | testPublishesNoSuchModuleAfterBuildContextReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testPublishesNoSuchModuleAfterBuildContextReady` |
| 136 | EditorProjectContextLSPRefresh | testSuppressesKnownModuleDiagnosticAfterBuildContextReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSuppressesKnownModuleDiagnosticAfterBuildContextReady` |
| 137 | EditorProjectContextLSPRefresh | testPublishesOtherDiagnosticsBeforeBuildContextReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testPublishesOtherDiagnosticsBeforeBuildContextReady` |
| 138 | EditorProjectContextLSPRefresh | testEditorStateRefreshesLSPWhenBuildContextBecomesAvailable | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateRefreshesLSPWhenBuildContextBecomesAvailable` |
| 139 | EditorProjectContextLSPRefresh | testEditorStateDoesNotRefreshLSPWhileBuildContextStillResolving | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateDoesNotRefreshLSPWhileBuildContextStillResolving` |
| 140 | EditorProjectContextLSPRefresh | testEditorStateReceivesBridgeNotificationAfterRefreshExtensionProviders | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateReceivesBridgeNotificationAfterRefreshExtensionProviders` |
| 141 | EditorProjectContextLSPRefresh | testInitializationOptionsMissingUntilBuildServerIsReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testInitializationOptionsMissingUntilBuildServerIsReady` |
| 142 | EditorProjectContextLSPRefresh | testInitializationOptionsIncludeBuildServerPathWhenReady | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testInitializationOptionsIncludeBuildServerPathWhenReady` |
| 143 | EditorProvidingV2AdapterCapability | testOpenDocumentLoadsContentAndActivatesSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenDocumentLoadsContentAndActivatesSession` |
| 144 | EditorProvidingV2AdapterCapability | testOpenDocumentInBackgroundDoesNotActivate | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenDocumentInBackgroundDoesNotActivate` |
| 145 | EditorProvidingV2AdapterCapability | testDiagnosticsSnapshotMapsSeverityMessageAndDocumentURI | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testDiagnosticsSnapshotMapsSeverityMessageAndDocumentURI` |
| 146 | EditorProvidingV2AdapterCapability | testDiagnosticsSnapshotEmptyWhenNoServiceData | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testDiagnosticsSnapshotEmptyWhenNoServiceData` |
| 147 | EditorProvidingV2AdapterCapability | testDocumentSymbolsMapTreeAndRefreshForwardsToProvider | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testDocumentSymbolsMapTreeAndRefreshForwardsToProvider` |
| 148 | EditorProvidingV2AdapterCapability | testPanelPresentAndObserveRoundTrip | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testPanelPresentAndObserveRoundTrip` |
| 149 | EditorProvidingV2AdapterCapability | testReferencesStateMapsResultsAndSelection | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testReferencesStateMapsResultsAndSelection` |
| 150 | EditorProvidingV2AdapterCapability | testCallHierarchyPrepareAndRootMapping | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCallHierarchyPrepareAndRootMapping` |
| 151 | EditorProvidingV2AdapterCapability | testCallHierarchyFetchForRootNodeUsesRootItemFallback | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCallHierarchyFetchForRootNodeUsesRootItemFallback` |
| 152 | EditorProvidingV2AdapterCapability | testWorkspaceSearchStateMapsResultsSummaryAndError | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testWorkspaceSearchStateMapsResultsSummaryAndError` |
| 153 | EditorProvidingV2AdapterCapability | testDefaultExtensionsHostingIsSharedWithServiceRegistry | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testDefaultExtensionsHostingIsSharedWithServiceRegistry` |
| 154 | EditorProvidingV2AdapterCapability | testComputeDiffProducesHunksWithLineKinds | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testComputeDiffProducesHunksWithLineKinds` |
| 155 | EditorProvidingV2AdapterCapability | testWorkingDiffEmptyWithoutDocument | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testWorkingDiffEmptyWithoutDocument` |
| 156 | EditorProvidingV2AdapterCapability | testWorkingDiffReflectsBufferVersusDisk | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testWorkingDiffReflectsBufferVersusDisk` |
| 157 | EditorProvidingV2AdapterCapability | testAcceptHunksAppliesOnlyAcceptedHunks | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testAcceptHunksAppliesOnlyAcceptedHunks` |
| 158 | EditorSelectionSet | testInitialSelection | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testInitialSelection` |
| 159 | EditorSelectionSet | testEmptySelectionsFallbackToInitial | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testEmptySelectionsFallbackToInitial` |
| 160 | EditorSelectionSet | testMultipleSelectionsAreSortedByLocation | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testMultipleSelectionsAreSortedByLocation` |
| 161 | EditorSelectionSet | testReplacingPrimaryKeepsSecondarySelections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testReplacingPrimaryKeepsSecondarySelections` |
| 162 | EditorSelectionSet | testAddingSelectionPreservesSortedOrder | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testAddingSelectionPreservesSortedOrder` |
| 163 | EditorSelectionSet | testRemovingLastSecondaryDropsTrailingSelection | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRemovingLastSecondaryDropsTrailingSelection` |
| 164 | EditorSelectionSet | testClearingSecondaryKeepsOnlyPrimary | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testClearingSecondaryKeepsOnlyPrimary` |
| 165 | EditorSelectionSet | testRoundTripsMultiCursorSelections | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRoundTripsMultiCursorSelections` |
| 166 | EditorSelectionSet | testToMultiCursorStateReflectsPrimaryAndEnabledState | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testToMultiCursorStateReflectsPrimaryAndEnabledState` |
| 167 | EditorSelectionSet | testReplacingAllFallsBackToInitialForEmptySelections | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `testReplacingAllFallsBackToInitialForEmptySelections` |
| 168 | EditorSelectionSet | testRemovingLastSecondaryLeavesSingleSelectionUntouched | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRemovingLastSecondaryLeavesSingleSelectionUntouched` |
| 169 | EditorServiceFacade | testOpenFileSessionOnlySignalsPendingContentLoadForActiveSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenFileSessionOnlySignalsPendingContentLoadForActiveSession` |
| 170 | EditorServiceFacade | testOpenFileCreatesAndActivatesSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenFileCreatesAndActivatesSession` |
| 171 | EditorServiceFacade | testOpenFileReusesExistingSessionForSameURL | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testOpenFileReusesExistingSessionForSameURL` |
| 172 | EditorServiceFacade | testCloseOtherSessionsKeepsOnlyRequestedSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCloseOtherSessionsKeepsOnlyRequestedSession` |
| 173 | EditorServiceFacade | testNavigationBackAndForwardSwitchesActiveSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testNavigationBackAndForwardSwitchesActiveSession` |
| 174 | EditorServiceFacade | testCloseAllSessionsClearsTabsAndActiveSession | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testCloseAllSessionsClearsTabsAndActiveSession` |
| 175 | EditorServiceFacade | testSessionLookupMapToleratesDuplicateSessionIDs | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSessionLookupMapToleratesDuplicateSessionIDs` |
| 176 | EditorServiceFacade | testBuiltinSavePersistsDirtyBufferAndClearsDirtyState | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testBuiltinSavePersistsDirtyBufferAndClearsDirtyState` |
| 177 | EditorServiceFacade | testReplaceCurrentDocumentTextUpdatesContentAndDirtyState | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testReplaceCurrentDocumentTextUpdatesContentAndDirtyState` |
| 178 | EditorServiceFacade | testRefreshProjectContextClosesPreviousContextWhenSwitchingToNonXcodeProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRefreshProjectContextClosesPreviousContextWhenSwitchingToNonXcodeProject` |
| 179 | EditorServiceFacade | testClearingEditorInvalidatesPendingFileLoads | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `testClearingEditorInvalidatesPendingFileLoads` |
| 180 | EditorStateTheme | testThemeObserverCancellationStopsCallbacks | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testThemeObserverCancellationStopsCallbacks` |
| 181 | EditorStateTheme | testSameThemeNotificationRefreshesThemeAfterContributorRegistration | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testSameThemeNotificationRefreshesThemeAfterContributorRegistration` |
| 182 | EditorSyntaxThemeResolver | testResolveUsesRegisteredContributorPalette | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testResolveUsesRegisteredContributorPalette` |
| 183 | EditorSyntaxThemeResolver | testRegisterOrReplaceThemeContributorOverridesFallback | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRegisterOrReplaceThemeContributorOverridesFallback` |
| 184 | EditorViewportRuntime | testViewportRenderControllerComputesBufferedRenderRange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testViewportRenderControllerComputesBufferedRenderRange` |
| 185 | EditorViewportRuntime | testViewportRenderControllerClampsAtDocumentBounds | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testViewportRenderControllerClampsAtDocumentBounds` |
| 186 | EditorViewportRuntime | testViewportRenderControllerDebounceDecisionTracksScrollDelta | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testViewportRenderControllerDebounceDecisionTracksScrollDelta` |
| 187 | EditorViewportRuntime | testEditorRuntimeModeControllerViewportFeatureRules | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorRuntimeModeControllerViewportFeatureRules` |
| 188 | EditorViewportRuntime | testEditorRuntimeModeControllerDisablesSyntaxFeaturesWhenLongLineProtectionApplies | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorRuntimeModeControllerDisablesSyntaxFeaturesWhenLongLineProtectionApplies` |
| 189 | EditorViewportRuntime | testEditorStateApplyViewportObservationUpdatesMirroredRanges | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateApplyViewportObservationUpdatesMirroredRanges` |
| 190 | EditorViewportRuntime | testEditorStateRenderedRangeHelpersUseViewportRenderRange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateRenderedRangeHelpersUseViewportRenderRange` |
| 191 | EditorViewportRuntime | testEditorStateRenderedRangeHelpersFilterOutOfViewportContent | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateRenderedRangeHelpersFilterOutOfViewportContent` |
| 192 | EditorViewportRuntime | testEditorStateResetViewportObservationClearsRanges | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateResetViewportObservationClearsRanges` |
| 193 | EditorViewportRuntime | testEditorStateStaticViewportHelpersMirrorRuntimeModeController | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateStaticViewportHelpersMirrorRuntimeModeController` |
| 194 | EditorViewportRuntime | testEditorStatePresentsSignatureHelpOverlayWhenCursorIsRendered | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStatePresentsSignatureHelpOverlayWhenCursorIsRendered` |
| 195 | EditorViewportRuntime | testEditorStateHidesOverlaysWhenPrimaryCursorFallsOutsideRenderedViewport | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateHidesOverlaysWhenPrimaryCursorFallsOutsideRenderedViewport` |
| 196 | EditorViewportRuntime | testEditorStateHandleViewportRuntimeTransitionClearsTransientProviders | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateHandleViewportRuntimeTransitionClearsTransientProviders` |
| 197 | EditorViewportRuntime | testEditorStateAvailabilityChangeHandlersClearOnlyWhenDisabling | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testEditorStateAvailabilityChangeHandlersClearOnlyWhenDisabling` |
| 198 | LSPCoordinatorJumpToDefinition | testRequestDefinitionReturnsNilBeforeDocumentOpen | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRequestDefinitionReturnsNilBeforeDocumentOpen` |
| 199 | LSPCoordinatorJumpToDefinition | testRequestDefinitionForwardsURIToServiceLayer | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRequestDefinitionForwardsURIToServiceLayer` |
| 200 | LSPCoordinatorJumpToDefinition | testRequestDefinitionWaitsForInFlightOpenTask | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `testRequestDefinitionWaitsForInFlightOpenTask` |
| 201 | CodeEditorHostSuperPlugin | registers the shared editor service and every host capability | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `registersEditorServices` |
| 202 | CodeEditorHostSuperPlugin | removes every editor capability during shutdown | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `removesEditorServices` |
| 203 | EditorDocumentEncoding | 打开 UTF-16 文本时记录检测到的编码，按该编码写回字节不变 | sample.txt 以 UTF-16 写入 | 调用 `loadDocument` 后按记录编码写回 | 编码非 UTF-8，写回字节与原文件完全一致（含 BOM） | P0 | ✅ 已覆盖 | `loadTextDocumentCapturesDetectedEncoding` |
| 204 | EditorDocumentEncoding | UTF-8 文本记录的编码仍为 UTF-8 | sample.txt 以 UTF-8 写入 | 调用 `loadDocument` | 编码为 UTF-8 | P1 | ✅ 已覆盖 | `loadUTF8DocumentKeepsUTF8` |
| 205 | EditorServiceFacade | 切回已加载过的文件时异步加载完成后恢复该 Session 保存的视图状态（**回归 #980**） | A 文件 Session 保存第 20 行光标与多光标状态，切换到 B 后再切回 A，触发异步重新加载 | 调用 `open(at:)` 并等待 A 重新加载完成 | 活动 Session 仍为 A，`cursorLine == 20`、`cursorColumn == 1`，不再被当前视图状态覆盖 | P1 | ✅ 已覆盖 | `testReopeningExistingSessionRestoresSavedStateAfterAsyncLoad` |
| 206 | EditorServiceFacade | 后退加载目标文件并应用历史项快照（**回归 #981**） | A 的历史项记录第 15 行光标，打开 B 后调用 `goBack()` | 等待 A 重新加载完成 | 活动 Session 为 A、`currentFileURL` 与正文切回 A、`cursorLine == 15` | P1 | ✅ 已覆盖 | `testGoBackLoadsTargetFileAndAppliesHistorySnapshot` |
| 207 | EditorServiceFacade | testBuiltinSavePostsEditorSaveNotification（**回归 #461**） | 隔离目录真实文件，订阅 .lumiEditorSave | 编辑后执行 builtin.save | 收到 object 为该文件 URL 的保存通知 | P1 | ✅ 已覆盖 | `testBuiltinSavePostsEditorSaveNotification` |
| 207 | EditorNavigationHistory | 关闭标签时清除该 Session 的全部历史项（**回归 #982**） | A → B → A → C 形成 `[A, B, A, C]` | 调用 `remove(a.id)` | 历史变为 `[B, C]`，当前项仍为 C，后退只能到 B，历史中不再有 A | P1 | ✅ 已覆盖 | `testRemoveDropsEveryEntryForClosedSession` |
| 208 | EditorNavigationHistory | 关闭当前历史项对应的 Session 后回退到最近有效项（**回归 #982**） | 历史 `[A, B, A, C]` 且当前索引位于第二个 A | 调用 `remove(a.id)` | 历史变为 `[B, C]`，当前项落在 C，不出现已关闭的 A | P1 | ✅ 已覆盖 | `testRemoveFallsBackToNearestEntryWhenCurrentSessionClosed` |
| 209 | EditorExternalReloadIdentity | 切到 B 后 A 的外部重读结果被丢弃（**回归 #206**） | A 已加载并启动异步外部重读 | 重读返回前切到 B，等待 A 的磁盘读取续体执行 | currentFileURL 仍为 B，正文仍为 B-original，不被 A 的内容覆盖 | P0 | ✅ 已覆盖 | `externalReloadDiscardedAfterTabSwitch` |
| 210 | EditorExternalReloadIdentity | 仍停留在 A 时外部重读正常应用（**回归 #206**） | A 已加载，磁盘改为 A-external | 启动 A 的外部重读并等待完成 | currentFileURL 仍为 A，正文更新为 A-external | P1 | ✅ 已覆盖 | `externalReloadAppliedWhenStillSameFile` |
| 211 | EditorFindMatchPerformance | 普通文本匹配结果不变 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `plainTextMatchesUnchanged` |
| 212 | EditorFindMatchPerformance | 全词匹配结果不变 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `wholeWordMatchesUnchanged` |
| 213 | EditorFindMatchPerformance | 正则匹配结果不变 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `regexMatchesUnchanged` |
| 214 | EditorFindMatchPerformance | 大小写敏感匹配结果不变 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `caseSensitiveMatchesUnchanged` |
| 215 | EditorFindMatchPerformance | 多字节字符的匹配文本正确 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `multibyteMatchedTextIsCorrect` |
| 216 | EditorFindMatchPerformance | 正则缓存不影响匹配结果 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cachedRegularExpressionProducesSameResult` |
| 217 | EditorFindMatchPerformance | 不同选项各自缓存且结果正确 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `differentOptionsCacheSeparately` |
| 218 | EditorFindMatchPerformance | 非法正则不崩溃且返回空结果 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `invalidRegexYieldsNoMatches` |
| 219 | EditorFindMatchPerformance | 防抖刷新在空闲后给出正确结果 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `debouncedRefreshProducesCorrectResult` |
| 220 | EditorFindMatchPerformance | 立即刷新同步给出结果 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `immediateRefreshIsSynchronous` |
| 221 | EditorTotalLineCount | 整体替换后总行数正确 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `totalLineCountAfterReplacement` |
| 222 | EditorTotalLineCount | 原生输入后总行数按编辑增量更新 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `totalLineCountAfterNativeEdit` |
| 223 | EditorTotalLineCount | 原生输入替换多行区间时总行数正确 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `totalLineCountAfterMultiLineNativeEdit` |
| 224 | EditorTotalLineCount | 总行数与正文换行数始终一致 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `totalLineCountAlwaysMatchesDocument` |
| 225 | EditorFindMatchPerformance | 关闭面板后保留查询但跳过扫描，重新打开恢复匹配 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `closedPanelSkipsScanAndReopenRestoresMatches` |
| 226 | EditorProvidingV2AdapterCapability | 接受替换 hunk 不得吞掉末行换行而粘连下一行（**回归 #586**） | 文档 a\nb\nc\n | computeDiff 到 a\nB\nc\n 后 accept 该 hunk | 缓冲为 a\nB\nc\n，下一行独立 | P0 | ✅ 已覆盖 | `testAcceptReplacementHunkPreservesFollowingNewline` |
| 227 | EditorProvidingV2AdapterCapability | 接受多行替换 hunk 保持行结构（**回归 #586**） | 文档 a\nb\nc\nd\n | computeDiff 到 a\nX\nY\nd\n 后 accept | 缓冲为 a\nX\nY\nd\n | P1 | ✅ 已覆盖 | `testAcceptMultiLineReplacementPreservesLineStructure` |
| 228 | EditorProvidingV2AdapterCapability | 接受末行（含尾换行）替换保留尾换行（**回归 #586**） | 文档 a\nb\n | computeDiff 到 a\nB\n 后 accept | 缓冲为 a\nB\n | P1 | ✅ 已覆盖 | `testAcceptReplacementOfLastLineWithTrailingNewline` |
| 229 | EditorProvidingV2AdapterCapability | 接受末行（无尾换行）替换不新增多余换行（**回归 #586**） | 文档 a\nb | computeDiff 到 a\nB 后 accept | 缓冲为 a\nB，无多余尾换行 | P1 | ✅ 已覆盖 | `testAcceptReplacementOfLastLineWithoutTrailingNewline` |
| 230 | EditorProvidingV2AdapterCapability | 接受纯删除 hunk 干净移除整行不留空行（**回归 #586**） | 文档 a\nb\nc\n | computeDiff 到 a\nc\n 后 accept | 缓冲为 a\nc\n，无残留空行 | P1 | ✅ 已覆盖 | `testAcceptPureDeletionRemovesLineCleanly` |
| 231 | EditorProvidingV2AdapterCapability | 接受替换为空行的 hunk 保留空行（**回归 #586**） | 文档 a\nb\nc\n | computeDiff 到 a\n\nc\n 后 accept | 缓冲为 a\n\nc\n，空行保留 | P1 | ✅ 已覆盖 | `testAcceptReplacementWithEmptyLineKeepsBlankLine` |
| 232 | EditorProvidingV2AdapterCapability | 接受纯新增 hunk 不得插在上下文开头而须落在真实插入点（**回归 #587**） | 文档 a\nb\n | computeDiff 到 a\nX\nb\n 后 accept 该纯新增 hunk | 缓冲为 a\nX\nb\n，X 在 a 之后 b 之前 | P0 | ✅ 已覆盖 | `testAcceptPureAdditionInsertsAtActualPosition` |
| 233 | EditorProvidingV2AdapterCapability | 接受文档开头的纯新增 hunk 插在最前（**回归 #587**） | 文档 a\nb\n | computeDiff 到 X\na\nb\n 后 accept | 缓冲为 X\na\nb\n | P1 | ✅ 已覆盖 | `testAcceptPureAdditionAtStart` |
| 234 | EditorProvidingV2AdapterCapability | 接受文档末尾的纯新增 hunk 插在末行之后（**回归 #587**） | 文档 a\nb\n | computeDiff 到 a\nb\nX\n 后 accept | 缓冲为 a\nb\nX\n | P1 | ✅ 已覆盖 | `testAcceptPureAdditionAtEnd` |
| 235 | EditorDirtyBodyRetention | Auto Save 关闭时切回文件必须恢复未保存正文并保持脏标记，随后保存写盘（**回归 #396**） | A 有未保存编辑，Auto Save 关闭 | 切到 B 再切回 A，同步一次内容后保存 | 正文为脏快照、脏标记保持、磁盘最终为编辑后内容 | P0 | ✅ 已覆盖 | `testSwitchingBackRestoresUnsavedBody` |
| 236 | EditorDirtyBodyRetention | 保存成功后清空脏正文快照，切回加载磁盘内容且保持干净（**回归 #396**） | A 编辑后已保存 | 切到 B 再切回 A | 正文为已保存内容，脏标记为 false，快照为 nil | P1 | ✅ 已覆盖 | `testSavingClearsDirtyBodyAndSwitchBackLoadsDisk` |
| 237 | EditorDirtyBodyRetention | 未编辑文件切回加载磁盘内容且保持干净（**回归 #396**） | A 未编辑 | 切到 B 再切回 A | 正文为磁盘内容，脏标记为 false | P1 | ✅ 已覆盖 | `testCleanFileSwitchKeepsDiskContent` |
| 238 | EditorDirtyBodyRetention | 正文改回磁盘内容或与磁盘一致的过期快照，切回判定为干净（**回归 #396**） | A 编辑后改回原内容；另构造与磁盘一致的 dirtyBody | 切到 B 再切回 A | 正文为磁盘内容，脏标记为 false | P1 | ✅ 已覆盖 | `testRevertedEditIsTreatedAsCleanAfterSwitchBack` |
| 239 | EditorDirtyBodyRetention | 后退到有未保存编辑的文件必须恢复脏正文不得丢失（**回归 #396**） | A 有未保存编辑，已打开 B | goBack 回到 A | 正文为脏快照，脏标记为 true | P0 | ✅ 已覆盖 | `testGoBackRestoresUnsavedBody` |
| 240 | EditorDocumentReloadRevert | revert 必须丢弃未保存编辑、清脏标记与脏正文快照且不写磁盘（**回归 #589**） | A 已打开并有未保存编辑 | 调用 V2 documents.revert | 正文回到磁盘内容，脏标记 false，快照 nil，加载已结束，磁盘未变 | P0 | ✅ 已覆盖 | `testRevertDiscardsUnsavedEditsAndClearsDirtySnapshot` |
| 241 | EditorDocumentReloadRevert | revert 丢弃的编辑不得在切走再切回时复活（**回归 #589**） | A revert 后已回到磁盘内容 | 切到 B 再切回 A | 正文为磁盘内容，脏标记 false | P0 | ✅ 已覆盖 | `testRevertThenSwitchBackDoesNotResurrectDiscardedEdits` |
| 242 | EditorDocumentReloadRevert | reload 必须把磁盘上的外部改动应用到干净 buffer（**回归 #589**） | A 已打开且干净，磁盘被外部改写 | 调用 V2 documents.reload | 正文为磁盘新内容，脏标记 false，快照 nil | P1 | ✅ 已覆盖 | `testReloadAppliesExternalDiskChangeToCleanBuffer` |
| 243 | EditorDocumentReloadRevert | reload 必须用磁盘内容替换脏 buffer 并重设持久化基线（**回归 #589**） | A 有未保存编辑，磁盘被外部改写 | 调用 reload 后再次编辑 | 正文为磁盘内容、脏标记 false；再次编辑重新判脏 | P0 | ✅ 已覆盖 | `testReloadAppliesExternalDiskChangeOverDirtyBuffer` |
| 244 | EditorDocumentReloadRevert | reload 后过期的「磁盘已变更」冲突提示必须清除（**回归 #589**） | A 脏且已登记外部冲突 | 调用 V2 documents.reload | hasExternalFileConflict 为 false，正文为磁盘内容 | P1 | ✅ 已覆盖 | `testReloadClearsStaleExternalConflictFlag` |
| 245 | EditorDocumentReloadRevert | 非活动文档的 revert 必须抛能力不可用且不动活动文档（**回归 #589**） | A、B 均已打开，活动为 B | 对 A 的 documentID 调用 revert | 抛 capabilityUnavailable(editor.documents.reload)，B 正文不变 | P1 | ✅ 已覆盖 | `testRevertOnBackgroundDocumentThrowsCapabilityUnavailable` |
| 246 | EditorDocumentReloadRevert | 未知文档的 reload 必须抛文档不存在（**回归 #589**） | 已打开 A | 用未注册的 documentID 调用 reload | 抛 documentNotFound(该 ID) | P1 | ✅ 已覆盖 | `testReloadOnUnknownDocumentThrowsDocumentNotFound` |
| 247 | EditorDocumentReloadRevert | 在途强制重读不得污染加载期间切换到的标签（**回归 #589 / #206**） | A 有未保存编辑并启动强制重读 | 重读返回前同步切到 B 并等待 | currentFileURL 仍为 B，正文为 B 的磁盘内容，脏标记 false | P0 | ✅ 已覆盖 | `testForcedReloadInFlightDoesNotPolluteSwitchedTab` |
| 248 | EditorSessionCloseRestoration | 关闭活跃 Session 后必须加载并恢复替补 Tab（**回归 #588**） | A、B 均已打开，活动为 B | V2 sessions.close(B, .discardChanges) | 返回时加载已收尾，活动/currentFileURL/正文均为 A，tabs 只剩 A，工作台状态同步 | P0 | ✅ 已覆盖 | `testClosingActiveSessionRestoresReplacementTab` |
| 249 | EditorSessionCloseRestoration | 替补 Tab 的未保存正文必须一并恢复且不写磁盘（**回归 #588 / #396**） | A 有未保存编辑，B 为活动 | 关闭 B | 正文为 A 的脏正文，脏标记 true，A 磁盘内容不变 | P0 | ✅ 已覆盖 | `testClosingActiveSessionRestoresReplacementUnsavedBody` |
| 250 | EditorSessionCloseRestoration | 关闭后台 Tab 不得触发加载或覆盖正在编辑的正文（**回归 #588**） | A 后台、B 活动且有未保存编辑 | 关闭 A | 不启动加载，活动仍为 B，正文与脏标记保持 B 的编辑 | P0 | ✅ 已覆盖 | `testClosingBackgroundSessionKeepsActiveBuffer` |
| 251 | EditorSessionCloseRestoration | 关闭最后一个 Session 必须清空编辑器（**回归 #588**） | 只打开 A | 关闭 A | activeSessionID/currentFileURL/content 均为 nil，tabs 为空 | P0 | ✅ 已覆盖 | `testClosingLastSessionClearsEditor` |
| 252 | EditorSessionCloseRestoration | requireConfirmation 被拒绝时不得改动正文与 Tab 集合 | B 活动且有未保存编辑 | close(B, .requireConfirmation) | 抛 closeRequiresConfirmation(B)，正文/活动/tabs 原样保留 | P0 | ✅ 已覆盖 | `testRequireConfirmationLeavesBufferAndTabsIntact` |
| 253 | EditorSessionCloseRestoration | closeOthers 关掉活跃 Tab 后必须恢复保留 Tab（**回归 #588**） | A、B、C 打开，活动为 C | closeOthers(keeping: A) | 活动/currentFileURL/正文均为 A，tabs 只剩 A，加载已收尾 | P0 | ✅ 已覆盖 | `testCloseOthersRestoresKeptTabWhenActiveIsClosed` |
| 254 | EditorSessionCloseRestoration | 保留 Tab 已是活跃 Tab 时 closeOthers 不得重新加载（**回归 #588**） | A 活动且有未保存编辑，B 后台 | closeOthers(keeping: A) | 不启动加载，正文与脏标记保持 A 的编辑 | P0 | ✅ 已覆盖 | `testCloseOthersKeepsBufferWhenKeptTabIsActive` |
| 255 | EditorSessionCloseRestoration | 左侧关闭吃掉活跃 Tab 后必须恢复参考 Tab（**回归 #588**） | A、B、C 打开，活动为 B | closeToLeft(of: C) | 活动/currentFileURL/正文均为 C，tabs 只剩 C | P0 | ✅ 已覆盖 | `testCloseToLeftRestoresReferenceTab` |
| 256 | EditorSessionCloseRestoration | 右侧关闭吃掉活跃 Tab 后必须恢复参考 Tab（**回归 #588**） | A、B、C 打开，活动为 C | closeToRight(of: A) | 活动/currentFileURL/正文均为 A，tabs 只剩 A，加载已收尾 | P0 | ✅ 已覆盖 | `testCloseToRightRestoresReferenceTab` |
| 257 | EditorSessionCloseRestoration | 在途加载期间关闭该 Tab，晚到结果不得写回 buffer（**回归 #588 / #206**） | A 已加载，B 的加载仍在飞行中 | 立即关闭 B 并等待 | 活动/currentFileURL/正文均为 A，B 的晚到加载不污染 buffer | P0 | ✅ 已覆盖 | `testCloseDuringInFlightLoadDoesNotResurrectClosedDocument` |
| 258 | LSPDiagnosticsFilter | 后台过滤结果与原同步过滤等价且 `.compile` mtime 变化使缓存失效 | 临时目录写入 `.compile` 模块列表 | 分别用无 buildServer / 有 buildServer / 改 mtime 后调用新入口 | 与旧 `filteredDiagnostics` 结果逐条一致，无 `"no such module"` 时零 IO 直通 | P1 | ✅ 已覆盖 | `testOffMainFilterMatchesLegacyFilterAndInvalidatesCacheByMtime` |
| 259 | LSPDiagnosticsFilter | 后台并发读 `.compile` 缓存与并发重写不得产生跨代撕裂的模块集合 | 原子重写 `.compile` 写 2 元素模块对并递增 mtime | 16 个读任务并发读缓存+过滤，20 个写任务并发更新文件 | 每次读到的都是完整代际集合，不出现跨代拼接或越界结果 | P1 | ✅ 已覆盖 | `testKnownModuleNamesConcurrentAccessNeverReturnsMixedGenerationSets` |
| 260 | LSPDiagnosticsFilter | 同一文档先发的慢过滤晚到不得覆盖后发的过滤结果 | 用门闩锁住第 1 次后台过滤计算 | 先发慢请求，再发快请求并等其完成，最后放行慢请求 | `currentDiagnostics` 始终保留快请求的结果，慢结果丢弃 | P0 | ✅ 已覆盖 | `testLSPServiceOutOfOrderFilterResultsOnlyNewestWritesBack` |
| 261 | LSPDiagnosticsFilter | 文档代际变化后旧过滤晚到不得写回；真实后台过滤结果正常发布 | 同一 URI 先启动挂起过滤再把代际从 10 切到 11；另起实例跑真实过滤 | 放开门闩并等待；再用含 `No such module` 与普通错误的参数触发真实后台过滤 | 代际切换后列表保持空不被旧结果污染；真实过滤正确抑制无构建上下文时的缺模块提示、保留普通错误 | P0 | ✅ 已覆盖 | `testLSPServiceStaleFilterDroppedAfterGenerationChangeAndRealFilterWritesBack` |

> 说明：258–261 为本次追加的 LSP diagnostics 后台过滤回归用例；上方 257 条统计、重复 ID 207 与未登记清单为既有状态，本次未改动。

> 说明：全部 **261 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。

> 变异验证（**#588**，`EditorSessionService.restoreAfterClose` + V2 `sessions.close`）：
> - **M1** `closeSession` 退回直接返回 store 结果（复现原 bug）→ `testClosingActiveSessionRestoresReplacementTab`、`testClosingActiveSessionRestoresReplacementUnsavedBody` 转红（正文/URL 停留在已关闭的 B）。
> - **M2** 去掉「活跃 Session 未变则不恢复」身份守卫 → `testClosingBackgroundSessionKeepsActiveBuffer`、`testCloseOthersKeepsBufferWhenKeptTabIsActive` 转红（后台关闭触发了多余加载）。
> - **M3** `closeOtherSessions` 退回裸 store 调用 → `testCloseOthersRestoresKeptTabWhenActiveIsClosed` 转红。
> - **M4** `closeTabsToLeft` 退回裸 store 调用 → `testCloseToLeftRestoresReferenceTab` 转红。
> - **M5** `closeTabsToRight` 退回裸 store 调用 → `testCloseToRightRestoresReferenceTab` 转红。
> - **M6** 无替补时不再 `loadFile(from: nil)` → `testClosingLastSessionClearsEditor` 转红（已关闭文档仍显示）。
> - **M7** 契约 `close` 去掉 `waitForFileLoad()` → `testClosingActiveSessionRestoresReplacementTab` 转红（返回时恢复尚未收尾）。
> - 还原完整修复 → 257 条全绿（`swift test` exit=0）。

## 覆盖率统计

- P0: 已覆盖 38 / 38
- P1: 已覆盖 205 / 205
- P2: 已覆盖 19 / 19
- **合计: 261 / 261**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（38 条）
- **P1**: 其余功能性用例（205 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（19 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 261 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginCodeEditorHost
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
