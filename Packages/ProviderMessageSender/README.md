# ProviderMessageSender

消息发送能力的契约包：定义「用户提交 → 落库 → 交给 AgentLoop 跑回合」这条链路的协议、附件挂起池与待发队列。

## Package

- Product: `ProviderMessageSender`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

发送器负责把输入区的内容变成一条落库的用户消息，并把回合交给 AgentLoop。它同时管理附件挂起池、附件读取窗口与同一会话的待发队列。本包把这些行为定义成协议，具体实现由宿主装配。

### 核心协议

| 协议 | 说明 |
|------|------|
| `MessageSendingProviding` | 发送能力：提交消息、附件管理、待发队列、取消 / 恢复回合、观察者注册 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `MessageSenderEvent` | 事件枚举：`started`、`turnCompleted`、`turnFailed`、`attachmentsChanged`、`pendingMessagesChanged` |
| `MessageSenderObserverHandle` | 回合级观察者句柄协议 |
| `SendingStateObserverHandle` | `isSending` 状态观察者句柄协议 |
| `MessageSendCommit` | 提交结果：会话 ID 与用户消息 ID（`userMessageID == nil` 表示进入待发队列） |
| `PendingChatMessage` | 待发队列条目：正文、图片 / 文件附件、折叠块、预编码的附件 metadata |
| `DefaultMessageSender` | 默认实现：落库、排队、附件读取门闩、回合跟踪 |

### 行为要点

- `commitUserMessage(_:conversationID:)` 是**同步轻量提交**：写入 pending 消息并发布插入事件，不等待回合完成；需要等待完整回合时用 `sendMessage(_:conversationID:)`。
- 携带折叠块的重载**不得预先 trim** 正文：`collapsedBlocks` 以原文为坐标系，调用方先 trim 会让区间越界而丢失 chip。
- 附件读取有独立门闩：`beginAttachmentRead()` / `endAttachmentRead()` / `recordAttachmentReadFailure()` / `waitForAttachmentReads()`。发送入口必须等在途读取结束再快照附件，否则附件会滚进下一条消息。
- `cancelCurrentRequest()` 的取消权归 AgentLoop：实现必须以「AgentLoop 认为该会话还有未完成的回合」为准，不得用发送器自己的任务账本守门。
- 协议为观察者注册与折叠块重载都提供了默认实现，自定义发送器无需改动即可编译。

### 目录结构

```
Sources/ProviderMessageSender/
├── MessageSendingProviding.swift        # 协议、提交结果与待发队列条目
├── MessageSenderObservation.swift       # 回合级事件与句柄
├── DefaultMessageSender.swift           # 默认实现
└── DefaultMessageSenderObserverHandle.swift
```

## 依赖与集成

- `ProviderMessage` → `Message`、用户附件模型、折叠块模型。
- `ProviderAgentLoop` → `AgentLoopOutcome` 与 `AgentTurnResumeRequest`（恢复挂起回合）。
- `LumiProviders` → `ProviderConversation`。
- `LumiLogging` → 日志输出。

```swift
dependencies: [
    .package(path: "../ProviderMessageSender"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderMessageSender"]),
]
```

### 使用示例

```swift
import ProviderAgentLoop
import ProviderMessageSender

// 通过内核解析 Provider
guard let sender = kernel.resolveProvider((any MessageSendingProviding).self) else {
    return
}

// 提交一条带附件的用户消息（同步提交，不阻塞回合）
let commit = try sender.commitUserMessage(
    "帮我看下这个文件",
    imageAttachments: [],
    fileAttachments: [attachment],
    conversationID: conversationID
)

// 同一会话正在跑回合时，消息进入待发队列
if let commit, commit.wasQueued {
    print("已排队")
}

// 恢复一个等待用户回答的回合
let outcome = try await sender.resumeTurn(
    in: conversationID,
    request: AgentTurnResumeRequest(suspensionID: suspensionID, answer: "允许")
)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderMessageSender.git
cd LumiProviderMessageSender && swift test
```
