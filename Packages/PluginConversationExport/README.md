# PluginConversationExport

会话导出插件：把当前会话导出为自包含的 HTML 文件，支持「调试」与「分享」两套预设。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationExport`。宿主通过
> `.product(name: "PluginConversationExport", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationExport`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话导出插件（插件 ID `com.coffic.lumi.plugin.conversation-export`，`order = 86`，
`policy = .enabledByDefault`）。它在 Chat 工具栏贡献一个导出入口，
点击后选择导出预设，生成一份自包含 HTML 文件并唤起系统保存面板。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationExportPlugin` | 插件入口：安装 / 撤回导出条目，管理 ViewModel 生命周期 |
| `ConversationExportViewModel` | 导出编排：快照会话、选择预设、后台生成、弹出保存面板 |
| `ConversationExportMode` | 导出预设：`debug`（保留全部技术细节）/ `share`（只保留可见内容） |
| `ConversationExportSnapshot` | 导出快照：会话元信息 + 消息列表 + 导出时刻 |
| `PreparedConversationExport` | 生成结果：HTML 数据 + 建议文件名 |
| `ConversationHTMLExporter` | 导出器：排序、去重、渲染元信息与消息，产出 HTML |
| `ConversationHTMLDocument` | `FileDocument` 包装（`UTType.html`），用于系统保存面板 |
| `ConversationExportToolbarView` / `ConversationExportPopoverView` | 工具栏入口与预设选择弹层 |

### 目录结构

```text
Sources/PluginConversationExport/
├── ConversationExportPlugin.swift      # 插件入口
├── ConversationExportViewModel.swift   # 导出编排
├── Export/
│   ├── ConversationExportMode.swift    # 导出预设
│   ├── ConversationHTMLDocument.swift  # FileDocument 包装
│   └── ConversationHTMLExporter.swift  # HTML 生成
├── Views/
│   ├── ConversationExportToolbarView.swift
│   └── ConversationExportPopoverView.swift
└── PluginLocalization.swift
```

### 能力要点

- **两套预设**：
  - `debug`：保留推理、工具调用、ID、路径等全部技术细节，用于排障；
  - `share`：只保留用户与助手的可见内容，隐藏技术细节，用于分享。
- **工具结果去重**：同一条工具结果会被生产流程同时写入嵌套 `toolCalls` 与独立的
  `.tool` 消息。`debug` 模式按 `toolCallID` 去重，避免导出里出现两份相同结果。
- **离线生成**：HTML 生成在 `Task.detached(priority: .userInitiated)` 中执行，
  不阻塞主线程；生成期间若切换了会话，结果会被丢弃（校验 `selectedConversationID`）。
- **运行时启停**：插件实现 `onEnable` / `onDisable`。内核在运行时禁用插件时只撤回
  **显式登记**的贡献，不会替插件清理 Provider 侧的写入；导出按钮是通过
  `chat.addBarItems` 直接写进 ChatSection 的、不带内核贡献归属，
  因此必须在 `onDisable` 里显式 `removeBarItem`，否则设置里显示「已禁用」后
  导出按钮仍在工具栏上，ViewModel 仍能生成并打开导出文件。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation`、`ProviderToast` |
| `LumiProviderMessage` | `ProviderMessage`：消息快照 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationExport", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationExportPlugin()`。

### 使用示例

```swift
import PluginConversationExport

// 宿主装配插件：注册 Chat 工具栏的导出入口
try kernel.registerPlugin(ConversationExportPlugin())

// 导出预设（插件内部使用）：
// ConversationExportMode.debug   // 保留推理 / 工具调用 / ID / 路径
// ConversationExportMode.share   // 只保留用户与助手的可见内容
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：导出预设差异、工具结果去重、HTML 生成与转义、运行时禁用时撤回入口。
