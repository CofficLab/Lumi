# TestPlan — PluginSubagent

## 包概述

PluginSubagent 的实现包：子代理委托（#1313）的隐藏子会话管道、`run_subagent` 工具、工具栏活动指示器与委托时间线卡片；子代理名字与树内寻址身份（#1328 Task 1）、派生注册表（#1328 Task 2）、面向模型的树清单工具 `list_subagents`（#1328 Task 3）、树内同伴消息工具 `send_subagent_message`（#1328 Task 4）及其 followup 投递协调器 `SubagentInboxCoordinator`（#1328 Task 5）。当前测试覆盖 82 条用例。

平台: macOS 14+, iOS 17+
测试文件: 10 个，用例总数: 82

核心组件（源码目录）:
- `SubagentConversationBridge.swift`
- `RunSubagentTool.swift`
- `SubagentIdentity.swift`
- `SubagentRegistry.swift`
- `ListSubagentsTool.swift`
- `SendSubagentMessageTool.swift`
- `SubagentInboxCoordinator.swift`
- `SubagentPlugin.swift`
- `SubagentActivityViewModel.swift`
- `Models/SubagentTimeline.swift`
- `Renderers/SubagentCardRenderer.swift`
- `Views/SubagentCardView.swift`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `SubagentConversationError`
- `SubagentConversationBridge`
- `SubagentNameError`
- `SubagentNamePolicy`
- `SubagentNameAllocator`
- `RunSubagentTool`
- `SubagentRegistryError`
- `SubagentRegistry`
- `ListSubagentsTool`
- `SendSubagentMessageTool`
- `AgentMessageProvenance`
- `SubagentInboxCoordinator`
- `SubagentPlugin`
- `SubagentActivityViewModel`
- `SubagentTimeline`
- `SubagentCardRenderer`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **SubagentChildConversation**（7 条）：由 `childIsHiddenFromListAndKeepsSelection`、`childInheritsParentProjectModelAndAutomation`、`unboundParentDoesNotBindChildToCurrentProject` 等用例锁定。子会话以 `parentConversationID` 标记归属：不进入会话列表缓存、不改变选中、不发 `.created`；继承父会话的项目绑定（含「明确不绑定」，不得回退当前项目）、模型与自动化等级；消息与父会话完全隔离；删除父会话时连带取消回合、清消息、删工具记录、删库行。
- **SubagentActivityViewModel**（16 条）：由 `onlySubagentJobsCountTowardBadge`、`staleEventsAfterConversationSwitchAreDropped`、`tickingFollowsActiveJobsAndSilentDurationAdvances`、`attentionGroupingSplitsJobs`、`indicatorTonePrioritizesFailure` 等用例锁定。只有当前选中会话的 `run_subagent` Job 计入徽标；其他会话与切换后的晚到事件不得写回状态；运行中驱动计时、全部终态后停止（ToolActivity #960 同款回归）。注意力分组把等待用户排最前、失败类紧随；子会话派生信息（名字、当前工具、已完成工具数、待投递数）分别取自委托卡片载荷、子会话 Job 与投递协调器。胶囊色调按失败（红）> 等待用户（橙）> 运行中（强调色）> 空闲；弹层按需要处理、运行中、已结束排序，行标题优先树内名字。
- **SubagentTimeline**（6 条）：由 `payloadRoundTrip`、`corruptedPayloadDecodesToNil`、`messageShape`、`payloadCarriesName`、`legacyPayloadDecodesWithoutName`、`childNamesScansCards` 锁定。卡片载荷除标识（label、父/子会话 ID、jobID）外还持久化树内名字（#1328），旧载荷缺 `name` 时解码为 nil；`childNames(in:)` 只从卡片消息收集名字，非卡片消息与无名字旧载荷被跳过；损坏载荷解码为 nil 走回退视图；卡片消息被 `isTimelineEvent` 排除出 LLM 上下文。
- **SubagentIdentity**（9 条）：由 `validNames`、`invalidNames`、`defaultNaming`、`duplicatesRejected`、`concurrentDefaultsGetDistinctNames` 等用例锁定。名字 3-32 位、小写字母开头、仅小写字母/数字/连字符，`lead` 为根保留名；默认名从 `agent-1` 起跳过已占用序号；分配器内存占用挡住同回合并发默认名撞车，名字空间按父会话隔离，显式重名（内存或已持久化）与非法名被拒绝，释放后可复用。
- **RunSubagentName**（6 条）：由 `explicitNamePersistsInCard`、`duplicateNameRejected`、`duplicateRejectedAfterRelaunch`、`concurrentDelegationsGetDistinctNames` 等用例锁定。`run_subagent` 的 `name` 参数在生产存储链路上生效：名字写进卡片载荷；同会话重名（含新工具实例只靠持久化载荷识别）抛 `ToolExecutionError`；缺省名按派发顺序分配 `agent-N`；非法名不创建子会话。
- **SubagentRegistry**（9 条）：由 `membersDerivedFromJobsAndPayloads`、`leadResolvesToTreeRoot`、`deletedChildIsNotAddressable`、`foreignTreeMembersAreNotVisible` 等用例锁定。树沿 `parentConversationID` 上溯，`lead` 恒指向根；成员必须同时有带名字的卡片载荷、配对的 `run_subagent` Job 与仍挂在根下的子会话；别的树、已删除子会话、缺名旧卡片、悬空载荷都不可寻址；同树重名解析报歧义；注册表无缓存，重建结果一致。
- **ListSubagents**（8 条）：由 `listsMembersWithLiveFields`、`availabilityFollowsJobLifecycle`、`otherTreesAreNotListed`、`unavailableConversationThrows` 等用例锁定。`list_subagents` 把注册表派生的树渲染成面向模型的紧凑表：每行含名字、Job 状态、耗时、可用方式与任务标签；非终态标 `contactable`、终态标 `resumable`；耗时从 `startedAt`（未开始取 `createdAt`）算到 `completedAt`（运行中算到当前时刻，终态缺 `completedAt` 退回 `updatedAt`）；只列当前树，别树成员不可见；空树返回空结果文案；上下文会话不存在时抛 `ToolExecutionError`。
- **SendSubagentMessage**（12 条）：由 `queuesMessageIntoChildConversation`、`childCanMessageSiblingAndLead`、`foreignTreeTargetRejected`、`childToolTableAllowsMessagingAndExcludesDelegation`、`followupModeStartsTurnForIdleChild`、`queueModeNeverStartsTurn` 等用例锁定。目标按名字限定在当前树内（父→子、子→兄弟、子→`lead`）；消息以 `role == .user` 立即写入目标会话，正文带「来自同伴、非用户」的包装，`metadata` 键 `lumi.agentMessage.senderName` 与 `lumi.agentMessage.senderConversationID` 记录来源；`mode` 缺省为 `queue`（只排队、不启动回合），`followup` 额外把递交交给投递协调器；工具只返回受理回执（消息 ID）、不返回回复；未知/跨树/已删除/自身目标、空参数、未知 mode 与缺协调器的 followup 抛 `ToolExecutionError`；工具声明只读并发能力，子会话只读过滤放行消息工具而 `run_subagent` 仍被排除。
- **SubagentInboxCoordinator**（7 条）：由 `followupToIdleChildStartsTurn`、`followupToRunningChildWaitsForTurnEnd`、`duplicateDeliveryGuard`、`idleNonSuppressedTargetDefersToAutoReply` 等用例锁定。空闲且被自动回复抑制的子会话收到 followup 立即显式起回合；目标忙时排队，等 completed/failed/cancelled 终态后只起一次（挂起不是终态，不排空）；空闲且未抑制的用户可见会话交给既有消息观察者唤醒，协调器不重复起回合；重复终态事件与重复排队的同一消息 ID 只投递一次；`stop()` 撤回观察者并丢弃队列。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | SubagentChildConversation | 子会话不进入列表、不改变选中、不发 created 事件 | 真实 ConversationStore + ConversationManager，已创建根会话 | 经桥接创建子会话 | 列表只含根会话；选中不变；无 `.created(child)`；库行 parentConversationID 指向根 | P0 | ✅ 已覆盖 | `childIsHiddenFromListAndKeepsSelection` |
| 2 | SubagentChildConversation | 子会话继承父会话的项目、模型与自动化等级 | 根会话绑定项目与模型，全局自动化为 chat，根会话覆盖为 autonomous | 经桥接创建子会话 | 子会话 projectPath/modelID 与根一致；automationLevel(for: child) 为 autonomous | P1 | ✅ 已覆盖 | `childInheritsParentProjectModelAndAutomation` |
| 3 | SubagentChildConversation | 父会话明确不绑定项目时，子会话不回退到当前项目 | 当前项目存在，根会话以 binding=.none 创建 | 经桥接创建子会话 | 子会话 projectPath 为 nil | P0 | ✅ 已覆盖 | `unboundParentDoesNotBindChildToCurrentProject` |
| 4 | SubagentChildConversation | 子会话消息不进入父会话历史，父会话消息不进入子会话历史 | 父子会话各插入消息 | 分别读取 messagesForLLM | 两侧历史只含各自消息 | P0 | ✅ 已覆盖 | `childMessagesStayOutOfParentHistory` |
| 5 | SubagentChildConversation | 删除父会话连带删除子会话库行并清空子会话消息 | 子会话已有消息 | deleteConversation(父) 后等待异步清理 | 父子库行均消失；子会话消息为空 | P0 | ✅ 已覆盖 | `deletingParentCascadesChildRowAndMessages` |
| 6 | SubagentChildConversation | 删除父会话连带取消子会话回合并删除其工具调用记录 | 注入 AgentLoop/ToolManager 替身 | deleteConversation(父) 后等待异步清理 | 替身收到父与子的 cancelTurn/deleteToolCalls | P0 | ✅ 已覆盖 | `deletingParentCancelsChildTurnAndClearsToolCalls` |
| 7 | SubagentChildConversation | 父会话不存在时抛出 parentConversationNotFound | 空会话管理器 | 用不存在的父 ID 创建子会话 | 抛出 SubagentConversationError.parentConversationNotFound | P1 | ✅ 已覆盖 | `missingParentThrows` |
| 8 | SubagentActivityViewModel | run_subagent 计入徽标，其他工具不计入 | 选中会话存在，注入 Job 事件替身 | 发送两个 run_subagent 与一个 read_file 的 started 事件 | activeCount 为 2，只含两个子代理 Job | P1 | ✅ 已覆盖 | `onlySubagentJobsCountTowardBadge` |
| 9 | SubagentActivityViewModel | Job 进入终态后退出运行中并进入已结束列表 | 子代理 Job 运行中 | 发送 completed 事件 | activeCount 归零；已结束列表含该 Job；不判为失败 | P1 | ✅ 已覆盖 | `terminalJobsLeaveActiveAndEnterFinished` |
| 10 | SubagentActivityViewModel | 执行抛异常与结构化错误结果都视为失败 | 注入 failed 事件与 isError 的 completed 结果 | 查询 isFailed | 两种形态均判为失败 | P0 | ✅ 已覆盖 | `failureShapesAreRecognized` |
| 11 | SubagentActivityViewModel | 其他会话的子代理事件不得写入当前会话状态 | 选中会话 A | 发送会话 B 的 started 事件 | jobs 为空，指示器不显示外部委托 | P0 | ✅ 已覆盖 | `eventsFromOtherConversationsAreIgnored` |
| 12 | SubagentActivityViewModel | 切换会话后旧会话晚到事件被丢弃，列表重读为新会话 | 旧会话有运行中子代理 | 切换到新会话后发送旧 Job 的 progress 事件 | 切换后列表清空；晚到事件不得写回新会话状态 | P0 | ✅ 已覆盖 | `staleEventsAfterConversationSwitchAreDropped` |
| 13 | SubagentActivityViewModel | 恢复批量快照补进列表 | 工具管理器持有已完成的 Job 快照 | 发送 restored 事件 | 已结束列表含恢复的 Job | P1 | ✅ 已覆盖 | `restoredEventRefreshesSnapshot` |
| 14 | SubagentActivityViewModel | 标签取 description 参数，缺失或空白回退默认文案 | 三个 Job 分别带有/空白/缺失 description | 查询 label(for:) | 有值取 description；空白与缺失回退本地化默认文案 | P2 | ✅ 已覆盖 | `labelFallsBackWhenDescriptionMissing` |
| 15 | SubagentActivityViewModel | 运行中必须驱动计时刷新，全部终态后停止；静默期耗时随时间增长 | 注入可控时钟 | started 后推进时钟并 tick，再 completed 后继续推进 | 运行中 isTicking 且耗时增长；终态后停止计时、耗时固定 | P0 | ✅ 已覆盖 | `tickingFollowsActiveJobsAndSilentDurationAdvances` |
| 16 | SubagentTimeline | 卡片载荷可编码进 metadata 并原样解码 | 构造含 label、父/子会话 ID、jobID 的载荷 | metadata 编码后解码 | 解码载荷与原始载荷相等 | P1 | ✅ 已覆盖 | `payloadRoundTrip` |
| 17 | SubagentTimeline | 损坏或缺失的载荷解码为 nil 而不崩溃 | metadata 为空或非法 JSON | decodePayload | 返回 nil，渲染走回退视图 | P0 | ✅ 已覆盖 | `corruptedPayloadDecodesToNil` |
| 18 | SubagentTimeline | 时间线卡片消息携带系统角色、渲染标识与载荷 | 构造载荷 | 生成卡片消息 | role 为 system；renderKind/preferredRendererID 指向子代理渲染器；isTimelineEvent 为真；正文含 label | P1 | ✅ 已覆盖 | `messageShape` |
| 19 | SubagentIdentity | 合法名字：小写字母开头、字母/数字/连字符、3-32 位 | 6 个合法样例（含 32 位边界） | isValid | 全部为真 | P1 | ✅ 已覆盖 | `validNames` |
| 20 | SubagentIdentity | 非法名字：长度、大小写、字符集与根保留名 | 过短/过长/大写/下划线/数字开头/连字符开头/点号/lead/带空白 | isValid | 全部为假 | P1 | ✅ 已覆盖 | `invalidNames` |
| 21 | SubagentIdentity | 默认名从 agent-1 起，跳过已占用的序号 | 空集、占 1、占 2、占 1/2/4 | defaultName | 依次得 agent-1、agent-2、agent-1、agent-3 | P1 | ✅ 已覆盖 | `defaultNaming` |
| 22 | SubagentIdentity | 同一父会话的连续默认分配互不相同 | 同一分配器、同一父会话 | 连续两次缺省分配 | 得 agent-1 与 agent-2 | P0 | ✅ 已覆盖 | `concurrentDefaultsGetDistinctNames` |
| 23 | SubagentIdentity | 不同父会话的名字空间互不影响 | 分配器，两个父会话 | 两个父会话各分配 explorer | 同名均被接受 | P1 | ✅ 已覆盖 | `nameSpacesArePerParent` |
| 24 | SubagentIdentity | 显式重名（内存占用或已持久化载荷）被拒绝 | 已占用 explorer；持久化集合含 researcher | 再分配同名 | 抛 duplicate | P0 | ✅ 已覆盖 | `duplicatesRejected` |
| 25 | SubagentIdentity | 非法显式名字被拒绝 | 请求名 Agent | 分配 | 抛 invalid("Agent") | P1 | ✅ 已覆盖 | `invalidRequestedRejected` |
| 26 | SubagentIdentity | 显式名字去首尾空白后再校验与占用 | 请求名两侧带空格 | 分配 | 返回 explorer | P2 | ✅ 已覆盖 | `requestedNameIsTrimmed` |
| 27 | SubagentIdentity | 释放占用后可重新分配同名 | 已占用 explorer | release 后重新分配 | 返回 explorer | P2 | ✅ 已覆盖 | `releaseFreesName` |
| 28 | SubagentTimeline | 名字随卡片载荷编码与解码往返 | 载荷含 name=explorer | metadata 编码后解码 | 解码载荷与原始相等，name 为 explorer | P1 | ✅ 已覆盖 | `payloadCarriesName` |
| 29 | SubagentTimeline | 旧卡片载荷（无 name 字段）重启解码为 nil | 手写旧格式 JSON | decodePayload | 载荷可解码且 name 为 nil | P1 | ✅ 已覆盖 | `legacyPayloadDecodesWithoutName` |
| 30 | SubagentTimeline | 从父会话消息收集已落箱子代理名字，忽略非卡片消息与无名字旧载荷 | 两张有名卡片、一张旧卡片、一条普通消息 | childNames | 只返回两个名字 | P1 | ✅ 已覆盖 | `childNamesScansCards` |
| 31 | RunSubagentName | 显式名字随委托卡片载荷持久化 | 真实会话存储 + 真实消息管理器 | 执行 name=explorer 的委托 | 载荷 name 为 explorer，label 保留；结论正常返回 | P1 | ✅ 已覆盖 | `explicitNamePersistsInCard` |
| 32 | RunSubagentName | 同一父会话内重名被拒绝，抛出 ToolExecutionError | 已成功派发 explorer | 再次派发 explorer | 抛 executionFailed，理由含 already exists；只有一张卡片 | P0 | ✅ 已覆盖 | `duplicateNameRejected` |
| 33 | RunSubagentName | 重启后的新工具实例仍按持久化载荷拒绝重名 | 新工具实例（内存占用为空） | 派发同名 explorer | 抛 executionFailed，理由含 already exists | P0 | ✅ 已覆盖 | `duplicateRejectedAfterRelaunch` |
| 34 | RunSubagentName | 缺省名字按 agent-N 递增分配并写入载荷 | 同一工具连续两次缺省派发 | 读取卡片载荷 | 名字依次为 agent-1、agent-2 | P1 | ✅ 已覆盖 | `defaultNamesIncrement` |
| 35 | RunSubagentName | 同一回合并发的缺省委托拿到互不相同的默认名 | 同一工具并发两次缺省派发 | 读取卡片载荷 | 名字集合为 agent-1/agent-2 | P0 | ✅ 已覆盖 | `concurrentDelegationsGetDistinctNames` |
| 36 | RunSubagentName | 非法名字被拒绝且不创建子会话 | 请求名 Agent | 派发 | 抛 executionFailed，理由含 Invalid subagent name；无卡片、无子会话 | P1 | ✅ 已覆盖 | `invalidNameRejected` |
| 37 | SubagentRegistry | 从 Job 与载荷派生成员：名字、子会话、Job、标签、状态 | 根会话下两条完整委托 | members(inTreeOf:) | 两个成员，字段与 Job/载荷一致 | P1 | ✅ 已覆盖 | `membersDerivedFromJobsAndPayloads` |
| 38 | SubagentRegistry | lead 恒指向树的根，从根或任一子会话解析结果一致 | 根 + 一个子会话 | 分别从根与子会话解析 lead | 均返回 .lead(根) | P1 | ✅ 已覆盖 | `leadResolvesToTreeRoot` |
| 39 | SubagentRegistry | 同一棵树内从任意成员出发都能按名字解析到成员 | 根 + 两个子会话 | 从根与两个子会话解析 explorer | 均解析到同一成员 | P1 | ✅ 已覆盖 | `nameResolvesWithinTreeFromAnyMember` |
| 40 | SubagentRegistry | 其他树的成员不能按名字解析进本树 | 两棵独立树各有一个成员 | 在本树解析另一棵树的名字 | 抛 unknownName；members 只含本树成员 | P0 | ✅ 已覆盖 | `foreignTreeMembersAreNotVisible` |
| 41 | SubagentRegistry | 已删除的子会话不再是可寻址成员 | 子会话已删除并等待库行消失 | members 与 resolve | 成员为空；解析抛 unknownName | P0 | ✅ 已覆盖 | `deletedChildIsNotAddressable` |
| 42 | SubagentRegistry | 缺名旧卡片、缺 Job 的悬空载荷、缺载荷的 Job 都不是可寻址成员 | 混合三种残缺条目与一条完整条目 | members(inTreeOf:) | 只返回完整条目 | P1 | ✅ 已覆盖 | `legacyAndUnpairedEntriesAreSkipped` |
| 43 | SubagentRegistry | 同树内重名（脏数据）解析时报歧义 | 两条同名字的有效委托 | members 与 resolve | 成员为 2；解析抛 ambiguousName | P1 | ✅ 已覆盖 | `ambiguousDuplicateNamesAreRejected` |
| 44 | SubagentRegistry | 不存在的会话上溯时报 conversationNotFound | 随机 UUID | treeRoot(for:) | 抛 conversationNotFound | P1 | ✅ 已覆盖 | `missingConversationIsRejected` |
| 45 | SubagentRegistry | 注册表不持有缓存，重启后从同一份持久化数据重建 | 同一存储上先后两个注册表实例 | 分别解析同一名字 | 两次结果一致 | P1 | ✅ 已覆盖 | `rebuiltRegistryUsesOnlyDurableData` |

| 46 | ListSubagents | 列出树内每个子代理的名字、状态、耗时、可用方式与任务标签 | 根下 running 与 completed 两条委托，注入固定时间源 | executeResult | 两行齐全；running 行含 2m 14s 与 contactable；completed 行含 1m 06s 与 resumable；标签保留 | P1 | ✅ 已覆盖 | `listsMembersWithLiveFields` |
| 47 | ListSubagents | 可用方式跟随 Job 生命周期 | 根下 queued/waitingForUser/failed/cancelled/timedOut 五个成员 | executeResult | 非终态标 contactable，终态标 resumable | P1 | ✅ 已覆盖 | `availabilityFollowsJobLifecycle` |
| 48 | ListSubagents | 空树返回空结果文案并指向 run_subagent | 无子代理的根会话 | executeResult | 正文以 No subagents 开头并含 run_subagent | P2 | ✅ 已覆盖 | `emptyTreeReturnsNoSubagentsMessage` |
| 49 | ListSubagents | 从任一子会话调用都列出整棵树 | 根会话 + 一个子会话 | 以子会话为上下文 executeResult | 表头 root: lead，含 explorer 行 | P1 | ✅ 已覆盖 | `listsWholeTreeFromChildConversation` |
| 50 | ListSubagents | 其他树的成员不出现在本树清单 | 两棵独立树各有一个成员 | 在 A 树 executeResult | 只有 alpha 行，不含 bravo | P0 | ✅ 已覆盖 | `otherTreesAreNotListed` |
| 51 | ListSubagents | 上下文会话不存在时抛 ToolExecutionError | 随机 UUID 会话 | executeResult | 抛 executionFailed，理由含 no longer available | P1 | ✅ 已覆盖 | `unavailableConversationThrows` |
| 52 | ListSubagents | 尚未开始的队列成员从创建时间起计时 | queued 成员无 startedAt，时间源为创建后 30s | executeResult | 行含 queued、30s 与 contactable | P2 | ✅ 已覆盖 | `queuedMemberElapsedCountsFromCreation` |
| 53 | ListSubagents | 工具声明的名字、只读能力与 schema 形状 | 真实会话存储与工具管理器替身 | 读取 name/executionCapability/schema/description | name 为 list_subagents、parallelReadOnly、schema type 为 object，描述含 lead/contactable/resumable | P2 | ✅ 已覆盖 | `toolShape` |

| 54 | SendSubagentMessage | 消息以用户角色与来源元数据队列进子会话并返回受理回执 | 根下 running 子代理 explorer | 向 explorer 发送消息 | 子会话新增 1 条 user 消息，包装含 not from your user，metadata 记 lead 与根会话 ID；回执含消息 ID；无助手消息 | P0 | ✅ 已覆盖 | `queuesMessageIntoChildConversation` |
| 55 | SendSubagentMessage | 子代理可给兄弟与 lead 发消息，来源标为发送者 | 根下 explorer 与 writer | 从 explorer 分别发给 writer 与 lead | 两条消息的 senderName 均为 explorer，各自落在目标会话 | P0 | ✅ 已覆盖 | `childCanMessageSiblingAndLead` |
| 56 | SendSubagentMessage | 未知名字抛 ToolExecutionError 且不写入任何会话 | 根下 explorer | 发给 ghost | 抛 executionFailed，理由含 No subagent named；无消息写入 | P1 | ✅ 已覆盖 | `unknownTargetThrows` |
| 57 | SendSubagentMessage | 其他树的成员不能被寻址 | 两棵独立树各有一个成员 | A 树发给 bravo | 抛 executionFailed；bravo 会话无消息 | P0 | ✅ 已覆盖 | `foreignTreeTargetRejected` |
| 58 | SendSubagentMessage | 已删除的子会话不是可投递目标 | 删除子会话并等待库行消失 | 发给 explorer | 抛 executionFailed，理由含 No subagent named | P1 | ✅ 已覆盖 | `deletedTargetIsRejected` |
| 59 | SendSubagentMessage | 把消息发给自己被拒绝 | 根会话与子会话 | 根发 lead、子发自身名字 | 均抛 executionFailed，理由含 itself | P1 | ✅ 已覆盖 | `selfTargetRejected` |
| 60 | SendSubagentMessage | 空 to 或空 message 被拒绝 | 根下 explorer | 发送空白参数 | 抛 executionFailed，理由含 Missing or empty；无消息写入 | P2 | ✅ 已覆盖 | `missingArgumentsRejected` |
| 61 | SendSubagentMessage | 子会话工具表放行消息工具，仍排除委托与副作用工具 | 四个工具：委托替身、消息工具、只读工具、副作用工具 | SubagentToolPolicy.childTools | 消息工具与只读保留；run_subagent 与副作用被排除 | P0 | ✅ 已覆盖 | `childToolTableAllowsMessagingAndExcludesDelegation` |

| 62 | SubagentInboxCoordinator | 空闲且被抑制的子会话收到 followup 立即起回合 | 子会话抑制自动回复、无运行回合 | scheduleFollowup | 协调器显式 runTurn 一次；队列清空 | P0 | ✅ 已覆盖 | `followupToIdleChildStartsTurn` |
| 63 | SubagentInboxCoordinator | 目标回合运行中时 followup 排队，终态后才起新回合 | 子会话运行中 | scheduleFollowup 后发送 completed 事件 | 期间不启动；终态后 runTurn 一次，队列清空 | P0 | ✅ 已覆盖 | `followupToRunningChildWaitsForTurnEnd` |
| 64 | SubagentInboxCoordinator | 重复终态事件与重复排队的同一消息只投递一次 | 子会话运行中，同一消息 ID 排两次 | 发送首终态后追加 cancelled 与 completed 事件 | 队列只留一条；全程 runTurn 仅一次 | P0 | ✅ 已覆盖 | `duplicateDeliveryGuard` |
| 65 | SubagentInboxCoordinator | 忙碌的父会话在回合结束后排空 followup | 父会话未抑制、运行中 | scheduleFollowup 后发送 completed 事件 | 期间排队不启动；终态后 runTurn 一次 | P1 | ✅ 已覆盖 | `busyParentQueuesAndDrains` |
| 66 | SubagentInboxCoordinator | 空闲且未抑制的目标交给既有自动回复，不重复起回合 | 父会话空闲、未抑制 | scheduleFollowup | 协调器不调用 runTurn，队列为空 | P1 | ✅ 已覆盖 | `idleNonSuppressedTargetDefersToAutoReply` |
| 67 | SubagentInboxCoordinator | 被取消的回合结束后仍投递一次，之后不再重复 | 子会话运行中 | 发送 cancelled 终态后再发 completed | 首次终态后 runTurn 一次；后续事件不重复 | P1 | ✅ 已覆盖 | `cancelledTurnDrainsPendingOnce` |
| 68 | SubagentInboxCoordinator | stop 后撤回观察者并丢弃排队消息 | 子会话运行中且有排队消息 | stop 后发送 completed 事件 | 队列清空；不再启动回合 | P2 | ✅ 已覆盖 | `stopDropsQueueAndObserver` |
| 69 | SendSubagentMessage | followup 模式给空闲子会话起回合并返回 followup 回执 | 根下 completed 子代理，抑制自动回复，注入协调器与 AgentLoop 替身 | mode=followup 发送 | 回执含 Followup mode；替身收到一次 runTurn；消息写入子会话 | P0 | ✅ 已覆盖 | `followupModeStartsTurnForIdleChild` |
| 70 | SendSubagentMessage | 缺省 queue 模式永不启动回合 | 同上但不传 mode | 发送消息 | 回执含 Queue mode；无 runTurn；消息照常写入 | P0 | ✅ 已覆盖 | `queueModeNeverStartsTurn` |
| 71 | SendSubagentMessage | followup 缺少协调器时抛错且不写入目标会话 | 未注入协调器 | mode=followup 发送 | 抛 executionFailed，理由含 coordinator；子会话无消息 | P1 | ✅ 已覆盖 | `followupWithoutCoordinatorThrows` |
| 72 | SendSubagentMessage | 未知 mode 被拒绝 | 注入协调器 | mode=later 发送 | 抛 executionFailed，理由含 mode 与 "later"；子会话无消息 | P2 | ✅ 已覆盖 | `invalidModeRejected` |
| 73 | SubagentActivityViewModel | 注意力分组：等待用户与失败优先，运行与已结束分开 | 六个 Job：等待用户、failed、isError 的 completed、running、cancelled、completed | 查询 attentionSubagents / runningSubagents / recentlyFinishedSubagents | 等待用户即使创建更晚也排最前；失败类紧随；运行与正常结束分列 | P0 | ✅ 已覆盖 | `attentionGroupingSplitsJobs` |
| 74 | SubagentActivityViewModel | 当前工具与已完成工具数来自子会话 Job | 父会话委托卡片指向子会话；子会话有已完成 read_file 与运行中 grep | 查询 currentTool 与 completedToolCount | currentTool 为 grep；completedToolCount 为 1 | P0 | ✅ 已覆盖 | `currentToolAndCompletedCountComeFromChildJobs` |
| 75 | SubagentActivityViewModel | 待投递消息数来自投递协调器 | 真实协调器，子会话运行中且抑制自动回复；投递一条 followup | 查询 pendingMessageCount | 返回 1 | P1 | ✅ 已覆盖 | `pendingMessageCountReadsCoordinator` |
| 76 | SubagentActivityViewModel | 名字取自委托卡片载荷，旧卡片缺 name 时为 nil | 一张有名卡片、一张旧格式卡片 | 查询 name(for:) | 新卡片取载荷名字；旧卡片为 nil | P1 | ✅ 已覆盖 | `nameFollowsCardPayload` |
| 77 | SubagentActivityViewModel | 无卡片载荷时子会话派生信息安全为空 | 父会话只有普通消息与 Job | 查询 name/currentTool/completedToolCount/pendingMessageCount | 全部返回空值与 0，不崩溃 | P2 | ✅ 已覆盖 | `missingPayloadYieldsEmptyDerivedInfo` |
| 78 | SubagentActivityViewModel | 胶囊色调：失败优先于等待用户，等待用户优先于运行中 | 运行中 + 等待用户，再加一个 failed | 查询 indicatorTone | 先为 waiting（橙）；出现失败后为 failure（红） | P0 | ✅ 已覆盖 | `indicatorTonePrioritizesFailure` |
| 79 | SubagentActivityViewModel | 胶囊色调：有运行中为运行色，全部结束后为空闲色 | 无 Job → 运行中 → 完成 | 查询 indicatorTone | 依次为 idle、running、idle | P1 | ✅ 已覆盖 | `indicatorToneFollowsRunningAndIdle` |
| 80 | SubagentActivityViewModel | 行标题优先使用树内名字，回退到任务标签 | 一张有名卡片、一个无卡片 Job | 查询 rowTitle(for:) | 有名字取树内名字；无名字取 description 标签 | P1 | ✅ 已覆盖 | `rowTitlePrefersTreeName` |
| 81 | SubagentToolbarLocalization | 工具栏新增文案在全部语言下均可解析，不回退为英文 key | 3 个键 × 20 种语言 | pluginLocalization.string(locale:) | 非空；非英文语言不等于英文 key | P1 | ✅ 已覆盖 | `toolbarKeysResolveInAllLanguages` |
| 82 | SubagentToolbarLocalization | 工具栏新增文案在中文下返回中文文本 | 3 个键，zh-Hans | pluginLocalization.string(locale:) | 均含汉字 | P1 | ✅ 已覆盖 | `toolbarKeysLocalizeToChinese` |

> 说明：全部 **82 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。

## 覆盖率统计

- P0: 已覆盖 30 / 30
- P1: 已覆盖 42 / 42
- P2: 已覆盖 10 / 10
- **合计: 82 / 82**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得等失效类信号的用例（30 条）
- **P1**: 其余功能性用例（42 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（10 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 82 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginSubagent
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」