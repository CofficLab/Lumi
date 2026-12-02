# PluginConversationState

会话状态插件：把 AgentLoop、工具管理器与消息发送器的事件汇总成「这个会话此刻在做什么」的状态快照。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationState`。宿主通过
> `.product(name: "PluginConversationState", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationState`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话状态插件（插件 ID `com.coffic.lumi.plugin.conversation-state`，`order = 10`，
`category = .core`，`policy = .alwaysOn`）。它本身不实现状态逻辑——状态逻辑由
`ConversationStateProvider` 负责；插件只负责在所有 AgentLoop / ToolManager 替换完成后
完成依赖解析、监听建立与 Provider 注册。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationStatePlugin` | 插件入口：解析 Provider、注册 `ConversationStateProviding`、建立三个观察者 |
| `ConversationStateProvider` | 状态实现：保存 / 读取 / 合并 `ConversationStateSnapshot`，发布结构化状态事件 |
| `AgentLoopStateObserver` | AgentLoop 生命周期事件 → 状态更新 |
| `ToolManagerStateObserver` | 工具管理器事件 + ToolJob 事件 → 状态更新 |
| `MessageSenderStateObserver` | 发送器事件 → 状态 activity 更新 |

### 目录结构

```text
Sources/PluginConversationState/
├── ConversationStatePlugin.swift              # 插件入口
├── Providers/
│   └── ConversationStateProvider.swift       # 状态实现
└── Observers/
    ├── AgentLoopStateObserver.swift          # AgentLoop 事件
    ├── ToolManagerStateObserver.swift        # 工具 / Job 事件
    └── MessageSenderStateObserver.swift      # 发送器事件
```

### 能力要点

- **终态不变量在 Provider 层强制**：`activity` 表达「这个会话**此刻**在做什么」，
  因此必须满足——**回合处于终态时不存在「正在做的事」，`activity` 必须为 nil**。
  这条不变量由 `ConversationStateProvider` 强制，而不是靠每个观察者各自记得清理：
  靠观察者清理必然漏，它们只看得到自己那几种事件，看不到彼此的时序。
  典型故障：回合被取消后，一条迟到的 ToolManager 事件把 activity 写回
  `.waitingForUser`，界面于是永远显示「等待你的输入…」，而此时已无卡片可回答。
- **迟到终态不得覆盖新回合**：`AgentLoopStateObserver.isStale` 用 `turnID` 判定
  事件是否属于已被新回合取代的旧回合——终态通知异步投递，旧回合的迟到终态
  不能把新回合的 running 状态覆盖成 completed / failed / cancelled。
- **授权等待与 Job 进度分离**：审批调用不产生 ToolJob，Job 事件不能决定是否清除
  「等待你的输入」，否则后台 Job 的进度会覆盖授权提示。因此
  `authorizationTurnByConversation` 单独记录仍在等待授权的回合。
- **新回合清空上一回合的工具汇总**：授权路径不产生 ToolJobEvent，
  不清的话 Brief 会在「等待确认」旁显示旧回合的工具描述。
- **suspended 不是完成**：`turnCompleted` 携带 `.suspended` 时代表回合仍在等待用户处理，
  不能按完成回合清除 activity。
- **会话删除即移除快照**：否则 turn / activity / job / error 会一直留在字典里，
  状态查询也会对已删除会话返回过期状态。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderConversation` |
| `LumiProviderConversationState` | `ProviderConversationState`：`ConversationStateProviding` 契约 |
| `LumiProviderAgentLoop` | `ProviderAgentLoop`：回合生命周期事件 |
| `LumiProviderToolManager` | `ProviderToolManager`：工具与 Job 事件 |
| `LumiProviderMessageSender` | `ProviderMessageSender`：发送状态事件 |
| `LumiKernel` / `LumiLogging` | 内核与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationState", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationStatePlugin()`。

### 使用示例

```swift
import PluginConversationState

// 宿主装配插件：注册 ConversationStateProviding
try kernel.registerPlugin(ConversationStatePlugin())

// 其他插件通过 Provider 契约读取会话状态
if let state = kernel.resolveProvider((any ConversationStateProviding).self) {
    let snapshot = state.state(for: conversationID)
    print(snapshot.agentLoopState, snapshot.activity)
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：activity 终态不变量、迟到终态与旧回合的隔离、授权等待与 Job 事件的分工、
会话删除后的快照清理、回合开始前的 activity。
