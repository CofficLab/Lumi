# PluginConversationStats

会话 Agent 回合状态插件：在聊天工具栏显示当前会话是否正在运行 Agent 回合。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationStats`。宿主通过
> `.product(name: "PluginConversationStats", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationStats`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话回合状态插件（插件 ID `com.coffic.lumi.plugin.conversation-agent-turn-count`，
`order = 87`，`policy = .alwaysOn`）。名字沿用旧版的「回合计数」，实际职责是
**运行状态指示器**：回合运行中时在 Chat 工具栏左侧显示脉冲动画与「Running」提示，
空闲时整个条目隐藏，不占位。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationAgentTurnCountPlugin` | 插件入口：装配观察者、注册工具栏条目 |
| `AgentTurnStatusToolbarState` | 工具栏状态中枢：选中会话 + AgentLoop 变化事件，带自己的 `ObserverHandle` |
| `AgentTurnStatusObserver` | 观察选中会话变化与 AgentLoop 事件，转成状态事件 |
| `AgentTurnStatusToolbarView` | 工具栏视图：脉冲圆点 + `person.2.wave.2` 图标 + 「Running」文案 |

### 目录结构

```text
Sources/PluginConversationStats/
├── ConversationAgentTurnCountPlugin.swift  # 插件入口
├── Observers/
│   └── AgentTurnStatusObserver.swift       # Provider 事件 → 状态
├── AgentTurnStatusToolbarView.swift        # 工具栏视图
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **状态来源**：`AgentLoopProviding.isRunning(for:)` 判断当前会话是否正在跑回合。
- **事件驱动**：订阅 `AgentLoopEvent` 的 `started` / `resumed` / `toolCallsReceived` /
  `llmResponseReceived` / `suspended` / `completed` / `failed` / `cancelled`，
  任意一种发生都会刷新对应会话的指示器。
- **只关心选中会话**：AgentLoop 事件携带的是会话 ID，状态层只把
  「当前选中会话」的事件转发给视图，避免后台会话的回合搅动前台 UI。
- **空闲即隐藏**：视图在 `isRunning == false` 时不渲染任何内容，
  工具栏不会留下空白占位。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation` |
| `LumiProviderAgentLoop` | `ProviderAgentLoop`：回合状态与事件 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationStats", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationAgentTurnCountPlugin()`。

### 使用示例

```swift
import PluginConversationStats

// 宿主装配插件：注册 Chat 工具栏的回合运行指示器
try kernel.registerPlugin(ConversationAgentTurnCountPlugin())

// 插件内部通过 AgentLoopProviding 判断运行态：
// let running = agentLoop.isRunning(for: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：插件注册 / 卸载、选中会话切换与 AgentLoop 事件到工具栏状态的转发链路。
