# ProviderMessageStreaming

流式输出存储的契约包：定义「正在生成的助手消息」这一中间态的读写与订阅接口。

## Package

- Product: `ProviderMessageStreaming`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

Agent 回合进行中，助手正文是逐 chunk 追加出来的；这段「尚未落库」的文本需要一个专门的存储。本包定义这份存储的协议：回合循环写入，UI 窄播订阅，落库仍由 `ProviderMessage` 负责。

### 核心协议

| 协议 | 说明 |
|------|------|
| `MessageStreamingProviding` | 流式存储能力：`start` / `appendContent` / `appendThinking` / `end` 写入，`streamingMessage(for:)` / `stage(for:)` 读取，`addMessageStreamingObserver(_:)` 订阅 |
| `MessageStreamingObserverHandle` | 观察者句柄协议，调用 `cancel()` 取消订阅 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `MessageStreamingStage` | 流式阶段：`idle`、`sending`、`thinking`、`generating` |
| `MessageStreamingChange` | 变化事件，目前只有 `updated(UUID)` |
| `DefaultMessageStreamingProviding` | 内存实现：按会话 ID 保存流式行与阶段 |

### 行为要点

- 协议标注 `@MainActor`：流式行由 AgentLoop 在回合循环中写入、UI 窄播订阅，与 `MessageManaging` / `ConversationManaging` 保持同一隔离域。
- `appendContent(_:conversationID:)` 在已存在的行上**原地追加**（避免整段 COW 复制带来的 O(n²) 开销），并把阶段切到 `generating`；`appendThinking(_:conversationID:)` 追加到 `reasoningContent` 并切到 `thinking`。
- 未 `start` 过就 `append` 的内容会被忽略。
- `end(conversationID:)` 清空流式行并把阶段复位为 `idle`。

### 目录结构

```
Sources/ProviderMessageStreaming/
└── MessageStreamingProviding.swift  # 协议、阶段、事件与内存实现
```

## 依赖与集成

- `ProviderMessage` → 复用 `Message` 模型承载流式正文与思考内容。

```swift
dependencies: [
    .package(path: "../ProviderMessageStreaming"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderMessageStreaming"]),
]
```

### 使用示例

```swift
import ProviderMessageStreaming

// 通过内核解析 Provider
guard let streaming = kernel.resolveProvider((any MessageStreamingProviding).self) else {
    return
}

// 回合循环侧：开始 / 追加 / 结束
streaming.start(conversationID: conversationID)
streaming.appendThinking("先读一遍配置…", conversationID: conversationID)
streaming.appendContent("结论是……", conversationID: conversationID)
streaming.end(conversationID: conversationID)

// UI 侧：订阅变化并读取当前阶段
let handle = streaming.addMessageStreamingObserver { change in
    guard case .updated(let id) = change else { return }
    let stage = streaming.stage(for: id)
    let text = streaming.streamingMessage(for: id)?.content ?? ""
    print("\(stage.rawValue): \(text.count) 字符")
}
defer { handle.cancel() }
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderMessageStreaming.git
cd LumiProviderMessageStreaming && swift test
```
