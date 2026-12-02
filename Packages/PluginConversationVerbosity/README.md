# PluginConversationVerbosity

消息列表风格插件：在聊天工具栏切换消息列表的呈现形态（简洁 / 标准 / 详细 / ZCode / ChatGPT / 无消息头）。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationVerbosity`。宿主通过
> `.product(name: "PluginConversationVerbosity", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationVerbosity`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

消息列表风格插件（插件 ID `com.coffic.lumi.plugin.verbosity`，`order = 85`，
`policy = .alwaysOn`，沿用旧版插件 ID）。它切换的只是**消息列表的呈现形态**：
风格值交给消息列表与消息渲染器，**不修改发送给 LLM 的提示词**。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationVerbosityPlugin` | 插件入口：装配能力适配器、ViewModel、观察者，注册工具栏条目 |
| `ConversationVerbosityCapability` / `…Adapter` | 收窄 `ConversationManaging`：会话级 / 全局详细度的读写与事件订阅 |
| `VerbosityViewModel` | 工具栏唯一数据源：当前详细度、派生刷新计数、串行化写入 |
| `VerbosityObserver` | 会话事件 → ViewModel 刷新 |
| `VerbosityToolbarView` | 工具栏 chip 视图 |
| `BetaBadgeView` | 「Beta」标记视图 |
| `ToolbarMetrics` | 工具栏尺寸常量 |

### 目录结构

```text
Sources/PluginConversationVerbosity/
├── ConversationVerbosityPlugin.swift  # 插件入口
├── Capabilities/
│   └── ConversationVerbosityCapability.swift # 能力边界 + Adapter
├── Observers/
│   └── VerbosityObserver.swift        # 会话事件 → ViewModel
├── ViewModels/
│   └── VerbosityViewModel.swift       # 详细度状态与串行写入
├── Views/
│   ├── VerbosityToolbarView.swift     # 工具栏 chip
│   └── BetaBadgeView.swift            # Beta 标记
└── Support/
    ├── VerbosityLocalization.swift
    ├── ToolbarMetrics.swift
    └── PluginLocalization.swift
```

### 能力要点

- **会话级 + 全局级**：会话级详细度读写 `verbosity(for:)` / `setVerbosity(_:for:)`；
  没有选中会话时落到 `globalVerbosity` / `setGlobalVerbosity(_:)`。
- **写入串行化**：每个会话记住「最近一次提交的写入任务」。新选择必须等上一次写入
  （内存 + 落盘）完全结束再提交，保证写入顺序与点击顺序一致。
- **身份校验**：await 之后写回前比对会话的选择代次，等待期间若已有更新的选择，
  本次直接放弃，不写任何状态——避免旧请求晚到覆盖用户刚选中的新值。
- **能力收窄**：工具栏视图只面向 `ConversationVerbosityCapability` 编程，
  不直接持有 `ConversationManaging` 具体类型；Provider 解析与适配在插件入口完成。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation`、`ProviderToast` |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationVerbosity", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationVerbosityPlugin()`。

### 使用示例

```swift
import PluginConversationVerbosity

// 宿主装配插件：注册 Chat 工具栏的消息列表风格 chip
try kernel.registerPlugin(ConversationVerbosityPlugin())

// 详细度读写由会话 Provider 承担（插件内部使用）：
// conversations.verbosity(for: conversationID)
// await conversations.setVerbosityAndWait(.concise, for: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：插件注册 / 卸载、详细度读取与切换、串行写入与代次校验、会话事件刷新。
