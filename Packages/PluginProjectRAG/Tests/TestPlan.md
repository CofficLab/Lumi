# TestPlan — PluginProjectRAG

## 包概述

PluginProjectRAG 的实现包（插件适配层 PluginProjectRAG + 检索引擎 ProjectRAGEngine）；当前测试覆盖 244 条用例。

平台: macOS 14+, iOS 17+
测试文件: 48 个，用例总数: 248

核心组件（源码目录）:
- PluginProjectRAG: `Hooks/` `Navigation/` `Observers/` `Providers/` `Support/` `Tools/`
- ProjectRAGEngine: `Core/` `Models/` `Observers/` `Services/` `Utils/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `ProjectRAGPlugin`
- `ProjectRAGRuntime`
- `ProjectRAGLLMContextHook`
- `ProjectRAGProjectLifecycleHook`
- `CodeNavigationCoordinator`
- `ProjectRAGProjectObserver`
- `ProjectRAGProvider`
- `ProjectRAGSearchMemory`
- `RAGCodeSearchTool`
- `RAGConfiguration`
- `RAGIntentAnalyzer`
- `RAGLanguagePreference`
- `RAGLineRange`
- `RAGError`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **综合**（12 条）：由 `retainsStableIdentifiers`、`registersProvider`、`reinjectsEvidenceForSameTurnWithoutResearching` 等用例锁定；改动该模块时优先跑对应测试文件。
- **ProjectRAGLLMContextHookEvidenceReuse**（3 条）：由 `evidenceReusedAfterToolCallRebuild`、`evidenceNotDuplicatedWhenAlreadyPersisted`、`newUserMessageTriggersFreshSearch` 锁定。自动注入的证据只插进单次请求的局部消息副本，工具调用后历史重建、去重键（会话 + 用户消息数 + 最新用户正文）不变；同一用户回合的后续请求必须复用缓存证据补回注入，不得因去重键命中早退导致证据消失，也不得重复检索或重复插入；新用户消息（键变化）才触发新检索（**回归 #604**）。改动 `ProjectRAGLLMContextHook.apply` 或 `RAGInjectionDeduplication` 的证据缓存时优先跑对应测试文件。
- **ProjectRAGLLMContextHookConversationProject**（3 条）：由 `usesConversationProjectNotGlobalCurrent`、`skipsWhenConversationUnboundEvenIfGlobalSet`、`trimsConversationProjectPath` 锁定。自动注入必须按 `context.conversationID` 经 `ConversationManaging.fetchConversation` 解析对话绑定的项目路径（裁剪空白）后检索，不得读全局 `provider.currentProjectPath`；外部打开切换全局项目后旧对话仍选中时，不得把别的项目代码注入旧对话；对话未绑定项目时不注入，绝不静默回退到全局项目（**回归 #603**）。改动 `ProjectRAGLLMContextHook` 的项目解析或 `ProjectRAGPlugin` 的 ConversationManaging 接线时优先跑对应测试文件。
- **ProjectRAGSearchMemoryConversation / CrossConversationSuppression**（4 条）：由 `suppressesSameConversationDuplicate`、`doesNotSuppressAcrossConversations`、`legacyNilConversationDoesNotConsumeBoundMarker`、`conversationBSearchIsNotSuppressedByA` 锁定。自动注入写入的重复检索抑制标记必须绑定 `conversationID`：只有同一对话紧接着的同项目同查询真实 `search_code` 才消费它；另一对话（含无 Context 的旧入口 nil）不得消费，否则其真实检索会被误判为「证据已注入当前上下文」而跳过（**回归 #467**）。改动 `ProjectRAGSearchMemory.recordAutomaticSearch/consumeRecentAutomaticSearch`、hook 的记录调用或 `RAGCodeSearchTool` 的消费调用时优先跑对应测试文件。
- **ProjectRAGPlugin 启动调度**（1 条）：由 `startsIdleSchedulerWithoutCurrentProject` 锁定；启动时没有当前项目也必须启动 idle 调度，否则整轮会话的后台索引都会被跳过。
- **RAGServiceEnsureOutcome**（2 条）：由 `ensureIndexedReportsDistinctOutcomes`、`onlyIndexedAndFreshConfirmProgress` 锁定。`ensureIndexed` 必须区分 `indexed` / `fresh` / `throttled` / `paused`；只有前两者算调度进展，节流或暂停跳过不得清除失败退避，也必须等待下一个轮询间隔，否则失败索引后 scheduler 会把节流跳过记成成功并空转（**回归 #1116**）。
- **RAGServiceCancellation**（2 条）：由 `staleTokenCannotRestartBackgroundIndexing`、`foregroundIndexingIgnoresBackgroundCancellation` 锁定。后台索引令牌必须在派发前捕获；`cancelBackgroundIndexing()` 后同一令牌永久失效，迟到切片不得再打开后台索引或写入索引状态；前台索引不受后台令牌影响（**回归 #1117**）。
- **RAGIndexScheduling**（4 条）：由 `selectsMissingIndexBeforeStaleIndex`、`neverSelectsCurrentProject`、`failedProjectUsesExponentialBackoff` 等用例锁定；改动该模块时优先跑对应测试文件。
- **RAG idle 调度候选扫描**（5 条）：由 `probesRunOffMainActor`、`currentProjectIsExcludedBeforeProbing`、`cancellingScanStopsProbing`、`projectSwitchDiscardsStaleScan`、`successfulSliceReusesCandidates` 锁定。候选扫描只在 MainActor 上捕获不可变路径快照，路径存在性探测必须放到后台 worker 并显式转发取消；当前项目在探测**之前**排除；探测结束后写回前比对当前项目身份，切换项目则整份丢弃旧扫描；成功切片消费候选而不是立刻重扫，缓存耗尽或超过 `candidateRefreshInterval` 才重新探测，避免 P 个项目追赶时产生 O(P²) 的主线程文件系统突发（**回归 #1251**）。改动 `RAGIndexScheduler.makeCandidates/candidatesForNextSlice/consumeCandidate` 或 `RAGProjectPathProbing` 时优先跑对应测试文件。
- **RAGPureLogic**（63 条）：由 `chunkEmptyInputReturnsEmpty`、`chunkSingleBlockProducesOneChunk`、`chunkProducesOverlapAcrossBlocks` 等用例锁定；改动该模块时优先跑对应测试文件。CRLF（`\r\n`）在 Swift 中是单个 Character，必须整体算一个换行，分块窗口与 `lineRange` 都按真实源码行计算（**回归 #1114**）。
- **RAGChunkerBoundary**（8 条）：由 `chunkBoundaryPrefersBlankLine`、`smallFunctionKeptWhole`、`lineRangeFollowsTrimmedContent` 等用例锁定。窗口切点优先空行 > 顶层声明起始行 > 窗口末端；trim 只去掉块首尾空白，`lineRange` 必须收缩到实际保留的内容行（含字符窗口分支），块中间的空行仍占真实行号（**回归 #606**）。
- **RAGSQLiteStoreConcurrency**（1 条）：由 `concurrentWritersOnOneConnectionDoNotCollide` 用例锁定；该用例用 8 个线程同时向同一 store 写入不同项目，移除 `RAGSQLiteStore` 的连接锁后必定因「cannot start a transaction within a transaction」失败。
- **RAGServiceModelMigration**（1 条）：由 `backgroundIndexRebuildsWhenEmbeddingModelChanged` 用例锁定；该用例预置一个模型标识过期但维度相同的索引状态，再以 `background: true` 触发索引，缺少后台迁移能力时会抛「后台索引暂不执行 embedding 模型迁移」。
- **RAGFileScannerFailure**（3 条）：由 `missingRootThrows`、`regularFileRootThrows`、`emptyDirectoryReturnsNoFiles` 用例锁定；扫描接口必须把「根目录不可用」与「项目确实为空」区分开，前者抛 `RAGError.projectRootUnavailable`，后者才返回空数组。
- **RAGIndexerScannerFailure**（2 条）：由 `incrementalIndexKeepsRecordsWhenRootDisappears`、`rebuildKeepsRecordsWhenRootDisappears` 用例锁定；项目根目录消失后索引必须中止，已索引文件数与索引状态保持不变，不得按「文件已删除」清空记录。
- **RAGIndexingRegistry**（3 条）：由 `overlappingScopesStayIndexingUntilLastFinish`、`projectScopesAreIndependent`、`unmatchedFinishDoesNotUnderflow` 锁定。同一项目的索引作用域可以重叠（`ensureIndexed` 在 await 处让出 actor），必须按项目引用计数：任一作用域先结束不得清除其他仍在运行的索引标记；不同项目互不影响；多余的 `finish` 不得留下负计数（**回归 #1110**）。
- **RAGCacheKey**（5 条）：由 `collidingQueryAndPathProduceDifferentKeys`、`cacheMissesAcrossCollidingTriples`、`identicalTriplesShareCacheEntry`、`topKParticipatesInTheKey`、`replacedProjectPathStillMisses` 锁定。query 与项目路径都允许出现 `|` 等字符，缓存键必须按字段长度编码而不是直接拼接分隔符，否则不同三元组会共用缓存并返回其他查询/项目的结果（**回归 #1112**）。
- **RAGLexicalIgnore**（2 条）：由 `ripgrepArgumentsDisableIgnoreRules`、`lexicalSearchFindsSourceInGitignoredDirectory` 锁定。索引扫描和路径搜索都不读取 `.gitignore`，词法搜索的 ripgrep 参数必须带 `--no-ignore`，否则被忽略目录中的源码在有其他匹配时会被静默漏掉（**回归 #1113**）。
- **RAGAncestorExclusion**（5 条）：由 `scannerFindsSourcesWhenProjectLivesUnderBuildAncestor`、`skipDecisionIgnoresAncestorsOutsideProjectRoot` 等用例锁定。排除目录（build/temp/DerivedData 等）只作用于项目根「内部」：`shouldSkipPath` 必须先相对 projectRoot 化再逐段匹配，扫描、词法 ripgrep 过滤与路径搜索都传入同一项目根，否则位于同名祖先目录下的项目整体不可搜索（**回归 #194**）。
- **RAGRipgrepLocator**（3 条）：由 `bundledRipgrepResolvesAndRuns`、`bundledCandidatePrecedesSystemPaths`、`bundledRipgrepIsUniversal` 锁定。ripgrep 随包内置（`Resources/rg`，universal），解析优先于系统 PATH，不依赖用户机器安装 rg；应用内签名副本由构建脚本放入 `Contents/MacOS`，资源 bundle 内未签名副本不得优先。
- **RAGSQLiteCandidateDedup**（3 条）：由 `mergeKeepsChunksThatShareContentPrefix`、`partialMatchDoesNotEvictFullMatch`、`fallbackOverlapIsDeduplicated` 锁定。词法与回退候选合并必须按数据库 chunk id 去重；不能用「路径 + 内容前 80 字符」，否则同前缀的不同 chunk 会互相覆盖，完整命中的旧 chunk 会在评分前被较新的部分匹配挤掉（**回归 #1115**）。
- **RAGSQLiteBlobBinding**（2 条）：由 `sqliteCopiesBlobBeforeBindReturns`、`storedEmbeddingSurvivesSourceBufferRelease` 锁定。`withUnsafeBytes` 只保证 buffer 在闭包内有效，`sqlite3_step` 在闭包外执行，因此 blob 必须用 `SQLITE_TRANSIENT` 绑定，让 SQLite 在 bind 返回前复制；bind 后覆写源缓冲区仍应能读回原值（**回归 #1111**）。
- **工具调度能力**（4 条）：由 grep/search_code 各自的 `declaresParallelReadOnlyCapability` 与 `concurrentGrepsKeepResultsIndependent`、`concurrentSearchesKeepResultsIndependent` 锁定。grep 与 search_code 声明 `parallelReadOnly`（#1312）：每次 grep 是独立 ripgrep 进程，索引访问经 RAGService actor 内部串行，工具层无共享可变状态；并发调用不得互相污染结果。
- **RAGProcessRunnerNonBlocking**（2 条）：由 `concurrentGrepsDoNotStarveCooperativePool`、`concurrentGrepsDoNotBlockEachOther` 锁定。ripgrep 调用必须离开 Swift Concurrency 协作线程池（在 GCD 线程上等待进程退出），否则并发 grep 会占满线程池、MainActor 停止调度、进程整体冻结；并发 grep 之间也不得串行化。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | 综合 | keeps the legacy plugin and tool identifiers | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `retainsStableIdentifiers` |
| 2 | 综合 | registers the RAG capability in KernelCore | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `registersProvider` |
| 3 | 综合 | 同一回合后续请求复用缓存证据，不重复检索（**回归 #604**） | — | 对同一会话同一用户消息连续 apply 两次，再换一个会话 apply | 两次都含证据；复用不重复检索，仅不同会话各检索一次 | P1 | ✅ 已覆盖 | `reinjectsEvidenceForSameTurnWithoutResearching` |
| 4 | 综合 | does not query RAG for casual conversation | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `skipsCasualConversation` |
| 5 | 综合 | does not wait for RAG while the project is indexing | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `skipsIndexingProject` |
| 6 | 综合 | includes line evidence in tool output | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `includesLineEvidence` |
| 7 | 综合 | 同一对话自动注入后紧接着的同查询检索被抑制（**回归 #467**） | — | 对同一 conversationID 先 hook.apply 再经 executeResult(context:) 调 search_code | 返回 already injected，provider 只检索一次 | P1 | ✅ 已覆盖 | `suppressesImmediateDuplicate` |
| 8 | 综合 | does not enqueue semantic search while indexing | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `skipsSemanticSearchDuringIndexing` |
| 9 | 综合 | indexes a missing project before searching | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `indexesMissingProjectBeforeSearching` |
| 10 | 综合 | merges semantic and exact file evidence | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `mergesSemanticAndExactFileEvidence` |
| 11 | 综合 | merges explicit file path evidence | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `mergesExplicitFilePathEvidence` |
| 12 | RAGIndexScheduling | selectsMissingIndexBeforeStaleIndex | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `selectsMissingIndexBeforeStaleIndex` |
| 13 | RAGIndexScheduling | neverSelectsCurrentProject | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `neverSelectsCurrentProject` |
| 14 | RAGIndexScheduling | failedProjectUsesExponentialBackoff | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `failedProjectUsesExponentialBackoff` |
| 15 | RAGIndexScheduling | selectorCanRepresentAProjectThatStillNeedsIndexing | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `selectorCanRepresentAProjectThatStillNeedsIndexing` |
| 16 | RAGPureLogic | chunkEmptyInputReturnsEmpty | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `chunkEmptyInputReturnsEmpty` |
| 17 | RAGPureLogic | chunkSingleBlockProducesOneChunk | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chunkSingleBlockProducesOneChunk` |
| 18 | RAGPureLogic | chunkProducesOverlapAcrossBlocks | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chunkProducesOverlapAcrossBlocks` |
| 19 | RAGPureLogic | chunkSkipsWhitespaceOnlyBlocks | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chunkSkipsWhitespaceOnlyBlocks` |
| 20 | RAGPureLogic | chunkSplitsOversizedBlockByCharWindow | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chunkSplitsOversizedBlockByCharWindow` |
| 21 | RAGPureLogic | chunkAssignsSequentialIndices | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chunkAssignsSequentialIndices` |
| 22 | RAGPureLogic | cosineSimilarityIdenticalVectors | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityIdenticalVectors` |
| 23 | RAGPureLogic | cosineSimilarityOrthogonalVectors | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityOrthogonalVectors` |
| 24 | RAGPureLogic | cosineSimilarityOppositeVectors | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityOppositeVectors` |
| 25 | RAGPureLogic | cosineSimilarityMismatchedLengths | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityMismatchedLengths` |
| 26 | RAGPureLogic | cosineSimilarityEmptyVectors | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `cosineSimilarityEmptyVectors` |
| 27 | RAGPureLogic | cosineSimilarityZeroMagnitude | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityZeroMagnitude` |
| 28 | RAGPureLogic | cosineSimilarityKnownValue | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cosineSimilarityKnownValue` |
| 29 | RAGPureLogic | tokenizeSplitsAsciiWords | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `tokenizeSplitsAsciiWords` |
| 30 | RAGPureLogic | tokenizeSplitsCjkIntoScalars | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `tokenizeSplitsCjkIntoScalars` |
| 31 | RAGPureLogic | tokenizeHandlesPunctuation | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `tokenizeHandlesPunctuation` |
| 32 | RAGPureLogic | tokenizeEmptyString | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `tokenizeEmptyString` |
| 33 | RAGPureLogic | lexicalBoostFullHit | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `lexicalBoostFullHit` |
| 34 | RAGPureLogic | lexicalBoostPartialHit | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `lexicalBoostPartialHit` |
| 35 | RAGPureLogic | lexicalBoostNoHit | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `lexicalBoostNoHit` |
| 36 | RAGPureLogic | lexicalBoostEmptyQuery | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `lexicalBoostEmptyQuery` |
| 37 | RAGPureLogic | sourcePathBoostScoresHits | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sourcePathBoostScoresHits` |
| 38 | RAGPureLogic | sourcePathBoostEmptyTerms | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `sourcePathBoostEmptyTerms` |
| 39 | RAGPureLogic | sourcePathBoostDoesNotMatchPartialPathToken | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sourcePathBoostDoesNotMatchPartialPathToken` |
| 40 | RAGPureLogic | normalizeProjectPathStripsTrailingSlash | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `normalizeProjectPathStripsTrailingSlash` |
| 41 | RAGPureLogic | normalizeProjectPathEmptyReturnsEmpty | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `normalizeProjectPathEmptyReturnsEmpty` |
| 42 | RAGPureLogic | normalizeProjectPathResolvesRelative | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `normalizeProjectPathResolvesRelative` |
| 43 | RAGPureLogic | displayPathStripsProjectPrefix | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `displayPathStripsProjectPrefix` |
| 44 | RAGPureLogic | displayPathReturnsLastComponentWhenEqualsProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `displayPathReturnsLastComponentWhenEqualsProject` |
| 45 | RAGPureLogic | displayPathWithoutProjectReturnsNormalizedPath | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `displayPathWithoutProjectReturnsNormalizedPath` |
| 46 | RAGPureLogic | displayPathReturnsFullPathWhenOutsideProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `displayPathReturnsFullPathWhenOutsideProject` |
| 47 | RAGPureLogic | shouldUseRAGEmptyMessageReturnsFalse | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `shouldUseRAGEmptyMessageReturnsFalse` |
| 48 | RAGPureLogic | shouldUseRAGChineseTrigger | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldUseRAGChineseTrigger` |
| 49 | RAGPureLogic | shouldUseRAGEnglishTrigger | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldUseRAGEnglishTrigger` |
| 50 | RAGPureLogic | shouldUseRAGFilePathReference | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldUseRAGFilePathReference` |
| 51 | RAGPureLogic | shouldUseRAGCodeMarker | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldUseRAGCodeMarker` |
| 52 | RAGPureLogic | shouldUseRAGQuestionWithCodeWord | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldUseRAGQuestionWithCodeWord` |
| 53 | RAGPureLogic | shouldNotUseRAGForCasualQuestion | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldNotUseRAGForCasualQuestion` |
| 54 | RAGPureLogic | shouldNotUseRAGForEnglishSubstring | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldNotUseRAGForEnglishSubstring` |
| 55 | RAGPureLogic | shouldUseRAGRejectsPlainStatement | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `shouldUseRAGRejectsPlainStatement` |
| 56 | RAGPureLogic | commonCJKIsDetected | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `commonCJKIsDetected` |
| 57 | RAGPureLogic | asciiIsNotCJK | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `asciiIsNotCJK` |
| 58 | RAGPureLogic | extensionAFromCJKIsDetected | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `extensionAFromCJKIsDetected` |
| 59 | RAGPureLogic | shouldSkipKnownBuildAndVcsDirs | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldSkipKnownBuildAndVcsDirs` |
| 60 | RAGPureLogic | shouldSkipTempAndSourcePackages | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldSkipTempAndSourcePackages` |
| 61 | RAGPureLogic | shouldSkipDerivedDataVariantsByPrefix | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shouldSkipDerivedDataVariantsByPrefix` |
| 62 | RAGPureLogic | grepExcludeDirPatternsCoverExactNamesAndPrefixGlobs | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `grepExcludeDirPatternsCoverExactNamesAndPrefixGlobs` |
| 63 | RAGPureLogic | discoverFilesCachedReturnsSameResultsAsUncached | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `discoverFilesCachedReturnsSameResultsAsUncached` |
| 64 | RAGPureLogic | findsMatchingSourceWithoutAnIndex | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `findsMatchingSourceWithoutAnIndex` |
| 65 | RAGPureLogic | respectsSearchFileFilters | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `respectsSearchFileFilters` |
| 66 | RAGPureLogic | includesContextAroundRipgrepMatch | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `includesContextAroundRipgrepMatch` |
| 67 | RAGPureLogic | returnsNoResultsForMissingProject | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `returnsNoResultsForMissingProject` |
| 68 | RAGPureLogic | findsExplicitFilePathWithoutReadingContent | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `findsExplicitFilePathWithoutReadingContent` |
| 69 | RAGPureLogic | extractsExplicitPathFromNaturalLanguage | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `extractsExplicitPathFromNaturalLanguage` |
| 70 | RAGPureLogic | findsFilenameWithFastPathEnumeration | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `findsFilenameWithFastPathEnumeration` |
| 71 | RAGPureLogic | doesNotScanPathsForOrdinaryQueries | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `doesNotScanPathsForOrdinaryQueries` |
| 72 | RAGPureLogic | persistsChunkLineRange | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `persistsChunkLineRange` |
| 73 | RAGPureLogic | removesOnlyIdenticalEvidence | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `removesOnlyIdenticalEvidence` |
| 74 | RAGPureLogic | appliesResultLimitAfterDeduplication | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `appliesResultLimitAfterDeduplication` |
| 75 | AppleNativeEmbedding | 并发 embed 不崩溃且维度一致 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `concurrentEmbedDoesNotCrash` |
| 76 | AppleNativeEmbedding | 并发 embed 结果与串行一致（向量稳定性） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `concurrentEmbedMatchesSerial` |
| 77 | AppleNativeEmbedding | 空文本返回零向量 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `emptyTextReturnsZeroVector` |
| 78 | AppleNativeEmbedding | embedBatch 结果数量与输入一致 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `embedBatchPreservesCount` |
| 79 | NLEmbeddingModelPool | 借出的泳道互不相同 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `borrowedLanesAreDistinct` |
| 80 | NLEmbeddingModelPool | 容量至少为 1 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `capacityIsAtLeastOne` |
| 81 | NLEmbeddingModelPool | 归还后可再次借出 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `releasedLaneCanBeBorrowedAgain` |
| 82 | NLEmbeddingModelPool | 池耗尽时借出会阻塞，归还后解除 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `borrowBlocksWhenExhausted` |
| 83 | NLEmbeddingModelPool | 同一泳道重复查询返回同一模型实例（缓存生效） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `laneCachesModelInstances` |
| 84 | NLEmbeddingModelPool | 没有模型的语言返回 nil 且被记录为缺失 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `laneRecordsMissingModels` |
| 85 | NativeEmbeddingCandidates | 检测语言排在首位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `detectedLanguageComesFirst` |
| 86 | NativeEmbeddingCandidates | 不支持的检测语言被忽略 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unsupportedDetectedLanguageIgnored` |
| 87 | NativeEmbeddingCandidates | 候选无重复 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `candidatesAreUnique` |
| 88 | WordLevelFallback | 整段文本的词级平均可用（不再返回 nil） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `averagedWordVectorWorksForLongText` |
| 89 | WordLevelFallback | 空文本的词级平均返回 nil | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `averagedWordVectorReturnsNilForEmptyText` |
| 90 | WordLevelFallback | 词级平均对不同文本产生不同向量 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `averagedWordVectorDistinguishesTexts` |
| 91 | EmbeddingThreshold | 长文本的 embed 显著快于句子级整段 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `longTextUsesWordLevelAveraging` |
| 92 | EmbeddingThreshold | 短文本与长文本都能产出有效向量 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `bothStrategiesProduceValidVectors` |
| 93 | EmbeddingThreshold | 阈值常量合理 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `thresholdIsReasonable` |
| 94 | ProjectRAGPlugin | search_code 未传 project_path 时使用会话绑定项目 | 会话绑定一个不存在的项目路径 | 调用 `executeResult(context:arguments:)` | 报错路径为会话项目而非当前项目 | P1 | ✅ 已覆盖 | `usesConversationProject` |
| 95 | ProjectRAGPlugin | search_code 显式 project_path 优先于会话绑定项目 | 会话绑定项目 A，显式传 B | 调用 `executeResult(context:arguments:)` | 报错路径为 B，不含 A | P1 | ✅ 已覆盖 | `explicitPathBeatsConversationProject` |
| 96 | RAGSQLiteStoreConcurrency | 并发索引不同项目不会因同一连接的嵌套事务互相失败 | 单一 `RAGSQLiteStore` 连接 | 8 个线程同时释放并各写入一个不同项目的 200 个 chunk | 全部写入成功，每个项目都有完整的文件状态与 chunk | P0 | ✅ 已覆盖 | `concurrentWritersOnOneConnectionDoNotCollide` |
| 97 | RAGServiceModelMigration | 模型不匹配时后台索引仍完成全量重建 | 索引状态记录旧 embedding 模型，维度与当前一致 | 以 `background: true` 调用 `ensureIndexed` | 重建完成，索引状态与 chunk 数量更新为新模型 | P1 | ✅ 已覆盖 | `backgroundIndexRebuildsWhenEmbeddingModelChanged` |
| 98 | ProjectRAGPlugin 启动调度 | 启动时没有当前项目也会启动 idle 调度 | kernel 注册了项目与 idle 能力，但当前项目为 nil | 调用 `onBoot` 并等待后台任务 | `scheduler` 非 nil；关闭后恢复 nil | P1 | ✅ 已覆盖 | `startsIdleSchedulerWithoutCurrentProject` |
| 99 | ProjectRAGProvider 观察者生命周期 | 释放 handle 后不再收到事件 | Provider 已注册一个观察者 | 广播事件、释放 handle 后再广播 | 释放前后事件次数不变 | P1 | ✅ 已覆盖 | `releasedHandleStopsReceivingEvents` |
| 100 | ProjectRAGProvider 观察者生命周期 | 释放 handle 后回调捕获的值可以释放 | 回调强引用一个测试对象 | 释放 handle 并检查弱引用 | 弱引用变为 nil，Provider 不再强持有回调 | P1 | ✅ 已覆盖 | `releasingHandleReleasesCallbackCapture` |
| 101 | ProjectRAGProvider 观察者生命周期 | cancel 立即注销观察者 | Provider 已注册一个观察者 | 调用 `cancel` 后再广播事件 | 回调只收到注销前的事件 | P1 | ✅ 已覆盖 | `cancelRemovesObserver` |
| 102 | RAGInjectionDeduplication | 去重键只保存固定长度摘要 | — | 用含敏感正文的消息构造去重键并比较 | 摘要为 64 位十六进制且不含原文；会话 ID 或消息序号不同则为不同键 | P1 | ✅ 已覆盖 | `keyStoresOnlyDigest` |
| 103 | RAGInjectionDeduplication | 超过容量后淘汰最旧的回合 | 容量为 2 的去重窗口 | 依次记录三个不同回合 | 集合始终不超过 2 条，最旧回合被淘汰 | P1 | ✅ 已覆盖 | `evictsOldestTurnBeyondCapacity` |
| 104 | RAGInjectionDeduplication | 重复记录同一回合不会扩大窗口 | 容量为 2 的去重窗口 | 记录同一回合两次再记录另一回合 | 集合为 2 条且原回合仍被记住 | P1 | ✅ 已覆盖 | `recordingSameTurnIsIdempotent` |
| 105 | RAGFileScannerFailure | 项目根目录不存在时扫描抛错 | — | 对不存在的路径调用 `discoverFilesOrThrow` | 抛 `RAGError.projectRootUnavailable`；宽松接口仍返回空数组 | P1 | ✅ 已覆盖 | `missingRootThrows` |
| 106 | RAGFileScannerFailure | 根路径是普通文件时扫描抛错 | 根路径指向一个 .swift 文件 | 对该路径调用 `discoverFilesOrThrow` | 抛 `RAGError.projectRootUnavailable` | P1 | ✅ 已覆盖 | `regularFileRootThrows` |
| 107 | RAGFileScannerFailure | 空目录扫描返回空数组 | 创建一个无文件的临时目录 | 对该目录调用 `discoverFilesOrThrow` | 返回空数组且不抛错 | P1 | ✅ 已覆盖 | `emptyDirectoryReturnsNoFiles` |
| 108 | RAGIndexerScannerFailure | 增量索引时项目根消失保留旧记录 | 已成功索引一个含 Swift 文件的项目 | 删除项目目录后再执行增量索引 | 抛错，已索引文件数与索引状态保持不变 | P1 | ✅ 已覆盖 | `incrementalIndexKeepsRecordsWhenRootDisappears` |
| 109 | RAGIndexerScannerFailure | 全量重建时项目根消失保留旧记录 | 已成功重建一个含 Swift 文件的项目 | 删除项目目录后再执行全量重建 | 抛错，已索引文件数保持不变（扫描先于删除） | P1 | ✅ 已覆盖 | `rebuildKeepsRecordsWhenRootDisappears` |
| 110 | RAGIndexingRegistry | 重叠索引作用域在最后一个结束前保持索引状态（**回归 #1110**） | 对同一项目调用两次 `start` | 调用一次 `finish` 后再查询 | `contains` 与 `hasAnyIndexing` 仍为真；第二次 `finish` 后才清空 | P0 | ✅ 已覆盖 | `overlappingScopesStayIndexingUntilLastFinish` |
| 111 | RAGIndexingRegistry | 不同项目的索引状态互不影响 | 两个项目各 `start` 一次 | 结束第一个项目 | 第一个项目不再 indexing，第二个仍 indexing | P1 | ✅ 已覆盖 | `projectScopesAreIndependent` |
| 112 | RAGIndexingRegistry | 多余的 finish 不会留下负计数 | 未调用 `start` | 直接调用 `finish` 后再 `start`/`finish` | 多余 `finish` 后为空；正常配对后仍能正确清空 | P2 | ✅ 已覆盖 | `unmatchedFinishDoesNotUnderflow` |
| 113 | RAGSQLiteBlobBinding | SQLite 在 bind 返回前复制 blob（**回归 #1111**） | 创建内存表并准备插入语句 | 用原始指针绑定 blob，bind 返回后覆写源缓冲区再 step/读回 | 读回值与原值一致，证明 SQLite 已复制 | P0 | ✅ 已覆盖 | `sqliteCopiesBlobBeforeBindReturns` |
| 114 | RAGSQLiteBlobBinding | 源缓冲区释放后仍能读回完整向量（**回归 #1111**） | 临时数据库与已知 embedding | `replaceFileChunks` 后制造内存复用并 `loadChunks` | 读回的 embedding 与写入值一致 | P1 | ✅ 已覆盖 | `storedEmbeddingSurvivesSourceBufferRelease` |
| 115 | RAGCacheKey | 含分隔符的 query/项目路径不产生相同缓存键（**回归 #1112**） | topK 固定为 3 | 对比 `("alpha\|/tmp/B", "/tmp/A")` 与 `("alpha", "/tmp/B\|/tmp/A")` 的 key | 两个 key 不相等 | P0 | ✅ 已覆盖 | `collidingQueryAndPathProduceDifferentKeys` |
| 116 | RAGCacheKey | 碰撞三元组之间不共享缓存条目（**回归 #1112**） | 先写入第一组结果 | 用第二组三元组构造 key 并 `get` | 返回 nil，未命中第一组结果 | P0 | ✅ 已覆盖 | `cacheMissesAcrossCollidingTriples` |
| 117 | RAGCacheKey | 相同三元组稳定命中同一条目 | 写入 query/projectPath/topK 完全相同的结果 | 用相同三元组再次构造 key 并 `get` | key 相同且读回原结果 | P1 | ✅ 已覆盖 | `identicalTriplesShareCacheEntry` |
| 118 | RAGCacheKey | topK 参与缓存键 | 其他字段相同 | 分别用 topK 3 与 4 构造 key | 两个 key 不相等 | P1 | ✅ 已覆盖 | `topKParticipatesInTheKey` |
| 119 | RAGCacheKey | 切换项目路径后不复用旧缓存 | 已向项目 A 写入结果 | 用项目 B 构造 key 并 `get` | 返回 nil | P1 | ✅ 已覆盖 | `replacedProjectPathStillMisses` |
| 120 | RAGLexicalIgnore | ripgrep 词法参数禁用 ignore 规则（**回归 #1113**） | 任意查询词与项目路径 | 构造 `RAGLexicalFileSearcher.ripgrepArguments` | 参数包含 `--no-ignore`，项目路径位于末尾 | P0 | ✅ 已覆盖 | `ripgrepArgumentsDisableIgnoreRules` |
| 121 | RAGLexicalIgnore | 词法搜索包含被忽略目录中的源码（**回归 #1113**） | 临时 git 仓库，`.gitignore` 忽略 `generated/` | `Tracked.swift` 与 `generated/Ignored.swift` 都含查询词，执行词法搜索 | 两条来源都出现在结果中，不得遗漏被忽略目录 | P0 | ✅ 已覆盖 | `lexicalSearchFindsSourceInGitignoredDirectory` |
| 122 | RAGPureLogic | CRLF 只计一次换行，内容与行号正确（**回归 #1114**） | 内容为 `"a\r\nb"` | 执行 `RAGChunker().chunk` | 内容为 `"a\nb"`，`lineRange` 为 1...2 | P0 | ✅ 已覆盖 | `chunkTreatsCRLFAsSingleLineBreak` |
| 123 | RAGPureLogic | CRLF 文件按真实源码行切窗口 | 10 行内容全部用 `\r\n` 连接 | `maxLines: 4, overlapLines: 0` 执行分块 | 窗口为 1...4、5...8、9...10 | P1 | ✅ 已覆盖 | `chunkCountsCRLFWindowsBySourceLines` |
| 124 | RAGPureLogic | CRLF 中的空行仍占真实行号 | 内容为 `"a\r\n\r\nb"` | 执行分块 | 内容为 `"a\n\nb"`，`lineRange` 为 1...3 | P1 | ✅ 已覆盖 | `chunkKeepsBlankLineInCRLF` |
| 125 | RAGPureLogic | 单独的 CR 也作为换行 | 内容为 `"a\rb"` | 执行分块 | 内容为 `"a\nb"`，`lineRange` 为 1...2 | P2 | ✅ 已覆盖 | `chunkTreatsLoneCarriageReturnAsLineBreak` |
| 126 | RAGSQLiteCandidateDedup | 前 80 字符相同的不同 chunk 不被合并丢弃（**回归 #1115**） | 同一文件两个 chunk 共享 80 字符前缀，后续内容不同 | `loadCandidateChunks` 检索 `alpha beta` | 两个 chunk 都保留 | P0 | ✅ 已覆盖 | `mergeKeepsChunksThatShareContentPrefix` |
| 127 | RAGSQLiteCandidateDedup | 较新的部分匹配不挤掉较旧的完整匹配（**回归 #1115**） | 旧 chunk 含 `alpha beta`，新 chunk 只含 `alpha`，前缀相同 | `loadCandidateChunks` 检索 `alpha beta` | 旧、新 chunk 的 id 都在候选中 | P0 | ✅ 已覆盖 | `partialMatchDoesNotEvictFullMatch` |
| 128 | RAGSQLiteCandidateDedup | 词法与回退重叠的同一 chunk 只保留一次 | 单 chunk 命中查询词 | `loadCandidateChunks` 合并词法与回退 | 结果仅一条，内容不变 | P1 | ✅ 已覆盖 | `fallbackOverlapIsDeduplicated` |
| 129 | RAGServiceEnsureOutcome | 暂停/新鲜/节流/完成索引返回不同结果（**回归 #1116**） | 当前模型且刚索引过的项目、无索引项目 | 依次在暂停、新鲜、节流与缺索引状态调用 `ensureIndexed` | 分别返回 `.paused`、`.fresh`、`.throttled`、`.indexed` | P0 | ✅ 已覆盖 | `ensureIndexedReportsDistinctOutcomes` |
| 130 | RAGServiceEnsureOutcome | 只有完成索引或索引新鲜算作进展（**回归 #1116**） | 四种结果值 | 检查 `confirmsProgress` | `indexed`/`fresh` 为 true，`throttled`/`paused` 为 false | P1 | ✅ 已覆盖 | `onlyIndexedAndFreshConfirmProgress` |
| 131 | RAGServiceCancellation | 中断前捕获的令牌无法重新打开后台索引（**回归 #1117**） | 服务已初始化，先捕获令牌再调用 `cancelBackgroundIndexing` | 用旧令牌以 `background: true` 调用 `ensureIndexed`（连续两次），再用新令牌索引 | 旧令牌抛 `CancellationError` 且没有写入索引状态；新令牌返回 `.indexed` 且 chunk 数大于 0 | P0 | ✅ 已覆盖 | `staleTokenCannotRestartBackgroundIndexing` |
| 132 | RAGServiceCancellation | 前台索引不受后台取消令牌影响 | 服务已初始化并调用过 `cancelBackgroundIndexing` | 以 `background: false` 调用 `ensureIndexed` | 返回 `.indexed`，索引状态有 chunk，前台工作不被后台令牌阻断 | P1 | ✅ 已覆盖 | `foregroundIndexingIgnoresBackgroundCancellation` |
| 133 | RAGRipgrepLocator | 内置 ripgrep 优先解析且可执行 | 包资源内置 rg | 调用 `RAGRipgrepLocator.executable()` 并运行 `--version` | 返回 bundle 内 rg 而非系统 PATH 副本，退出码 0 且输出含 ripgrep | P0 | ✅ 已覆盖 | `bundledRipgrepResolvesAndRuns` |
| 134 | RAGRipgrepLocator | bundle 候选排在系统 PATH 之前 | 包资源内置 rg，PATH 中可能存在 rg | 比较 `candidates()` 中 bundle 路径与各 PATH 候选的顺序 | bundle 候选先于所有系统 PATH 候选 | P0 | ✅ 已覆盖 | `bundledCandidatePrecedesSystemPaths` |
| 135 | RAGRipgrepLocator | 内置 rg 为双架构 universal 二进制 | 包资源内置 rg | 对 bundle rg 运行 `lipo -archs` | 同时包含 arm64 与 x86_64 | P1 | ✅ 已覆盖 | `bundledRipgrepIsUniversal` |
| 136 | RAGContextBuilderBudget | prompt 落在 token 预算内且片段完整 | 10 个片段、maxTokens 600、utf8/3 估算器 | 调用 `buildPrompt` 并估算结果 | 估算 ≤ 600，保留片段内容完整无半截，且少于 10 个 | P1 | ✅ 已覆盖 | `promptFitsTokenBudget` |
| 137 | RAGContextBuilderBudget | nil 预算保留 9000 字符旧上限 | 6 个 4000 字符片段、maxTokens nil | 调用 `buildPrompt` | 总字符 < 11000 且含截断标记 | P1 | ✅ 已覆盖 | `nilBudgetKeepsLegacyCharLimit` |
| 138 | RAGContextBuilderBudget | 极小预算丢弃全部片段并跳过注入 | maxTokens 10 | 调用 `buildPrompt` | 返回 nil（连 disclaimer 都放不下） | P1 | ✅ 已覆盖 | `tinyBudgetDropsAllSnippets` |
| 139 | ProjectRAGLLMContextHookBudget | 预算为 0 时不注入 | injectedContentTokenBudget 0 | 调用 `hook.apply` | messages 不变 | P0 | ✅ 已覆盖 | `hookSkipsInjectionWhenBudgetZero` |
| 140 | ProjectRAGLLMContextHookBudget | 注入消息整体遵守预算 | injectedContentTokenBudget 600、10 个片段 | 调用 `hook.apply` 并估算注入消息 | 注入消息估算 ≤ 600 | P0 | ✅ 已覆盖 | `hookHonorsInjectedContentBudget` |
| 141 | ProjectRAGLLMContextHookPosition | 注入保留历史前缀 | [system, user1, assistant1, user2] | 调用 `hook.apply` | 前 3 条逐元素不变，新 system 位于下标 3，user2 顺延 | P1 | ✅ 已覆盖 | `injectionPreservesHistoryPrefix` |
| 142 | ProjectRAGLLMContextHookPosition | 末尾有 system 时仍以最后一条 user 为锚 | [user1, assistant1, user2, system] | 调用 `hook.apply` | 新 system 位于下标 2，user2 与末尾 system 顺延 | P1 | ✅ 已覆盖 | `injectionBeforeLatestUserWhenTrailingSystemExists` |
| 143 | RAGIntentAnalyzerAutoInject | 闲聊问句不自动注入 | 「今天天气怎么样」 | 调用 `shouldAutoInject` | false | P1 | ✅ 已覆盖 | `casualQuestionDoesNotAutoInject` |
| 144 | RAGIntentAnalyzerAutoInject | 设计类问句自动注入 | 「登录功能是怎么设计的」 | 调用 `shouldAutoInject` | true（含「设计」） | P1 | ✅ 已覆盖 | `designQuestionAutoInjects` |
| 145 | RAGIntentAnalyzerAutoInject | 标识符问句自动注入 | 「LoginViewController 在哪初始化」 | 调用 `shouldAutoInject` | true（含标识符样词） | P1 | ✅ 已覆盖 | `identifierQuestionAutoInjects` |
| 146 | RAGIntentAnalyzerAutoInject | 宽触发词仍允许工具侧检索但不自动注入 | 「这个项目怎么样」 | 比较 `shouldUseRAG` 与 `shouldAutoInject` | 前者 true，后者 false | P1 | ✅ 已覆盖 | `broadTriggerStillAllowsToolUse` |
| 147 | RAGInjectionPolicy | 语义分低于阈值不注入 | 单条 semantic 0.49 | 调用 `shouldInject` | false | P1 | ✅ 已覆盖 | `semanticBelowThresholdDoesNotInject` |
| 148 | RAGInjectionPolicy | 语义分达到阈值注入 | 单条 semantic 0.50 | 调用 `shouldInject` | true | P1 | ✅ 已覆盖 | `semanticAtThresholdInjects` |
| 149 | RAGInjectionPolicy | 两条词法命中注入 | filesystemLexical + indexedLexical | 调用 `shouldInject` | true | P1 | ✅ 已覆盖 | `twoLexicalHitsInject` |
| 150 | RAGInjectionPolicy | 单条词法命中不注入 | 单条 filesystemLexical | 调用 `shouldInject` | false | P1 | ✅ 已覆盖 | `singleLexicalHitDoesNotInject` |
| 151 | ProjectRAGLLMContextHookGate | 低置信结果不注入 | 单条 semantic 0.40 | 调用 `hook.apply` | messages 不变 | P1 | ✅ 已覆盖 | `lowConfidenceResultsSkipInjection` |
| 152 | RAGCodeSearchToolContract | 缺少 query 必须抛工具错误 | arguments 为空 | 调用 `execute` | 抛 `ToolExecutionError`，不返回错误字符串 | P0 | ✅ 已覆盖 | `missingQueryThrows` |
| 153 | RAGCodeSearchToolContract | 无项目上下文必须抛工具错误 | Runtime 未配置且无 project_path | 调用 `execute` | 抛 `ToolExecutionError` | P0 | ✅ 已覆盖 | `missingProjectThrows` |
| 154 | RAGCodeSearchToolContract | 不存在的路径必须抛工具错误 | project_path 指向不存在目录 | 调用 `execute` | 抛 `ToolExecutionError` 且 reason 含该路径 | P0 | ✅ 已覆盖 | `nonexistentPathThrows` |
| 155 | RAGCodeSearchToolContract | provider 不可用必须抛工具错误 | Runtime 已 reset、路径存在 | 调用 `execute` | 抛 `ToolExecutionError` | P0 | ✅ 已覆盖 | `unavailableProviderThrows` |
| 156 | RAGCodeSearchToolContract | 越界 top_k 安全钳制不得崩溃 | top_k = -5 / 999 / "abc" | 调用 `execute` 并记录 provider 收到的 topK | 依次钳制为 1 / 20 / 默认 8，无 trap | P0 | ✅ 已覆盖 | `topKClampedToSchemaRange` |
| 157 | RAGCodeSearchToolContract | 空结果返回引导文案而非错误 | provider 返回空结果 | 调用 `execute` | 含 No code matched 与 grep 建议，不含 Error | P1 | ✅ 已覆盖 | `emptyResultReturnsInformationalString` |
| 158 | RAGGrepSearcher | 字面量与正则命中 | fixture 含 handleRequest/HandleRequest | 分别用字面量与 `[Hh]andleRequest` 搜索 | 命中 1 与 2 条，行号正确 | P1 | ✅ 已覆盖 | `findsLiteralAndRegexMatches` |
| 159 | RAGGrepSearcher | gitignore 目录内文件不得漏掉（**回归 #1113 同构**） | git 仓库且 generated/ 被忽略 | 搜索 needle | 跟踪与被忽略文件都命中 | P0 | ✅ 已覆盖 | `respectsNoIgnore` |
| 160 | RAGGrepSearcher | glob 过滤生效 | a.swift 与 notes.md 均含 needle | glob `*.swift` | 仅 a.swift 命中 | P1 | ✅ 已覆盖 | `globFilterWorks` |
| 161 | RAGGrepSearcher | case_insensitive 开关生效 | 文件内容为 Needle | 默认与 caseInsensitive 搜索 needle | 分别命中 0 与 1 条 | P1 | ✅ 已覆盖 | `caseInsensitiveFlagWorks` |
| 162 | RAGGrepSearcher | 非法正则必须抛错 | pattern 为 `[` | 调用 `search` | 抛 `RAGGrepError` | P0 | ✅ 已覆盖 | `invalidRegexThrows` |
| 163 | RAGGrepSearcher | rg 缺失必须显式报错不得静默回退 | 注入不存在的可执行路径 | 调用 `search` | 抛 `RAGGrepError.ripgrepUnavailable` | P0 | ✅ 已覆盖 | `missingRipgrepThrows` |
| 164 | RAGGrepSearcher | maxResults 截断命中但总数完整 | 10 行命中、maxResults 3 | 调用 `search` | 3 条命中、totalMatchCount 10 | P1 | ✅ 已覆盖 | `maxResultsCapsMatchesButCountsAll` |
| 165 | RAGGrepSearcher | context_lines 携带上下文行 | 3 行文件、contextLines 1 | 调用 `search` | 共 3 行其中 2 行 isContext | P1 | ✅ 已覆盖 | `contextLinesIncluded` |
| 166 | RAGGrepSearcher | 超预算输出截断附标记且字节封顶 | 400 条 120 字符命中 | 调用 `formatOutput` | utf8 ≤ 20000 且 truncated 计数正确 | P0 | ✅ 已覆盖 | `outputBudgetTruncatesWithMarker` |
| 167 | RAGGrepSearcher | 输出用相对路径且上下文行用 - 分隔 | 合成 2 行 outcome | 调用 `formatOutput` | `src/A.swift-1-` 与 `src/A.swift:2:` | P1 | ✅ 已覆盖 | `formatOutputUsesRelativePathsAndContextSeparator` |
| 168 | RAGGrepTool | 缺少 pattern 必须抛工具错误 | arguments 为空 | 调用 `execute` | 抛 `ToolExecutionError` | P0 | ✅ 已覆盖 | `missingPatternThrows` |
| 169 | RAGGrepTool | 不存在的路径必须抛工具错误 | path 指向不存在目录 | 调用 `execute` | 抛错且 reason 含该路径 | P0 | ✅ 已覆盖 | `nonexistentPathThrows` |
| 170 | RAGGrepTool | 无项目上下文必须抛工具错误 | Runtime 已 reset 且无 path | 调用 `execute` | 抛 `ToolExecutionError` | P0 | ✅ 已覆盖 | `missingProjectThrows` |
| 171 | RAGGrepTool | 无命中返回引导文案 | fixture 无匹配 pattern | 调用 `execute` | 含 No matches，不含 Error | P1 | ✅ 已覆盖 | `noMatchReturnsInformationalString` |
| 172 | RAGGrepTool | 越界 max_results 安全钳制不得崩溃 | -5 / 9999 / "abc" | 调用 `execute` 并统计命中行 | 依次 1 / 10 / 10 行，无 trap | P0 | ✅ 已覆盖 | `maxResultsClampedToSchemaRange` |
| 173 | RAGGrepTool | 显式 path 优先于会话项目 | 会话指向不存在目录 | 带 path 调用 `executeResult` | 命中显式目录内文件 | P1 | ✅ 已覆盖 | `explicitPathBeatsConversationProject` |
| 174 | RAGGrepTool | 无显式 path 时使用会话项目 | 会话绑定真实目录 | 不带 path 调用 `executeResult` | 命中该目录文件 | P1 | ✅ 已覆盖 | `conversationProjectUsedWhenNoExplicitPath` |
| 175 | RAGGrepTool | context_lines 输出上下文 | 3 行 fixture、context_lines 1 | 调用 `execute` | 含 -1- / :2: / -3- 三种行 | P1 | ✅ 已覆盖 | `contextLinesAddsSurroundingLines` |
| 176 | CodeNavigationCoordinatorIndexing | 索引进行中实时搜索必须仍返回结果 | isIndexing true、项目内有匹配文件 | 调用 `coordinator.search` | 非空且全部为实时 matchKind | P0 | ✅ 已覆盖 | `liveSearchWorksWhileIndexing` |
| 177 | CodeNavigationCoordinatorIndexing | 索引进行中语义检索不得排队 | isIndexing true | 调用 search 并统计 provider 调用 | search 与 ensureIndexed 均 0 次 | P0 | ✅ 已覆盖 | `semanticSkippedWhileIndexing` |
| 178 | CodeNavigationCoordinatorIndexing | 索引就绪时语义与实时结果合并 | isIndexing false、索引存在 | 调用 search | semantic 与 filesystemLexical 都在 | P1 | ✅ 已覆盖 | `semanticMergedWhenIdle` |
| 179 | RAGQueryAnalyzer | 中文设计问句提取领域词 | 「登录功能是怎么设计的」 | 调用 `extractTerms` | 含登录，不含怎么/功能/设计 | P1 | ✅ 已覆盖 | `chineseDesignQuestionExtractsDomainTerm` |
| 180 | RAGQueryAnalyzer | 标识符保留原大小写且普通英文词不算 | 「Where is LoginViewController defined」 | 调用 `extractTerms` | 含 LoginViewController，不含 where/defined | P1 | ✅ 已覆盖 | `identifierPreserved` |
| 181 | RAGQueryAnalyzer | 文件名片段保留 | 「打开 Package.swift 看看」 | 调用 `extractTerms` | 含 Package.swift | P1 | ✅ 已覆盖 | `fileNamePreserved` |
| 182 | RAGQueryAnalyzer | 空提取回退旧分词 | 「hello world」 | 调用 `extractTerms` | 与 `RAGTextUtils.tokenize` 一致 | P1 | ✅ 已覆盖 | `emptyExtractionFallsBackToTokenize` |
| 183 | RAGQueryAnalyzer | 搜索词上限 8 个 | 10 个标识符 | 调用 `extractTerms` | 取前 8 个 | P1 | ✅ 已覆盖 | `termCapAtEight` |
| 184 | RAGQueryAnalyzer | 优先级标识符 > 文件名 > CJK | 混合查询 | 调用 `extractTerms` | 按优先级顺序输出 | P1 | ✅ 已覆盖 | `priorityOrderIdentifierThenFileNameThenCJK` |
| 185 | RAGQueryAnalyzer | 下划线/数字算标识符 | 「user_id 和 abc123 在哪」 | 调用 `extractTerms` | 含 user_id 与 abc123 | P1 | ✅ 已覆盖 | `snakeCaseAndDigitsQualifyAsIdentifiers` |
| 186 | CodeNavigationCoordinatorQuery | 词法搜索必须使用提取后的搜索词 | A 仅含疑问词、B 含领域词 | search topK 1 | 命中 B.swift 而非 A.swift | P0 | ✅ 已覆盖 | `lexicalSearchUsesExtractedTerms` |
| 187 | CodeNavigationFusion | 跨源共识必须优先于单路高分 | X 词法/路径第 1、语义第 5；Y 仅语义第 1 原始分 0.99 | 调用 `fuse` | X 排第一，展示分 0.3 | P0 | ✅ 已覆盖 | `rrfPrefersCrossSourceConsensus` |
| 188 | CodeNavigationFusion | 同文件重叠区间去重 | A.swift 15-25 与 10-20 | 调用 `fuse` | 仅 1 条且 fusedScore > 1/61 | P1 | ✅ 已覆盖 | `overlappingLineRangesDeduplicated` |
| 189 | CodeNavigationFusion | 展示分保留簇内最佳原始分 | 同一证据两路 0.4 / 0.7 | 调用 `fuse` | bestOriginalScore 0.7 | P1 | ✅ 已覆盖 | `displayScoreKeepsBestOriginal` |
| 190 | CodeNavigationFusion | 相同内容跨文件去重 | A/B 不同文件同内容 | 调用 `fuse` | 仅 1 条 | P1 | ✅ 已覆盖 | `identicalContentDeduplicatedAcrossSources` |
| 191 | CodeNavigationFusion | 协调器排序走 RRF 且保留最佳展示分 | 语义 Y 0.99 + X、词法 X | 调用 `coordinator.search` | X 第一且 score ≈ 0.85 | P0 | ✅ 已覆盖 | `coordinatorOrdersCrossSourceConsensusFirst` |
| 192 | RAGCodeSearchToolOutput | 超预算输出必须截断附标记 | 20 个大片段 | 调用 `execute` | utf8 ≤ 20000 且含 truncated 与 grep 建议 | P0 | ✅ 已覆盖 | `searchCodeOutputBudgetTruncates` |
| 193 | RAGCodeSearchToolOutput | 单片段 3000 字符截断 | 5000 字符片段 | 调用 `execute` | 不含 3001 连续字符且含 snippet clipped | P0 | ✅ 已覆盖 | `searchCodeSnippetClippedAt3000` |
| 194 | RAGCodeSearchToolOutput | 头部展示证据构成 | semantic/lexical/path 各 1 | 调用 `execute` | 含 semantic: 1, live-lexical: 1, path: 1 | P1 | ✅ 已覆盖 | `searchCodeHeaderShowsEvidenceMix` |
| 195 | RAGFTS5AvailabilityProbe | 探测内置 SQLite 的 FTS5 可用性 | 内存数据库 | CREATE VIRTUAL TABLE fts5 + PRAGMA compile_options | 建表结果与 ENABLE_FTS5 编译项一致 | P2 | ✅ 已覆盖 | `probeFTS5Availability` |
| 196 | RAGBM25 | 稀有词命中排在高频词之上 | 3 候选文档 cache 高频 quokka 稀有 | 调用 `RAGBM25.scores` | 含稀有词文档得分最高 | P1 | ✅ 已覆盖 | `bm25RanksRareTermHigher` |
| 197 | RAGBM25 | 同词频下短文档得分更高 | needle 各出现一次的长短文档 | 调用 `RAGBM25.scores` | 短文档得分高于长文档 | P1 | ✅ 已覆盖 | `bm25PrefersShorterDocumentAtEqualFrequency` |
| 198 | RAGBM25 | 中文查询逐字分词后仍有得分 | 查询「登录」中英候选各一 | 调用 `RAGBM25.scores` | 中文文档 > 0 无关文档 = 0 | P1 | ✅ 已覆盖 | `cjkQueryReturnsResults` |
| 199 | RAGRetrieverBM25Fusion | ANN 与 BM25 候选必须经 RRF 融合排序 | ANN X/Y + 词法 Z/X | 调用 `retrieve` | 共识 X 第一且 Z 为 indexedLexical | P0 | ✅ 已覆盖 | `rrfFusesAnnAndLexical` |
| 200 | RAGChunkerBoundary | 切点优先落在空行 | 窗口内含空行与函数 | 调用 `chunk` | 首块收口在空行前不进函数体 | P1 | ✅ 已覆盖 | `chunkBoundaryPrefersBlankLine` |
| 201 | RAGChunkerBoundary | 小函数整体保留在同一块 | 13 行文件函数跨窗口末端 | 调用 `chunk` | 函数首尾同块且首块不含函数 | P1 | ✅ 已覆盖 | `smallFunctionKeptWhole` |
| 202 | RAGChunkerBoundary | 无空行时切在顶层声明之前 | public struct 起始行在窗口内 | 调用 `chunk` | 首块止于声明前一行 | P1 | ✅ 已覆盖 | `declarationStartPreferredOverMidBody` |
| 203 | RAGChunkerBoundary | 超长声明退回字符窗口 | 单行 500+ 字符声明 | 调用 `chunk` | 多块且每块 ≤ maxChars | P1 | ✅ 已覆盖 | `oversizedDeclarationFallsBackToCharWindow` |
| 204 | RAGRetrieverThreshold | 低分语义候选必须丢弃 | cosine≈0.1 语义 + 词法命中 | 调用 `retrieve` | 仅剩词法结果 | P1 | ✅ 已覆盖 | `lowScoreSemanticCandidatesDropped` |
| 205 | RAGRetrieverThreshold | 语义全丢时走词法兜底 | topK=1 融合仅低分语义 | 调用 `retrieve` | 返回词法命中 indexedLexical | P1 | ✅ 已覆盖 | `allDroppedFallsBackToLexical` |
| 206 | RAGVectorPersistence | 二次初始化不得 DROP 或回灌 vec 行 | chunks embedding 漂移为 32 维 | 两次 `configureVectorBackend` | 二次成功且 ANN 仍命中 | P0 | ✅ 已覆盖 | `secondInitializeKeepsVectorRows` |
| 207 | RAGVectorPersistence | 维度变化强制重建 vec 表 | 64→32 维且 chunks 已重嵌 | 调用 `configureVectorBackend` | ANN 命中且 rag_meta 记录 32 | P1 | ✅ 已覆盖 | `dimensionChangeForcesRebuild` |
| 208 | RAGVectorPersistence | vec 行数不一致必须触发回灌 | 模拟崩溃丢失 vec 行 | 调用 `configureVectorBackend` | ANN 重新命中 | P0 | ✅ 已覆盖 | `rowCountMismatchTriggersRebuild` |
| 209 | RAGProjectWatcher | debounce 合并连续事件为一次触发 | debounce 0.1s，连发 3 个事件 | 调用 `handleEvent` 三次 | 仅触发 1 次增量索引 | P1 | ✅ 已覆盖 | `debounceCoalescesEvents` |
| 210 | RAGProjectWatcher | 旧项目晚到事件不得触发索引 | 当前项目已切换为其它路径 | 旧路径事件过 debounce | 身份校验丢弃，0 次触发 | P0 | ✅ 已覆盖 | `staleProjectEventDropped` |
| 211 | RAGProjectWatcher | 索引暂停时不得触发 | `isPaused` 返回 true | 事件过 debounce | 0 次触发 | P0 | ✅ 已覆盖 | `pausedWatcherDoesNotTrigger` |
| 212 | RAGProjectWatcher | 真实 FSEvents 流写入后触发 | 临时目录真实流，latency 0.1s | 写入一个 Swift 文件 | debounce 后触发该项目索引 | P1 | ✅ 已覆盖 | `fileEventsStreamTriggersOnWrite` |
| 213 | RAGGrepTool | grep 声明并行只读能力（#1312） | — | 读取 `executionCapability` | 为 `.parallelReadOnly` | P1 | ✅ 已覆盖 | `declaresParallelReadOnlyCapability` |
| 214 | RAGGrepTool | 并发 grep 结果互不污染（#1312） | fixture A/B 各含不同标记行 | TaskGroup 并发执行 4 个 grep | 每份输出只含自己的标记，4 份结果各自独立 | P1 | ✅ 已覆盖 | `concurrentGrepsKeepResultsIndependent` |
| 215 | RAGCodeSearchToolContract | search_code 声明并行只读能力（#1312） | — | 读取 `executionCapability` | 为 `.parallelReadOnly` | P1 | ✅ 已覆盖 | `declaresParallelReadOnlyCapability` |
| 216 | RAGCodeSearchToolContract | 并发 search_code 结果互不污染（#1312） | echo 桩 provider 按查询返回结果 | 并发执行 4 个查询 | 每份输出只含自己的 echo 标记，不含其他查询的标记 | P1 | ✅ 已覆盖 | `concurrentSearchesKeepResultsIndependent` |
| 217 | RAGProcessRunnerNonBlocking | 并发 ripgrep 不会占满协作线程池 | 200 文件大项目、2×核数个并发 grep | grep 期间以主 actor 心跳为探针 | 心跳全程持续增长，协作池未被占满 | P0 | ✅ 已覆盖 | `concurrentGrepsDoNotStarveCooperativePool` |
| 218 | RAGProcessRunnerNonBlocking | 并发 grep 不会互相阻塞 | 150 文件大项目 | 并发执行 3 个 grep | 三个都命中且总耗时 < 2s（非串行） | P0 | ✅ 已覆盖 | `concurrentGrepsDoNotBlockEachOther` |
| 219 | RAGAncestorExclusion | 位于 build 祖先目录下的项目仍可被扫描索引（**回归 #194**） | `<tmp>/build/Demo` 含 Sources/App.swift 与项目内 build/Junk.swift | 调用 `discoverFiles` | 仅返回 App.swift；祖先 build 不触发排除，项目内 build 仍被跳过 | P0 | ✅ 已覆盖 | `scannerFindsSourcesWhenProjectLivesUnderBuildAncestor` |
| 220 | RAGAncestorExclusion | build 祖先目录下词法搜索必须命中（**回归 #194**） | 同上，App.swift 含唯一符号 | 调用 `RAGLexicalFileSearcher.search` | 结果包含 Sources/App.swift | P0 | ✅ 已覆盖 | `lexicalSearchFindsSourcesWhenProjectLivesUnderBuildAncestor` |
| 221 | RAGAncestorExclusion | build 祖先目录下路径搜索必须命中（**回归 #194**） | 同上 | 以 "Sources/App.swift" 调用 `RAGFilePathSearcher.search` | 结果包含 Sources/App.swift | P1 | ✅ 已覆盖 | `pathSearchFindsSourcesWhenProjectLivesUnderBuildAncestor` |
| 222 | RAGAncestorExclusion | 排除判定不得误杀项目根之外的祖先目录（**回归 #194**） | 祖先分别为 build/temp/DerivedData-* 的根 | 带 projectRoot 调用 `shouldSkipPath` | 项目内源码不被跳过（含尾斜杠根）；项目内 build/node_modules/DerivedData 仍跳过 | P0 | ✅ 已覆盖 | `skipDecisionIgnoresAncestorsOutsideProjectRoot` |
| 223 | RAGAncestorExclusion | ripgrep 结果过滤必须相对项目根（**回归 #194**） | build 祖先下的绝对路径 | 调用 `acceptsResultPath` | 源码被接受；项目内 build 与非允许扩展名被拒绝 | P1 | ✅ 已覆盖 | `lexicalResultFilterUsesProjectRelativeExclusions` |
| 224 | ProjectRAGLLMContextHookEvidenceReuse | 工具调用后历史重建，同一回合后续请求仍含证据且不重复检索（**回归 #604**） | 首次 apply 已注入证据 | 以同会话、同用户消息但含 assistant/tool 的重建历史再次 apply | 后续请求仍含 1 条证据，searchCallCount 保持 1 | P0 | ✅ 已覆盖 | `evidenceReusedAfterToolCallRebuild` |
| 225 | ProjectRAGLLMContextHookEvidenceReuse | 历史已持久化证据时复用不得重复插入（**回归 #604**） | 输入历史已含上次注入的系统消息 | 再次 apply | 证据仍只有 1 条，不被重复插入 | P0 | ✅ 已覆盖 | `evidenceNotDuplicatedWhenAlreadyPersisted` |
| 226 | ProjectRAGLLMContextHookEvidenceReuse | 新用户消息触发新检索，不复用旧回合证据（**回归 #604**） | 首次 apply 已注入 | 追加一条新的代码问题用户消息后 apply | searchCallCount 增至 2，新请求含 1 条证据 | P1 | ✅ 已覆盖 | `newUserMessageTriggersFreshSearch` |
| 227 | RAGInjectionDeduplication | 缓存的注入证据随回合淘汰一起清除（**回归 #604**） | 容量为 2 的去重窗口 | 记录三个回合各带证据 | 最旧回合的证据被清除，其余保留 | P1 | ✅ 已覆盖 | `evidenceEvictedWithTurn` |
| 228 | ProjectRAGLLMContextHookConversationProject | 检索使用对话绑定的项目 A，而非全局当前项目 B（**回归 #603**） | 对话绑定 `/tmp/A`，全局 currentProjectPath=`/tmp/B` | 对该对话 apply | 检索路径为 `/tmp/A`，注入代码上下文 | P0 | ✅ 已覆盖 | `usesConversationProjectNotGlobalCurrent` |
| 229 | ProjectRAGLLMContextHookConversationProject | 对话未绑定项目时不注入，也不回退到全局项目（**回归 #603**） | 对话 projectPath=nil，全局=`/tmp/B` | 对该对话 apply | 消息不变，searchCallCount=0 | P0 | ✅ 已覆盖 | `skipsWhenConversationUnboundEvenIfGlobalSet` |
| 230 | ProjectRAGLLMContextHookConversationProject | 对话项目路径两侧空白被裁剪后再检索（**回归 #603**） | 对话绑定 `  /tmp/A  ` | 对该对话 apply | 检索路径为裁剪后的 `/tmp/A` | P1 | ✅ 已覆盖 | `trimsConversationProjectPath` |
| 231 | ProjectRAGSearchMemoryConversation | 同一对话的同查询重复检索被抑制 | 记录对话 A 的自动检索 | 以 A consume 同项目同查询 | 返回 true | P1 | ✅ 已覆盖 | `suppressesSameConversationDuplicate` |
| 232 | ProjectRAGSearchMemoryConversation | 另一对话不得消费抑制标记，原对话仍可消费（**回归 #467**） | 记录对话 A 的自动检索 | 先以 B consume，再以 A consume | B 返回 false，A 返回 true | P0 | ✅ 已覆盖 | `doesNotSuppressAcrossConversations` |
| 233 | ProjectRAGSearchMemoryConversation | 无对话上下文的旧入口不得消费已绑定对话的标记（**回归 #467**） | 记录对话 A 的自动检索 | 以 conversationID=nil consume | 返回 false | P0 | ✅ 已覆盖 | `legacyNilConversationDoesNotConsumeBoundMarker` |
| 234 | ProjectRAGCrossConversationSuppression | 对话 A 注入后，对话 B 的同查询真实检索不被跳过（**回归 #467**） | A 已自动注入，B 在 2s 内同项目同查询 | 经 executeResult(context: B) 调 search_code | 不含 already injected，返回真实结果，searchCallCount=2 | P0 | ✅ 已覆盖 | `conversationBSearchIsNotSuppressedByA` |
| 235 | RAG idle 调度候选扫描 | 路径探测不得在 MainActor 上执行（**回归 #1251**） | 3 个已保存项目，其中 1 个目录不存在 | 调用 `makeCandidates`，记录探测线程与顺序 | 探测全部发生在后台线程；只保留存在的 2 个目录，顺序与输入一致 | P0 | ✅ 已覆盖 | `probesRunOffMainActor` |
| 236 | RAG idle 调度候选扫描 | 当前项目在探测之前就被排除（**回归 #1251**） | 2 个项目，当前项目为第一个 | 调用 `makeCandidates` | 只探测第二个路径，当前项目不浪费文件系统调用 | P1 | ✅ 已覆盖 | `currentProjectIsExcludedBeforeProbing` |
| 237 | RAG idle 调度候选扫描 | 取消扫描后不得继续探测路径（**回归 #1251**） | 50 个项目，门闩拦住第一次探测 | 探测进行中 cancel 扫描任务再放行门闩 | 返回空候选，探测次数 ≤ 2（detached worker 收到取消转发） | P0 | ✅ 已覆盖 | `cancellingScanStopsProbing` |
| 238 | RAG idle 调度候选扫描 | 探测期间切换项目，旧扫描结果必须整份丢弃（**回归 #1251**） | 2 个项目，门闩拦住第一次探测 | 探测进行中把当前项目切到 A 再放行门闩 | 返回空候选，不采用切换前的扫描结果 | P0 | ✅ 已覆盖 | `projectSwitchDiscardsStaleScan` |
| 239 | RAG idle 调度候选扫描 | 成功切片后复用候选，缓存空了才重扫路径（**回归 #1251**） | 3 个存在的项目 | 连续取候选、消费一个、再取、全部消费后再取 | 探测次数 3 → 3 → 3 → 6；P 个项目各成功一片只触发一次全量探测 | P1 | ✅ 已覆盖 | `successfulSliceReusesCandidates` |
| 240 | RAGChunkerBoundary | trim 后行号必须收缩到实际保留的内容行（**回归 #606**） | 内容 `"\\n\\nfunc foo() {}\\n"` | 调用 `RAGChunker().chunk` | 1 块，content 为 `func foo() {}`，lineRange 为 3...3 | P0 | ✅ 已覆盖 | `lineRangeFollowsTrimmedContent` |
| 241 | RAGChunkerBoundary | 尾部空白行同样计入收缩（**回归 #606**） | 内容 `"let a = 1\\nlet b = 2\\n\\n\\n"` | 调用 `chunk` | 1 块，lineRange 为 1...2 | P1 | ✅ 已覆盖 | `trailingBlankLinesShrinkEndLine` |
| 242 | RAGChunkerBoundary | 块中间的空行保留真实行号（**回归 #606** 护栏） | 内容 `"func a() {}\\n\\n\\nfunc b() {}"` | 调用 `chunk` | 1 块，lineRange 为 1...4 | P2 | ✅ 已覆盖 | `interiorBlankLinesKeepTheirLineNumbers` |
| 243 | RAGChunkerBoundary | 字符窗口分支同样跳过 segment 首尾空白行（**回归 #606**） | 内容 `\\n\\n` + 120 个 `x`，maxChars=50 | 调用 `chunk` | 3 块，每块 lineRange 均为 3...3 | P1 | ✅ 已覆盖 | `charWindowLineRangeSkipsTrimmedBlankLines` |
| 244 | ProjectRAGIndexingPause | Provider 把后台索引暂停状态转发给 RAGService | 未暂停的 RAGService | 调用 `provider.setIndexingPaused(true)` 后回读 | provider 与 service 状态一致 | P1 | ✅ 已覆盖 | `providerForwardsPauseState` |
| 245 | RAGWriteCoalescing | 内容哈希与 mtime 都未变化的文件不产生任何文件状态写入 | 3 个已索引文件 | 连续执行两次增量索引 | 第二次 `indexedFiles=0` 且 `upsertFileStateOnly`/`upsertFileStatesBatch`/`replaceFileChunks` 调用均为 0 | P1 | ✅ 已覆盖 | `unchangedFilesPerformZeroStateWrites` |
| 246 | RAGWriteCoalescing | 仅 mtime 变化时哈希不变且只触发一次批量刷新 | 首轮已索引 3 个文件 | touch 其中 2 个文件 mtime（不改内容）后再跑增量索引 | `upsertFileStatesBatch` 恰好调用 1 次共 2 条，单行 upsert 为 0，不重建 chunk 且新 mtime 落库 | P1 | ✅ 已覆盖 | `touchedMTimeUsesSingleBatchFlush` |
| 247 | RAGWriteCoalescing | 删除文件走 `removeFileIndexesBatch` 协议入口一次提交（验证动态分派） | 首轮已索引 3 个文件 | 磁盘删除其中 2 个文件后跑增量索引 | `removeFileIndexesBatch` 恰好调用 1 次携带 2 个路径，单条 `deleteFileState` 调用为 0，剩余状态正确 | P0 | ✅ 已覆盖 | `removedFilesUseBatchDeletionRequirement` |
| 248 | RAGWriteCoalescing | SQLite 启用 WAL、相同状态 upsert 零行变更且批量增删分块生效 | 临时目录真实 `RAGSQLiteStore` | 查询 journal_mode，重复幂等 upsert，跨 200 条分块边界批写 250 条与批量删除 | journal_mode 为 `wal`，相同状态重复 upsert `sqlite3_total_changes` 不增长，批量删除与 250 条批写全部正确落库 | P0 | ✅ 已覆盖 | `sqliteStoreWALAndConditionalUpsertAvoidDirtyRewrites` |

> 说明：全部 **244 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。
> Task 2.1a 探测结论（2026-11-12）：CSQLite 3.51.3 的 compile_options 不含 ENABLE_FTS5，`CREATE VIRTUAL TABLE ... USING fts5` 失败 → 索引词法检索走 Task 2.1b' Swift BM25 路线。
> Task 2.2 手工抽样（2026-11-12）：对 PluginProjectRAG 自身 10 个 Swift 文件分块，8/8 个切点全部落在空行或顶层声明边界，无函数拦腰切断。
> Task 3.1 启动成本实测（2026-11-12）：500 chunks×384 维，全量回灌 370.2ms → 保留路径 0.8ms（约 460 倍）。
> Task 3.2 新鲜度链路（2026-11-12）：真实 FSEvents 流测试证明「保存文件 → debounce → 触发增量索引」；macOS 27 实测 dispatch queue 回调的 eventPaths 为 C 字符串数组（按 CFArray 解引用会段错误），已按此 ABI 读取。索引完成后 search_code 即可命中新内容。
> Task 4.1 设置开关（2026-12-02 改）：自动注入开关取消——注入是既定行为，不给用户开关的机会；后台索引暂停开关改由 `ProjectRAGProviding` 的暂停能力提供，独立设置入口「Project RAG」已移除，暂停开关落在「设置-项目」页顶部（全局语义，对所有项目生效）。Provider 转发暂停状态由 `providerForwardsPauseState` 覆盖，布局登记进 FactoryLumi SettingsLayoutConformance 审计表。真实 App 内手工拨动开关未验证（环境无法启动整 App）。

## 覆盖率统计

- P0: 已覆盖 65 / 65
- P1: 已覆盖 168 / 168
- P2: 已覆盖 15 / 15
- **合计: 248 / 248**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（65 条）
- **P1**: 其余功能性用例（169 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（15 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 248 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginProjectRAG
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
