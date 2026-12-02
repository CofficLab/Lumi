# PluginAppIconDesigner

App 图标设计插件：把 App 图标建模成一份**分层矢量文档**（背景 + 多个图层），交给 Agent 通过工具直接编辑，
并在应用内实时预览，最终导出为 Xcode 26 的 `AppIcon.icon`、传统 `.appiconset` 或 SVG。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAppIconDesigner`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `IconDocument` | 图标文档：`schemaVersion` / `id` / `title` / `width` / `height` / `background` / `layers` / 时间戳，`Codable` |
| `IconLayer` | 图层：`shape` + `fill` + `stroke` + `opacity` + `transform` + `shadow` + `blurRadius` |
| `IconShape` | 图形枚举：`rectangle` / `circle` / `capsule` / `triangle` / `line` / `symbol`（SF Symbol）/ `text` |
| `IconPaint` | 填充枚举：`color` / `linearGradient` / `radialGradient`（配合 `IconUnitPoint` 归一化坐标） |
| `IconStroke`、`IconTransform`、`IconShadow` | 描边、变换（平移 / 缩放 / 旋转）、阴影 |
| `IconPreset` / `IconPresetLibrary` | 内置预设：`gradient-symbol`、`glass-tile`、`neon-ring`、`developer-tool`、`minimal-mono` |
| `IconDocumentStore` | 文档仓库（`ObservableObject`）：项目内列表、选中、增删改图层、撤销 / 重做、落盘 |
| `IconDocumentSanitizer` | 归一化：画布尺寸钳制到 16–4096、图层数上限 256、颜色十六进制规范化 |
| `IconDocumentLinter` / `IconDocumentLintReport` | 导出前校验，产出 error / warning，`isExportable` 决定是否放行导出 |
| `IconSVGRenderer` | 把文档渲染成 SVG 文本（SF Symbol 无矢量表示时栅格化） |
| `IconSwiftUIViewRenderer` | 把文档渲染成 SwiftUI `View` 用于画布预览 |
| `AppIconExportService` | 导出传统 macOS `.appiconset`（10 个尺寸槽位 + `Contents.json`） |
| `IconComposerExportService` | 导出 Xcode 26 可编译的 `AppIcon.icon`（Icon Composer manifest） |
| `AppIconArtifact` / `AppIconArtifactStore` | 候选图产物登记（外部图片 → 可被导出的 artifact） |
| `IconScope` | 存储作用域，目前为 `.project`（项目内 `.lumi/app-icon-designer`） |
| `IconDesignReviewLLMProviding` | 宿主注入的设计评审能力协议，供 `review_icon` 使用 |
| `AppIconDesignerPlugin` | `SuperPlugin` 入口：注册工具 / Rail / ActivityBar / Docs / Skill / Agent Rule |

### Agent 工具

| 工具 | 说明 |
|------|------|
| `list_icon_documents` | 列出项目内的图标文档 |
| `create_icon_document` | 新建图标文档 |
| `apply_icon_preset` | 用内置预设生成文档 |
| `load_icon_document` | 按 ID 载入文档 |
| `save_icon_document` | 保存文档到项目存储 |
| `set_icon_background` | 设置背景（纯色 / 渐变） |
| `add_icon_shape` | 新增图形图层 |
| `update_icon_shape` | 更新图层图形几何 |
| `update_icon_layer` | 更新图层填充 / 描边 / 变换 / 阴影等属性 |
| `lint_icon_document` | 校验文档，列出 error 与 warning |
| `preview_icon` | 渲染预览图供模型视觉检查 |
| `export_icon_svg` | 导出 SVG 文本 |
| `export_app_icon` | 导出 `AppIcon.icon` / `.appiconset` 到指定目录 |
| `register_app_icon_artifact` | 登记候选图片为 artifact |
| `review_icon` | 借助宿主 LLM 做视觉设计评审 |

所有工具都通过 `ConversationScopedIconTool` 包装，**按「调用所属对话绑定的项目」读写**，
避免多对话并行时把文档写进另一个项目。

### 目录结构

```
Sources/PluginAppIconDesigner/
├── AppIconDesignerPlugin.swift        # SuperPlugin 入口与 Provider 装配
├── AppIconDesignerRuleContributor.swift  # Agent Rule 贡献者
├── AppIconDesignerSkillContributor.swift # Skill 贡献者
├── Models/
│   ├── IconDocument.swift              # 文档 / 图层 / 形状 / 填充模型
│   ├── IconPreset.swift                # 内置预设库
│   └── AppIconArtifact.swift           # 候选图产物模型
├── Services/
│   ├── IconDesignerRuntime.swift       # 运行时：项目目录、store 隔离、评审服务注入
│   ├── IconDocumentStore.swift         # 文档仓库与撤销 / 重做
│   ├── IconDocumentFileStore.swift     # 磁盘读写
│   ├── IconDocumentSanitizer.swift     # 输入归一化
│   ├── IconDocumentLinter.swift        # 导出前校验
│   ├── IconSVGRenderer.swift           # SVG 渲染
│   ├── AppIconExportService.swift      # 传统 .appiconset 导出
│   ├── IconComposerExportService.swift # Xcode 26 AppIcon.icon 导出
│   ├── AppIconArtifactStore.swift      # 候选图产物登记
│   └── IconRenderSupport.swift         # 颜色 / 渐变 → SwiftUI Color 转换
├── Tools/                              # 15 个 SuperAgentTool + IconToolSupport
├── ViewModels/AppIconDesignerViewModel.swift
├── Views/                              # 画布、Rail、任务选择、关于页、手册
└── Observers/IconDesignerProjectObserver.swift # 监听当前项目切换
```

### 行为要点

- 插件 ID `com.coffic.lumi.plugin.app-icon-designer`，`order = 79`，策略 `disabledByDefault`（在设置里显式开启）。
- 文档存放在当前项目 `.lumi/app-icon-designer` 下；对话绑定的项目与 UI 当前项目不同时使用**隔离的 store 实例**，
  避免跨项目串写。
- 编辑由 Agent 驱动，UI 负责预览、选择与导出入口。
- 导出前强制 lint，命中 error 直接拒绝导出。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginAppIconDesigner"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAppIconDesigner"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` / `PluginMetadata` / `KernelCoreContainer` 内核契约 |
| `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolArgument` / `ToolCallResult` |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderProject` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` / `ProviderPromptSuggestion` / `ProviderSkill` / `ProviderAgentRules` |
| `ProviderToolManager` | Agent 工具注册与撤回 |
| `LumiUI` | 设计系统组件（工具栏、按钮、空状态等） |
| `LumiLocalizationKit` | 本地化文案（`Resources/Localizable.xcstrings`） |
| `LumiLoggingKit` | 日志（`SuperLog`） |

### 使用示例

```swift
import PluginAppIconDesigner

// 用内置预设生成一份图标文档
let store = IconDocumentStore.shared
let document = store.createDocument(
    from: IconPresetLibrary.neonRing,
    title: "My App Icon",
    scope: .project
)

// 追加一个图层
store.addLayer(
    IconLayer(name: "Badge", shape: .circle(cx: 780, cy: 240, radius: 90), fill: .color("#22d3ee")),
    documentId: document.id,
    scope: .project
)

// 校验并导出 Xcode 26 可用的 AppIcon.icon
let report = IconDocumentLinter().lint(store.selectedDocument!)
precondition(report.isExportable)

let result = try await IconComposerExportService().export(
    document: store.selectedDocument!,
    outputDirectory: URL(fileURLWithPath: "/tmp/IconExport"),
    name: "AppIcon"
)
print(result.iconURL.path)
```

## Testing

From this package directory:

```sh
swift test
```
