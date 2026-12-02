# KitMessageList

Lumi 的消息列表 Kit 包：把消息列表 UI 需要的宿主能力抽象成一组「能力协议 + 适配器」，
并提供分页、尾部刷新、开发者模式状态与 turn 活动汇总等列表侧服务。

> 说明：本包的实现已迁移到远程仓库 `lumi-softworks/LumiKitMessageList`（当前消费版本 1.0.0），
> Lumi 仓库中通过 SwiftPM 远程依赖引入；本目录仅保留本文档。

## Package

- Product: `KitMessageList`（远程 package 名 `LumiKitMessageList`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 能力协议与适配器（Capabilities）

每项能力都由一个协议定义需求、一个适配器把宿主的 Provider 包装成该协议，
UI 只依赖协议，不直接依赖具体 Provider。

| 协议 / 适配器 | 职责 |
| --- | --- |
| `MessageListConversationCapability` / `…Adapter` | 当前会话、响应详细度 `verbosity(for:)` |
| `MessageListConversationStateCapability` / `…Adapter` | 会话状态快照 `state(for:)` |
| `MessageListMessageCapability` / `…Adapter` | 消息快照与分页：`messagesSnapshot(in:)`、`messagePageAsync(...)`、`hasEarlierMessagesAsync(...)` |
| `MessageListRenderingCapability` / `…Adapter` | 消息渲染项 `renderer(for:)` |
| `MessageListStreamingCapability` / `…Adapter` | 流式消息 `streamingMessage(for:)` 与阶段 `stage(for:)` |
| `MessageListToolManagerCapability` / `…Adapter` | 工具调用记录与取消：`toolCalls(for:)`、`toolCalls(forTurnIDs:)`、`cancelJobs(forTurnID:)` |
| `MessageListAgentLoopCapability` / `…Adapter` | Agent Loop 状态 `state(for:)` |
| `MessageListDeveloperModeCapability` / `…Adapter` | 开发者模式开关与观察者 |
| `MessageListPromptSuggestionCapability` / `…Adapter` | 提示词建议与观察者 |
| `MessageListPromptSuggestionExecutorCapability` / `…Adapter` | 执行建议 `execute(_:pickProjectFolder:)` |
| `MessageListProjectCapability` / `…Adapter` | 项目列表、当前项目与 `openProject(at:reason:)` |
| `MessageListToolbarCapability` / `…Adapter` | 工具栏分类隐藏 `setHiddenCategories(_:for:)` |
| `MessageListChatSectionCapability` / `…Adapter` | 聊天区块上下文 `activeContext` |

### 列表服务（Services / Models / Views）

| 类型 | 职责 |
| --- | --- |
| `MessageListServices` | 能力聚合容器：持有全部能力对象，提供 `selectedConversationID`、`activeChatContext`、`verbosity(for:)`、`activityMessage(for:)`、`withResolver(_:)` |
| `MessageListPaginationService` | 分页服务：`loadFirstPage(...)`、`loadEarlier(...)`、`refreshTail(...)`、`evictTailIfNeeded(messages:)`；结果模型 `LoadFirstPageResult` / `LoadEarlierResult` / `RefreshTailResult` |
| `InitialPositionGate` | 首屏定位闸门：`isReady` / `isPreparing` |
| `MessageListTailRefreshGate` | 尾部刷新闸门 |
| `BottomEdgeEvaluator` | 底边判定（是否已到列表底部） |
| `HistoryWindowChange` | 历史窗口变化描述 |
| `TurnActivityBuilder` | turn 活动汇总构造 |
| `LumiTurnActivity` | turn 活动模型：`id`、`conversationID`、`state`、`toolCalls`、`totalCount`、`completedCount`、`failedCount`、`totalDuration` |
| `DeveloperModeStateViewModel` | 开发者模式状态（`ObservableObject`，`isDeveloperModeEnabled`） |
| `DeveloperModeStateObserver` | 开发者模式状态观察者 |
| `VerbosityObservationBox` | 详细度观测容器 |
| `MessageExtensions` | 消息模型扩展 |
| `AtBottomBox` / `ListRowStyleModifier` / `LiveResizeFrozenView` | 列表视图辅助组件 |
| `MessageListLocalization` | 本地化取值入口 |

### 行为要点

- **能力与宿主解耦**：UI 只面对 `MessageList*Capability` 协议，
  宿主把 `ConversationManaging` / `MessageManaging` / `MessageRenderingProviding` 等
  Provider 交给对应适配器即可接入。
- **可选能力**：`MessageListServices` 中每个能力都是可选（`?`），宿主可以只装配自己需要的部分。
- **分页有上限**：`MessageListPaginationService` 默认 `pageSize = 40`、
  `maxRetainedCount = 300`，超出后由 `evictTailIfNeeded(messages:)` 裁剪，避免长会话无限增长。
- **尾部刷新保留历史状态**：`refreshTail(...)` 的结果带 `hasEarlierMessages`，
  供列表在刷新后保持「还有更早消息」的判断。
- **本地化可替换**：`MessageListServices.resolveText` 默认走 `MessageListLocalization`，
  可用 `withResolver(_:)` 替换。

### 目录结构

```
Sources/KitMessageList/
├── Capabilities/  # 能力协议与对应适配器
├── Services/      # 分页、闸门、底边判定、活动汇总
├── Models/        # MessageListServices、LumiTurnActivity、消息扩展
├── ViewModels/    # DeveloperModeStateViewModel
├── Observers/     # 开发者模式状态观察
└── Views/         # 列表辅助视图组件
```

## 依赖与集成

远程包依赖：`LumiProviders`（`ProviderConversation` / `ProviderChatSection` / `ProviderDeveloperMode` /
`ProviderPromptSuggestion` / `ProviderProject` / `ProviderToolbar`）、`LumiProviderConversationState`、
`LumiProviderMessage`、`LumiProviderMessageRendering`、`LumiProviderMessageStreaming`、
`LumiProviderToolManager`、`LumiProviderAgentLoop`、`LumiLocalization`。

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiKitMessageList.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "KitMessageList", package: "LumiKitMessageList"),
    ]),
]
```

### 使用示例

```swift
import KitMessageList

// 1) 用宿主 Provider 组装能力集合
let services = MessageListServices(
    conversations: MessageListConversationCapabilityAdapter(conversations: conversationManager),
    messages: MessageListMessageCapabilityAdapter(messages: messageManager),
    rendering: MessageListRenderingCapabilityAdapter(rendering: renderingProvider),
    streaming: MessageListStreamingCapabilityAdapter(streaming: streamingProvider),
    toolManager: MessageListToolManagerCapabilityAdapter(toolManager: toolManager)
)

// 2) 分页加载（分页服务直接使用消息能力）
let pagination = MessageListPaginationService(pageSize: 40, maxRetainedCount: 300)
let first = await pagination.loadFirstPage(
    conversationID: conversationID,
    messageManager: services.messages
)
print(first.messages.count, first.hasEarlierMessages)

// 3) 向上翻页
if let earlier = await pagination.loadEarlier(
    conversationID: conversationID,
    messageManager: services.messages,
    currentFirstID: first.messages.first?.id,
    hasEarlier: first.hasEarlierMessages
) {
    print(earlier.earlier.count)
}

// 4) 尾部刷新
let tail = await pagination.refreshTail(
    conversationID: conversationID,
    messageManager: services.messages,
    current: first.messages
)
print(tail?.merged.count ?? 0)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiKitMessageList.git
cd LumiKitMessageList && swift test
```
