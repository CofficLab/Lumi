# KitAppStorePromo

Lumi 的 App Store 宣传图（promotional artwork）Kit 包：负责宣传图任务的文档存储、
HTML 模板与校验、素材导入，以及基于 WebKit 的 PNG 导出。

- 文档层：以「任务 → 图片 → 本地化」三级目录组织，`manifest.json` 描述任务结构。
- 校验层：在导出前拦住不合规 HTML（远程资源、脚本、超出体积限制等）。
- 导出层：`WKWebView` 离屏渲染 + 快照，输出符合 App Store 尺寸要求的 PNG。

## Package

- Product: `KitAppStorePromo`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `AppStorePromoDeviceFamily` | 设备族枚举（`iphone` / `ipad` / `mac`），`displayTypes` 给出对应展示类型 |
| `AppStorePromoDisplayPreset` | 展示预设：`displayType`、`family`、`width`、`height`、`cgSize`、`isPortrait` |
| `AppStorePromoDisplaySpec` | 预设表：`presets`、`preset(for:)`、`presets(for:)` |
| `AppStorePromoTask` | 任务模型：`id`、`title`、`appName`、`deviceFamily`、`localeIdentifier`、`images`、`schemaVersion`（当前 2） |
| `AppStorePromoImage` | 单张宣传图模型：`id`、`title`、`order`、`htmlFileName`、`localeIdentifiers`、`createdAt`、`updatedAt` |
| `AppStorePromoResolvedImage` | 解析后的图片：`task`、`image`、`directoryURL`、`html`、`htmlURL`、`assetsDirectoryURL`、`localeIdentifier` |
| `AppStorePromoLocale` | 本地化条目：`common`、`identifier`、`localizedName`、`displayName`、`normalize(_:)` |
| `AppStorePromoDocumentStore` | 文档存储：`listTasks` / `createTask` / `readTask` / `createImage` / `readImage` / `addLocalization` / `replaceHTML` / `patchHTML` / `lintImage` / `assetsDirectoryURL` / `deleteTask` / `deleteImage`；静态工具 `resolvePath(_:)`、`isPathAllowed(_:allowedDirectories:)`、`validatedSlug(_:)` |
| `AppStorePromoPatchOperation` | HTML 定点替换操作：`oldText` / `newText` |
| `AppStorePromoStoreError` | 存储层错误（不存在、已存在、非法 slug / locale 等） |
| `AppStorePromoHTMLLinter` | HTML 校验：`lint(html:documentDirectory:htmlDirectory:)` → `AppStorePromoLintReport` |
| `AppStorePromoLintReport` / `AppStorePromoLintIssue` / `AppStorePromoLintSeverity` | 校验结果与问题项（`errors` / `warnings` / `isValid`） |
| `AppStorePromoHTMLExporter` | PNG 导出：`exportPNG(html:fileURL:readAccessRootURL:preset:loadTimeout:resourceTimeout:)` |
| `AppStorePromoExportError` | 导出错误：加载超时、资源超时、快照超时、尺寸不符、PNG 编码失败 |
| `AppStorePromoAssetImporter` | 素材导入：`importImage(sourceURL:destinationDirectory:preferredFileName:fileManager:)` → `AppStorePromoImportedAsset` |
| `AppStorePromoTemplateFactory` | 初始模板：`html(title:appName:family:)` |

### 行为要点

- **目录结构**：`<storagePath>/tasks/<task-slug>/manifest.json`，
  任务目录下 `images/<image-id>/` 存 HTML，`images/<image-id>/assets/` 存导入素材，
  `localizations/` 存多语言版本。
- **slug 与路径校验**：slug 必须匹配 `^[a-z0-9]+(?:-[a-z0-9]+)*$`；
  `isPathAllowed` 用解析符号链接后的规范路径做前缀比对，防止越权访问。
- **本地化共享素材**：本地化 HTML 位于 `localizations/` 子目录，通过 `../assets/` 引用共享素材；
  导出时 `readAccessRootURL` 需放行图片根目录才能读到上级 assets。
- **导出禁用脚本**：导出用的 `WKWebView` 使用非持久化数据存储且关闭 JavaScript，
  并在渲染前禁用动效，避免动画导致截图时机不稳定。
- **导出超时分级**：加载超时（默认 8s）、资源超时（默认 5s）、快照超时分别对应不同错误。
- **尺寸校验**：导出结果尺寸必须与预设一致，否则抛 `unexpectedImageSize`。
- **lint 规则**：禁止 `<script>`、`<iframe>`、CSS `@import`、远程资源（`http(s)://`、`//cdn.`）、
  绝对路径素材与 `..` 越界路径；缺少 viewport、文档不完整、HTML 超过 1MB 视为错误；
  存在动画/过渡、未设置 `overflow: hidden`、未声明背景色视为警告。
- **远程资源检测精准**：只检查真正会触发资源加载的位置（`src` / `href` / `srcset` / `poster` /
  CSS `url(...)`），不会把 inline SVG 的 `xmlns` 误判为网络依赖。
- **素材导入限制**：单文件上限 50MB；文件名做安全字符过滤，重名时自动追加 `-2`、`-3` 后缀。

### 目录结构

```
Sources/KitAppStorePromo/
├── AppStorePromoModels.swift        # 设备族、预设、任务、图片、本地化模型
├── AppStorePromoDocumentStore.swift  # manifest 读写、任务/图片/本地化管理
├── AppStorePromoHTMLLinter.swift     # HTML 合规性校验
├── AppStorePromoHTMLExporter.swift   # WebKit 离屏渲染导出 PNG
├── AppStorePromoAssetImporter.swift  # 素材导入
└── AppStorePromoTemplateFactory.swift # 初始模板
```

## 依赖与集成

本包零外部依赖，只使用系统框架（AppKit / CoreGraphics / WebKit / Foundation）。

```swift
dependencies: [
    .package(path: "../KitAppStorePromo"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitAppStorePromo"]),
]
```

### 使用示例

```swift
import KitAppStorePromo

let store = AppStorePromoDocumentStore()

// 1) 建任务并生成一张宣传图
let task = try store.createTask(
    storagePath: storagePath,
    slug: "launch-promo",
    title: "首发宣传图",
    appName: "Lumi",
    deviceFamily: .iphone,
    localeIdentifier: "zh-Hans"
)

let image = try store.createImage(
    storagePath: storagePath,
    taskSlug: task.id,
    imageSlug: "hero",
    title: "Hero",
    html: AppStorePromoTemplateFactory.html(title: "Hero", appName: "Lumi", family: .iphone)
)

// 2) 导入素材
let assets = try store.assetsDirectoryURL(storagePath: storagePath, taskSlug: task.id, imageSlug: "hero")
let imported = try AppStorePromoAssetImporter().importImage(
    sourceURL: logoURL,
    destinationDirectory: assets
)
print(imported.relativePath, imported.pixelWidth, imported.pixelHeight)

// 3) 校验 + 导出 PNG
let report = try store.lintImage(storagePath: storagePath, taskSlug: task.id, imageSlug: "hero")
guard report.isValid else { throw report.errors.first! }

let preset = AppStorePromoDisplaySpec.preset(for: "APP_IPHONE_67")!
let png = try await AppStorePromoHTMLExporter.exportPNG(
    html: image.html,
    fileURL: image.htmlURL,
    readAccessRootURL: image.directoryURL,
    preset: preset
)
```

## Testing

From this package directory:

```sh
swift test
```
