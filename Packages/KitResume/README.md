# KitResume

Lumi 的简历设计 Kit 包：负责简历文档的存储与模板、HTML 合规校验、素材导入，
以及基于 WebKit 的 PDF / PNG 导出（含分页与溢出检查）。

- 文档层：「任务目录 + manifest.json + index.html + assets/」结构。
- 校验层：在写入与导出前拦住不合规 HTML（脚本、远程资源、分页约束等）。
- 导出层：先用 WebKit 渲染并测量 `.resume-page`，再合并成矢量 PDF，最后按 DPI 栅格化为 PNG。

## Package

- Product: `KitResume`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `ResumePaperKind` | 纸张枚举：`a4` / `letter`，`displayName` 给出尺寸说明 |
| `ResumePaperPreset` | 纸张预设：`cssWidth` / `cssHeight`（96dpi CSS 像素）、`cgSize`、`pdfWidth` / `pdfHeight` / `pdfSize`（72dpi 点）、`pixelSize(dpi:)` |
| `ResumePaperSpec` | 预设表：`presets`、`preset(for:)`（A4 = 794×1123，Letter = 816×1056） |
| `ResumeTemplateKind` | 内置模板：`classic`（单栏 ATS 友好）/ `modern`（双栏）/ `minimal`（极简）/ `blank`（空白） |
| `ResumeExportResolution` | 导出分辨率：`screen`(96) / `high`(150) / `print`(300) |
| `ResumeDocument` | 简历 manifest 模型：`id`、`title`、`paper`、`template`、`createdAt`、`updatedAt`、`schemaVersion` |
| `ResumeResolvedDocument` | 解析后的简历：`document`、`directoryURL`、`html`、`htmlURL`、`assetsDirectoryURL` |
| `ResumeDocumentStore` | 文档存储：`listResumes` / `createResume` / `readResume` / `replaceHTML` / `patchHTML` / `lintResume` / `assetsDirectoryURL` / `deleteResume`；静态工具 `resolvePath(_:)`、`isPathAllowed(_:allowedDirectories:)`、`validatedSlug(_:)` |
| `ResumePatchOperation` | HTML 定点替换：`oldText` / `newText` |
| `ResumeStoreError` | 存储层错误（不存在、已存在、非法 slug、HTML 不合规、补丁文本缺失或不唯一等） |
| `ResumeHTMLLinter` | HTML 校验：`lint(html:paper:documentDirectory:)` → `ResumeLintReport` |
| `ResumeLintReport` / `ResumeLintIssue` / `ResumeLintSeverity` | 校验结果与问题项（`errors` / `warnings` / `isValid`） |
| `ResumeHTMLExporter` | 导出：`renderPDFDocument(...)`、`exportPDF(...)`、`exportPNG(...)`、`exportPNGs(...)`、`pngData(page:paper:dpi:)`、`inspectPages(...)` |
| `ResumePageInspection` | 分页检查结果：`pages`（每页 `index` / `top` / `left` / `width` / `height` / `isOverflowing`）、`pageCount`、`overflowingPages` |
| `ResumeExportError` | 导出错误：加载/资源/快照超时、页面尺寸不符、内容溢出、PDF 创建失败等 |
| `ResumeAssetImporter` | 素材导入：`importImage(sourceURL:destinationDirectory:preferredFileName:fileManager:)` → `ResumeImportedAsset` |
| `ResumeTemplateFactory` | 模板生成：`html(title:template:paper:)` |

### 行为要点

- **目录结构**：`<storagePath>/resumes/<slug>/` 下有 `manifest.json`、`index.html`、`assets/`。
- **创建具备事务性**：生成 → 校验 → 写入任一步失败都会回收半成品目录，
  否则目录残留会让后续合法重试一直报 `alreadyExists`。
- **写入前必过 lint**：`createResume` / `replaceHTML` 都会先跑 `ResumeHTMLLinter`，不通过直接抛错。
- **补丁唯一性**：`patchHTML` 要求 `oldText` 在文档中恰好出现一次，否则抛
  `patchTextMissing` / `patchTextNotUnique`。
- **lint 规则**：禁止 `<script>`、内联事件处理器与 `javascript:` URL、`<iframe>`、
  CSS `@import`、远程资源；HTML 上限 2MB；必须声明 viewport、完整文档结构，
  必须至少有一个 `.resume-page` 容器且其 CSS 规则声明固定宽高；
  动画/过渡、缺少 `overflow: hidden`、缺少 `break-inside: avoid`、缺少不透明背景色为警告。
- **导出禁用脚本**：使用非持久化 `WKWebView` 并关闭 JavaScript，渲染前禁用动效，
  保证截图时机稳定。
- **PDF 尺寸校正**：WebKit 的 PDF 输出固定 1 CSS px = 0.75 pt，导出时显式重设 `mediaBox`，
  保证页面尺寸与物理纸张严格一致。
- **PNG 由矢量 PDF 栅格化**：先渲染一次 PDF，再按 DPI（96 / 150 / 300）栅格化，
  批量导出可复用同一次渲染结果。
- **溢出可检查**：`inspectPages` 报告每页渲染框与溢出情况，lint 工具只报告不抛错。

### 目录结构

```
Sources/KitResume/
├── ResumeModels.swift          # 纸张、模板、分辨率、文档模型
├── ResumeDocumentStore.swift   # manifest 读写与文档生命周期
├── ResumeHTMLLinter.swift      # HTML 合规性校验
├── ResumeHTMLExporter.swift    # WebKit 渲染 + PDF/PNG 导出
├── ResumeAssetImporter.swift   # 素材导入
└── ResumeTemplateFactory.swift # 内置模板生成
```

## 依赖与集成

- `KitHTMLPreview`（本地 path 依赖）：复用其 WebKit 预览 / 截图基础设施。

```swift
dependencies: [
    .package(path: "../KitResume"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitResume"]),
]
```

### 使用示例

```swift
import KitResume

let store = ResumeDocumentStore()

// 1) 创建一份 A4 现代模板简历
let resume = try store.createResume(
    storagePath: storagePath,
    slug: "zhang-san",
    title: "张三 · 后端工程师",
    paper: .a4,
    template: .modern
)

// 2) 导入头像素材
let assets = try store.assetsDirectoryURL(storagePath: storagePath, slug: "zhang-san")
let avatar = try ResumeAssetImporter().importImage(sourceURL: photoURL, destinationDirectory: assets)

// 3) 校验
let report = try store.lintResume(storagePath: storagePath, slug: "zhang-san")
guard report.isValid else { throw report.errors.first! }

// 4) 导出 PDF 与 PNG
let pdfData = try await ResumeHTMLExporter.exportPDF(
    html: resume.html,
    fileURL: resume.htmlURL,
    paper: .a4
)
let pngs = try await ResumeHTMLExporter.exportPNGs(
    html: resume.html,
    fileURL: resume.htmlURL,
    paper: .a4,
    dpi: ResumeExportResolution.print.rawValue
)
```

## Testing

From this package directory:

```sh
swift test
```
