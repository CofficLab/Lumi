# PluginMessageManager

用 **SwiftData 持久化**的消息管理替换内核默认的内存实现：消息后台串行落盘（write-behind），读取时合并内存中的待落盘消息，做到 read-your-writes；并在启动时后台迁移 v4 历史消息。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMessageManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `MessageManagerPlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.message-store`，`order = 8`，分类 `.chat`，策略 `.required` |
| `MessageManager` | `MessageManaging` 实现：消息读写、分页、统计、观察者通知与待落盘队列 |
| `MessageStore` | SwiftData 持久层：`insertMessage` / `fetchMessages` / `fetchMessagePage` / `updateToolCallResult` / 聚合统计等 |
| `MessageModel` | SwiftData 实体：与 `Message` 互转（`from(message:)` / `toMessage()` / `toLLMContextMessage()`） |
| `MessageStoreError` | 存储层错误枚举 |
| `PendingMessageBuffer` | 待落盘消息缓冲：入队、出队、工具结果补丁（包内可见） |
| `MessageLegacyMigration` | v4 历史消息后台迁移（`public struct`） |
| `V4MessageReader` | v4 旧数据读取器（`public actor`） |
| `LegacyV4ChatMessage` | v4 旧消息结构（包内可见） |

### 装配方式

`onBoot` 的顺序：

1. 从 `StorageProviding` 取插件数据目录（`<数据根>/MessageManagerPlugin`）。
2. 创建 `MessageStore(databaseRootURL:)`；**失败则保留默认内存实现**，只记日志，不阻塞内核启动。
3. 创建 `MessageManager`，先 `unregisterProvider((any MessageManaging).self)` 再 `registerProvider`，替换 `DefaultProviderFactory` 预注册的 `DefaultMessageManaging`。
4. 后台启动 v4 历史消息迁移（`Task.detached`，`onBoot` 立即返回）。

`order = 8` 的原因：必须早于消费方插件的 `onBoot`——AgentLoop 回合写消息、MessageSender 发送、MessageList 渲染的 order 均大于 10；紧随 `ConversationManagerPlugin`（`order = 7`）。

### 行为要点

- **write-behind**：user / assistant / tool 消息进入待落盘队列后台串行落盘；error 消息立即落盘；status 消息纯内存不落盘。
- **read-your-writes**：读取（列表、分页、统计、LLM 上下文）时把待落盘队列合并进结果；队列条目带 generation，乱序回写会被丢弃。
- **退出排空**：`onShutdown` 调用 `flushPendingWrites()` 同步排空队列，否则最后一条用户消息 / 助手回复 / 工具结果只存在于内存，正常退出后重启即丢失（回归 #152）。
- **工具结果补丁**：`updateToolCallResult` 通过 `PendingMessageBuffer.ToolResultPatch` 合并工具结果，避免整条消息重写。
- **分页与统计**：`messagePage` / `hasEarlierMessages` 支持分页；`dailyMessageCounts` / `dailyTokenCounts` 提供按日聚合（走 SQL 聚合，兼容 WAL 与非 WAL 模式）。
- **LLM 上下文读取**：`messagesForLLM` 使用专门的轻量查询，只取 LLM 需要的字段（`fetchMessagesForLLMContext`）。
- **观察者**：`addMessageInsertedObserver` / `addMessageChangeObserver` 提供消息插入与变更通知（句柄释放即注销）。
- **v4 迁移**：会话摘要由 `ConversationManagerPlugin` 迁移，消息实体不在其 schema 内，因此本插件单独迁移消息；marker 独立于会话迁移，已完成会话迁移的用户重启后仍会补迁消息（回归 #394）。迁移策略 `MessageLegacyMigration.policy` 默认 `.once`。
- **数据隔离**：旧目录名 `MessageManagerPlugin` 参与 `PluginDataMigrating` 迁移。

### 目录结构

```
Sources/PluginMessageManager/
├── MessageManagerPlugin.swift        # 插件入口：替换 MessageManaging、启动 v4 迁移
├── Managers/MessageManager.swift     # MessageManaging 实现（读写、分页、统计、观察者）
├── Service/
│   ├── MessageStore.swift            # SwiftData 持久层与聚合查询
│   ├── PendingMessageBuffer.swift    # 待落盘缓冲与工具结果补丁
│   ├── MessageLegacyMigration.swift  # v4 历史消息迁移
│   └── V4MessageReader.swift         # v4 旧数据读取
├── Models/
│   ├── MessageModel.swift            # SwiftData 实体与 Message 互转
│   └── LegacyV4ChatMessage.swift     # v4 旧消息结构
└── Errors/MessageStoreError.swift    # 存储错误
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderMessage` → `ProviderMessage` | `Message`、`MessageManaging`、`MessageToolCall`、`MessageChange` 等契约与模型 |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，会话标识与模型 |
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，数据库根目录 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | 回合相关契约 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 注册/解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginMessageManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginMessageManager"]),
]
```

### 使用示例

```swift
import PluginMessageManager

// 注册插件（由 Factory* 统一装配）
let plugin = MessageManagerPlugin()
kernel.registerPlugin(plugin)

// 之后所有插件通过 MessageManaging 契约读写消息
let messages = kernel.resolveProvider((any MessageManaging).self)!
let snapshot = await messages.messagesSnapshot(in: conversationID)
let page = await messages.messagePageAsync(for: conversationID, limit: 50, beforeMessageID: nil)
```

直接使用存储层：

```swift
let store = try MessageStore(databaseRootURL: rootURL)
let rows = try store.fetchMessages(conversationId: conversationID)
```

## Testing

From this package directory:

```sh
swift test
```
