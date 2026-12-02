# PluginConversationElapsedTime

会话模型用时插件：在聊天头部显示当前会话累计的模型工作时间，并可查看「等首 token / 生成时长」拆分。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationElapsedTime`。宿主通过
> `.product(name: "PluginConversationElapsedTime", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationElapsedTime`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话用时插件（插件 ID `com.coffic.lumi.plugin.conversation-elapsed-time`，
`order = 92`，`policy = .alwaysOn`）。它统计的是**模型真正在推理的时间**，
而不是用户从「发出消息」到「看到回复」的墙钟时间。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationElapsedTimePlugin` | 插件入口：装配观察者、注册 header 条目 |
| `ElapsedTimeToolbarState` | header 状态中枢：选中会话 + 消息变化事件，自带 `ObserverHandle` |
| `ElapsedTimeObserver` | 观察选中会话与消息变更，转成状态事件 |
| `ElapsedTimeStats` | 聚合模型：总耗时、首 token 等待、生成时长、请求数 |
| `ElapsedTimeFormatter` | 时长的紧凑格式化（`45s` / `23m` / `1.2h`） |
| `ElapsedTimeHeaderView` / `ElapsedTimePopover` | header 徽标与详情弹窗 |

### 目录结构

```text
Sources/PluginConversationElapsedTime/
├── ConversationElapsedTimePlugin.swift  # 插件入口
├── ElapsedTimeToolbarState.swift        # header 状态
├── Models/
│   └── ElapsedTimeStats.swift           # 聚合口径
├── Observers/
│   └── ElapsedTimeObserver.swift        # Provider 事件 → 状态
├── Support/
│   ├── ElapsedTimeFormatter.swift       # 紧凑格式化
│   └── PluginLocalization.swift
└── Views/
    ├── ElapsedTimeHeaderView.swift      # header 徽标
    └── ElapsedTimePopover.swift         # 详情弹窗
```

### 能力要点

- **统计口径**：每次 LLM 请求自带一段计时（`latencyMs`，从请求发出到完整响应返回）。
  计时窗口只包住那一次推理，用户思考、等待输入的空闲期不产生 assistant 消息，
  因此完全不计入。工具执行时间也不在其中——它属于工具调用记录，不是模型推理。
- **只统计 assistant 消息**：只有它们对应一次真实的模型请求。
  没有计时数据的老消息、失败重试产生的空响应都不参与统计——
  宁可少算，也不要用 0 冒充一次请求。
- **拆分展示**：`firstTokenWaitMs`（等首 token）与 `generationMs`（首个 token 之后的生成）
  分开呈现，能直接看出「慢在排队」还是「慢在生成」。
- **紧凑格式**：不到 1 分钟显示秒，不到 1 小时显示分钟，
  1 小时以上显示小时（10 小时以内保留 1 位小数）。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册 header 条目）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：消息快照与计时字段 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationElapsedTime", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationElapsedTimePlugin()`。

### 使用示例

```swift
import PluginConversationElapsedTime

// 宿主装配插件：注册 Chat header 的用时徽标
try kernel.registerPlugin(ConversationElapsedTimePlugin())

// 聚合口径（插件内部使用）：
// ElapsedTimeStats.compute(messages: snapshot).totalSeconds
// ElapsedTimeFormatter.compact(1_380)   // "23m"
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：聚合口径（assistant 过滤、缺失计时不计数、首 token 与生成分解）、
紧凑格式化、Provider 事件到 header 状态的转发链路。
