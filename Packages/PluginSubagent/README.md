# PluginSubagent

**子代理委托插件**：让 Agent 把自包含的子任务交给一个隔离的子会话执行，只把结论带回父上下文；同时提供子代理清单、消息投递、运行指示器与委托卡片。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginSubagent`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `SubagentPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.subagent`，`order = 9`，分类 `.core`，策略 `.alwaysOn` |
| `RunSubagentTool` | 工具 `run_subagent`：创建子会话并在其上跑完任务，把结论带回父上下文 |
| `ListSubagentsTool` | 工具 `list_subagents`：列出当前会话树内的子代理及其状态 |
| `SendSubagentMessageTool` | 工具 `send_subagent_message`：向子代理投递后续消息（follow-up） |
| `SubagentConversationBridge` | 创建隐藏子会话：继承父会话的项目绑定、模型与自动化等级 |
| `SubagentRegistry` | 子代理登记表：按会话树查询成员、解析名称到地址 |
| `SubagentNamePolicy` / `SubagentNameAllocator` | 子代理命名规则（根名 `lead`、长度 3–32）与名称分配/回收 |
| `SubagentTimeline` | 委托卡片负载模型：payload 编解码、渲染器 ID 与摘要文案 |
| `SubagentInboxCoordinator` | follow-up 投递协调：回合结束后把排队的消息送回子会话 |
| `SubagentActivityViewModel` / `SubagentActivityToolbarButton` | Chat 工具栏运行指示器 |
| `SubagentCardRenderer` / `SubagentCardView` | 委托卡片的渲染器与视图 |

### 提供的工具

| 工具名 | 类型 | 必填参数 | 说明 |
|--------|------|----------|------|
| `run_subagent` | `RunSubagentTool` | `task` | 委托一个自包含任务给隔离子会话 |
| `list_subagents` | `ListSubagentsTool` | 无 | 列出子代理与状态 |
| `send_subagent_message` | `SendSubagentMessageTool` | `to`、`message` | 向子代理投递后续消息 |

`run_subagent` 的工具名来自 `ProviderAgentLoop` 的 `SubagentToolPolicy.delegationToolName`，与 AgentLoop 侧的子会话工具过滤共用同一来源。

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 三个子代理工具 | `ToolManagerProviding` | `onBoot` / `onEnable` 注册，`onDisable` / `onShutdown` 摘除 |
| Chat 工具栏条目 `com.coffic.lumi.plugin.subagent.toolbar` | `ChatSectionProviding` | 运行指示器，有运行中的委托才占位 |
| 委托卡片渲染器 `com.coffic.lumi.plugin.subagent.card` | `MessageRenderingProviding` | 在消息列表里渲染委托卡片 |

### 行为要点

- **执行顺序**：`order = 9`，必须晚于 `PluginAgentLoop`（`order = 8`），注册时才能解析到真实的 `AgentLoopProviding` 而不是默认降级实现。
- **隐式子会话**：子会话以 `parentConversationID` 标记归属——不进入会话列表缓存、不改变当前选中会话、不发布 `.created` 事件；删除父会话时由会话管理器连带清理（回合取消、消息清空、工具记录删除、落库删除）。
- **递归在契约层被禁止**：子会话工具表由 `SubagentToolPolicy.childTools(from:)` 过滤，只保留 `parallelReadOnly` 能力工具，且永远排除委托工具自身。
- **工具必须自己撤回**：内核禁用插件时只撤回显式登记的贡献，工具必须由插件在 `onDisable` 里自行摘除，否则禁用后 LLM 仍能调用。
- **后台模式**：复用 `PluginToolManager` 的 `BackgroundTaskRegistry`（内核 Provider）；登记表缺席时工具仍注册，后台调用显式失败。后台任务被显式停止（`.stopped`）时级联取消子回合；自然完成不需要取消。
- **follow-up 投递**：`SubagentInboxCoordinator` 监听回合事件，把排队的消息在回合结束后送回子会话并重新发起回合。
- **可降级**：`ChatSectionProviding` 缺席只影响 UI 指示器，`MessageRenderingProviding` 缺席只影响卡片呈现，都不阻止工具注册。

### 目录结构

```
Sources/PluginSubagent/
├── SubagentPlugin.swift            # 插件入口：注册工具、工具栏条目、卡片渲染器
├── RunSubagentTool.swift           # run_subagent
├── ListSubagentsTool.swift         # list_subagents
├── SendSubagentMessageTool.swift   # send_subagent_message
├── SubagentConversationBridge.swift# 隐藏子会话创建
├── SubagentRegistry.swift          # 子代理登记表
├── SubagentIdentity.swift          # 命名策略与名称分配器
├── SubagentInboxCoordinator.swift  # follow-up 投递
├── SubagentActivityViewModel.swift # 运行指示器状态
├── SubagentActivityToolbarButton.swift
├── Models/SubagentTimeline.swift   # 委托卡片负载模型
├── Renderers/SubagentCardRenderer.swift
├── Views/SubagentCardView.swift
└── PluginLocalization.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `PluginToolManager`（本地 `../PluginToolManager`） | `BackgroundTaskRegistry`（后台任务登记表） |
| `PluginConversationManager`（本地 `../PluginConversationManager`） | 会话管理实现（测试与宿主装配） |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | `AgentLoopProviding`、`AgentLoopEvent`、`SubagentToolPolicy` |
| `LumiProviderMessage` → `ProviderMessage` | `Message`、`MessageManaging` |
| `LumiProviderMessageRendering` → `ProviderMessageRendering` | `MessageRenderingProviding`，注册卡片渲染器 |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`、`ProjectBinding` |
| `LumiProviders` → `ProviderChatSection` | `ChatSectionProviding`，工具栏条目 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiUI` / `LumiLocalization` / `LumiKernel` | UI 组件、本地化、内核契约 |

```swift
dependencies: [
    .package(path: "../PluginSubagent"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginSubagent"]),
]
```

### 使用示例

```swift
import PluginSubagent

// 注册插件（由 Factory* 统一装配）
let plugin = SubagentPlugin()
kernel.registerPlugin(plugin)

// 工具由插件注册进 ToolManagerProviding：
//   run_subagent / list_subagents / send_subagent_message

// 直接创建隐藏子会话
let bridge = SubagentConversationBridge(
    conversations: kernel.resolveProvider((any ConversationManaging).self)!
)
let childID = try await bridge.createChildConversation(
    parentID: parentConversationID,
    description: "生成接口文档"
)
```

## Testing

From this package directory:

```sh
swift test
```
