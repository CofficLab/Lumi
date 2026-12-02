# PluginAppStorePromoDesigner

App Store 宣传图设计插件：让 Agent 在「任务 → 图片 → HTML」的层级结构里生成 App Store 促销素材，
按 iPhone / iPad / Mac 的**精确尺寸**渲染成 PNG，并支持多语言版本与外部目录导出。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAppStorePromoDesigner`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `AppStorePromoDesignerPlugin` | `SuperPlugin` 入口：注册工具 / Rail / ActivityBar / Docs / Skill / Agent Rule / PromptSuggestion |
| `WorkspaceStore` | 工作区状态：任务列表、选中任务 / 图片 / 语言、显示类型、错误与导出结果 |
| `AppStorePromoTask` / `AppStorePromoImage` | 任务与图片的 manifest 模型（`Codable`，落盘为 `manifest.json`） |
| `AppStorePromoResolvedImage` | 读盘后解析出的完整图片：HTML 文本、HTML 文件 URL、资源目录 URL |
| `AppStorePromoDeviceFamily` | 设备族：`iphone` / `ipad` / `mac` |
| `AppStorePromoDisplaySpec` / `AppStorePromoDisplayPreset` | App Store 尺寸表（`APP_IPHONE_67` 1290×2796、`APP_IPAD_PRO_3GEN_129` 2048×2732、`APP_DESKTOP` 1280×800 等） |
| `AppStorePromoDocumentStore` | 文档仓库：任务 / 图片的增删改查、HTML 替换与补丁、多语言派生、资源目录 |
| `AppStorePromoHTMLExporter` | 把 HTML 按目标尺寸渲染为 PNG（后台执行，带超时与取消） |
| `AppStorePromoHTMLLinter` / `AppStorePromoLintReport` | HTML 结构与尺寸校验，产出 error / warning |
| `AppStorePromoAssetImporter` | 导入外部图片到图片资源目录（限 50 MB，重名自动改名） |
| `AppStorePromoTemplateFactory` | 生成宣传图 HTML 模板骨架 |

> 上述 `KitAppStorePromo` 类型来自 `KitAppStorePromo` 包；本包负责插件装配、UI 与 Agent 工具。

### Agent 工具

| 工具 | 说明 |
|------|------|
| `app_store_promo_list_tasks` | 列出宣传图任务 |
| `app_store_promo_create_task` | 创建任务（slug / 标题 / App 名 / 设备族 / 语言） |
| `app_store_promo_read_task` | 读取任务 manifest 与图片清单 |
| `app_store_promo_create_image` | 在任务下用响应式 HTML 创建一张图片 |
| `app_store_promo_add_image_language` | 基于现有图片派生语言版本 |
| `app_store_promo_read_html` | 读取图片的 HTML 源 |
| `app_store_promo_replace_html` | 整体替换 HTML |
| `app_store_promo_patch_html` | 按补丁操作局部修改 HTML |
| `app_store_promo_import_asset` | 导入图片素材到任务资源目录 |
| `app_store_promo_preview_image` | 按精确 App Store 尺寸渲染 PNG 并作为附件返回，供模型视觉检查 |
| `app_store_promo_lint_task` | 校验任务内 HTML 与尺寸 |
| `app_store_promo_export_task` | 把任务中的图片渲染并导出到用户选择的外部目录 |
| `app_store_promo_review_image` | 借助宿主 LLM 做视觉评审 |

所有工具都通过 `ConversationScopedPromoTool` 包装，**按「调用所属对话绑定的项目」读写**，
避免多对话并行时写进另一个项目。

### 目录结构

```
Sources/PluginAppStorePromoDesigner/
├── AppStorePromoDesignerPlugin.swift          # SuperPlugin 入口与 Provider 装配
├── AppStorePromoDesignerRuleContributor.swift  # Agent Rule 贡献者
├── AppStorePromoDesignerSkillContributor.swift # Skill 贡献者
├── ViewModels/WorkspaceStore.swift            # 任务 / 图片 / 语言选中状态
├── Services/
│   ├── PromoDesignerRuntime.swift             # 项目目录绑定与对话项目隔离
│   └── PromoLocalization.swift                # 本地化文案
├── Tools/                                     # 13 个 SuperAgentTool + PromoToolSupport
├── Views/
│   ├── PromoDesignerView.swift                # 主工作区（HTML 预览 + 尺寸切换）
│   ├── PromoDesignerToolbar.swift             # 工具栏
│   ├── PromoTaskTreeView.swift / PromoImageRowView.swift  # 任务 / 图片树
│   ├── PromoRailView.swift / PromoTaskSelectionView.swift  # 侧栏
│   └── PromoAboutView.swift / PromoManualView.swift       # 关于页 / 手册
└── Observers/PromoDesignerProjectObserver.swift # 监听当前项目切换
```

### 行为要点

- 插件 ID `com.coffic.lumi.plugin.app-store-promo-designer`，`order = 80`，策略 `disabledByDefault`。
- 任务数据存放在当前项目 `.lumi/app-store-promo` 下；无打开项目时不预建空目录，避免留下困惑的空文件夹。
- 预览与导出都先 lint，HTML 非法或尺寸不合法时直接失败，不产出错误素材。
- 导出写入用户显式选择的外部目录；`overwrite` 默认为 `false`，覆盖属于高风险操作。
- 编辑由 Agent 驱动，UI 负责浏览、预览与导出入口。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginAppStorePromoDesigner"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAppStorePromoDesigner"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `KitAppStorePromo` | 宣传图文档模型、文档仓库、HTML 导出器、校验器、素材导入器 |
| `KitHTMLPreview` | `HTMLPreviewView` 在工作区内渲染 HTML 宣传图预览 |
| `KernelCore` | `SuperPlugin` / `PluginMetadata` / `KernelCoreContainer` 内核契约 |
| `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolArgument` / `ToolCallResult` |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderProject` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` / `ProviderPromptSuggestion` / `ProviderConversationInput` / `ProviderSkill` / `ProviderAgentRules` |
| `ProviderToolManager` | Agent 工具注册与撤回 |
| `LumiUI` | 设计系统组件 |
| `LumiLocalizationKit` | 本地化文案（`Resources/Localizable.xcstrings`） |
| `LumiLoggingKit` | 日志（`SuperLog`） |

### 使用示例

```swift
import KitAppStorePromo

let store = AppStorePromoDocumentStore()
let storagePath = "/path/to/project/.lumi/app-store-promo"

// 1) 建任务
let task = try store.createTask(
    storagePath: storagePath,
    slug: "launch-hero",
    title: "Launch Hero",
    appName: "Lumi",
    deviceFamily: .iphone,
    localeIdentifier: "en-US"
)

// 2) 用响应式 HTML 创建一张宣传图
try store.createImage(
    storagePath: storagePath,
    taskSlug: task.id,
    imageSlug: "hero-01",
    title: "Hero 01",
    html: AppStorePromoTemplateFactory.html(title: "Launch", appName: "Lumi", family: .iphone)
)

// 3) 校验并按精确尺寸导出 PNG
let report = try store.lintImage(storagePath: storagePath, taskSlug: task.id, imageSlug: "hero-01")
guard report.isValid else { throw AppStorePromoStoreError.invalidHTML(report.errors) }

let preset = AppStorePromoDisplaySpec.preset(for: "APP_IPHONE_67")!
let png = try await AppStorePromoHTMLExporter.exportPNG(
    html: "<html>...</html>",
    fileURL: URL(fileURLWithPath: storagePath),
    preset: preset
)
```

## Testing

From this package directory:

```sh
swift test
```
