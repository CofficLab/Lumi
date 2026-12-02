# PluginConversationTokenUsage

会话 token 用量插件：在聊天头部显示当前会话的累计 token 消耗，点击弹出输入 / 输出拆分。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationTokenUsage`。宿主通过
> `.product(name: "PluginConversationTokenUsage", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationTokenUsage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话 token 用量插件（插件 ID `com.coffic.lumi.plugin.conversation-token-usage`，
`order = 93`，`policy = .alwaysOn`）。它在 Chat header 右侧展示当前会话的**总** token 数，
点击后弹出 popover 拆分输入 / 输出。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationTokenUsagePlugin` | 插件入口：装配观察者、注册 header 条目 |
| `TokenUsageToolbarState` | header 状态中枢：选中会话 + 消息变化事件，自带 `ObserverHandle` |
| `TokenUsageObserver` | 观察选中会话与消息变更，转成状态事件 |
| `TokenUsageStats` | 用量聚合模型：输入 / 输出 token、请求数、`totalTokens` |
| `TokenUsageHeaderView` | header 徽标视图（紧凑数字） |
| `TokenUsagePopover` | 详情弹窗（输入 / 输出拆分） |
| `TokenCountFormatter` | token 数量的紧凑格式化 |

### 目录结构

```text
Sources/PluginConversationTokenUsage/
├── ConversationTokenUsagePlugin.swift   # 插件入口
├── TokenUsageToolbarState.swift         # header 状态
├── Models/
│   └── TokenUsageStats.swift            # 用量聚合与口径
├── Observers/
│   └── TokenUsageObserver.swift         # Provider 事件 → 状态
├── Support/
│   ├── TokenCountFormatter.swift        # 紧凑数字格式化
│   └── PluginLocalization.swift
└── Views/
    ├── TokenUsageHeaderView.swift       # header 徽标
    └── TokenUsagePopover.swift          # 详情弹窗
```

### 能力要点

- **口径**：`TokenUsageStats.compute` 只统计 **assistant 消息**——user / tool 消息
  没有服务端上报的用量，算进来会重复计入同一批 prompt。
- **缓存型端点**：`inputTokenCount` 在缓存型端点（如 Anthropic 兼容协议）上可能
  只表示**未命中缓存**的部分，因此优先取 `cacheTotalInputTokenCount`，
  缺失时才退回 `inputTokenCount`。
- **请求计数**：一条既没有输入也没有输出的 assistant 消息（供应商未上报 usage）
  不算一次请求，否则「请求数」会与供应商实际调用次数不一致。
- **刷新时机**：选中会话变化、消息插入 / 更新 / 删除，都会触发重新聚合。
- **与「上下文用量」的分工**：本插件统计的是**已消耗**的累计用量；
  上下文用量展示的是当前窗口的占用比例。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册 header 条目）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：消息快照与变更事件 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationTokenUsage", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationTokenUsagePlugin()`。

### 使用示例

```swift
import PluginConversationTokenUsage

// 宿主装配插件：注册 Chat header 的 token 用量徽标
try kernel.registerPlugin(ConversationTokenUsagePlugin())

// 聚合口径（插件内部使用）：
// TokenUsageStats.compute(messages: snapshot)
//   .totalTokens   // 输入 + 输出
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：用量聚合口径（assistant 过滤、缓存字段优先、空响应不计数）、
数字格式化、Provider 事件到 header 状态的转发链路。
