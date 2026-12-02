# PluginConversationFork

会话分叉插件：把当前会话浓缩成一段摘要，接到一个新会话里继续写。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationFork`。宿主通过
> `.product(name: "PluginConversationFork", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationFork`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话分叉插件（插件 ID `com.coffic.lumi.plugin.conversation-fork`，`order = 80`，
`policy = .alwaysOn`，沿用旧版插件 ID）。用户在 Action Bar 点击「续接到新对话」，
先看到一份「将被带走的上下文」预览，确认后用**当前模型**生成历史摘要
（失败则回退为本地精简摘要），创建新对话，把摘要作为首条 user 消息注入并自动续写。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationForkPlugin` | 插件入口：装配摘要器与协调器，按「是否有选中对话」动态挂载按钮 |
| `ConversationForkCoordinator` | 执行器：读历史 → 摘要 → 建对话 → 发消息启动回合；产出预览与结果 |
| `ConversationSummarizer` | 摘要器：优先调 LLM 生成摘要，失败回退本地精简摘要 |
| `ConversationForkPreviewModel` | 弹窗预览状态：锁定源对话、代次校验 |
| `ConversationForkPreview` | 预览数据：标题、消息条数、请求条数、末条请求、模型、项目 |
| `ConversationForkButton` / `ConversationForkPopoverContent` | Action Bar 按钮与确认弹窗 |
| `ConversationForkSelectionObserver` | 观察选中会话：有选中才把按钮放进 Action Bar |

### 目录结构

```text
Sources/PluginConversationFork/
├── ConversationForkPlugin.swift              # 插件入口
├── ConversationForkCoordinator.swift         # 分叉执行器
├── ConversationSummarizer.swift              # 摘要生成 + 回退
├── ConversationForkPreviewModel.swift        # 弹窗预览状态
├── ConversationForkButton.swift              # Action Bar 按钮
├── ConversationForkPopoverContent.swift      # 确认弹窗
├── Observers/
│   └── ConversationForkSelectionObserver.swift # 按选中态挂载 / 摘除按钮
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **预览与摘要同口径**：预览里的条数来自 `ConversationSummarizer.filteredMessages`，
  与真正被摘要的内容一致，避免弹窗显示的数量和实际带走的对不上。
- **源对话在弹窗打开时锁定**：`ConversationForkPreviewModel.open(for:)` 记录
  `target`，确认分叉以它为准，不跟随当前选中对话。
- **代次校验**：预览加载是异步链路，期间用户可能关掉弹窗又重开（源对话随之切换）。
  每次打开递增代次，写回前比对；旧请求结果直接丢弃——
  否则弹窗会显示 A 的上下文，而确认按钮实际分叉的是 B。
- **摘要永不卡死**：LLM 不可用或失败时回退为本地拼装的精简摘要，
  结果里用 `usedFallback` 标记。
- **摘要预算**：参与摘要最多 60 条消息、单条正文截断 4000 字符、
  附件文本 1500 字符、工具参数 800 字符、工具结果 1500 字符、
  回退摘要保留最近 12 条工具事件。
- **失败分类**：`ForkError.emptyConversation`（无可摘要内容）与
  `ForkError.createFailed`（新建对话失败）。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册 Action Bar 条目）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：历史消息快照 |
| `LumiProviderMessageSender` | `ProviderMessageSender`：把摘要作为首条消息发出并启动回合 |
| `LumiProviderLLMManager` | `LLMManaging`：用当前模型生成摘要 |
| `LumiProviderAgentLoop` | `ProviderAgentLoop` |
| `LumiProviderLifecycleHooks` | `ProviderLifecycleHooks` |
| `LumiKitLLM` | `KitLLM`：LLM 消息类型 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationFork", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationForkPlugin()`。

### 使用示例

```swift
import PluginConversationFork

// 宿主装配插件：按选中态动态挂载「续接到新对话」按钮
try kernel.registerPlugin(ConversationForkPlugin())

// 分叉链路（插件内部）：
// 1. coordinator.preview(for: conversationID)  取预览
// 2. summarizer 摘要（LLM 失败则本地回退）
// 3. conversations.createConversation(...)     建新对话
// 4. sender.sendMessage(...)                   注入摘要并自动续写
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：预览与摘要的口径一致性、LLM 失败时的回退摘要、源对话锁定与代次校验、
按钮按选中态挂载 / 摘除。
