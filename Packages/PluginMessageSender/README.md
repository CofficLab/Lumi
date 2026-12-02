# PluginMessageSender

**消息发送装配插件**：把「发送用户消息」这条链路装配成内核 Provider —— 负责提交消息、启动/恢复回合、排队与重发附件、编辑重发用户消息，并把待发队列落盘以便重启恢复。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginMessageSender`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginMessageSender` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMessageSender`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `MessageSenderPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.message-sender`，`order = 9`，分类 `.chat`，阶段 `.stable`，策略 `.required` |
| `MessageSender` | `MessageSendingProviding` 实现：提交消息、启动回合、取消、恢复、附件池、待发队列 |
| `MessageEditor` | `MessageEditingProviding` 实现：编辑用户消息并重发 |
| `MessageEditError` | 编辑错误类型（消息不可编辑、草稿为空等） |
| `PendingQueueStore` | 待发队列的磁盘存储（JSON 文件） |
| `PendingQueuePersistence` | 待发队列持久化协调：恢复、订阅变化即时落盘、退出前兜底落盘 |
| `AgentLoopObserver` | 订阅回合事件，把终态同步给发送器 |
| `MessageSenderObserverHandleImpl` | 发送状态/消息事件观察句柄 |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| `MessageSender` | `MessageSendingProviding` | `registerProvider` 注册发送能力 |
| `MessageEditor` | `MessageEditingProviding` | `registerProvider` 注册编辑能力 |

### 行为要点

- **可选依赖降级**：`ToolManagerProviding` 缺失时编辑照常可用，只是不清理旧回合的工具调用记录。
- **附件读入门闩**：`beginAttachmentRead` / `endAttachmentRead` / `waitForAttachmentReads` 保证附件读取完成前不会提交消息；读取失败会被单独计数。
- **提交与发送分离**：`commitUserMessage` 只落库并返回 `MessageSendCommit`，`startTurn(for:)` 再启动回合，便于后台提交（`commitUserMessageInBackground`）。
- **会话级忙判定**：`isSessionBusy` 覆盖「回合运行中」与「存在待发消息」两种占用，避免重复提交。
- **终态去重**：`markTerminalNotified` / `isStaleTerminalEvent` 保证同一回合的终态事件只通知一次，迟到的旧回合事件被忽略。
- **待发队列可恢复**：已提交但尚未发送的消息与附件在重启后从磁盘恢复并继续排空（#596）；退出前再兜底落盘一次。
- **会话删除失效**：会话被删除时清理其待发队列与附件池。

### 目录结构

```
Modules/PluginMessageSender/Sources/PluginMessageSender/
├── MessageSenderPlugin.swift          # 插件入口
├── Providers/MessageSender.swift      # 发送器实现
├── Providers/MessageEditor.swift      # 编辑/重发实现
├── PendingQueueStore.swift            # 待发队列磁盘存储
├── PendingQueuePersistence.swift      # 持久化协调
├── Observers/AgentLoopObserver.swift  # 回合事件观察
└── MessageSenderObserverHandle.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderMessageSender` → `ProviderMessageSender` | `MessageSendingProviding` / `MessageEditingProviding` 契约与事件模型 |
| `LumiProviders` → `ProviderConversation` / `ProviderMessage` | 会话管理、消息模型 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | `AgentLoopProviding`：启动、取消、恢复回合 |
| `LumiProviderToolManager` → `ProviderToolManager` | 可选：编辑后清理旧回合工具调用 |
| `LumiKernel` / `LumiLogging` | 内核契约、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginMessageSender", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import ProviderMessageSender

// 发送能力由插件注册进内核
guard let sending = kernel.resolveProvider((any MessageSendingProviding).self) else { return }
try await sending.sendMessage("你好", conversationID: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
