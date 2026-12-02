# PluginConversationMode

会话自动化级别插件：在聊天工具栏提供「对话 / 构建 / 自主」三档运行模式切换。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationMode`。宿主通过
> `.product(name: "PluginConversationMode", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationMode`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

自动化级别插件（插件 ID `com.coffic.lumi.plugin.conversation-mode`，`order = 84`，
`policy = .alwaysOn`，沿用旧版插件 ID 以保留用户的启用状态与自动化偏好）。
它在 Chat 分区工具栏注册一个 chip，点击弹出三档选择，写入会话的自动化级别。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationModePlugin` | 插件入口：装配观察盒、注册工具栏条目 |
| `ConversationManagerObservationBox` | 会话事件转发盒：把 `ConversationManaging` 的 typed 事件转成插件内部事件 |
| `AutomationLevelToolbarView` | 工具栏 chip 视图（显示当前级别 + 弹出选择） |
| `AutomationLevelToolbarView` | 自动化级别的工具栏视图 |

### 目录结构

```text
Sources/PluginConversationMode/
├── ConversationModePlugin.swift              # 插件入口
├── AutomationLevelToolbarView.swift          # 工具栏 chip
├── Observers/
│   └── ConversationManagerObservationBox.swift # 会话事件转发
└── Support/
    ├── AutomationLevelLocalization.swift
    └── PluginLocalization.swift
```

### 能力要点

- **三档模式**：chat（只聊天）、build（可构建）、autonomous（自主执行）。
  写入 `ConversationManaging` 的自动化级别字段。
- **影响面在下游**：AgentLoop 每轮请求读取 `automationLevel`，据此决定
  是否附带工具、工具执行是否需要用户批准。插件本身只负责写入，不介入回合逻辑。
- **事件驱动 UI**：`ConversationManagerObservationBox` 把会话事件
  （如切换会话、级别变更）转成插件内部事件，再交给 chip 视图刷新，
  避免视图直接持有宽 Provider 接口。
- **与旧版对应**：旧版 `chatSectionToolbarBarItems` → 现在的
  `ChatSectionProviding.addBarItems(.toolbarTrailing)`。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation` |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationMode", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationModePlugin()`。

### 使用示例

```swift
import PluginConversationMode

// 宿主装配插件：注册 Chat 工具栏的自动化级别 chip
try kernel.registerPlugin(ConversationModePlugin())

// 级别读写由会话 Provider 承担（插件内部使用）：
// conversations.automationLevel(for: conversationID)
// conversations.setAutomationLevel(.autonomous, for: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：插件注册 / 卸载、会话事件到 chip 的转发、级别切换后的 UI 刷新。
