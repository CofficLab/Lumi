# ProviderMessage

消息模型与消息存储的契约包：定义对话消息的数据模型、时间线事件语义与消息读写协议。

## Package

- Product: `ProviderMessage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包是整个对话体系的数据地基：一条消息长什么样、工具调用结果怎么表达、哪些消息只是「界面时间线事件」、消息怎么读写与被观察，都在这里定义。持久化实现由数据库插件提供，其他插件只依赖协议。

### 核心协议

| 协议 | 说明 |
|------|------|
| `MessageManaging` | 消息读写能力：查询、分页、插入 / 更新 / 删除、按日聚合统计、工具结果回填、观察者注册 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `Message` | 消息模型：角色、正文、回合 ID、metadata、错误标记，以及供应商 / 模型、用量、延迟、思考内容、工具调用等渲染元数据 |
| `MessageRole` | 角色枚举：`system`、`user`、`assistant`、`tool`、`error`、`status` |
| `MessageToolCall` | 工具调用展示快照：名称、参数、结果、面向用户的描述、授权状态 |
| `MessageToolResult` | 工具调用结果：正文、耗时、是否错误、图片附件、是否等待用户回答、交互状态 |
| `MessageToolInteractionState` | 工具交互状态：`waiting` / `answered(String)` |
| `MessageImageAttachment` | base64 图片附件（`data` + `mimeType`） |
| `MessageChange` | 结构化变化事件：`inserted`、`persisted`、`updated`、`deleted`、`cleared` |
| `MessageChangeObserverHandle` / `MessageInsertedObserverHandle` | 两种观察者句柄协议 |
| `MessageTimelineEvent` | 时间线事件常量与判定（上下文压缩、Agent 重试、模型切换、Finder / HTML 画布 / 测速 / 设备卡片、子代理委托等） |
| `CollapsedContentBlock` | 正文里被折叠成 chip 的一段内容的区间与标题 |
| `CollapsedContentBlockMetadata` | 折叠块在 `Message.metadata` 中的编解码与区间归一化 |
| `CollapsedContentChipStyle` | 折叠 chip 的共享视觉规格（圆角、内边距、字号、描边等） |
| `UserImageAttachment` / `UserFileAttachment` | 用户侧图片 / 文件附件模型 |
| `UserAttachmentMetadata` | 附件在 `Message.metadata` 中的编解码与追加 |
| `UserFileAttachmentLoader` / `UserAttachmentSnapshotStore` | 附件读取与二进制快照落盘 |
| `ImageBase64Decoder` | 带缓存与容量上限的 base64 图片解码器 |
| `DefaultMessageManager` | 内存实现（测试 / 预览用） |

### 行为要点

- `Message` 的 `Codable` 实现对历史数据做了兼容：缺失 `imageAttachments` 视为空数组，缺失 `awaitingUserResponse` 视为 `false`，缺失 `authorizationState` 视为 `pendingAuthorization`。
- `MessageTimelineEvent.isTimelineEvent(_:)` 判定哪些消息只属于界面时间线，**不应重新发送给 LLM**。
- `MessageTimelineEvent.compactionNetTokens(for:)` = 压缩节省（估算）− 摘要消耗，任一端缺失时为 `nil`。
- `CollapsedContentBlock.start` / `length` 是 **Character 偏移**而非 UTF-16；落库前必须经 `normalizedBlocks(from:contentLength:)` 校验，丢弃越界与重叠区间。
- `MessageManaging` 提供了大量默认实现（分页、统计、观察者），自定义实现只需覆盖必须的能力。

### 目录结构

```
Sources/ProviderMessage/
├── MessageModels.swift            # Message 及工具调用 / 结果模型
├── MessageManaging.swift          # 读写协议、变化事件与默认实现
├── MessageTimelineEvents.swift    # 时间线事件常量与判定
├── CollapsedContentBlocks.swift   # 折叠块模型与 metadata 编解码
├── CollapsedContentChipStyle.swift # 折叠 chip 视觉规格
├── UserAttachments.swift          # 用户附件模型、编解码与快照
├── ImageBase64Decoder.swift       # base64 图片解码缓存
└── DefaultMessageManager.swift    # 内存实现
```

## 依赖与集成

- `LumiProviders` → `ProviderConversation`：会话标识与消息所属会话。

```swift
dependencies: [
    .package(path: "../ProviderMessage"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderMessage"]),
]
```

### 使用示例

```swift
import ProviderMessage

// 通过内核解析 Provider
guard let messages = kernel.resolveProvider((any MessageManaging).self) else {
    return
}

// 插入一条带工具调用的助手消息
let message = Message(
    conversationID: conversationID,
    role: .assistant,
    content: "我来读取一下配置文件。",
    providerID: "anthropic",
    modelName: "claude-sonnet-4",
    toolCalls: [
        MessageToolCall(
            id: "call_1",
            name: "read_file",
            arguments: #"{"path":"Package.swift"}"#,
            displayDescription: "读取 Package.swift"
        )
    ]
)
messages.insertMessage(message, to: conversationID)

// 订阅结构化变化
let handle = messages.addMessageChangeObserver { change in
    if case .inserted(let msg, _) = change {
        print("新消息：\(msg.role.rawValue)")
    }
}
defer { handle.cancel() }
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderMessage.git
cd LumiProviderMessage && swift test
```
