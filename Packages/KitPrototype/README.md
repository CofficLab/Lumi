# KitPrototype

产品原型设计器的核心 Kit：原型工程的数据模型、画板尺寸、HTML 校验与导出。

本包不包含任何 UI；原型编辑器的界面由上层插件基于这里的模型与存储实现。

## Package

- Product: `KitPrototype`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 数据模型

| 类型 | 说明 |
|------|------|
| `PrototypeProject` | 原型工程：`schemaVersion` / `id` / `title` / `style` / `device` / `screens` / `startScreenID` / 时间戳；提供 `sortedScreens`、`screen(id:)`、`resolvedStartScreen` |
| `PrototypeScreen` | 单屏：`id` / `title` / `order` / `htmlFileName` / `hotspots` / 时间戳 |
| `PrototypeHotspot` | 跳转热点：目标屏幕 ID + 可选标签 |
| `PrototypeResolvedScreen` | 读取屏幕后的组合结果：工程 + 屏幕 + 屏幕目录地址 + HTML 文本 |
| `PrototypeDevice` | 画板设备：设备类型 + 逻辑宽高 + `scale` + 圆角；提供 `logicalSize` / `pixelWidth` / `pixelHeight` / `isPortrait` |
| `PrototypeDeviceKind` | 设备类型枚举（`iPhone15Pro`、`iPhone15ProMax`、`iPhoneSE`、`iPadPro11`、`iPadPro129`、`desktop`、`custom`），每种带 `preset` 默认尺寸 |
| `PrototypeStyle` | 视觉风格枚举（低保真线框 / 高保真等） |
| `PrototypeHTMLAttributes` | 原型 HTML 约定的自定义属性名：`data-prototype-link`、`data-prototype-label`、`data-block`、`data-block-label`，以及保留目录名 `assets` |

### 存储与校验

| 类型 | 说明 |
|------|------|
| `PrototypeDocumentStore` | 原型工程读写：建 / 读 / 改名 / 删除工程，增删改屏幕、复制屏幕、排序、设置起始屏，替换与补丁式修改 HTML，整体与单屏 lint；文件名常量 `manifest.json` / `index.html` / `assets`，默认根目录 `tasks` |
| `PrototypeStoreError` | 存储层错误（已存在 / 未找到 / slug 非法等） |
| `PrototypePatchOperation` | 补丁操作：`oldText` → `newText` |
| `PrototypeHTMLLinter` | HTML 合法性校验器，输出 `PrototypeLintReport` / `PrototypeLintIssue`（含 severity、code、message） |
| `PrototypeLintReport` | 校验报告：`errors` / `warnings` 便捷集合与 `isValid` |
| `PrototypeLintSeverity` | 校验级别（error / warning） |

`PrototypeDocumentStore` 还提供路径安全工具：`resolvePath(_:)`、`isPathAllowed(_:allowedDirectories:)`、`validatedSlug(_:)`，
用于阻止路径逃逸与保留名冲突。

### 导出与素材

| 类型 | 说明 |
|------|------|
| `PrototypeTemplateFactory` | 生成新屏 HTML 模板：`html(title:appName:style:device:)`，按风格分低保真线框与高保真两套 |
| `PrototypeHTMLExporter` | 单屏 HTML → 精确像素 PNG（`exportPNG(html:fileURL:device:)`）；渲染按逻辑尺寸布置 CSS 视口，再栅格化到 `pixelWidth × pixelHeight` |
| `PrototypeExportError` | 导出错误：加载超时 / 资源超时 / 渲染尺寸不符 / PNG 编码失败 |
| `PrototypeExportNaming` | 导出文件名与冲突检测：`filename(for:)`、`filenames(for:)`、`existingConflicts(in:filenames:)`，UI 导出与 Agent 导出工具共用同一套命名契约 |
| `PrototypeAssetImporter` | 素材导入（`importImage(sourceURL:destinationDirectory:preferredFileName:)`），返回 `PrototypeImportedAsset`（相对路径、像素宽高） |
| `PrototypeImportedAsset` | 导入后的素材元信息 |
| `PrototypeAssetError` | 素材导入错误（源不存在 / 超限 / 非支持图片） |

### 能力要点

- **尺寸约定**：原型画板使用**逻辑点（CSS px）**，与 HTML/CSS 视口一致；导出像素 = 逻辑尺寸 × `scale`。
  这与 `KitAppStorePromo` 的「固定 App Store 枚举尺寸」不同——原型需要支持任意设备，尺寸由用户在建工程时选定。
- **工程目录结构**：`manifest.json`（工程清单）+ `index.html`（每屏 HTML）+ `assets/`（项目级共享素材）。
  素材放在项目级而非每屏一份，避免重复占空间，替换素材一次生效。
- **安全约束**：lint 会校验 `../assets/` 这类相对资源是否逃逸出项目目录，并（提供 `knownScreenIDs` 时）校验跳转目标是否存在。
- **导出一致性**：UI 导出与 Agent 导出共用 `PrototypeExportNaming`，保证「同名文件默认不被静默覆盖」。

### 目录结构

```
Sources/KitPrototype/
├── PrototypeModels.swift          # 画板 / 屏幕 / 热点 / 工程模型与 HTML 属性约定
├── PrototypeDocumentStore.swift   # 原型工程读写、屏幕操作、路径安全
├── PrototypeTemplateFactory.swift # 新屏 HTML 模板（线框 / 高保真）
├── PrototypeHTMLLinter.swift      # HTML 合法性校验
├── PrototypeHTMLExporter.swift    # HTML → PNG 导出
├── PrototypeExportNaming.swift    # 导出命名与冲突检测
└── PrototypeAssetImporter.swift   # 图片素材导入
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `KitHTMLPreview` | HTML 预览 / 渲染能力，`PrototypeHTMLExporter` 借助其进行 WebKit 渲染与资源等待 |

```swift
dependencies: [
    .package(path: "../KitPrototype"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitPrototype"]),
]
```

### 使用示例

```swift
import KitPrototype

let store = PrototypeDocumentStore()

// 1) 建工程（设备逻辑尺寸 + 导出倍率）
let device = PrototypeDeviceKind.iPhone15Pro.preset!
let project = try store.createProject(
    storagePath: storagePath,
    slug: "onboarding",
    title: "Onboarding",
    style: .wireframe,
    device: device
)

// 2) 新增一屏（使用模板生成初始 HTML）
let template = PrototypeTemplateFactory.html(
    title: "首页",
    appName: "Demo",
    style: project.style,
    device: device
)
let resolved = try store.addScreen(
    storagePath: storagePath,
    projectSlug: project.id,
    screenSlug: "home",
    title: "首页",
    html: template
)
let screen = resolved.screen

// 3) 校验 HTML
let report = try store.lintScreen(
    storagePath: storagePath,
    projectSlug: project.id,
    screenSlug: screen.id
)
if !report.isValid {
    for issue in report.errors { print("✗ \(issue.code): \(issue.message)") }
}

// 4) 导出为 PNG
let png = try await PrototypeHTMLExporter.exportPNG(
    html: template,
    fileURL: nil,
    device: device
)
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖导出取消、导出离开主线程、只读访问与路径约束等行为。
