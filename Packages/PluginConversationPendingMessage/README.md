# PluginConversationPendingMessage

Lumi 插件：在聊天区底部展示当前会话的「待发消息队列」，支持逐条取消。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginConversationPendingMessage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

待发消息插件（插件 ID `com.coffic.lumi.plugin.conversation-pending-message`，
`order = 82`，`policy = .alwaysOn`）。当用户在一个正在跑的回合里继续发言，
这些消息会排进待发队列；本插件在输入框上方把这队列显示出来，让用户知道
「还有几条没发出去」，并可以单独取消某一条。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationPendingMessagePlugin` | 插件入口：注册 ChatSection 条目、装配能力适配器与观察者 |
| `PendingMessageViewModel` | 列表数据源：按会话维护待发消息、展示 / 隐藏状态 |
| `PendingMessageListView` | 聊天区底部的待发消息列表视图 |
| `PendingMessageSendingCapability` / `…Adapter` | 收窄 `MessageSendingProviding`：`pendingMessages(for:)`、`cancelPendingMessage(id:in:)`、观察者 |
| `PendingMessageConversationCapability` / `…Adapter` | 收窄 `ConversationManaging`：选中会话与选中变化观察者 |
| `PendingMessageSendingEvent` | 插件内 typed 事件：`pendingMessagesChanged(conversationID)` |
| `PendingMessageObserver` | 把能力层的回调转成 ViewModel 更新 |

### 目录结构

```text
Sources/PluginConversationPendingMessage/
├── ConversationPendingMessagePlugin.swift  # 插件入口
├── Capabilities/
│   ├── ConversationCapability.swift        # 选中会话能力边界 + Adapter
│   └── MessageSendingCapability.swift      # 待发队列能力边界 + Adapter
├── Observers/
│   └── PendingMessageObserver.swift        # 事件 → ViewModel
├── Support/
│   ├── PendingMessageListLocalization.swift
│   └── PluginLocalization.swift
├── ViewModels/
│   └── PendingMessageViewModel.swift
└── Views/
    └── PendingMessageListView.swift
```

### 能力要点

- **数据来源**：待发队列完全来自 `ProviderMessageSender` 的
  `pendingMessages(for:)`，插件不自己维护队列副本。
- **能力收窄**：插件不直接持有宽接口，只依赖两个内部 capability：
  发送侧（列出 / 取消 / 观察）与会话侧（选中会话 / 选中变化），
  Adapter 在插件入口构造并注入。
- **UI 位置**：`ChatSectionItem(placement: .bottomFixed, order: 82)`，
  即消息列表与输入框之间的固定区域，`fillsRemainingHeight = false`。
- **逐条取消**：每条待发消息可单独取消（`cancelPendingMessage(id:in:)`），
  不影响队列中的其他条目。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册底部列表）、`ProviderConversation`（选中会话） |
| `LumiProviderMessageSender` | `ProviderMessageSender`：待发队列与取消 |
| `LumiProviderMessage` | `ProviderMessage` |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginConversationPendingMessage"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginConversationPendingMessage"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationPendingMessagePlugin()`。

### 使用示例

```swift
import PluginConversationPendingMessage

// 宿主装配插件：注册聊天区底部的待发消息列表
try kernel.registerPlugin(ConversationPendingMessagePlugin())

// 待发队列本身由 MessageSendingProviding 提供，宿主/其他插件可直接读取：
// let pending = sender.pendingMessages(for: conversationID)
// sender.cancelPendingMessage(id: pendingID, in: conversationID)
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：插件注册 / 卸载、待发消息队列的加载与取消、会话切换时的列表重置。
