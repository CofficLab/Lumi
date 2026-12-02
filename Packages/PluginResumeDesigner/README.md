# PluginResumeDesigner

简历排版插件：把简历建模成一份 **HTML 文档 + manifest**，用内置模板起步，
由 Agent 逐段改写内容与样式，并在应用内实时预览，最终导出为**矢量 PDF**（文字可选中、字体内嵌）或按 DPI 栅格化的 PNG。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginResumeDesigner`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `ResumeDesignerPlugin` | `SuperPlugin` 入口：注册工具 / Rail / ActivityBar / Docs / Skill / Agent Rule / PromptSuggestion |
| `WorkspaceStore` | 工作区状态：项目内简历列表、选中简历、错误与导出结果 |
| `ResumeDocument` | 简历 manifest：`id` / `title` / `paper` / `template` / 时间戳，`Codable` |
| `ResumeResolvedDocument` | 读盘后的完整简历：manifest + HTML 文本 + HTML 文件 URL + 资源目录 URL |
| `ResumePaperKind` / `ResumePaperSpec` / `ResumePaperPreset` | 纸张预设：A4（794×1123 CSS px ≈ 595.5×842 pt）、US Letter |
| `ResumeTemplateKind` | 内置模板：`classic`（单栏 ATS 友好）、`modern`（双栏）、`minimal`（极简）、`blank`（空白） |
| `ResumeExportResolution` | PNG 导出分辨率：96 / 150 / 300 dpi |
| `ResumeDocumentStore` | 文档仓库：创建 / 读取 / 删除简历，HTML 整体替换与补丁，校验，资源目录 |
| `ResumeHTMLExporter` | 导出管线：按 `.resume-page` 容器捕获 WebKit **矢量 PDF**，校正 mediaBox 后合并成多页 PDF，再按 DPI 栅格化为 PNG |
| `ResumePageInspection` | 页面检查结果：页数、每页渲染框、是否内容溢出 |
| `ResumeHTMLLinter` / `ResumeLintReport` | HTML 校验：完整文档、viewport、页面尺寸、字节上限等 |
| `ResumeAssetImporter` | 导入头像等图片素材到简历资源目录 |
| `ResumeTemplateFactory` | 按模板与纸张生成 HTML 骨架 |

> 上述 `KitResume` 类型来自 `KitResume` 包；本包负责插件装配、UI 与 Agent 工具。

### Agent 工具

| 工具 | 说明 |
|------|------|
| `resume_list` | 列出项目内的简历 |
| `resume_create` | 用模板与纸张创建一份简历 |
| `resume_read` | 读取简历 manifest 与基本信息 |
| `resume_read_html` | 读取简历的 HTML 源 |
| `resume_replace_html` | 整体替换 HTML |
| `resume_patch_html` | 按补丁操作局部修改 HTML |
| `resume_import_asset` | 导入图片素材到简历资源目录 |
| `resume_lint` | 校验 HTML 与页面尺寸 |
| `resume_preview_page` | 渲染某一页为 PNG 并作为附件返回，供模型视觉检查 |
| `resume_export` | 导出矢量 PDF 和 / 或指定 DPI 的 PNG 到用户选择的外部目录 |

所有工具都通过 `ConversationScopedResumeTool` 包装，**按「调用所属对话绑定的项目」读写**，
避免多对话并行时写进另一个项目。

### 目录结构

```
Sources/PluginResumeDesigner/
├── ResumeDesignerPlugin.swift           # SuperPlugin 入口与 Provider 装配
├── ResumeDesignerRuleContributor.swift  # Agent Rule 贡献者
├── ResumeDesignerSkillContributor.swift # Skill 贡献者
├── ViewModels/WorkspaceStore.swift      # 简历列表与选中状态
├── Services/
│   ├── ResumeDesignerRuntime.swift      # 运行时：项目目录绑定
│   ├── ResumeExportTargets.swift        # 导出目标文件命名与覆盖检测
│   ├── ResumeDesignerLocalization.swift # 本地化文案
│   └── PluginLocalization.swift
├── Tools/                                # 10 个 SuperAgentTool + ResumeToolSupport
├── Views/
│   ├── DesignerView.swift               # 主工作区（HTML 预览 + PDF 预览）
│   ├── ResumeRailView.swift / ResumeTaskSelectionView.swift  # 侧栏
│   └── DesignerAboutView.swift / DesignerManualView.swift     # 关于页 / 手册
└── Observers/ResumeDesignerProjectObserver.swift # 监听当前项目切换
```

### 行为要点

- 插件 ID `com.coffic.lumi.plugin.resume-designer`，`order = 81`，策略 `disabledByDefault`。
- 简历存放在当前项目 `.lumi/resume-designer` 下，目录结构为 `manifest.json` + `index.html` + `assets/`。
- **PDF 是唯一导出源**：先捕获矢量 PDF，再由它栅格化 PNG，因此 PNG 与 PDF 版式一致。
- 导出前强制校验：HTML 非法、页面尺寸不符或内容溢出会直接失败，不会产出错误的简历。
- 导出文件名由简历 ID 与页码决定（`<id>.pdf`、`<id>-p01.png` …），写入前检测冲突，
  默认不覆盖已有文件（`overwrite = false`）。
- 编辑由 Agent 驱动，UI 负责预览、模板 / 纸张选择与导出入口。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginResumeDesigner"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginResumeDesigner"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `KitResume` | 简历模型、文档仓库、HTML 导出器（PDF / PNG）、校验器、素材导入器、模板工厂 |
| `KitHTMLPreview` | `HTMLPreviewView` 在工作区内渲染简历 HTML 预览 |
| `KernelCore` | `SuperPlugin` / `PluginMetadata` / `KernelCoreContainer` 内核契约 |
| `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolArgument` / `ToolCallResult` |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderProject` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` / `ProviderPromptSuggestion` / `ProviderConversationInput` / `ProviderSkill` / `ProviderAgentRules` |
| `ProviderToolManager` | Agent 工具注册与撤回 |
| `LumiUI` | 设计系统组件 |
| `LumiLocalizationKit` | 本地化文案（`Resources/Localizable.xcstrings`） |
| `LumiLoggingKit` | 日志（`SuperLog`） |

### 使用示例

```swift
import KitResume

let store = ResumeDocumentStore()
let storagePath = "/path/to/project/.lumi/resume-designer"

// 1) 用模板创建一份 A4 简历
let resume = try store.createResume(
    storagePath: storagePath,
    slug: "zhang-san",
    title: "张三 · 高级 iOS 工程师",
    paper: .a4,
    template: .classic
)

// 2) 校验 HTML 与页面尺寸
let report = try store.lintResume(storagePath: storagePath, slug: resume.document.id)
guard report.isValid else { throw ResumeStoreError.invalidHTML(report.errors) }

// 3) 导出矢量 PDF（文字可选中、字体内嵌）
let pdfData = try await ResumeHTMLExporter.exportPDF(
    html: resume.html,
    fileURL: resume.htmlURL,
    paper: .a4
)

// 4) 需要位图时由 PDF 按 DPI 栅格化
let pngData = try await ResumeHTMLExporter.exportPNG(
    html: resume.html,
    fileURL: resume.htmlURL,
    paper: .a4,
    pageIndex: 0,
    dpi: ResumeExportResolution.print.rawValue
)
```

## Testing

From this package directory:

```sh
swift test
```
