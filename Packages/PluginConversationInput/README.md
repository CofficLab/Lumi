# PluginConversationInput

会话输入框插件：聊天输入区、附件预览区、发送动作栏与编辑重发能力。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationInput`。宿主通过
> `.product(name: "PluginConversationInput", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationInput`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

输入区插件（插件 ID `com.coffic.lumi.plugin.conversation-input`，`order = 83`，
`policy = .alwaysOn`）。它在 Chat 分区底部注册三个条目：附件预览区（order 899）、
固定输入框（order 900）以及发送动作栏，负责草稿、附件、发送、停止与编辑重发。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationInputPlugin` | 插件入口：解析 Provider、装配能力 / ViewModel / 观察者、注册 ChatSection 条目 |
| `ConversationInputCapability` / `…Adapter` | 收窄输入 / 发送 / 会话 / 会话状态 / 编辑 / LLM 管理的调用面 |
| `ConversationInputViewModel` | 输入框主状态：草稿、附件、发送、拖放分流、折叠块 |
| `SendActionBarViewModel` / `SendActionBarState` | 发送动作栏状态：可发送、发送中、停止 |
| `MessageEditSession` | 编辑重发会话状态 |
| `LocalModelMemoryWarning` | 本地模型内存告警能力 |
| `ChatInputEditorView` / `ComposerView` / `ComposerSurface` | 输入框视图与组合表面 |
| `AttachmentPreviewView` | 附件预览区视图 |
| `SendButton` / `StopButton` / `SendActionBarButton` | 动作按钮与发送按钮 |
| `EditSessionBanner` | 编辑模式提示条 |
| `DroppedItemResolver` | 把 `NSItemProvider` 还原为本地文件 URL |
| `AttachmentImageDecoder` | 图片附件解码（后台执行） |

### 目录结构

```text
Sources/PluginConversationInput/
├── ConversationInputPlugin.swift        # 插件入口
├── Capabilities/
│   ├── ConversationInputCapability.swift # 能力边界 + Adapter
│   └── LocalModelMemoryWarning.swift
├── Observers/
│   ├── ConversationInputObserver.swift
│   ├── ActionBarInputObserver.swift
│   ├── ActionBarConversationObserver.swift
│   ├── SendActionBarConversationObserver.swift
│   └── EditSessionObserver.swift
├── Editor/
│   ├── ChatInputEditorView.swift        # 输入框视图
│   ├── ChatInputEditorRules.swift        # 输入规则
│   ├── ComposerView.swift
│   ├── DroppedItemResolver.swift        # 拖放项解析
│   ├── PasteChipPalette.swift
│   ├── InputActionButtonMetrics.swift
│   └── InputErrorView.swift
├── Services/
│   └── AttachmentImageDecoder.swift
├── ViewModels/
│   ├── ConversationInputViewModel.swift
│   ├── SendActionBarViewModel.swift
│   ├── SendActionBarState.swift
│   └── MessageEditSession.swift
└── Views/
    ├── ConversationInputView.swift
    ├── ComposerSurface.swift
    ├── AttachmentPreviewView.swift
    ├── AttachmentPreviewDropTypes.swift
    ├── AttachmentPreviewAccessibility.swift
    ├── ActionButtons.swift
    ├── SendActionBarButton.swift
    ├── EditSessionBanner.swift
    └── SendActionBarAccessibility.swift
```

### 能力要点

- **拖放：两个落点，一套规则**

  | 落点 | 实现 | 说明 |
  | --- | --- | --- |
  | 输入框 | AppKit `NSTextView.performDragOperation` | 从 `NSPasteboard` 读 `NSURL` / `NSString` |
  | 附件预览区 | SwiftUI `.onDrop` | 从 `NSItemProvider` 读数据表示，只接受 `.fileURL` |

  两处走的是**两套拖放 API**，但分流规则必须一致，因此规则收敛在
  `ConversationInputViewModel.attach(droppedURL:)` 一处：目录 → 路径插入输入框文本，
  图片 → 图片附件池，其他文件 → 文件附件池。

- **`NSItemProvider` 不是 `Sendable`**，不能捕获进 `Task`；解析因此走回调式 API，
  在主线程交付结果。
- **预览区 `.onDrop` 只能声明 `.fileURL`**：SwiftUI 会按声明的类型给
  `NSItemProvider` 降级并丢弃其余表示——声明含 `.image` 时，拖入 PNG 会降级成
  `public.png`，`public.file-url` 随之丢失，拖放随即静默失败。
  纯文本路径请拖到输入框，那条路直接读 `NSPasteboard`，不受降级影响。
- **发送按钮的文本来源**：`ActionBarInputObserver`（`addTextObserver`）只覆盖逐键输入。
  因此「直接写入」也接到按钮上，否则粘贴、语音输入与 UI 测试的 `typeText`
  会让按钮停在 disabled。
- **草稿提交窗口**：附件编码期间 `isCommittingDraft` 为 true，
  `send()` 必须忽略重复触发，`canSend` 也为 false——
  正文此时还没清空，不挡的话同一条草稿会被当成新消息再提交一次。
  该标记的范围只覆盖提交阶段，`startTurn` 之前必须复位。
- **折叠块属于草稿状态**：`collapsedBlocks` 放在能力层而不是某一个 ViewModel，
  因为**两条发送路径**（回车发送与发送按钮）都要用到它。
- **在途附件读取**：发送前需等待全部在途附件读取结束；
  窗口内至少一次读取失败时，中止本次发送而不是降级为纯文本。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`、`ProviderConversation`、`ProviderConversationInput`、`ProviderConversationState` |
| `LumiProviderConversationInputBlock` | `ProviderConversationInputBlock`：折叠内容块 |
| `LumiProviderMessage` | `ProviderMessage` |
| `LumiProviderMessageSender` | `ProviderMessageSender`：发送与附件挂起池 |
| `LumiProviderLLMManager` | `LLMManaging`：本地模型发送确认 |
| `LumiKitLLM` | `KitLLM` |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationInput", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationInputPlugin()`。

### 使用示例

```swift
import PluginConversationInput

// 宿主装配插件：注册附件预览区、输入框与发送动作栏
try kernel.registerPlugin(ConversationInputPlugin())

// 发送链路（插件内部）：
// capability.commitUserMessage(text,
//                               imageAttachments: pendingImageAttachments,
//                               fileAttachments: pendingFileAttachments,
//                               collapsedBlocks: collapsedBlocks,
//                               conversationID: selectedConversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：输入规则（IME 合成、发送 / 清除）、高度稳定性、草稿在会话切换时的保留、
拖放分流与顺序、附件预览与移除、折叠块、编辑会话、发送动作栏的可用态、
本地化完整性。
