# PluginCodeEditor

在 Lumi 内提供一块 **VS Code 风格的工作区**：左侧文件树、右侧对话，中间是当前选中文件的编辑表面，支持语法高亮、选区右键「发送到对话」，并跟随应用主题切换配色。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginCodeEditor`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `CodeEditorPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.code-editor`，`order = 82`，分类 `.editor`，策略 `.disabledByDefault` |
| `CodeEditorViewModel` | 编辑器最小状态模型：持有 `EditorProviding`，跟踪 `currentFileURL` 并驱动打开/关闭文档 |
| `EditorWorkbenchView` | 工作区视图：把 `EditorSurfaceProviding` 的编辑器视图嵌入内容区 |
| `SendSelectionToConversationContributor` | 编辑器右键菜单贡献者：把当前选区送进聊天输入框 |
| `CodeEditorThemeAdapter` | 应用主题 → 编辑器语法色板的映射（包内可见） |
| `CodeEditorThemeObserver` | 监听 `ThemeProviding` 与系统外观变化，同步编辑器主题（包内可见） |
| `CodeEditorProjectObserver` | 转发 `ProjectProviding` 的 `currentFileChanged` 事件（包内可见） |
| `CodeEditorAboutView` / `CodeEditorManualView` | 关于页与使用手册 |

### 安装的贡献

`installContributions(kernel:)` 在 `onBoot` 与 `onEnable` 时安装、`onDisable` / `onShutdown` 时卸载：

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 活动栏条目 `com.coffic.lumi.plugin.code-editor.entry` | `ActivityBarProviding` | 激活时切换工具栏/侧栏可见类别、打开 Chat、设置宽度档案并把 `EditorWorkbenchView` 设为内容视图 |
| 编辑器扩展包 `EditorContributionBundle` | `EditorProviding.extensions` | 携带右键菜单贡献者 `SendSelectionToConversationContributor` |
| 关于页 + 使用手册 | `DocsViewProviding` | 在 `onRegister` 中加入、`onUnregister` 中移除（即使插件默认禁用也能在设置里查看） |

### 行为要点

- **依赖声明**：插件声明依赖 `com.coffic.lumi.plugin.editor-host` 与 `com.coffic.lumi.plugin.project-file-tree`。
- **工作区布局**：Code Editor 激活时是唯一显示 ContentHeader 的工作区；侧栏只显示 `.fileTree` 类别，Chat 可见并设置激活上下文 `ChatContext`。
- **宽度档案**：侧栏宽度建议 `240/300/440`，Chat 宽度建议 `300/360/560`，宽度持久化在插件数据目录下的 `rail-view-width.plist` 与 `chat-section-width.plist`。
- **文件切换**：`ProjectProviding` 的当前文件是唯一来源，变化时打开对应文档（`EditorOpenRequest(uri:kind: .activate)`）；清空当前文件则关闭活动标签（`.discardChanges`）。
- **主题同步**：`CodeEditorThemeAdapter` 把 `ProviderTheme.LumiTheme` 的语义色板（accent/text/background）映射成 `EditorSyntaxPalette`；主题为 `.system` 时同时注册深浅两套。系统外观变化（`AppleInterfaceThemeChangedNotification`）会重新同步；插件卸载时恢复默认 `xcode-dark`。
- **选区发送**：右键菜单项「Send to Conversation」把选区（连同文件路径、项目根、语言、行范围）整理成消息负载递交到聊天输入框；**只准备消息、不直接发送**，用户可在发送前补充指令。选区短于 `collapseThreshold`（400 字符）时按纯文本插入，更长则折叠成 chip。
- **可禁用**：插件策略为 `.disabledByDefault`，需要用户在设置中开启。

### 目录结构

```
Sources/PluginCodeEditor/
├── CodeEditorPlugin.swift                   # 插件入口与贡献安装/卸载
├── CodeEditorViewModel.swift                # 当前文件状态与文档打开/关闭
├── SendSelectionToConversationContributor.swift  # 右键「发送到对话」
├── CodeEditorAboutView.swift                # 关于页
├── CodeEditorManualView.swift               # 使用手册
├── CodeEditorLocalization.swift             # 本地化入口
├── Theme/CodeEditorThemeAdapter.swift       # 应用主题 → 语法色板
├── Workbench/EditorWorkbenchView.swift      # 工作区视图
└── Observers/
    ├── CodeEditorProjectObserver.swift       # 当前文件变化转发
    └── CodeEditorThemeObserver.swift        # 主题/系统外观同步
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `ProviderEditor`（本地 `../ProviderEditor`） | `EditorProviding` / `EditorSurfaceProviding` / `EditorContributionBundle` / `EditorSyntaxPalette` 等编辑器契约 |
| `PluginCodeEditorHost`（本地 `../PluginCodeEditorHost`） | 编辑器宿主插件（编辑表面实现） |
| `LumiProviders` → `ProviderActivityBar` | `ActivityBarProviding`，活动栏条目 |
| `LumiProviders` → `ProviderContentView` / `ProviderRootView` / `ProviderRailView` | 内容视图、根视图、侧栏可见性与宽度 |
| `LumiProviders` → `ProviderChatSection` | `ChatSectionProviding`，Chat 上下文与宽度 |
| `LumiProviders` → `ProviderConversationInput` / `ProviderConversationInputBlock` | 聊天输入框与输入块（chip）递交 |
| `LumiProviders` → `ProviderToolbar` / `ProviderDocsView` / `ProviderProject` / `ProviderStorage` / `ProviderTheme` | 工具栏类别、文档页、项目、插件数据目录、应用主题 |
| `LumiProviderConversationInputBlock` → `ProviderConversationInputBlock` | 输入块契约 |
| `LumiUI` | 通用 UI 组件（`LumiTheme`、`LandingHero`、`ManualHeader` 等） |
| `LumiLocalization` → `LumiLocalizationKit` | 本地化 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginCodeEditor"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginCodeEditor"]),
]
```

### 使用示例

```swift
import PluginCodeEditor
import ProviderEditor

// 在宿主中注册插件
let plugin = CodeEditorPlugin()
kernel.registerPlugin(plugin)

// 编辑器能力通过 Provider 契约使用
let editor = kernel.resolveProvider(EditorProviding.self)!
let viewModel = CodeEditorViewModel(editor: editor)
viewModel.updateCurrentFile(URL(fileURLWithPath: "/path/to/main.swift"))

// 选区发送到对话：作为编辑器扩展包的一部分被调用
let contributor = SendSelectionToConversationContributor(
    conversationInput: kernel.resolveProvider((any ConversationInputProviding).self),
    conversationBlocks: kernel.resolveProvider((any ConversationInputBlockProviding).self)
)
```

## Testing

From this package directory:

```sh
swift test
```
