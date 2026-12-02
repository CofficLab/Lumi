# ProviderConversationInputBlock

跨插件递交「折叠内容块」的契约包：让插件把一段长文本以内联 chip 的形式交给对话输入框，而不是把大段纯文本直接塞进草稿。

## Package

- Product: `ProviderConversationInputBlock`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了「生产方 → 输入框」这一条单向通道的协议。生产方（例如代码编辑器把选区发送到对话）只负责描述内容，不关心输入框如何渲染；输入插件是唯一的消费者，负责按 `collapseThreshold` 决定折叠成内联 chip 还是按纯文本插入，并在发送时还原成完整文本。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ConversationInputBlockProviding` | 递交折叠内容块的能力：`submit(_:)` 提交块，`addObserver(_:)` 订阅事件 |
| `ConversationInputBlockObserverHandle` | 观察者句柄协议，调用 `cancel()` 取消订阅 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ConversationInputBlock` | 内容块数据：`id`、`text`（完整文本）、`title`（chip 上的一行标题）、`systemImage`（SF Symbol 名）、`collapseThreshold`（折叠阈值） |
| `ConversationInputBlockProvidingEvent` | 事件枚举，目前只有 `blockSubmitted(ConversationInputBlock)` |
| `NoopConversationInputBlockObserverHandle` | 空实现句柄 |
| `DefaultConversationInputBlockProvider` | 内存实现：广播给消费方，并在消费方注册前缓冲块 |

### 行为要点

- `shouldCollapse` 只在正文非空且 `text.count >= collapseThreshold` 时为真；`collapseThreshold == 0` 表示任何非空文本都折叠。
- `submit(_:)` 会忽略空正文或空标题的块。
- `DefaultConversationInputBlockProvider` 在还没有观察者时把块缓存在缓冲区，第一个观察者注册时补投，避免插件启动顺序导致内容静默丢失。

### 目录结构

```
Sources/ProviderConversationInputBlock/
├── ConversationInputBlockProviding.swift  # 内容块、事件、协议与空句柄
└── DefaultConversationInputBlockProvider.swift  # 内存实现（广播 + 缓冲补投）
```

## 依赖与集成

无外部依赖。

```swift
dependencies: [
    .package(path: "../ProviderConversationInputBlock"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderConversationInputBlock"]),
]
```

### 使用示例

```swift
import ProviderConversationInputBlock

// 生产方：把一段选区交给输入框
guard let provider = kernel.resolveProvider((any ConversationInputBlockProviding).self) else {
    return
}

provider.submit(
    ConversationInputBlock(
        text: selectedText,
        title: "选中的代码",
        systemImage: "curlybraces",
        collapseThreshold: 40
    )
)

// 消费方（输入插件）：接收事件并决定如何插入
let handle = provider.addObserver { event in
    guard case .blockSubmitted(let block) = event, block.shouldCollapse else { return }
    insertInlineChip(title: block.title, systemImage: block.systemImage)
}
defer { handle.cancel() }
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderConversationInputBlock.git
cd LumiProviderConversationInputBlock && swift test
```
