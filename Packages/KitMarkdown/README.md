# KitMarkdown

Lumi 的 Markdown 渲染 Kit 包：把 Markdown 文本解析成块级模型，并提供 SwiftUI 渲染视图、
代码语法高亮与 Mermaid 图表支持。

> 说明：本包的实现已迁移到远程仓库 `lumi-softworks/LumiKitMarkdown`（当前消费版本 1.0.1），
> Lumi 仓库中通过 SwiftPM 远程依赖引入；本目录仅保留本文档。

## Package

- Product: `KitMarkdownCore`（纯解析）、`KitMarkdown`（渲染 + 高亮 + Mermaid）、`KitMarkdownTesting`（测试夹具）
  （远程 package 名 `LumiKitMarkdown`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `MarkdownBlock` | 块级模型：`heading` / `paragraph` / `unorderedList` / `orderedList` / `codeBlock` / `quote` / `table` / `thematicBreak` |
| `MarkdownListItem` / `MarkdownOrderedItem` / `MarkdownTaskState` | 列表项模型（含任务列表勾选状态） |
| `MarkdownParser` | 解析入口：`parse(_ content:)` → `[MarkdownBlock]`、`isMermaidCodeBlock(language:)` |
| `MarkdownInlineParser` | 行内解析：`parse(_ text:)` → `AttributedString` |
| `MarkdownTheme` | 渲染主题：字体、间距、代码块背景、引用边框、表头底色、是否显示语言标签等；提供 `.standard` |
| `MarkdownBlockRenderer` | 主渲染视图：`init(markdown:theme:)` |
| `CodeHighlightProviding` | 语法高亮提供者协议：`cacheIdentifier`、`highlight(code:language:)`；通过 SwiftUI 环境 `codeHighlightProvider` 注入 |
| `TreeSitterCodeHighlightProvider` | 内置 tree-sitter 高亮实现：`make(for:)`、`shared(for:)`、`supportedLanguageAliases` |
| `MermaidDiagramView` | Mermaid 图表视图：`init(source:)` |
| `MarkdownRenderCache` | 渲染缓存预热入口：`warm(markdown:)`，供宿主在后台线程批量预热 |
| `KitMarkdownLocalization` | 本地化取值入口 |

### 行为要点

- **解析与渲染分层**：`KitMarkdownCore` 只依赖 `swift-markdown` 与本地化，不含任何 UI；
  `KitMarkdown` 负责 Mermaid、语法高亮与 SwiftUI 视图。
- **高亮实现可注入**：宿主注入 `codeHighlightProvider` 时以注入为准；
  未注入时回落到内置的 tree-sitter 实现，保证代码块默认带语法高亮而不是退化成纯文本。
- **缓存优先渲染**：`MarkdownBlockRenderer` 初始化时同步命中缓存则直接拿到块与测量高度；
  未命中时先渲染空数组，再由 `.task` 异步解析填充，避免主线程首屏同步全量解析。
- **预热接口**：宿主（消息列表等）在会话加载完成后于后台线程调用 `MarkdownRenderCache.warm(markdown:)`，
  使滚动到未物化过的行时首帧即有内容，不出现「留空 → 填充」的两阶段高度跳变。
- **Mermaid 判定**：`MarkdownParser.isMermaidCodeBlock(language:)` 识别 Mermaid 代码块，
  渲染时切换为 `MermaidDiagramView`。
- 高亮查询资源（`tree-sitter-*.scm`）与 `PluginCodeEditorLanguages` 共用同一份文件，
  保证两处解析结果一致。

### 目录结构

```
Models/       # MarkdownBlock 与列表项模型
Parsers/      # MarkdownParser、行内解析、表格解析与归一化
Highlighting/ # CodeHighlightLanguage、调色板、TreeSitterCodeHighlightProvider
Mermaid/      # MermaidDiagramView 与本地化
Views/        # MarkdownBlockRenderer、MarkdownTheme、代码块视图、渲染缓存
```

## 依赖与集成

- `swift-markdown` → `Markdown`：核心解析。
- `beautiful-mermaid-swift` → `BeautifulMermaid`：Mermaid 渲染。
- `LumiLocalization` → `LumiLocalizationKit`：本地化。
- `LumiUI`：SwiftUI 组件与主题。
- `SwiftTreeSitter` + 各 tree-sitter 语法包（swift / typescript / javascript / json / python / bash / markdown / yaml）：
  代码语法高亮；其中 JavaScript / Python / YAML 来自 `LumiKitTreeSitterGrammars`。

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiKitMarkdown.git", from: "1.0.1"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "KitMarkdownCore", package: "LumiKitMarkdown"),
        .product(name: "KitMarkdown", package: "LumiKitMarkdown"),
    ]),
]
```

### 使用示例

```swift
import KitMarkdownCore
import KitMarkdown

// 1) 只解析文本（无 UI 依赖）
let blocks = MarkdownParser.parse("# 标题\n\n正文段落")
for block in blocks {
    if case .heading(let level, let text) = block {
        print("H\(level): \(text)")
    }
}

// 2) 渲染成 SwiftUI 视图
MarkdownBlockRenderer(markdown: source, theme: .standard)

// 3) 自定义语法高亮（通过环境注入）
struct MyHighlighter: CodeHighlightProviding {
    var cacheIdentifier: String { "my-highlighter" }
    func highlight(code: String, language: String?) -> AttributedString? { nil }
}
MyView()
    .environment(\.codeHighlightProvider, MyHighlighter())

// 4) 后台预热渲染缓存
Task.detached(priority: .utility) {
    MarkdownRenderCache.warm(markdown: longMessage)
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiKitMarkdown.git
cd LumiKitMarkdown && swift test
```
