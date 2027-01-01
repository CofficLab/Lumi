# TestPlan — PluginNetworkManager

## 包概述

PluginNetworkManager Network monitoring and HTTP exchange management plugin for Lumi. Migrated from the legacy `Plugins/NetworkManagerPlugin` (KernelLumi / LumiPlugin architecture) to the new KernelCore / SuperPlugin architecture.

平台: macOS 14+, iOS 17+
测试文件: 32 个，用例总数: 161

核心组件（源码目录）:
- `Extensions/`
- `Models/`
- `Observers/`
- `ProcessNetworkMonitor/`
- `Providers/`
- `Services/`
- `Support/`
- `Tools/`
- `ViewModels/`
- `Views/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `NetworkManagerPlugin`
- `HTTPExchangeRecord`
- `NetworkState`
- `HTTPExchangeChangeCenter`
- `NetworkMetricsObserver`
- `ProcessMonitorService`
- `NetworkProcess`
- `LLMNetworkProviderAdapter`
- `NetworkProvider`
- `HTTPExchangeRetentionCoordinator`
- `HTTPExportProgress`
- `NetworkDataPoint`
- `NetworkService`
- `HTTPExchangeBodyFileWriter`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **LLMNetworkProviderAdapterRetry**（9 条）：由 `errorIsNormalizedToRetryableHTTPStatus`、`normalizedErrorIsClassifiedRetryable`、`agentLoopFailureIsRetryable` 等用例锁定；改动该模块时优先跑对应测试文件。
- **NetworkProviderResponseHeaderTimeout**（1 条）：由 `stalledResponseHeaderTimeoutSurvivesRetryClassification` 锁定兜底超时必须带 `NSURLErrorTimedOut`；改动流式响应头超时或错误归一化时优先跑对应测试文件。
- **NetworkProviderRedirectURL**（1 条）：由 `requestReturnsFinalURLAfterRedirect` 锁定重定向后 `HTTPResponse.url` 为最终响应 URL（#192）；改动 `NetworkProvider.request` 响应构造时优先跑对应测试文件。
- **NetworkProviderURLErrorCode**（2 条）：由 `requestPreservesURLErrorCode`、`nonStreamingTimeoutRetriesThroughRealRequestPath` 锁定（**回归 #310**）：非流式 `NetworkProvider.request` 捕获传输错误时必须保留 `NSURLErrorDomain` 的底层码（`underlyingCode`），与流式路径一致，否则 `LLMNetworkProviderAdapter` 无法归一化为可重试网络错误，超时/断网/连接丢失退化为 `requestFailed`、重试白名单永不命中。用 URLProtocol 桩驱动真实 `request` 路径（而非直接抛 `HTTPNetworkError` 的桩）。改动 `NetworkProvider.request` 的错误转换时优先跑对应测试文件（串行套件）。
- **NetworkProviderStreamStatus**（2 条）：由 `streamRejects529BodyWithoutForwardingEvents`、`streaming529RetriesThroughRealStreamPath` 锁定（**回归 #163**）：流式 `NetworkProvider.stream` 收到非 2xx（如 529/5xx）时必须在**转发任何 SSE 事件之前**按状态码拒绝，错误正文只收进 `receivedBody` 供错误上下文、绝不回调 `onChunk`；否则上层 `VendorAPIService` 的 `EventReceipt.hasReceived` 置真，「首个事件前断线才安全重试」的保护拒绝重放，瞬态重试被永久禁止。用 URLProtocol 桩驱动真实 `stream` 路径（返回 529 **且带 SSE 错误正文**，而非直接抛错、不投递 chunk 的桩）。改动 `NetworkProvider.stream` 的状态码检查时机或正文转发时优先跑对应测试文件（串行套件）。
- **DownloadFileToolExchangeLogging**（3 条）：由 `successfulDownloadIsRecordedInExchangeLog`、`failedDownloadIsRecordedWithError`、`non2xxDownloadIsRecordedWithStatus` 锁定下载工具的 exchange 记录；改动 `network_download_file` 时优先跑对应测试文件。
- **DownloadFileToolSchemeCase**（2 条）：由 `uppercaseSchemeDownloadsLikeLowercase`、`nonHTTPSchemesAreStillRejected` 锁定 scheme 校验必须大小写不敏感（Foundation 保留 scheme 原样），大写/混合大小写 HTTP/HTTPS 不得被误拒，非 HTTP(S) 协议仍拒绝（**回归 #825**）；改动 `network_download_file` 协议校验时优先跑对应测试文件。
- **DownloadFileToolPathSafety**（4 条）：由 `escapingOrNestedFilenameIsRejected`、`absoluteFilenameIsRejected`、`existingFileIsNotOverwritten`、`plainFilenameStillDownloads` 锁定（**回归 #448**）：`filename` 标准化后必须仍是保存目录的直接子路径（拒绝 `/`、`..`、嵌套与绝对路径），非法文件名在发起下载前即抛出，已有文件不得被静默覆盖，普通文件名仍正常下载。改动 `network_download_file` 的目标路径拼接或写入逻辑时优先跑对应测试文件。
- **ProcessMonitorUTF8ChunkBoundary**（3 条）：由 `multibyteNameSplitAcrossChunksSurvives`、`completeASCIIRowInFailedChunkIsNotLost`、`invalidBytesDoNotDiscardValidRows` 锁定 nettop 输出跨 chunk 的多字节 UTF-8 字符必须合并解码，未完成的尾部字节留到下一 chunk，真正非法序列用替换字符兜底，正常进程行绝不丢失（**回归 #824**）；改动 `ProcessMonitorService.processOutput` 解码或缓冲逻辑时优先跑对应测试文件。
- **NetworkSpeedFormatter**（13 条）：由 `formatsGigabytesPerSecond`、`formatsMegabytesPerSecond`、`formatsKilobytesPerSecond` 等用例锁定；改动该模块时优先跑对应测试文件。
- **NetworkHistoryGraphGeometry**（3 条）：由 `timeFractionsReflectSamplingGap`、`hoverPicksPointByTimestamp` 等用例锁定；改动历史图表时间轴或悬停命中逻辑时优先跑对应测试文件。
- **网络历史范围裁剪**（4 条）：由 `oneHourRangeUsesHighResolutionBuffer`、`fourHourRangeTrimsLongTermBuffer` 等用例锁定；改动历史时间范围语义或视图取数方式时优先跑对应测试文件。
- **综合**（25 条）：由 `brotliSSEDecompressionHandlesHighCompressionRatio`、`publicIPRefreshUsesCache`、`publicIPRefreshCanBeForced` 等用例锁定；改动该模块时优先跑对应测试文件。
- **HTTPExchangeStorePaginationOverflow**（3 条）：由 `overflowMatchesSurviveWhenScanEndsBelowWindow`、`overflowMatchesSurviveWhenScanFillsWindow`、`overflowMatchesSurviveWithDomainFilter` 锁定 `loadListPage` 一次扫描产出多于 limit 的匹配时，游标只前进到本页实际返回的最后一条匹配，溢出匹配必须能在后续页取回、不得永久丢弃（**回归 #215**）；改动 HTTP 日志分页游标逻辑时优先跑对应测试文件。
- **NetworkUsageSnapshot**（4 条）：由 `samplingTickPublishesExactlyOneAtomicSnapshot`、`usageRecordingWritesOneHistoryPointPerSnapshot`、`observerRecordsExactlyOneHistoryPointPerPublishedSnapshot` 等用例锁定（**回归 #216**）：每个 1Hz 采样 tick 只发布一个原子快照，历史边界每个快照只写一个点，订阅时重放的当前值不得再记录；改动 `NetworkService` 采样发布或 `NetworkMetricsObserver` 接线时优先跑 `NetworkUsageSnapshotTests.swift`（串行套件，共享进程级单例）。
- **HTTPFailedRequestClassification**（2 条）：由 `networkFilterExcludesRecordsThatReceivedAnHTTPStatus`、`summaryAndDetailsDoNotDoubleCountHTTPStatusErrors` 锁定（**回归 #821**）：`get_http_failed_requests` 的 network 类别只保留「未取得 HTTP 状态码」的传输失败（`errorDescription != nil && responseStatusCode == nil`）；已收到 4xx/5xx 响应、同时带 errorDescription 的记录只归入 http_4xx/http_5xx，过滤、汇总与明细都不得把同一条请求重复计为 network。改动该工具的分类谓词时优先跑对应测试文件（串行套件，共享进程级单例）。
- **HTTPExchangeDetailBody**（4 条）：由 `detailIncludesResponseBodyWhenRequested`、`detailOmitsBodiesWhenNotRequested`、`detailResponseBodyHonorsSameLengthLimitAsRequest`、`detailSkipsNonUTF8ResponseBodyLikeRequest` 锁定（**回归 #311**）：`get_http_exchange_detail` 的 `include_body=true` 必须同时输出请求与响应正文，响应正文沿用与请求相同的规则（UTF-8 解码、截断到 1000 字符、非 UTF-8 跳过），未请求时两者都不输出。改动该工具的正文装配时优先跑对应测试文件（串行套件，共享进程级单例）。
- **HTTPPendingRequestClassification**（5 条）：由 `pendingRequestIsNotAbnormal`、`transportFailureWithoutStatusIsAbnormal`、`httpErrorStatusIsAbnormal`、`successIsNormalNotAbnormal`、`mixedRecordsClassifyCorrectly` 锁定（**回归 #823**）：`matchesStatus` 的 `.abnormal` 谓词对「无状态码」记录不得一律判异常——在途 Pending（既无 `responseStatusCode` 也无 `errorDescription`）必须排除，只有已带错误的终止失败（`errorDescription != nil`）或已收到非 2xx 状态码的记录才算异常；列表、计数与导出共用该谓词，三处都不得把 Pending 误报为异常。改动 `HTTPExchangeStore.matchesStatus` 时优先跑对应测试文件（串行套件，共享进程级单例）。
- **HTTPExchangeBodyExportOffMain**（3 条）：由 `jsonExportOffMain`、`binaryExportOffMain`、`writeFailureThrows` 锁定（**回归 #1200**）：大体积 HTTP body 导出的格式化（JSON pretty + sortedKeys / 非 UTF-8 逐字节 hex 回退）与原子写入必须在后台线程完成，主线程不得参与；目标目录不存在时写出必须抛错而非静默失败。改动 `HTTPExchangeExportFormatter` 或导出线程模型时优先跑对应测试文件。
- **HTTPExchangeExportFilenameBytes**（5 条）：由 `cjkFilenameWithinByteBudget`、`emojiGraphemeFilenameWithinByteBudget`、`batchContinuesPastFailure` 等锁定（**回归 #822**）：HTTP 日志批量导出文件名必须按最终 UTF-8 字节预算截断（序号/方法/host/ID/扩展名全部计入，APFS 单组件 ≤255 字节），逐字素簇累加不切断字符、ID 后缀完整保留，短名不被误截；`writeBatch` 每条写入独立 `do/catch`，单条失败只收集错误并继续整批，不得中止后续记录，进度只对成功写入推进。改动 `HTTPExchangeExportFormatter.exportFileName`/`writeBatch` 或导出循环时优先跑对应测试文件。
- **HTTPExchangeQueryCancellation**（5 条）：由 `cancelledCountQueriesStopEarly`、`cancelledListPageStopsEarly`、`parentCancellationReachesDetachedQuery` 等锁定（**回归 #1247**）：HTTP 日志的列表/计数/图表/域名查询被新一轮重载取代时，取消必须传播到 detached 子查询并让 store 的批量扫描循环协作式停下（`Task.isCancelled`），不得把整段扫描跑完；被取代的每日计数不得写缓存。改动 `HTTPExchangeStore` 查询循环或 `HTTPExchangeSettingsView` 的重载/取消接线时优先跑对应测试文件（串行套件，独立本地 store）。
- **NetworkHistoryConfigure**（4 条）：由 `configureReturnsBeforeDecodingAndPublishesInBackground`、`configureQuarantinesCorruptHistoryInBackground`、`staleInFlightPublishDoesNotOverwriteReconfiguredState` 等锁定（**回归 #1212**）：`NetworkHistoryService.configure` 不得在主 actor 同步解码 30 天历史（最多 43200 点），必须把目录创建/读取/解码/过滤放到后台任务，准备好后再回主 actor 发布，让 onBoot 的 UI/provider 注册不被阻塞；在途结果写回前必须比对代次与目标 URL，旧目录/旧代次的加载晚到不得覆盖重新配置后的新状态；后台路径遇损坏文件必须隔离；发布时合并保留加载期间已录制的分钟点。改动 `configure`/`publishLoadedHistory`/`readHistoryOffMain` 时优先跑对应测试文件。
- **NetworkManager 禁用生命周期**（1 条）：由 `disableWithdrawsToolsAndStopsMonitoring` 锁定（**回归 #449**）：Kernel 运行时 `disablePlugin` 只调用 `onDisable` 并撤回经 `trackContribution` 注册的贡献（菜单栏 speed/popup），不会调用 `onShutdown`，也不会过滤插件直接写入 `ToolManager` 的工具或插件自持的采样/定时器/历史/交换存储。插件必须在 `onDisable` 停止 `NetworkMetricsObserver`（进而停掉 1Hz 采样与历史录制）、撤回全部 7 个 Agent 工具、移除设置入口、断开 `HTTPExchangeObserver` 并把 `NetworkService` 的交换存储置空；`onEnable` 幂等恢复上述贡献。Provider 与 viewModels/store 在禁用期间保持存活（Kernel 保留 Provider 注册）。改动 `NetworkManagerPlugin` 的 `onBoot`/`onEnable`/`onDisable`/`onShutdown` 或 `installRuntimeContributions`/`removeRuntimeContributions` 时优先跑对应测试文件（串行套件，共享进程级单例）。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | LLMNetworkProviderAdapterRetry | 修复后：529 被归一化为 VendorAPIError.httpStatus，重试策略可识别 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `errorIsNormalizedToRetryableHTTPStatus` |
| 2 | LLMNetworkProviderAdapterRetry | 修复后：归一化错误命中可重试判定（500...599） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `normalizedErrorIsClassifiedRetryable` |
| 3 | LLMNetworkProviderAdapterRetry | 修复后：AgentLoopFailure 归类为 .server 且可整回合重试 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `agentLoopFailureIsRetryable` |
| 4 | LLMNetworkProviderAdapterRetry | 修复后：529 触发传输层重试至 maxAttempts 上限 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `vendorAPIServiceRetriesOn529` |
| 5 | LLMNetworkProviderAdapterRetry | 修复后：流式路径 529 同样触发重试 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `streamingPathRetriesOn529` |
| 6 | LLMNetworkProviderAdapterRetry | 修复后：流式响应头 529 在转发任何 SSE 事件前抛出，保护重放安全 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `streamingRejectsNon2xxBeforeForwardingEvents` |
| 7 | LLMNetworkProviderAdapterRetry | 取消错误原样透出，不触发重试 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `cancellationPassesThroughWithoutRetry` |
| 8 | LLMNetworkProviderAdapterRetry | 4xx 客户端错误仍不重试（避免放大无效请求） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `clientErrorStillDoesNotRetry` |
| 9 | LLMNetworkProviderAdapterRetry | 连接类失败（NSURLError 码）行为不变：可重试 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `transportFailureStillRetries` |
| 10 | NetworkSpeedFormatter | formatsGigabytesPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `formatsGigabytesPerSecond` |
| 11 | NetworkSpeedFormatter | formatsMegabytesPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `formatsMegabytesPerSecond` |
| 12 | NetworkSpeedFormatter | formatsKilobytesPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `formatsKilobytesPerSecond` |
| 13 | NetworkSpeedFormatter | formatsBytesPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `formatsBytesPerSecond` |
| 14 | NetworkSpeedFormatter | gigabyteThresholdIsInclusive | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `gigabyteThresholdIsInclusive` |
| 15 | NetworkSpeedFormatter | zeroSpeedDisplaysZeroKB | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroSpeedDisplaysZeroKB` |
| 16 | NetworkSpeedFormatter | nonzeroSpeedAppendsPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonzeroSpeedAppendsPerSecond` |
| 17 | NetworkSpeedFormatter | zeroBytesDisplaysZeroKB | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroBytesDisplaysZeroKB` |
| 18 | NetworkSpeedFormatter | nonzeroBytesNoPerSecondSuffix | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonzeroBytesNoPerSecondSuffix` |
| 19 | NetworkSpeedFormatter | zeroSpeedDisplaysZeroKB | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroSpeedDisplaysZeroKB` |
| 20 | NetworkSpeedFormatter | nonzeroSpeedAppendsPerSecond | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonzeroSpeedAppendsPerSecond` |
| 21 | NetworkSpeedFormatter | zeroBytesDisplaysZeroKB | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroBytesDisplaysZeroKB` |
| 22 | NetworkSpeedFormatter | nonzeroBytesNoPerSecondSuffix | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonzeroBytesNoPerSecondSuffix` |
| 23 | 综合 | brotliSSEDecompressionHandlesHighCompressionRatio | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `brotliSSEDecompressionHandlesHighCompressionRatio` |
| 24 | 综合 | publicIPRefreshUsesCache | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `publicIPRefreshUsesCache` |
| 25 | 综合 | publicIPRefreshCanBeForced | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `publicIPRefreshCanBeForced` |
| 26 | 综合 | processMonitorToggleIgnoresRepeatedAssignments | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `processMonitorToggleIgnoresRepeatedAssignments` |
| 27 | 综合 | networkUsageUpdatePublishesOnce | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `networkUsageUpdatePublishesOnce` |
| 28 | 综合 | networkHistoryQuarantinesInvalidStorageAndRecovers | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `networkHistoryQuarantinesInvalidStorageAndRecovers` |
| 29 | 综合 | dailyHTTPExchangeCountSeriesIncludesEmptyDaysAndIgnoresOlderRecords | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `dailyHTTPExchangeCountSeriesIncludesEmptyDaysAndIgnoresOlderRecords` |
| 30 | 综合 | dailyHTTPExchangeCountCachePersistsCleanDaysAndInvalidatesDirtyDays | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `dailyHTTPExchangeCountCachePersistsCleanDaysAndInvalidatesDirtyDays` |
| 31 | 综合 | dailyHTTPExchangeCountCacheRejectsStaleReadAfterInvalidation | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `dailyHTTPExchangeCountCacheRejectsStaleReadAfterInvalidation` |
| 32 | 综合 | dailyHTTPExchangeSeriesPersistsHistoricalCountsAndRefreshesToday | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dailyHTTPExchangeSeriesPersistsHistoricalCountsAndRefreshesToday` |
| 33 | 综合 | dailyHTTPExchangeSeriesInvalidatesCacheAfterRetentionDeletesRecords | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `dailyHTTPExchangeSeriesInvalidatesCacheAfterRetentionDeletesRecords` |
| 34 | 综合 | httpExchangeExportIncludesRequestResponseAndErrorDetails | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpExchangeExportIncludesRequestResponseAndErrorDetails` |
| 35 | 综合 | fetchDomainsCollectsDistinctHostsFromRecentRecords | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `fetchDomainsCollectsDistinctHostsFromRecentRecords` |
| 36 | 综合 | httpExchangeRetentionKeepsOnlyRecentRecordsWithinCountLimit | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpExchangeRetentionKeepsOnlyRecentRecordsWithinCountLimit` |
| 37 | 综合 | searchPageAndCountFilterByExactHost | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `searchPageAndCountFilterByExactHost` |
| 38 | 综合 | listPageFiltersMetadataAndLoadsBodiesOnlyForSelectedDetail | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `listPageFiltersMetadataAndLoadsBodiesOnlyForSelectedDetail` |
| 39 | 综合 | httpExchangeStoreCreatesStartedAtIndexForExistingStoreCompatibility | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpExchangeStoreCreatesStartedAtIndexForExistingStoreCompatibility` |
| 40 | 综合 | httpExchangeBatchExportIncludesAllRecordsWithNumberedHeaders | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpExchangeBatchExportIncludesAllRecordsWithNumberedHeaders` |
| 41 | 综合 | httpExchangeSnapshotExportMatchesRecordExport | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpExchangeSnapshotExportMatchesRecordExport` |
| 42 | 综合 | batchExportFromSnapshotsReportsProgressPerRecord | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `batchExportFromSnapshotsReportsProgressPerRecord` |
| 43 | 综合 | exportFileNameIsStableUniqueAndSanitized（文件名带 exchange ID，不同批次同方法/URL 不碰撞；长 URL 截断保留 ID 后缀，**回归 #976**） | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `exportFileNameIsStableUniqueAndSanitized` |
| 44 | 综合 | timeRangeFilterCutOffsAreCorrect | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `timeRangeFilterCutOffsAreCorrect` |
| 45 | 综合 | exportProgressTracksLifecycleAndFailure | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `exportProgressTracksLifecycleAndFailure` |
| 46 | 综合 | emitSSEEventsSplitsByBlankLineAndKeepsTail | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `emitSSEEventsSplitsByBlankLineAndKeepsTail` |
| 47 | 综合 | emitSSEEventsHonorsStopAndHandlesDelimiterVariants | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `emitSSEEventsHonorsStopAndHandlesDelimiterVariants` |
| 48 | LLMNetworkProviderAdapterRetry | 529 携带 Retry-After 时，归一化错误保留服务端建议的等待时间 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `normalizedErrorCarriesRetryAfter` |
| 49 | LLMNetworkProviderAdapterRetry | Retry-After 进入重试决策，成为实际等待时长 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `retryAfterBecomesRetryDelay` |
| 50 | LLMNetworkProviderAdapterRetry | 流式路径同样保留 Retry-After | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `streamingPathCarriesRetryAfter` |
| 51 | LLMNetworkProviderAdapterRetry | 没有 Retry-After 头时退避建议为空，交由本地抖动退避决定 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingRetryAfterYieldsNoAdvice` |
| 52 | LLMNetworkProviderAdapterRetry | AgentLoopFailure 保留服务端退避建议，供整回合重试遵守 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `agentLoopFailureCarriesRetryAfter` |
| 53 | ProcessMonitorLifecycle | start 后 nettop 处于运行状态 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `startMonitoringLaunchesNettop` |
| 54 | ProcessMonitorLifecycle | stop 后 nettop 被终止 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `stopMonitoringTerminatesNettop` |
| 55 | ProcessMonitorLifecycle | 多次 start 只启动一个 nettop | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `repeatedStartLaunchesSingleNettop` |
| 56 | ProcessMonitorLifecycle | 引用计数归零后 nettop 退出 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `nettopStopsWhenRefCountReachesZero` |
| 57 | ProcessMonitorLifecycle | stop 多于 start 不会崩溃且保持停止状态 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `extraStopKeepsServiceStopped` |
| 58 | ProcessMonitorLifecycle | 观察者不再启动 nettop（#128 核心断言） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `observerDoesNotStartNettop` |
| 59 | ProcessMonitorLifecycle | 面板开关切换会成对调用 start/stop | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `togglePairsStartAndStop` |
| 60 | ProcessMonitorLifecycle | 面板开关重复赋值不会重复启停 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `repeatedAssignmentDoesNotDuplicateCalls` |
| 61 | ProcessMonitorLifecycle | 面板可见时 nettop 启动，隐藏时退出（端到端联动） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `panelVisibilityDrivesNettopLifecycle` |
| 62 | ProcessMonitorLifecycle | 默认 nettop 参数包含 `-n` 与 `-s 1` | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `defaultNettopArgumentsIncludeNameResolutionOffAndInterval` |
| 63 | ProcessMonitorLifecycle | 默认 nettop 环境包含 `NSUnbufferedIO=YES` | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `defaultNettopEnablesUnbufferedOutput` |
| 64 | ProcessMonitorLifecycle | start 为子进程保留阻塞 stdin 管道 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `startRetainsInputPipe` |
| 65 | ProcessMonitorLifecycle | stop 释放 stdin 管道与 nettop 进程 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `stopReleasesInputPipeAndProcess` |
| 66 | ProcessMonitorLifecycle | 只返回能解析到运行程序的 PID，不存在的 PID 不给兜底图标 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `batchSkipsPIDsWithoutRunningApplication` |
| 67 | 网络历史范围裁剪 | 1 小时范围取高频缓冲并剔除过期样本 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `oneHourRangeUsesHighResolutionBuffer` |
| 68 | 网络历史范围裁剪 | 4 小时范围剔除超出范围的长期样本 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `fourHourRangeTrimsLongTermBuffer` |
| 69 | 网络历史范围裁剪 | 24 小时与 30 天范围返回不同的数据量 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `differentLongRangesReturnDifferentData` |
| 70 | 网络历史范围裁剪 | 迷你趋势图按时间窗口取样而非按条数 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `miniTrendUsesTimeWindow` |
| 71 | get_http_exchange_detail | schema 允许仅传 id 或仅传 url | 读取工具 inputSchema | 检查 required/anyOf | 不存在全局 required；anyOf 同时包含 id 与 url 的 required 分支 | P0 | ✅ 已覆盖 | `httpExchangeDetailSchemaAcceptsIDOrURL` |
| 72 | NetworkManager 菜单栏生命周期 | 禁用自动撤回，重新启用恢复贡献 | 真实 kernel 启停插件 | 禁用/启用插件 | 禁用后贡献为空，启用后恢复 speed 与 popup 贡献 | P1 | ✅ 已覆盖 | `disableAndEnableRestoresContributions` |
| 73 | HTTP 统计工具 | limit 只裁剪明细，不改变匹配总数 | 60 条记录（30×200 / 30×500，500 均 2.5s），limit 分别取 10/10/20 | 调用 domain / failed / slow 三个工具 | Total=60、Summary=30、5xx=30、Found=30，且明细数量受限 | P0 | ✅ 已覆盖 | `summariesCountAllMatchesWhileLimitOnlyCapsDetails` |
| 74 | ProcessMonitorParsing | nettop 首帧的累计字节不会作为瞬时速度发布 | 注入首帧 900MB/100MB 累计值 | 解析 + flush | processes 为空 | P1 | ✅ 已覆盖 | `firstSampleIsIgnored` |
| 75 | ProcessMonitorParsing | 第二帧才按周期 delta 发布速度 | 首帧累计值 + 第二帧 1024/2048 | 解析 + flush | 仅一条进程记录，速度为 1024/2048 | P1 | ✅ 已覆盖 | `secondSamplePublishesDeltaSpeed` |
| 76 | ProcessMonitorParsing | 截断到同名的不同进程按完整名称区分，不会错误合并 | 两行截断名均为 `com.apple.WebKi`、PID 100/101，注入完整名称 | 解析 + flush | 得到 2 条记录，名称分别为 WebContent 与 Networking | P1 | ✅ 已覆盖 | `truncatedNamesAreResolvedAndNotMerged` |
| 77 | ProcessMonitorParsing | 无法解析完整名称时回退 nettop 原名 | 假 PID 无法通过 proc_pidpath 解析 | 解析 + flush | 名称保留为 `Lumi` | P2 | ✅ 已覆盖 | `fallsBackToNettopNameWhenResolutionFails` |
| 78 | ProcessMonitorParsing | 首个有效 delta 发布后才标记快照就绪 | 首帧仅累计值，第二帧为 delta | 解析 + flush | 首帧后未就绪，第二帧后置位 | P2 | ✅ 已覆盖 | `snapshotFlagTurnsReadyAfterFirstDelta` |
| 79 | TopNetworkProcesses | 内联进程列表按总速率降序、最多 5 条并排除零值与显示为 0 的速率 | 构造 8 条不同速率的进程，其中 1 条零速率、1 条亚字节速率 | 读取 `topNetworkProcesses` | 得到 5 条且顺序为速率降序 | P1 | ✅ 已覆盖 | `sortsLimitsAndFiltersZeroSpeed` |
| 80 | TopNetworkProcesses | 速率格式化随量级切换单位与小数位 | 512 B/s、16 KB/s、1.5 MB/s、2 GB/s | 调用 `formatForStatusBar` | 分别输出 512B/s、16KB/s、1.5MB/s、2.0GB/s | P2 | ✅ 已覆盖 | `rateFormattingSwitchesUnitsAndDecimals` |
| 81 | TopNetworkProcesses | 内联列表与详情浮层同时可见时不会提前停止监控 | 连续 acquire 两次后 release 一次 | 观察启动/停止次数 | 启动 1 次、停止 0 次；再次 release 后停止 1 次 | P1 | ✅ 已覆盖 | `concurrentVisibilityKeepsMonitoring` |
| 82 | ProcessMonitorParsing | 同名进程聚合为一条并标注份数，本应用组单独标记 | 两个同名 Helper + Lumi 自身 PID | 解析 + flush | Helper 一条且份数 2、速率相加；Lumi 标记为本应用 | P1 | ✅ 已覆盖 | `sameNameProcessesAggregateWithCountAndSelfFlag` |
| 83 | ProcessMonitorParsing | 单次 flush 合并多帧时按采样跨度归一化速率 | 一次输出两帧、每帧 1024 字节 | 解析 + flush | 速率为 1024 B/s 而非 2048 | P1 | ✅ 已覆盖 | `coalescedFramesNormalizeBySampleSpan` |
| 84 | NetworkHistoryGraphGeometry | 历史图表按真实时间戳布置点位，采样空档占据对应水平距离 | 10 个点，中间有 600s 空档 | 计算水平比例 | 第 5 点为 40/680，空档后点 > 0.9，非等距 5/9 | P1 | ✅ 已覆盖 | `timeFractionsReflectSamplingGap` |
| 85 | NetworkHistoryGraphGeometry | 悬停按时间映射命中最近点，空档中间不误选相邻序号 | 同上不规则时间序列 | 以 0.5 比例求最近点 | 命中空档两端更近者；0/1 分别命中首末点 | P1 | ✅ 已覆盖 | `hoverPicksPointByTimestamp` |
| 86 | NetworkHistoryGraphGeometry | 单点或时间戳相同时退回等距布局，空输入返回 nil | 单点、同时间戳两点、空数组 | 求值比例与最近点 | 比例为 nil，最近点按下标钳制，空数组为 nil | P2 | ✅ 已覆盖 | `degenerateInputsFallBackToEvenSpacing` |
| 87 | HTTP 统计工具 | exchange store 不可用时抛出而非返回错误字符串 | 清空 store | 依次调用 summary / failed / slow / list / detail | 五次均抛出 `ToolExecutionError` | P1 | ✅ 已覆盖 | `toolsThrowWhenExchangeStoreIsUnavailable` |
| 88 | HTTP 统计工具 | 参数非法时抛出而非返回错误字符串 | 无 | 调用 domain 工具缺 domain、下载工具传非法 URL | 两次均抛出 `ToolExecutionError` | P1 | ✅ 已覆盖 | `toolsThrowForInvalidArguments` |
| 89 | get_http_exchange_detail | 记录不存在时抛出而非返回 "not found" 字符串 | 空 store | 调用 detail 工具传随机 id | 抛出 `ToolExecutionError` | P1 | ✅ 已覆盖 | `exchangeDetailThrowsWhenRecordIsMissing` |
| 90 | HTTP 查询窗口 | 过滤在完整保留数据上执行，旧匹配不被固定窗口截断 | 5,001 条记录，最旧一条命中 domain / 失败 / 慢请求 / URL 关键词 | 依次调用 list / domain / failed / slow | 四个工具均找到该记录（各 1 条），list 额外返回其请求体 | P0 | ✅ 已覆盖 | `filtersFindMatchesOlderThanTheFormerFetchWindow` |
| 91 | get_http_exchange_detail | 按 UUID 与 URL 都能查到超出旧 1,000 条窗口的记录 | 1,001 条记录，最旧一条使用唯一 URL | 分别按 id 与 url 调用 detail 工具 | 两次都返回该记录详情 | P1 | ✅ 已覆盖 | `exchangeDetailFindsRecordOlderThanTheFormerWindow` |
| 92 | NetworkProviderResponseHeaderTimeout | 响应头兜底超时保留可重试分类（**回归 #975**） | 注入永不返回响应头的 URLProtocol 桩，兜底超时 0.2s | 调用 `withResponseHeaderTimeout`，再把合成错误经 `LLMNetworkProviderAdapter` 归一化并判定重试 | 错误带 `NSURLErrorTimedOut`；归一化为 `NSURLErrorDomain/-1001`；默认 3 次尝试下 `shouldRetry == true` | P0 | ✅ 已覆盖 | `stalledResponseHeaderTimeoutSurvivesRetryClassification` |
| 93 | DownloadFileToolExchangeLogging | 成功下载写入一条 HTTP exchange（**回归 #977**） | 注入返回 200 + 正文的下载桩，配置临时 exchange store | 调用 `network_download_file` | 记录 1 条 GET，URL/状态码/响应正文/完成时间/耗时齐全 | P1 | ✅ 已覆盖 | `successfulDownloadIsRecordedInExchangeLog` |
| 94 | DownloadFileToolExchangeLogging | 网络失败下载写入带错误的 HTTP exchange（**回归 #977**） | 注入抛 `URLError(.timedOut)` 的下载桩 | 调用 `network_download_file` | 仍然记录 1 条 exchange，errorDomain/errorCode 为 NSURLError 超时，状态码为空 | P1 | ✅ 已覆盖 | `failedDownloadIsRecordedWithError` |
| 95 | DownloadFileToolExchangeLogging | 非 2xx 下载写入带状态码的 HTTP exchange（**回归 #977**） | 注入返回 500 + 正文的下载桩 | 调用 `network_download_file` | 记录 1 条 exchange，状态码 500 且保留响应正文 | P1 | ✅ 已覆盖 | `non2xxDownloadIsRecordedWithStatus` |
| 96 | NetworkProviderRedirectURL | 重定向后 request 返回最终响应 URL，供相对链接解析（**回归 #192**） | 注入 `/start` 302 → `/docs/index.html` 200 的 URLProtocol 桩 | 调用 `NetworkProvider.request` | 状态码 200，`response.url` 为 `/docs/index.html` 而非原始请求 URL | P1 | ✅ 已覆盖 | `requestReturnsFinalURLAfterRedirect` |
| 97 | DownloadFileToolSchemeCase | 大写/混合大小写的 HTTP/HTTPS scheme 必须走正常下载（**回归 #825**） | 注入返回 200 + 正文的下载桩与临时 exchange store | 分别以 `HTTPS://`、`HTTP://`、`HtTpS://` 调用 `network_download_file` | 三种地址均下载成功、文件落盘且记录 1 条 exchange，不得在请求前被拒绝 | P0 | ✅ 已覆盖 | `uppercaseSchemeDownloadsLikeLowercase` |
| 98 | DownloadFileToolSchemeCase | 非 HTTP(S) 协议无论大小写仍被拒绝 | 注入会记录失败的下载桩 | 以 `ftp://`、`FTP://`、`file://` 调用 `network_download_file` | 全部抛出工具错误，不发起下载、不记录 exchange | P1 | ✅ 已覆盖 | `nonHTTPSchemesAreStillRejected` |
| 99 | ProcessMonitorUTF8ChunkBoundary | 进程名跨 chunk 边界时整行不得丢失（**回归 #824**） | 中文进程名「微信」，第二帧在「微」的首字节后切成两个 chunk | 依次 `processOutput` 两个 chunk + flush | 进程行完整发布，名称为「微信」，速率 1024/2048 | P0 | ✅ 已覆盖 | `multibyteNameSplitAcrossChunksSurvives` |
| 100 | ProcessMonitorUTF8ChunkBoundary | 解码失败的 chunk 中已完整的 ASCII 行不得被连带丢弃（**回归 #824**） | chunk1 = 完整 Lumi 行 + 「中」首字节，chunk2 = 剩余字节 + 完整行 | 依次 `processOutput` 两个 chunk + flush | Lumi 与「中」两条进程行均发布，速率各自正确 | P0 | ✅ 已覆盖 | `completeASCIIRowInFailedChunkIsNotLost` |
| 101 | ProcessMonitorUTF8ChunkBoundary | 真正非法的字节不得吞掉同一 chunk 里的有效进程行（**回归 #824**） | chunk 以非法字节 0xFF 开头，后接完整 Lumi 行 | `processOutput` + flush | 有效进程行仍发布，速率 1024/2048 | P0 | ✅ 已覆盖 | `invalidBytesDoNotDiscardValidRows` |
| 102 | HTTPExchangeStorePaginationOverflow | 扫描不足一窗时溢出匹配仍须可翻页取回，不得永久丢弃（#215） | limit=3（窗口 12），仅 4 条匹配 | drain 所有页 | 首页 hasMore=true，4 条全部取回且不重复 | P0 | ✅ 已覆盖 | `overflowMatchesSurviveWhenScanEndsBelowWindow` |
| 103 | HTTPExchangeStorePaginationOverflow | 满窗扫描溢出时游标不得越过未返回的匹配（#215） | limit=2（窗口 8），9 条匹配 | drain 所有页 | 9 条全部取回且不重复 | P0 | ✅ 已覆盖 | `overflowMatchesSurviveWhenScanFillsWindow` |
| 104 | HTTPExchangeStorePaginationOverflow | 带域名过滤的溢出翻页须取回全部匹配且不混入他域（#215） | limit=3（窗口 12），12 行中 5 行匹配目标域名 | 按域名 drain 所有页 | 5 条匹配全部取回，无他域记录 | P0 | ✅ 已覆盖 | `overflowMatchesSurviveWithDomainFilter` |
| 105 | NetworkUsageSnapshot | 每个采样 tick 必须只发布一个原子快照（**回归 #216**） | 启动监控并订阅 `$usageSnapshot` | 连续驱动 3 个采样 tick 并等待完成 | 恰好 3 个快照，末个与四个 legacy 属性一致 | P0 | ✅ 已覆盖 | `samplingTickPublishesExactlyOneAtomicSnapshot` |
| 106 | NetworkUsageSnapshot | 历史录制边界每个快照必须只写一个点（**回归 #216**） | 受控发布器 + 录制/UI 回调 | 连发 3 个快照 | 3 次记录与 3 次 UI 更新，数值逐一对应 | P0 | ✅ 已覆盖 | `usageRecordingWritesOneHistoryPointPerSnapshot` |
| 107 | NetworkUsageSnapshot | 快照四字段在录制与 UI 更新中原子到达（**回归 #216**） | 受控发布器 | 发送单个各字段不同的快照 | 录制与 UI 各收到一次该完整四元组，无字段混用 | P1 | ✅ 已覆盖 | `usageRecordingKeepsSnapshotFieldsAtomic` |
| 108 | NetworkUsageSnapshot | observer 接线只记录新快照，订阅重放值不得再记一点（**回归 #216**） | 同步构造真实 observer（不让出主 actor） | 直接给 service 赋新快照 | 历史恰好新增 1 点，UI 状态同步更新 | P0 | ✅ 已覆盖 | `observerRecordsExactlyOneHistoryPointPerPublishedSnapshot` |
| 109 | HTTPFailedRequestClassification | network 过滤排除已收到 HTTP 状态码的记录（**回归 #821**） | 临时 store：1 条无状态码传输失败 + 404 + 500（均带 errorDescription） | 以 `error_types=["network"]` 调用 `get_http_failed_requests` | 仅返回传输失败那一条，404/500 不出现，Summary=1、Network Errors=1 | P0 | ✅ 已覆盖 | `networkFilterExcludesRecordsThatReceivedAnHTTPStatus` |
| 110 | HTTPFailedRequestClassification | 汇总与明细不把 HTTP 状态错误重复计为 network（**回归 #821**） | 同上 3 条记录 | 不带 `error_types` 调用 `get_http_failed_requests` | Summary=3、Network/4xx/5xx 各 1，404 在明细中只出现一次 | P0 | ✅ 已覆盖 | `summaryAndDetailsDoNotDoubleCountHTTPStatusErrors` |
| 111 | HTTPExchangeDetailBody | include_body=true 必须输出响应正文，不得丢失（**回归 #311**） | 临时 store：一条带请求/响应正文的 200 记录 | 按 id + include_body=true 调用 detail 工具 | 请求与响应正文均出现，响应正文落在 Response 段之后 | P0 | ✅ 已覆盖 | `detailIncludesResponseBodyWhenRequested` |
| 112 | HTTPExchangeDetailBody | 未请求正文时不输出请求/响应正文（**回归 #311**） | 同上记录 | 分别以 include_body=false 与缺省调用 detail 工具 | 两种情况都不含请求/响应正文 | P1 | ✅ 已覆盖 | `detailOmitsBodiesWhenNotRequested` |
| 113 | HTTPExchangeDetailBody | 响应正文与请求一样截断到 1000 字符（**回归 #311**） | 响应正文超过 1000 字符，首尾各带标记 | 按 id + include_body=true 调用 detail 工具 | 保留开头标记，超出 1000 的尾部标记不出现 | P0 | ✅ 已覆盖 | `detailResponseBodyHonorsSameLengthLimitAsRequest` |
| 114 | HTTPExchangeDetailBody | 非 UTF-8 响应正文与请求一样被跳过（**回归 #311**） | 请求/响应正文均为非法 UTF-8 字节 | 按 id + include_body=true 调用 detail 工具 | 输出含 Response 段但无任何正文代码块围栏 | P1 | ✅ 已覆盖 | `detailSkipsNonUTF8ResponseBodyLikeRequest` |
| 115 | DownloadFileToolPathSafety | 逃出目录或嵌套的文件名被拒绝，且不发起下载（**回归 #448**） | 注入返回 200 + 正文的下载桩与临时 store，保存目录 root/downloads | 分别以 `../victim`、`sub/file.bin`、`..`、`.` 作为 filename 调用 | 均抛出工具错误，store 为空，root/victim 不被写出 | P0 | ✅ 已覆盖 | `escapingOrNestedFilenameIsRejected` |
| 116 | DownloadFileToolPathSafety | 绝对路径文件名被拒绝（**回归 #448**） | 同上 | filename 传目录外的绝对路径 | 抛出工具错误，不发起下载，目录外文件不被写出 | P0 | ✅ 已覆盖 | `absoluteFilenameIsRejected` |
| 117 | DownloadFileToolPathSafety | 已有文件不被静默覆盖（**回归 #448**） | 预置 target.bin 内容为 original，下载桩返回 new | 以同名 filename 调用 | 抛出工具错误，target.bin 内容仍为 original，store 为空 | P0 | ✅ 已覆盖 | `existingFileIsNotOverwritten` |
| 118 | DownloadFileToolPathSafety | 普通文件名仍正常下载，防止过度拒绝（**回归 #448**） | 注入返回 200 + 正文的下载桩 | 以 `ok.bin` 调用 | 下载成功，文件内容为 payload，记录 1 条 exchange | P1 | ✅ 已覆盖 | `plainFilenameStillDownloads` |
| 119 | Network 图表几何量 | 几何量与逐点计算一致 | 50 个采样点 | 构造 ChartGeometry | downloadValues/uploadValues 与逐点 map 一致 | P1 | ✅ 已覆盖 | `geometryMatchesPointWiseComputation` |
| 120 | Network 图表几何量 | 最大值取上下行较大值并留 10% 余量 | 上行峰值高于下行 | 构造 ChartGeometry | maxValue 为两者较大值乘 1.1 且不低于下限 | P1 | ✅ 已覆盖 | `maxValueUsesBothSeries` |
| 121 | Network 图表几何量 | 最大值有最小刻度下限 | 极小速率点 | 构造 ChartGeometry | maxValue 为 1024*10 下限 | P2 | ✅ 已覆盖 | `maxValueHasFloor` |
| 122 | Network 图表几何量 | 空数据返回空几何量 | 空点数组 | 构造 ChartGeometry | 上下行值为空，timeFractions 为 nil | P2 | ✅ 已覆盖 | `emptyPointsProduceEmptyGeometry` |
| 123 | Network 图表几何量 | 时间位置与静态 timeFractions 一致 | 20 个采样点 | 构造 ChartGeometry | geometry.timeFractions 与视图静态 helper 一致 | P1 | ✅ 已覆盖 | `timeFractionsMatchStaticHelper` |
| 124 | Network 图表几何量 | 裁剪结果按范围缓存，缓冲变化后必须失效 | 应用缓冲后取 hour1 两次，再追加新点 | 调用 data(for:) | 缓存命中条数一致；缓冲更新后返回新条数 | P0 | ✅ 已覆盖 | `rangeCacheInvalidatesOnBufferChange` |
| 125 | NetworkProvider URLError 码 | 非流式 request 必须保留 URLError 底层码（**回归 #310**） | URLProtocol 桩按路径抛 timedOut/offline/connectionLost | 调用真实 NetworkProvider.request | 抛出的 HTTPNetworkError.underlyingCode 等于对应 NSURLError 码 | P0 | ✅ 已覆盖 | `requestPreservesURLErrorCode` |
| 126 | NetworkProvider URLError 码 | 非流式超时经真实 request 路径触发重试至上限（**回归 #310**） | 计数桩始终超时 | 经 LLMNetworkProviderAdapter+VendorAPIService 发送 | 请求计数为 3（maxAttempts），而非首次即止 | P0 | ✅ 已覆盖 | `nonStreamingTimeoutRetriesThroughRealRequestPath` |
| 127 | NetworkProviderStreamStatus | 流式 529 带错误正文时 onChunk 一次都不调用且按状态码抛错（**回归 #163**） | URLProtocol 桩返回 529 + SSE 错误正文 | 调用真实 NetworkProvider.stream | onChunk 计数为 0，抛出 HTTPNetworkError.statusCode==529 | P0 | ✅ 已覆盖 | `streamRejects529BodyWithoutForwardingEvents` |
| 128 | NetworkProviderStreamStatus | 流式 529 经真实 stream 路径触发重试至上限且不转发事件（**回归 #163**） | 计数桩返回 529 + SSE 错误正文 | 经 LLMNetworkProviderAdapter+VendorAPIService 流式发送 | 请求计数为 3（maxAttempts），onEvent 计数为 0 | P0 | ✅ 已覆盖 | `streaming529RetriesThroughRealStreamPath` |
| 129 | HTTPPendingRequestClassification | 在途 Pending 请求不得计入 Abnormal（**回归 #823**） | 临时 store：只 begin 不 finish 的一条记录（无状态码、无错误） | 查询 `.abnormal`/`.normal`/`.all` 计数与 `.abnormal` 列表 | abnormal=0、normal=0、all=1，abnormal 列表为空 | P0 | ✅ 已覆盖 | `pendingRequestIsNotAbnormal` |
| 130 | HTTPPendingRequestClassification | 无状态码但已带错误的传输失败仍归入 Abnormal（**回归 #823**） | 临时 store：一条 finish 带 URLError、无状态码的记录 | 查询 `.abnormal`/`.normal` 计数 | abnormal=1、normal=0 | P1 | ✅ 已覆盖 | `transportFailureWithoutStatusIsAbnormal` |
| 131 | HTTPPendingRequestClassification | 已收到非 2xx 状态码的请求归入 Abnormal（**回归 #823**） | 临时 store：一条 404、无错误的记录 | 查询 `.abnormal`/`.normal` 计数 | abnormal=1、normal=0 | P1 | ✅ 已覆盖 | `httpErrorStatusIsAbnormal` |
| 132 | HTTPPendingRequestClassification | 2xx 成功请求归入 Normal 而非 Abnormal（**回归 #823**） | 临时 store：一条 200、无错误的记录 | 查询 `.abnormal`/`.normal` 计数 | abnormal=0、normal=1 | P1 | ✅ 已覆盖 | `successIsNormalNotAbnormal` |
| 133 | HTTPPendingRequestClassification | Pending/传输失败/4xx/2xx 混合时各分类计数与列表正确（**回归 #823**） | 临时 store：Pending + 传输失败 + 404 + 200 各一条 | 查询三类计数与 `.abnormal` 列表 URL 集合 | all=4、abnormal=2、normal=1，abnormal 仅含传输失败与 404 | P1 | ✅ 已覆盖 | `mixedRecordsClassifyCorrectly` |
| 134 | HTTPExchangeBodyExportOffMain | JSON body 在后台线程格式化并写出（pretty + sortedKeys）（**回归 #1200**） | 乱序 JSON `{"b":2,"a":1}`，后台 Task 执行格式化+写入 | 调用 `exportBodyOffMain` 并读回文件 | 主线程标志为 false，输出中 a 排在 b 之前 | P1 | ✅ 已覆盖 | `jsonExportOffMain` |
| 135 | HTTPExchangeBodyExportOffMain | 非 UTF-8 二进制 body 在后台线程回退为 hex（**回归 #1200**） | 字节 `[0x00,0xFF,0x10]`，后台 Task 执行 | 调用 `exportBodyOffMain` 并读回文件 | 主线程标志为 false，文件内容为 `00 ff 10` | P1 | ✅ 已覆盖 | `binaryExportOffMain` |
| 136 | HTTPExchangeBodyExportOffMain | 目标目录不存在时导出抛出错误而非静默失败（**回归 #1200**） | 写入路径指向不存在的子目录 | 后台 Task 执行原子写入 | 抛出错误，不静默成功 | P0 | ✅ 已覆盖 | `writeFailureThrows` |
| 137 | HTTPExchangeExportFilenameBytes | CJK 长 URL 文件名 ≤ APFS 255 字节且保留 ID 后缀（**回归 #822**） | URL 含 80×测，序号/方法/host/ID/扩展名计入预算 | 调用 `exportFileName` 量最终 UTF-8 字节 | 字节 ≤255，ID 后缀完整，字素簇不切断 | P0 | ✅ 已覆盖 | `cjkFilenameWithinByteBudget` |
| 138 | HTTPExchangeExportFilenameBytes | ZWJ emoji 长 URL 按字节截断且字素簇完整（**回归 #822**） | URL 含 40×家庭 emoji（多标量字素簇） | 调用 `exportFileName` | 字节 ≤255，多标量字素簇整体保留 | P1 | ✅ 已覆盖 | `emojiGraphemeFilenameWithinByteBudget` |
| 139 | HTTPExchangeExportFilenameBytes | 短 multibyte URL 不被字节预算误截（**回归 #822**） | URL 含 5×测，远低于预算 | 调用 `exportFileName` | 文件名与未截断形式完全一致 | P1 | ✅ 已覆盖 | `shortMultibyteFilenameUnchanged` |
| 140 | HTTPExchangeExportFilenameBytes | 单条写入失败不中止整批，其余记录仍导出（**回归 #822**） | 第 0 条目标路径预建为目录，共 3 条记录 | 调用 `writeBatch` | 仅第 0 条失败，第 1/2 条仍写出，进度只推进成功项 | P0 | ✅ 已覆盖 | `batchContinuesPastFailure` |
| 141 | HTTPExchangeExportFilenameBytes | 全部成功时写出所有记录并逐条推进进度（**回归 #822**） | 3 条记录，目标目录可写 | 调用 `writeBatch` | 无失败，3 文件均存在，进度为 [0,1,2] | P1 | ✅ 已覆盖 | `batchWritesAllOnSuccess` |
| 142 | HTTPExchangeQueryCancellation | 被取消的计数查询协作式停下，不得跑完整段扫描（**回归 #1247**） | 播种 1100 条记录（近期时间戳，避开保留期清理） | 对照未取消计数为 1100；已取消的 `loadSnapshotCount`/`loadListCount` | 快照计数返回 0，列表计数 < 1100 | P0 | ✅ 已覆盖 | `cancelledCountQueriesStopEarly` |
| 143 | HTTPExchangeQueryCancellation | 被取消的分页扫描在循环顶部即停，不返回匹配（**回归 #1247**） | 播种 300 条记录 | 对照 `loadListPage(limit:40)` 返回 40；已取消的同查询 | 未取消返回 40，已取消 records 为空 | P0 | ✅ 已覆盖 | `cancelledListPageStopsEarly` |
| 144 | HTTPExchangeQueryCancellation | 被取消的近期域名收集提前返回空（**回归 #1247**） | 播种 300 条不同域名记录 | 对照 `loadRecentDomains` 为 300；已取消的同查询 | 未取消 300，已取消为空 | P1 | ✅ 已覆盖 | `cancelledRecentDomainsStopsEarly` |
| 145 | HTTPExchangeQueryCancellation | 被取消的每日计数返回空且不污染缓存（**回归 #1247**） | 播种 120 条跨 3 天记录 | 已取消 `loadDailyCountSeries`；随后完整查询 | 取消返回空点集，后续完整序列 total 仍为 120 | P0 | ✅ 已覆盖 | `cancelledDailySeriesReturnsEmptyAndKeepsCacheIntact` |
| 146 | HTTPExchangeQueryCancellation | 父任务取消必须传播到 detached 子查询（**回归 #1247**） | 播种 1100 条记录 | 对照完整计数 1100；取消包裹 detached 查询的父任务 | 父取消后 detached 计数 < 1100 | P0 | ✅ 已覆盖 | `parentCancellationReachesDetachedQuery` |
| 147 | NetworkHistoryConfigure | configure 立即返回不在主 actor 同步解码，后台准备好后才发布历史（**回归 #1212**） | 临时目录预置 2 个近期历史点 | configure 后未让出主 actor 即检查，再等待后台恢复 | configure 同步返回后 longTermHistory 仍为空；等待后等于播种的 2 点，存储目录已创建 | P0 | ✅ 已覆盖 | `configureReturnsBeforeDecodingAndPublishesInBackground` |
| 148 | NetworkHistoryConfigure | configure 后台加载遇损坏文件必须隔离，不得阻塞或抛出（**回归 #1212**） | history.json 内容为非法 JSON | configure 后等待后台恢复 | longTermHistory 为空，history.corrupt.json 保留非法内容，原 history.json 被移走 | P0 | ✅ 已覆盖 | `configureQuarantinesCorruptHistoryInBackground` |
| 149 | NetworkHistoryConfigure | 重新配置后旧代次或旧目录的在途加载晚到不得覆盖新状态（**回归 #1212**） | 先 configure(dirA) 再 configure(dirB)，各自加载完成 | 以旧代次旧目录、旧代次新目录、新代次旧目录三种组合模拟晚到发布 | 三种 stale 发布均被丢弃，longTermHistory 始终为 dirB 的点 | P0 | ✅ 已覆盖 | `staleInFlightPublishDoesNotOverwriteReconfiguredState` |
| 150 | NetworkHistoryConfigure | 后台加载期间已录制的分钟点发布时必须保留，不得被旧加载覆盖丢失（**回归 #1212**） | configure 空目录后手动置入一个已录制分钟点 | 以当前代次与目录发布一段更旧的历史 | 合并后两点都在，按时间先后排列（旧历史在前、录制点在后） | P0 | ✅ 已覆盖 | `publishPreservesPointsRecordedDuringInFlightLoad` |
| 151 | NetworkManager 禁用生命周期 | 运行时禁用撤回 7 个工具、停止采样并清空交换存储，重新启用恢复（**回归 #449**） | 真实 kernel 启停插件，注册 MenuBar/ToolManager/SettingView/Storage | 禁用/启用插件 | 禁用后 7 工具撤回、采样停止、交换存储清空、设置入口撤回、菜单栏空；启用后全部恢复；stop 后同样清空 | P0 | ✅ 已覆盖 | `disableWithdrawsToolsAndStopsMonitoring` |

| 152 | NetworkHistoryViewModel | recent-only 采样不得重复发布长期缓冲（**回归 #1214**） | 已应用一次长期缓冲，订阅 `$longTermHistory` 发布计数 | 连续两次 `applyRecent` | 长期缓冲发布计数保持 0，`longTermHistory` 内容不变 | P0 | ✅ 已覆盖 | `recentOnlySampleDoesNotRepublishLongTermHistory` |
| 153 | NetworkHistoryViewModel | 长期缓冲更新仍会发布并失效长期范围缓存（**回归 #1214**） | 已缓存 month1 裁剪结果，订阅发布计数 | `applyLongTerm` 追加一个新点 | 发布计数为 1，`data(for: .month1)` 反映新点数 | P1 | ✅ 已覆盖 | `longTermUpdateRepublishesAndInvalidatesLongRangeCache` |
| 154 | NetworkHistoryDownsample | 长范围降采样后点数不得超过渲染上限且首尾点必须保留（回归 30d 卡顿） | 43,200 条分钟级历史点（长期缓冲上限） | 分别以默认 2400、自定义 800 与极小预算 1 调用 `downsampledForRendering` | 输出点数不超过各预算上限（极小预算不超过 4），保留足够分辨率，首末点及时间戳原样保留且单调不减 | P0 | ✅ 已覆盖 | `downsampleBoundsCountAndKeepsEndpoints` |
| 155 | NetworkHistoryDownsample | 极端尖峰与深谷在降采样后不得丢失且纵轴峰值不变（回归 30d 卡顿） | 30,000 条平直线中埋入单点下行尖峰、单点上行尖峰与深谷 | 降采样后用 `ChartGeometry(points:maxValue:)` 计算纵轴 | 下行峰值、上行峰值、深谷与对应原始时间戳均在结果中；`maxValue` 与全量计算一致，上下行数组长度与降采样后点数一致 | P0 | ✅ 已覆盖 | `downsamplePreservesGlobalExtremaAndIsolatedSpike` |
| 156 | NetworkHistoryDownsample | 短范围点数不超过上限时原样返回不降采样 | 1 / 60 / 240 / 912 / 2400 条历史点 | 以 maxCount=2400 调用 `downsampledForRendering` | 输出点数与每个元素的时间戳、上下行速率完全等于输入 | P1 | ✅ 已覆盖 | `shortRangesAreNotDownsampled` |
| 157 | NetworkHistoryDownsample | 降采样后时间位置仍按真实时间戳映射且全量悬停命中不受影响 | 含 5 天采样空档的 21,600 个样本 | 对降采样结果求 `timeFractions`，并在全量点上做 `nearestIndex` 二分查找 | 时间比例首尾为 0/1、长度匹配且单调不减；悬停命中时间戳与目标时间戳误差不超过 1 秒 | P1 | ✅ 已覆盖 | `downsampledPointsKeepTimeFractionsAndHoverAccuracy` |
| 158 | SSEEventFramer | 混合分隔符与多字节字符在任意字节边界切分下结果与旧切分器一致 | 含 CRLF/CR/LF 混用、空行连击与无尾空行尾块的输入 | 按 11 种 chunkSize 与逐字节喂入切分器 | 输出事件序列与旧实现逐字节参照完全相等且无空事件 | P1 | ✅ 已覆盖 | `framerMatchesLegacyAcrossArbitraryByteBoundaries` |
| 159 | SSEEventFramer | 跨多次缓冲压缩后 5 万条事件不得丢失或错位 | 连续 5 万条编号 SSE 事件 | 逐字节喂入并抽样核对首尾与跨压缩点事件 | 事件总数 50000，抽样内容精确相等，无尾部残留 | P0 | ✅ 已覆盖 | `framerCompactionKeepsLargeStreamExact` |
| 160 | SSEEventFramer | emitSSEEvents 混合分隔输入保持早停与尾块契约 | 含三种分隔符与未闭合尾块的混合文本 | 分别测试全量回调与第 2 条返回 false | 全量切出正确事件，早停恰停在第 2 条且返回 false | P1 | ✅ 已覆盖 | `emitSSEEventsPreservesEarlyStopAndTailContracts` |
| 161 | SSEEventFramer | 真实 stream 未压缩路径跨网络块切分不得丢失 SSE 事件 | URLProtocol 桩按 5 字节块投递含 CRLF 与中文的 SSE | 调用 NetworkProvider.stream 全量与首条早停 | 完整切出 3 个事件含中文与 DONE，早停只回调第 1 条 | P0 | ✅ 已覆盖 | `uncompressedStreamSplitsAcrossNetworkChunksAndStopsEarly` |

> 说明：全部 **157 条场景**已在本包 `swift test` 中实跑通过。
> ID 119–124 为此前已实跑通过、但漏登记到清单的既有图表几何量用例
> （`NetworkChartGeometryTests`，见 #1211），本轮一并补齐，使
> `verify-testplan.py` 的双向方法核对恢复绿色。
> ID 134–136 为既有但漏登记的 HTTP body 后台导出用例
> （`HTTPExchangeBodyExportOffMainTests`，见 #1200），本轮一并补齐。
> ID 137–141 为本轮新增的导出文件名字节预算与批量写入隔离回归用例
> （`HTTPExchangeExportFilenameBytesTests`，见 #822）。
> ID 142–146 为本轮新增的 HTTP 日志查询协作式取消回归用例
> （`HTTPExchangeQueryCancellationTests`，见 #1247）。
> ID 147–150 为本轮新增的网络历史后台配置与身份校验回归用例
> （`NetworkHistoryConfigureTests`，见 #1212）。
> ID 151 为本轮新增的运行时禁用生命周期回归用例
> （`NetworkManagerDisableLifecycleTests`，见 #449）。
> ID 154–157 为本轮新增的 30 天历史档位绘图降采样回归用例
> （`NetworkHistoryDownsampleTests`，修复 30d 全量 2.7 万点单次重绘超 1.2 秒、
> 切换档位与悬浮重绘卡顿的问题）。
>
> **鉴别力验证（#448）**：本轮用三处独立变异确认用例不是「恒绿」——
> （1）删除标准化包含性守卫后，`../victim` 真的写出目录外文件、
> `sub/file.bin` 与绝对路径都发起了下载，ID 115/116 失败（5 issues）；
> （2）把包含性比较 `==` 改成 `!=` 后，普通文件名 `ok.bin` 被误拒，
> ID 118 失败（6 issues）；
> （3）删除「不覆盖已有文件」守卫后，`target.bin` 被新内容覆盖，
> ID 117 失败（3 issues）。三处变异均已还原。
>
> **鉴别力验证（#310）**：对 `NetworkProvider.request` 的错误转换施加三处独立变异，
> 逐一跑 `swift test --filter NetworkProviderURLErrorCodeTests` 确认 RED 再还原——
> （1）删除 `underlyingCode` 字段（退回仅 description）→ ID 125 三个码全部 nil、
> ID 126 请求计数为 1（首次即止，不重试），4 issues；
> （2）把域判断 `== NSURLErrorDomain` 改成 `== "NotNSURLErrorDomain"`（恒不命中）→
> 底层码恒 nil，ID 125/126 同样失败，4 issues；
> （3）域判断正确但把码值写成 `0`（`? 0 : nil`）→ ID 125 码值不符、
> ID 126 因 0 不在可重试白名单仍只请求 1 次，4 issues。三处变异均已还原。
>
> **鉴别力验证（#163）**：对 `NetworkProvider.stream` 的状态码拒绝时机施加三处独立变异，
> 逐一跑 `swift test --filter NetworkProviderStreamStatusTests` 确认 RED 再还原——
> （1）在早期拒绝分支里把错误正文 `onChunk(receivedBody)` 转发出去 → ID 127 的 onChunk
> 计数为 1、ID 128 因 EventReceipt 置真只请求 1 次且 onEvent 计数为 1，3 issues；
> （2）删除早期分支的 `throw`（只收正文不拒绝）→ ID 127 未抛错（Issue recorded），1 issue
> （ID 128 仍绿，因适配层 onResponse 元数据后置检查兜底抛 529，证明 ID 127 守的是传输层本身）；
> （3）整体退回原始顺序（删早期检查、恢复方法末尾检查）→ 错误正文经正常 SSE 路径先转发、
> 末尾才抛 529，ID 127 onChunk 计数为 1、ID 128 只请求 1 次，3 issues。三处变异均已还原。
>
> **鉴别力验证（#823）**：对 `HTTPExchangeStore.matchesStatus` 的 `.abnormal` 谓词施加三处独立变异，
> 逐一跑 `swift test --filter <对应用例>` 确认 RED 再还原——
> （1）把无状态码分支的 `return record.errorDescription != nil` 退回 `return true`（原始 bug）→
> 在途 Pending 被误判异常，ID 129 `pendingRequestIsNotAbnormal` 失败；
> （2）把同一分支改成 `return false`（恒不异常）→ 已带错误的传输失败被漏判，
> ID 130 `transportFailureWithoutStatusIsAbnormal` 失败；
> （3）把有状态码分支的 `!(200..<300)` 放宽成 `!(200..<500)`→ 404 落入「正常」区间被漏判，
> ID 131 `httpErrorStatusIsAbnormal` 失败。三处变异分别由不同用例捕获，均已还原。
>
> **鉴别力验证（#822）**：对导出文件名截断与批量写入隔离施加两处独立变异，
> 逐一跑 `swift test --filter <对应用例>` 确认 RED 再还原——
> （1）把 `exportFileName` 的字节预算截断退回纯字符数拼接（`return cleaned + "-" + uuid + ".md"`）→
> 80×测 的 CJK 文件名占 266 UTF-8 字节超 APFS 255 限，ID 137 `cjkFilenameWithinByteBudget` 失败；
> （2）把 `writeBatch` 的逐条 `do/catch` 改成首条失败即 `return failures`（中止整批）→
> 第 0 条目标为目录写入失败后第 1/2 条不再写出，ID 140 `batchContinuesPastFailure` 失败。
> 两处变异分别由不同用例捕获，均已还原。
>
> **鉴别力验证（#1247）**：对 store 查询循环的协作式取消检查施加两处独立变异，
> 逐一跑 `swift test --filter <对应用例>` 确认 RED 再还原——
> （1）禁用 `loadListCount` 循环顶部的 `Task.isCancelled` 检查（被取代的计数扫描跑完整段）→
> ID 142 `cancelledCountQueriesStopEarly` 与 ID 146 `parentCancellationReachesDetachedQuery`
> 的已取消计数仍为 1100（未提前停下），两例变红；
> （2）禁用 `loadListPage` 扫描循环顶部的 `Task.isCancelled` 检查 →
> ID 143 `cancelledListPageStopsEarly` 的已取消分页仍返回匹配，变红。
> 两处变异分别由不同用例捕获，均已还原。视图层的防抖/保留单一重载任务/代次守卫
> 属 SwiftUI 装配，由 `swift build` 与上述 store/取消传播机制用例共同锁定。
>
> **鉴别力验证（#1212）**：对 configure 的后台化与发布守卫施加四处独立变异，
> 逐一跑 `swift test --filter <对应用例>` 确认 RED 再还原——
> （1）在 configure 中恢复同步 `loadHistory()`（旧实现）→ ID 147 的「configure 返回后
> longTermHistory 仍为空」断言失败（历史被同步填满，随后后台合并又产生重复点），4 issues；
> （2）删除 `publishLoadedHistory` 的代次/URL 身份守卫 → ID 149 三种 stale 发布把
> dirB 的状态污染成 [999,999,999,222]，3 issues；
> （3）删除 `readHistoryOffMain` catch 中的 `quarantineCorruptHistory` → ID 148 损坏文件
> 未被隔离（history.json 仍在、corrupt 文件缺失），2 issues；
> （4）把发布的合并 `loaded + longTermHistory` 退回纯覆盖 `loaded` → ID 150 已录制分钟点
> 丢失（count 1 而非 2），2 issues。四处变异分别由不同用例捕获，均已还原。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。
>
> **鉴别力验证（#449）**：把 `NetworkManagerPlugin.onDisable` 的实现掏空
> （不再调用 `removeRuntimeContributions`），跑
> `swift test --filter NetworkManagerDisableLifecycleTests` 确认 RED 再还原——
> 禁用后 7 个 Agent 工具仍可查到、`NetworkService` 采样定时器仍在运行、
> 交换存储未置空、设置入口未撤回，共 10 处断言失败；菜单栏 speed/popup 仍被
> Kernel 的 `cancelContributions` 自动撤回（证明这两类贡献的清理路径不同）。
> 还原后全套 151 条绿。

## 覆盖率统计

- P0: 已覆盖 74 / 74
- P1: 已覆盖 79 / 79
- P2: 已覆盖 8 / 8
- **合计: 161 / 161**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（74 条）
- **P1**: 其余功能性用例（79 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（8 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 161 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginNetworkManager
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
