# TestPlan — PluginLLMProviderQoder

## 包概述

PluginLLMProviderQoder 把 Qoder 中国版 CLI（`qoderclicn`）包装成 Lumi 标准 LLM 供应商（`SuperLLMProvider` + `LLMStreamingProviding`），复用用户在 Qoder 中国站购买的订阅额度。默认是纯聊天供应商（体验与 DeepSeek 等一致），也可在设置页按「受控路线 A」开启只读或完整 Agent 工具档位。 ## 使用方式 1. 本机已安装 `qoderclicn`（官方安装命令：`curl -fsSL https://static.qoder.com.cn/qoder-cli-cn/install.sh | bash`）。注意中国版二进制名为 `qoderclicn` / `qodercn`，与国际版 `qodercli` 配置目录、域名和额度均不互通。 2. 在聊天界面模型选择器中选择 `Qoder` 下的模型后，聊天工具栏右侧（`ChatSectionProviding` 的 `.toolbarTrailing`）会出现「Qoder」胶囊按钮（带 PAT 状态圆点：绿已保存 / 橙未配置）。当前供应商不是 Qoder 时按钮自动隐藏，**不向 Lumi 系统设置页注入配置项**。 - 当前供应商判定：优先取 `ConversationManaging.providerID(for: selectedConversationID)`，会话未绑定时回退 `LLMManaging.selectedProviderID`；通过会话选择/模型变更观察与 `LLMManaging`

平台: macOS 14+, iOS 17+
测试文件: 1 个，用例总数: 27

核心组件（源码目录）:
- `Views/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `QoderCLILocator`
- `QoderCLIRunResult`
- `QoderParserHolder`
- `QoderProviderError`
- `QoderProviderPlugin`
- `QoderHistoryTurn`
- `QoderSettingsStore`
- `QoderStreamParser`
- `QoderToolMode`
- `QoderToolbarVisibility`
- `QoderConfigView`
- `QoderToolbarEntryView`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **QoderProvider**（27 条）：由 `parserStreamsWithoutDuplication`、`parserFallsBackToResultOrAssistantText`、`parserIgnoresNoise` 等用例锁定；改动该模块时优先跑对应测试文件。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | QoderProvider | 增量流式事件累加正文与思考且忽略全量 assistant 重复文本 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserStreamsWithoutDuplication` |
| 2 | QoderProvider | 未开启增量或只有全量 assistant 时仍能得到正文 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `parserFallsBackToResultOrAssistantText` |
| 3 | QoderProvider | 非 JSON 噪声行被安全忽略且纯文本响应不触发工具调用 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserIgnoresNoise` |
| 4 | QoderProvider | PAT 被服务端拒绝时报认证失败并提示重新生成 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserMapsRejectedPATToAuthError` |
| 5 | QoderProvider | result 标记 is_error 时抛上游失败而不是空成功 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserRejectsResultErrorPayload` |
| 6 | QoderProvider | 退出码 0 但缺 result 且无已收正文时仍抛 missingResult 并附带 stdout 尾部诊断（回归：触发条件为 CLI 尾帧截断且无正文可恢复） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserRejectsMissingResult` |
| 7 | QoderProvider | 首轮使用新 session-id 持久化会话且禁用工具参数在末尾 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sessionPlanFirstTurnArguments` |
| 8 | QoderProvider | 第二轮前缀匹配走 --resume 且只发送新增用户消息 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sessionPlanResumeOnlySendsDelta` |
| 9 | QoderProvider | 历史被压缩或 systemPrompt 改变时新建可续接会话重灌上下文 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sessionPlanFallsBackOnPrefixMismatch` |
| 10 | QoderProvider | 没有新增用户消息（重生成）时新建可续接会话而非复用旧 session 空问 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sessionPlanRegenerateUsesFreshReplay` |
| 11 | QoderProvider | 三档工具权限映射到预期 permission-mode 且 --tools 恒在末尾 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolModesMapToPermissionAndTrailingToolsArguments` |
| 12 | QoderProvider | 工具档位在隔离 UserDefaults 中持久化且默认纯聊天 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `settingsStorePersistsToolMode` |
| 13 | QoderProvider | 切换工具档位或工作目录使 contextKey 变化并重开新会话，随后可继续 resume | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `sessionContextKeySwitchStartsFreshSessionAndResumesNext` |
| 14 | QoderProvider | 只读与完整档使用存在的项目目录，纯聊天或缺失目录时使用隔离目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `workingDirectoryResolutionHonorsToolModeAndFallback` |
| 15 | QoderProvider | 工具调用按 id 去重推送思考预览进度且不污染最终正文与思考 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolProgressDoesNotPolluteFinalResponse` |
| 16 | QoderProvider | 模型列表文本解析去表头、空行与重复项 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `locatorParsesModelList` |
| 17 | QoderProvider | 自定义路径存在且可执行时优先，非法路径不误用国际版 qodercli | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `locatorCustomPathAndInternationalGuard` |
| 18 | QoderProvider | onBoot 把 Qoder 供应商注册进管理器并支持注销 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `pluginRegistersAndUnregistersProvider` |
| 19 | QoderProvider | 工具栏按钮按会话优先、全局兜底的当前供应商决定是否显示 Qoder 入口 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolbarStateTracksConversationThenGlobalProvider` |
| 20 | QoderProvider | PAT 写入读取删除在测试隔离钥匙串命名空间内生效 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `patKeychainRoundtripIsIsolated` |
| 21 | QoderProvider | 尾帧 result 丢失但退出码为 0 且已有流式正文时必须兜底成功返回防误报重跑（回归：触发条件为 CLI process.exit 丢 result 尾帧） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserRecoversStreamedTextWhenResultFrameLostOnExitZero` |
| 22 | QoderProvider | 无增量 delta 时 result 帧丢失可由全量 assistant 正文兜底恢复 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `parserRecoversAssistantTextWhenResultFrameLostAndNoDeltas` |
| 23 | QoderProvider | 部分正文不得掩盖认证失败与非零退出码且错误详情须带诊断 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `parserDoesNotMaskAuthOrExitFailureWithPartialText` |
| 24 | QoderProvider | 慢速行消费不阻塞管道读取且全部行严格 FIFO 不丢失（macOS） | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `cliRunnerDeliversAllLinesInOrderWithSlowConsumer` |
| 25 | QoderProvider | 端到端模拟 result 尾帧丢失：首轮不误报失败且次轮 resume 不重发旧命令（macOS） | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `providerStreamCompleteRecoversMissingResultAndResumesNextTurn` |
| 26 | QoderProvider | Qoder 声明外部 Agent 托管模式以让内核收敛原生专属功能 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `providerDeclaresExternalAgentExecutionMode` |
| 27 | QoderProvider | Qoder 模型声明 CLI 支持的全部推理档位且支持关闭思考 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `modelInfoDeclaresSupportedReasoningEfforts` |

> 说明：全部 **27 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。

## 覆盖率统计

- P0: 已覆盖 9 / 9
- P1: 已覆盖 17 / 17
- P2: 已覆盖 1 / 1
- **合计: 27 / 27**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（9 条）
- **P1**: 其余功能性用例（17 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（1 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 27 条用例位于 `Tests/`（其中 ID 24、25 依赖子进程，以 `#if os(macOS)` 限定在 macOS 执行），需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/PluginLLMProviderQoder
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
