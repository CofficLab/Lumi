# PluginChatFileAttachment

聊天文件附件插件：在聊天 Action Bar 提供「添加文件」按钮，把选中的文件加入待发送附件池。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginChatFileAttachment`。宿主通过
> `.product(name: "PluginChatFileAttachment", package: "LumiChat")` 引用。

## Package

- Product: `PluginChatFileAttachment`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

文件附件插件（插件 ID `com.coffic.lumi.plugin.chat-file-attachment`，`order = 81`，
`policy = .alwaysOn`，沿用旧版插件 ID）。它在 Chat 分区 Action Bar 的 leading 位置
注册回形针按钮，点击弹出 `.fileImporter` 文件选择器，用户选择的任意文件
经 `MessageSendingProviding` 进入待发送附件挂起池。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ChatFileAttachmentPlugin` | 插件入口：解析 Provider、构造能力适配器、注册 Action Bar 按钮 |
| `ChatFileAttachmentCapability` | 按钮所需的最小能力边界（协议） |
| `ChatFileAttachmentCapabilityAdapter` | 把发送 / 输入区 / 会话 Provider 收窄为上述能力 |
| `ChatFileAttachmentButton` | 回形针按钮视图：文件选择器与附件读取流程 |

### 目录结构

```text
Sources/PluginChatFileAttachment/
├── PluginChatFileAttachment.swift              # 插件入口
├── Capabilities/
│   └── ChatFileAttachmentCapability.swift      # 能力边界 + Adapter
├── Views/
│   └── ChatFileAttachmentButton.swift           # 附件按钮
└── PluginLocalization.swift
```

### 能力要点

- **能力边界**：View 不再直接持有 `KernelCoreContainer` 解析 Provider，
  只面向 `ChatFileAttachmentCapability` 编程；Provider 的解析与适配在插件入口完成。
- **会话身份校验**：附件读取写回前必须比对选择时捕获的会话 ID，
  避免读取期间用户切换会话，附件被写到别的会话里。
- **在途读取计数**：`beginAttachmentRead` / `endAttachmentRead` 让发送入口知道
  「还有附件正在读」，读完后才允许提交，避免附件还没加载完就被发出去。
- **读取失败即中止**：`recordAttachmentReadFailure` 使等待中的发送**中止**，
  而不是降级为纯文本——避免用户以为文件已附上，实际只发了一句空话。
- **职责边界**：图片与文件的**拖放**附件管线由 `PluginConversationInput` 负责，
  两者复用同一个发送器接口，不重复实现。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册按钮）、`ProviderConversation`、`ProviderConversationInput` |
| `LumiProviderMessage` | `ProviderMessage` |
| `LumiProviderMessageSender` | `ProviderMessageSender`：待发送附件池与读取窗口 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginChatFileAttachment", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ChatFileAttachmentPlugin()`。

### 使用示例

```swift
import PluginChatFileAttachment

// 宿主装配插件：注册 Action Bar 的回形针按钮
try kernel.registerPlugin(ChatFileAttachmentPlugin())

// 附件加入待发送池由发送 Provider 承担（插件内部使用）：
// sender.addFileAttachment(attachment)
// sender.beginAttachmentRead() / sender.endAttachmentRead()
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：插件注册 / 卸载、文件选择后的附件入池、会话切换时的身份校验、
读取失败的发送中止语义。
