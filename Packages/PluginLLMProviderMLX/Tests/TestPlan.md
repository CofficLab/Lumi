# TestPlan — PluginLLMProviderMLX

## 包概述

MLX 本地模型供应商插件：模型注册表、下载管理（断点续传 / 限速 / 暂停 / 删除）与本地推理
（MLXLLM / MLXVLM），按模型系列注册多个本地供应商。

平台: macOS 14+, iOS 17+
测试文件: 27 个，套件: 27 个，用例总数: 184

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `MLXDownloadCacheIndex`
- `MLXDownloadManager`
- `MLXDownloadPolicy`
- `MLXDownloadQueue`
- `MLXGenerationConsumer`
- `MLXIdleUnloadPolicy`
- `MLXModelDownloader`
- `MLXModelPaths`
- `MLXModelRegistration`
- `MLXModelSession`
- `MLXProviderCatalog`
- `MLXProviderError`
- `MLXProviderPlugin`
- `MLXProviderPluginLocalStore`
- `MLXProviderRuntime`
- `MLXRuntime`
- `MLXSendableJSON`
- `MLXSessionContinuation`
- `MLXSessionImageStore`
- `MLXTokenizerAdapter`
- `MLXVLMFactoryLinkage`

## 关键行为契约（实现约定，非协议要求）

按测试套件归纳，改动对应模块时须保持既有断言成立:

- **MLX 历史消息图片桥接**（6 条）：历史 user 消息各自保留图片（#412）、tool 消息与 assistant 的 toolCalls 进入提示词历史（#286）。
- **MLX 下载缓存扫描索引**（4 条）：扫描结果只在结构性变化时重算，进度事件只读缓存。
- **MLX 下载失败态携带模型 id**（2 条）：`.failed` 状态必须保留出错的模型 id；开始新下载或取消后清空。
- **MLX 下载文件筛选**（8 条）：白名单与排除规则决定多下无用权重（几十 GB 白等）或漏下必需文件（下载完成却加载失败）。
- **MLX 下载策略**（24 条）：端点选择、磁盘空间判定、进度比例与错误翻译的边界行为。
- **MLX 下载进度不触发磁盘扫描**（7 条）：进度事件不得触发全量磁盘扫描（回归 #1125）。
- **MLX 下载队列**（10 条）：开始下载第二个模型不会顶掉第一个。
- **MLX 生成阶段的工具 Schema**（3 条）：工具 Schema 同时用于提示词渲染与响应解析层的类型解析 / 函数名授权。
- **MLX 生成事件的信息消费**（7 条）：`.info` 终态映射为 token 用量与停止原因，否则本地模型的统计与校准永远为空。
- **MLX 生成事件的拒绝消费**（5 条）：`.rejectedToolCall` 必须 surfaced 为带诊断的错误，不得静默丢弃（#1228）。
- **MLX 空闲卸载策略**（6 条）：过早卸载会反复重载模型，过晚卸载长期挤占统一内存。
- **MLX 模型完成标记**（9 条）：「是否已完整下载」是本地模型的唯一真相源：过严反复重下，过松把缺权重的模型送进加载流程。
- **MLX 模型目录布局**（6 条）：模型 ID 中的 `.` / `..` / 分隔符必须净化，否则下载会落到模型根目录之外。
- **MLX 模型会话状态**（3 条）：加载失败必须丢弃旧模型 ID，否则重选原本可用的模型会被跳过（#411）。
- **MLX 供应商基类**（5 条）：非流式收敛不得丢用量与停止原因；未注册模型必须在进入运行时之前被拒绝。
- **MLX 模型注册表过滤**（10 条）：内存过滤决定模型能否出现在选择器里：太松列出跑不动的模型，太紧藏起能跑的模型。
- **MLX 文案与格式化**（16 条）：用户可见的错误文案必须给出下一步动作（清理磁盘、换网络、换模型）。
- **MLX 旧版下载限速导入**（6 条）：旧限速只在插件存储尚无 settings.plist 时导入，且 UserDefaults 原值保留便于回退。
- **MLX 插件本地存储**（9 条）：下载限速是用户显式偏好，写坏会在下次启动后恢复成不限速或非法值。
- **PluginLLMProviderMLX**（3 条）：boot 注入存储目录并注册 11 个本地供应商 / 49 条模型注册。
- **MLX 运行时目录**（4 条）：测试进程下未注入目录必须拒绝回退到真实数据目录，注入状态不得跨用例污染。
- **MLX 工具 Schema 的数值 0/1**（5 条）：JSON 数字 0/1 不得被 `NSNumber`→`Bool` 桥接改写成布尔值。
- **MLX 工具 Schema 的 JSON 空值**（6 条）：JSON `null` 不得变成字符串 `"<null>"`。
- **MLX 会话续接判定**（7 条）：只有当前历史为已消费历史的精确前缀时才复用 KV 缓存，其余情况必须重建。
- **MLX 会话图片临时文件**（7 条）：图片临时文件必须活过单次请求，且多轮追加后同一张图仍指向首次写入的文件。
- **MLX tokenizer 的本地加载**（2 条）：tokenizer 必须走本地目录入口，否则「已下载」并不等于可离线使用。
- **MLX VLM factory 的链接**（2 条）：目录公开的 VL 模型必须链接 VLM factory，否则加载时抛 `unsupportedModelType`。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | MLX 历史消息图片桥接 | 历史 user 消息保留各自的图片，最后一条也不多不少 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `historyImagesSurviveByPosition` |
| 2 | MLX 历史消息图片桥接 | 多轮各自带图时按消息位置对应，不串图 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `perTurnImagesMapToOwnMessage` |
| 3 | MLX 历史消息图片桥接 | tool 消息带 id/name 进入历史，未知角色仍丢弃 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `systemAndToolMapping` |
| 4 | MLX 历史消息图片桥接 | assistant 的 toolCalls 与对应工具结果进入提示词历史（#286） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `toolHistorySurvivesIntoPrompt` |
| 5 | MLX 历史消息图片桥接 | 只有能进入提示词的角色才参与历史与缓存前缀比较 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `promptMessageRoles` |
| 6 | MLX 历史消息图片桥接 | 参数解析失败时保留调用并降级为空对象（#286） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `malformedArgumentsDegradeToEmptyObject` |
| 7 | MLX 下载缓存扫描索引 | 首次读取才扫描一次 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `firstReadScansOnce` |
| 8 | MLX 下载缓存扫描索引 | 连续读取不再扫描 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `repeatedReadsDoNotRescan` |
| 9 | MLX 下载缓存扫描索引 | 作废后下次读取重新扫描 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `invalidateForcesRescan` |
| 10 | MLX 下载缓存扫描索引 | 作废后读到的是最新磁盘状态 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `invalidateReflectsLatestDiskState` |
| 11 | MLX 下载失败态携带模型 id | 下载失败后状态仍指向出错的模型 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `failedStateKeepsModelID` |
| 12 | MLX 下载失败态携带模型 id | 取消后失败态被清空，不再指向任何模型 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `cancelClearsFailedModelID` |
| 13 | MLX 下载文件筛选 | 保留 MLX 加载需要的文件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `keepsRequiredFiles` |
| 14 | MLX 下载文件筛选 | 排除其它框架的权重 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dropsOtherFrameworkWeights` |
| 15 | MLX 下载文件筛选 | 排除文档与许可证 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dropsDocumentation` |
| 16 | MLX 下载文件筛选 | 排除 git 元数据 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dropsGitMetadata` |
| 17 | MLX 下载文件筛选 | 排除未列入白名单的后缀 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dropsUnknownExtensions` |
| 18 | MLX 下载文件筛选 | 后缀匹配不区分大小写 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `matchingIsCaseInsensitive` |
| 19 | MLX 下载文件筛选 | 排除规则作用于整条路径而非仅文件名 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `exclusionLooksAtWholePath` |
| 20 | MLX 下载文件筛选 | 同名的许可证与配置按文件名区分 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `filenameTakesPrecedenceOverPath` |
| 21 | MLX 下载策略 | 文件树地址指向官方站点 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `treeURLUsesOfficialHost` |
| 22 | MLX 下载策略 | 文件树地址可切换到镜像站点 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `treeURLUsesMirrorHost` |
| 23 | MLX 下载策略 | 文件地址保留子目录层级 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `fileURLKeepsNestedPath` |
| 24 | MLX 下载策略 | 非法模型 ID 抛错而不是崩溃 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `invalidModelIDThrows` |
| 25 | MLX 下载策略 | 端点尝试顺序为官方优先、镜像兜底 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `endpointOrderPrefersOfficial` |
| 26 | MLX 下载策略 | 空间充足时放行 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sufficientSpacePasses` |
| 27 | MLX 下载策略 | 写满卷会被拒绝：必须给系统留出保留量 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `exhaustsVolumeIsRejected` |
| 28 | MLX 下载策略 | 刚好满足保留量时放行 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `exactReserveBoundaryPasses` |
| 29 | MLX 下载策略 | 续传时只按尚未写入的部分判定 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `resumeOnlyCountsRemainingBytes` |
| 30 | MLX 下载策略 | 已落盘部分超过声明体积时缺口按 0 计 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `negativeRequirementClampsToZero` |
| 31 | MLX 下载策略 | 下载中最多显示 99%，写完不等于可用 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `inProgressIsCapped` |
| 32 | MLX 下载策略 | 按字节比例计算 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `fractionFollowsBytes` |
| 33 | MLX 下载策略 | 体积未知时退回按文件数计算 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `fallsBackToFileCount` |
| 34 | MLX 下载策略 | 续传不会让进度条回退 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `floorPreventsRegression` |
| 35 | MLX 下载策略 | 没有任何进度信息时为 0 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `emptyProgressIsZero` |
| 36 | MLX 下载策略 | 负字节数不会产生负进度 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `negativeBytesClampToZero` |
| 37 | MLX 下载策略 | 断网被翻译成可行动的中文提示 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `offlineIsTranslated` |
| 38 | MLX 下载策略 | 域名解析失败被翻译成网络错误 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `dnsFailureIsTranslated` |
| 39 | MLX 下载策略 | 写入空间耗尽被翻译成磁盘不足 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `outOfSpaceIsTranslated` |
| 40 | MLX 下载策略 | 下载错误自身原样返回 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `downloadErrorPassesThrough` |
| 41 | MLX 下载策略 | 无法识别的错误返回 nil，由调用方回退原始描述 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unknownErrorReturnsNil` |
| 42 | MLX 下载策略 | 磁盘不足文案同时给出缺口与可用量 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `insufficientSpaceMessageIsActionable` |
| 43 | MLX 下载策略 | 写入中途耗尽空间时不谎报缺口 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `runtimeOutOfSpaceOmitsNumbers` |
| 44 | MLX 下载策略 | 网络错误文案指向可行动的排查方向 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `networkMessagePointsToRemedies` |
| 45 | MLX 下载进度不触发磁盘扫描 | 下载状态被反复读取时只扫描一次 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `repeatedStateReadsScanOnce` |
| 46 | MLX 下载进度不触发磁盘扫描 | 下载状态包含已下载模型的实际磁盘占用 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `stateExposesDownloadedModelSizes` |
| 47 | MLX 下载进度不触发磁盘扫描 | 显式刷新会重新扫描（磁盘可能已被外部改动） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `explicitRefreshRescans` |
| 48 | MLX 下载进度不触发磁盘扫描 | 扫描结果被缓存，状态里的模型集合与缓存大小一致 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `stateUsesCachedSnapshot` |
| 49 | MLX 下载进度不触发磁盘扫描 | 进度事件只读缓存，反复回调不触发磁盘扫描（#1125） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `progressEventsDoNotRescan` |
| 50 | MLX 下载进度不触发磁盘扫描 | 进度事件仍然更新字节数与比例（#1125） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `progressEventsStillUpdateBytesAndFraction` |
| 51 | MLX 下载进度不触发磁盘扫描 | 进度事件之后显式刷新仍会重新扫描（缓存不被永久冻结） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `explicitRefreshAfterProgressRescans` |
| 52 | MLX 下载队列 | 新队列为空 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `startsEmpty` |
| 53 | MLX 下载队列 | 按入队顺序先进先出 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dequeuesInFIFOOrder` |
| 54 | MLX 下载队列 | 同一模型重复入队只排一次 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `enqueueDeduplicates` |
| 55 | MLX 下载队列 | 重复入队不改变原有位置 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `duplicateEnqueueKeepsPosition` |
| 56 | MLX 下载队列 | 恢复暂停的下载时插回队首 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `requeueFirstMovesToFront` |
| 57 | MLX 下载队列 | 恢复已在队列中的模型不会留下重复项 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `requeueFirstDeduplicates` |
| 58 | MLX 下载队列 | 恢复队首模型保持原位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `requeueFirstOnHeadIsStable` |
| 59 | MLX 下载队列 | 取消会清空整个队列 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `removeAllClearsQueue` |
| 60 | MLX 下载队列 | contains 反映当前排队情况 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `containsTracksMembership` |
| 61 | MLX 下载队列 | 取出后队列长度递减 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `dequeueShrinksQueue` |
| 62 | MLX 生成阶段的工具 Schema | 工具 Schema 让响应解析按声明的类型转换参数 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolSchemaEnablesTypedArgumentParsing` |
| 63 | MLX 生成阶段的工具 Schema | 没有工具 Schema 时参数不做类型转换 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `noToolSchemaLeavesArgumentsUntyped` |
| 64 | MLX 生成阶段的工具 Schema | 工具 Schema 拒绝未声明的函数名 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `toolSchemaRejectsUndeclaredFunctionName` |
| 65 | MLX 生成事件的信息消费 | info 事件的 token 用量进入响应 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `infoEventProvidesTokenUsage` |
| 66 | MLX 生成事件的信息消费 | info 事件的停止原因进入响应 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `infoEventProvidesStopReason` |
| 67 | MLX 生成事件的信息消费 | 缓存复用的 token 计入输入总量，并单独暴露复用数 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cachedPromptTokensAreAccounted` |
| 68 | MLX 生成事件的信息消费 | 没有缓存复用时复用数为空 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroCachedTokensStaysNil` |
| 69 | MLX 生成事件的信息消费 | info 事件不影响正文与工具调用 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `infoEventDoesNotDisturbContent` |
| 70 | MLX 生成事件的信息消费 | 没有 info 事件时用量保持为空 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingInfoEventKeepsUsageNil` |
| 71 | MLX 生成事件的信息消费 | 非流式响应保留用量与停止原因 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonStreamingResponseKeepsUsage` |
| 72 | MLX 生成事件的拒绝消费 | rejectedToolCall 事件必须被捕获而不是静默丢弃 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `rejectionEventIsCaptured` |
| 73 | MLX 生成事件的拒绝消费 | 被拒绝的原始输出不得进入正文或流式回调 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `rejectionNeverBecomesContent` |
| 74 | MLX 生成事件的拒绝消费 | 多个拒绝事件保留第一个诊断 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `firstRejectionIsKept` |
| 75 | MLX 生成事件的拒绝消费 | 错误描述携带原因与工具名且不泄漏原始输出 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `errorDescriptionCarriesSafeDiagnostics` |
| 76 | MLX 生成事件的拒绝消费 | 没有拒绝事件时保持为空 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `noRejectionKeepsNil` |
| 77 | MLX 空闲卸载策略 | 空闲超过阈值后卸载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unloadsAfterTimeout` |
| 78 | MLX 空闲卸载策略 | 刚好达到阈值时卸载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `boundaryUnloads` |
| 79 | MLX 空闲卸载策略 | 空闲不足阈值时保持驻留 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `keepsModelBeforeTimeout` |
| 80 | MLX 空闲卸载策略 | 有回合正在生成时绝不卸载 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `neverUnloadsWhileBusy` |
| 81 | MLX 空闲卸载策略 | 刚结束生成时保持驻留，承接追问 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `keepsModelRightAfterGeneration` |
| 82 | MLX 空闲卸载策略 | 阈值为正，避免加载后立刻卸载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `timeoutIsPositive` |
| 83 | MLX 模型完成标记 | 标记与必需文件齐全时判定为已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `completeLayoutIsComplete` |
| 84 | MLX 模型完成标记 | 缺完成标记时不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingMarkerIsIncomplete` |
| 85 | MLX 模型完成标记 | 缺 config.json 时不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingConfigIsIncomplete` |
| 86 | MLX 模型完成标记 | 缺 tokenizer.json 时不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingTokenizerIsIncomplete` |
| 87 | MLX 模型完成标记 | 空的 config.json 不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `emptyConfigIsIncomplete` |
| 88 | MLX 模型完成标记 | 没有权重文件时不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingWeightsIsIncomplete` |
| 89 | MLX 模型完成标记 | 零字节权重不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroByteWeightsIsIncomplete` |
| 90 | MLX 模型完成标记 | 权重位于子目录时同样识别 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nestedWeightsAreFound` |
| 91 | MLX 模型完成标记 | 目录不存在时不算已下载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingDirectoryIsIncomplete` |
| 92 | MLX 模型目录布局 | 模型目录按 owner/name 分层 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelDirectoryMirrorsModelID` |
| 93 | MLX 模型目录布局 | 模型根目录位于注入根目录之下 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelsDirectoryIsUnderRoot` |
| 94 | MLX 模型目录布局 | 路径穿越片段被替换，不能逃出模型根目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `traversalComponentsAreNeutralized` |
| 95 | MLX 模型目录布局 | 反斜杠被替换，避免在其它平台被当作分隔符 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `backslashIsReplaced` |
| 96 | MLX 模型目录布局 | 空白与空片段回退为占位符 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `blankComponentsFallBack` |
| 97 | MLX 模型目录布局 | 首尾空白被裁掉 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `surroundingWhitespaceIsTrimmed` |
| 98 | MLX 模型会话状态 | 成功加载后同 ID 不重复加载，换 ID 触发加载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `successfulLoadSkipsReloadForSameModel` |
| 99 | MLX 模型会话状态 | 加载失败丢容器后重选原模型必须重新加载（#411） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `discardedContainerForcesReloadOfPreviouslyLoadedModel` |
| 100 | MLX 模型会话状态 | unload 等价于丢容器，任何模型都需要重新加载 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unloadClearsEverything` |
| 101 | MLX 供应商基类 | 非流式收敛保留正文、模型与工具调用 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonStreamingResponseKeepsContentAndToolCalls` |
| 102 | MLX 供应商基类 | 非流式收敛保留 token 用量与停止原因 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonStreamingResponseKeepsUsageAndStopReason` |
| 103 | MLX 供应商基类 | 未注册模型在进入运行时之前被拒绝 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `unknownModelIsRejectedBeforeRuntime` |
| 104 | MLX 供应商基类 | 供应商元数据标记为本地且默认模型在模型池中 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `providerInfoIsLocalWithContainedDefaultModel` |
| 105 | MLX 供应商基类 | 同一供应商的模型 id 不重复 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelIDsAreUnique` |
| 106 | MLX 模型注册表过滤 | 内存不足的模型不出现在可用清单里 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `filtersOutModelsAboveMachineMemory` |
| 107 | MLX 模型注册表过滤 | 恰好等于机器内存的模型仍然可见 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `boundaryIsInclusive` |
| 108 | MLX 模型注册表过滤 | 内存越大可见模型越多 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `moreMemoryShowsMoreModels` |
| 109 | MLX 模型注册表过滤 | 按供应商筛选同时受内存约束 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `providerFilterRespectsMemory` |
| 110 | MLX 模型注册表过滤 | 未知供应商返回空列表而不是崩溃 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `unknownProviderReturnsEmpty` |
| 111 | MLX 模型注册表过滤 | 系列列表去重且保持注册顺序 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `seriesAreDeduplicatedInRegistrationOrder` |
| 112 | MLX 模型注册表过滤 | 内存不足时系列列表随之收缩 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `seriesShrinkWithMemory` |
| 113 | MLX 模型注册表过滤 | 每个模型的元数据自洽 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `registrationsAreSelfConsistent` |
| 114 | MLX 模型注册表过滤 | 模型 ID 不重复 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelIDsAreUnique` |
| 115 | MLX 模型注册表过滤 | 声明了体积的模型体积为正 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `declaredSizesArePositive` |
| 116 | MLX 文案与格式化 | 平台不支持时点明硬件前提 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unsupportedPlatformNamesRequirement` |
| 117 | MLX 文案与格式化 | 模型未注册时带上模型 ID | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelNotAvailableIncludesID` |
| 118 | MLX 文案与格式化 | 模型占用时给出可行的下一步 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelInUseSuggestsNextStep` |
| 119 | MLX 文案与格式化 | 加载与生成失败保留底层细节 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `loadAndGenerationFailuresKeepDetail` |
| 120 | MLX 文案与格式化 | 下载失败保留底层细节 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `downloadFailureKeepsDetail` |
| 121 | MLX 文案与格式化 | 空提示词有明确文案 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `emptyPromptHasMessage` |
| 122 | MLX 文案与格式化 | 百分比按整数展示 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `percentLabelTruncates` |
| 123 | MLX 文案与格式化 | 完成时显示 100% | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `percentLabelAtCompletion` |
| 124 | MLX 文案与格式化 | 没有速度时不显示速度 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `speedLabelEmptyWithoutSpeed` |
| 125 | MLX 文案与格式化 | 速度为零或负值时不显示 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `speedLabelEmptyForNonPositiveSpeed` |
| 126 | MLX 文案与格式化 | 有速度时带单位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `speedLabelFormatsBytes` |
| 127 | MLX 文案与格式化 | 缺必需文件时点明缺什么 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingRequiredFilesMessage` |
| 128 | MLX 文案与格式化 | 文件不完整时带上文件名 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `incompleteFileNamesFile` |
| 129 | MLX 文案与格式化 | HTTP 错误带上状态码 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `httpErrorIncludesCode` |
| 130 | MLX 文案与格式化 | 无效模型 ID 带上 ID | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `invalidModelIDIncludesID` |
| 131 | MLX 文案与格式化 | 没有可下载文件时有明确文案 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `noFilesMessage` |
| 132 | MLX 旧版下载限速导入 | 有旧值且插件存储为空时导入限速 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `importsLegacyValueIntoEmptyStore` |
| 133 | MLX 旧版下载限速导入 | 插件存储已有 settings.plist 时不覆盖用户新值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `keepsExistingPluginStoreValue` |
| 134 | MLX 旧版下载限速导入 | 没有旧值时不写入插件存储 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `writesNothingWithoutLegacyValue` |
| 135 | MLX 旧版下载限速导入 | 旧值为零或负值时按不限速处理，不导入 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `ignoresNonPositiveLegacyValue` |
| 136 | MLX 旧版下载限速导入 | domain 不存在时不导入 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `ignoresMissingDomain` |
| 137 | MLX 旧版下载限速导入 | 旧值在 UserDefaults 中保留，便于回退 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `legacyValueIsKeptForRollback` |
| 138 | MLX 插件本地存储 | 未设置时限速为空 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `unsetLimitIsNil` |
| 139 | MLX 插件本地存储 | 写入的限速可以读回 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `limitRoundTrips` |
| 140 | MLX 插件本地存储 | 限速跨实例持久化 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `limitPersistsAcrossInstances` |
| 141 | MLX 插件本地存储 | 零与负值按不限速处理并清除旧值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nonPositiveLimitClearsValue` |
| 142 | MLX 插件本地存储 | 传 nil 清除限速 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nilClearsLimit` |
| 143 | MLX 插件本地存储 | 清除后不会残留旧值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `clearedValueDoesNotResurface` |
| 144 | MLX 插件本地存储 | 损坏的设置文件回退为空而不是崩溃 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `corruptedFileFallsBackToEmpty` |
| 145 | MLX 插件本地存储 | 损坏的设置文件可以被重新写入覆盖 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `corruptedFileCanBeOverwritten` |
| 146 | MLX 插件本地存储 | 并发写入后读到的是合法值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `concurrentWritesKeepFileValid` |
| 147 | PluginLLMProviderMLX | 注册 5.16.0 的本地 MLX 供应商 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `registersAllLocalProviders` |
| 148 | PluginLLMProviderMLX | 模型元数据携带最低内存与磁盘体积 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelMetadataIncludesMemoryAndDisk` |
| 149 | PluginLLMProviderMLX | 启动时把存储目录注入模型根目录与运行时目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `bootInjectsStorageDirectory` |
| 150 | MLX 运行时目录 | 注入目录后 rootDirectory 返回该目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelPathsUseInjectedDirectory` |
| 151 | MLX 运行时目录 | 未注入目录时守卫拒绝回退到真实数据目录 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `modelPathsRefuseWithoutInjectedDirectory` |
| 152 | MLX 运行时目录 | 注入目录后 settingsDirectory 返回该目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `providerRuntimeUseInjectedDirectory` |
| 153 | MLX 运行时目录 | 重置后清空注入目录，不再回退到真实数据目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `providerRuntimeResetClearsInjectedDirectory` |
| 154 | MLX 工具 Schema 的数值 0/1 | JSON 数字 0 保持为数值而不是 false | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zeroStaysNumeric` |
| 155 | MLX 工具 Schema 的数值 0/1 | JSON 数字 1 保持为数值而不是 true | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `oneStaysNumeric` |
| 156 | MLX 工具 Schema 的数值 0/1 | JSON 布尔值仍然是布尔值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `booleansStayBoolean` |
| 157 | MLX 工具 Schema 的数值 0/1 | Schema 里的 minimum/default 为 0 时保持数值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `schemaNumbersStayNumeric` |
| 158 | MLX 工具 Schema 的数值 0/1 | 数组里的 0/1 也保持数值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `arrayNumbersStayNumeric` |
| 159 | MLX 工具 Schema 的 JSON 空值 | 顶层 NSNull 转换为空值而不是字符串 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `topLevelNullBecomesNil` |
| 160 | MLX 工具 Schema 的 JSON 空值 | enum 里的 null 保持为空值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nullInEnumStaysNil` |
| 161 | MLX 工具 Schema 的 JSON 空值 | 嵌套字典里的 null 保持为空值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nestedNullStaysNil` |
| 162 | MLX 工具 Schema 的 JSON 空值 | 普通值不受影响 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `regularValuesUnchanged` |
| 163 | MLX 工具 Schema 的 JSON 空值 | NSNumber 保留为数值 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `nsNumberStaysNumeric` |
| 164 | MLX 工具 Schema 的 JSON 空值 | JSON null 绝不变成字符串 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `nullNeverBecomesString` |
| 165 | MLX 会话续接判定 | 历史前缀一致时只追加新增消息 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `appendsOnlyNewMessages` |
| 166 | MLX 会话续接判定 | 工具调用参数相同即视为同一轮输出，id 不参与比较 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolCallIdentityIgnoresIDs` |
| 167 | MLX 会话续接判定 | 历史前缀被编辑后必须重建 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `prefixMismatchRebuilds` |
| 168 | MLX 会话续接判定 | 上一轮 assistant 被编辑或重新生成后必须重建 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `assistantMismatchRebuilds` |
| 169 | MLX 会话续接判定 | 模型或工具集变化后必须重建 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `identityChangeRebuilds` |
| 170 | MLX 会话续接判定 | 没有新增消息时（重新生成）必须重建 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `nothingNewRebuilds` |
| 171 | MLX 会话续接判定 | 历史短于已消费内容时重建 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `shorterHistoryRebuilds` |
| 172 | MLX 会话图片临时文件 | 文件名以全局下标为基准，多轮追加时同一张图复用同一文件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `fileNamesFollowGlobalIndex` |
| 173 | MLX 会话图片临时文件 | 同一张图在后续轮次仍指向首次写入的文件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `repeatedTurnReusesSameFile` |
| 174 | MLX 会话图片临时文件 | 已写过的文件不重复写入 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `alreadyWrittenFileIsNotRewritten` |
| 175 | MLX 会话图片临时文件 | 扩展名跟随 mimeType，未知类型按 jpg 落盘 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `extensionFollowsMimeType` |
| 176 | MLX 会话图片临时文件 | 只有 user 消息产生条目，键为切片内下标 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `onlyUserMessagesProduceEntries` |
| 177 | MLX 会话图片临时文件 | 没有图片的消息不产生条目 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `messagesWithoutImagesProduceNoEntries` |
| 178 | MLX 会话图片临时文件 | 每个 store 使用独立目录，remove 后目录消失 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `storesAreIsolatedAndRemovable` |
| 179 | MLX tokenizer 的本地加载 | 本地模型目录能直接加载出 tokenizer | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `localDirectoryLoadsTokenizer` |
| 180 | MLX tokenizer 的本地加载 | 本地目录缺少 tokenizer.json 时给出配置缺失错误 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `missingTokenizerFileReportsConfigurationMissing` |
| 181 | MLX VLM factory 的链接 | MLXVLM 的 trampoline factory 在运行时可被发现 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `vlmTrampolineFactoryIsDiscoverable` |
| 182 | MLX VLM factory 的链接 | factory 注册表非空（LLM factory 至少可用） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `factoryRegistryIsNotEmpty` |
| 183 | MLX 阶段文案 | 阶段文案随包资源发布，中文译文可解析 | — | 从包 bundle 取 zh-Hans 并解析两个词条 | 译文与目录一致 | P1 | ✅ 已覆盖 | `phaseTextShipsChineseTranslationsInPackageBundle` |
| 184 | MLX 阶段文案 | 两个阶段词条都能解析出非空文案 | — | 解析两个词条 | 文案非空 | P2 | ✅ 已覆盖 | `phaseTextResolvesEveryShippedKey` |

> 说明：全部 **184 条用例**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。
>
> 变异验证（#1125）：
> - **M1**：把 `publishProgress` 末尾改回 `refreshDownloadState()`（作废缓存）→ `progressEventsDoNotRescan` 变红（`counter.callCount == baseline` 失败，200 次进度各触发一次扫描）；恢复 `publishDownloadState()` 后转绿。

## 覆盖率统计

- P0: 已覆盖 28 / 28
- P1: 已覆盖 148 / 148
- P2: 已覆盖 8 / 8
- **合计: 184 / 184**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、拒绝、失败、回归、守卫等失效类信号的用例（28 条）
- **P1**: 其余功能性用例（147 条）
- **P2**: 稳定常量、占位、文案、空集合、默认排序等边界用例（7 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 182 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginLLMProviderMLX
swift test
```

## 已知覆盖缺口

以下实现尚无直接用例，补齐前需要先解决各自的隔离前提：

- `MLXRuntime` 的真实生成路径（加载模型、流式消费）：依赖 `MLXRuntime.shared` 与真实权重，需要先支持注入运行时替身。
- `MLXProviderPlugin.migrateData` 的旧目录合并分支：会读本机 Application Support 下的旧目录，测试需先提供可注入的源目录。

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
