# KitEditorLanguageRuntime

Lumi 的编辑器语言运行时 Kit 包：提供语言描述符注册、语言识别（扩展名 / shebang / modeline）、
tree-sitter grammar 提供协议与高亮查询缓存，支撑代码编辑器与语言插件。

- 语言由插件注册到 `LanguageRegistry`，运行时按语言 id、grammar id、扩展名查询。
- 语法（grammar）与高亮查询（`.scm`）由语言插件通过 `LanguageGrammarProviding` 提供，
  本包只负责注册、查找与缓存。

## Package

- Product: `EditorLanguageRuntime`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `EditorLanguageDescriptor` | 语言描述符：`languageId`、`displayName`、`fileExtensions`、`shebangAliases`、`additionalModelineIds`、行注释/块注释符号、`highlightLanguageId`、`lspLanguageId`、`parentHighlightLanguageId`、`additionalHighlightStems` |
| `EditorLanguageContext` | 面向运行时的语言上下文，是描述符的轻量视图（`languageId` / `highlightLanguageId` / `lspLanguageId` / `tsName` / `lineCommentString` / `rangeCommentStrings` / `extensions`），并提供 `.plainText` 兜底 |
| `LanguageRegistry` | 语言注册表（`ObservableObject`）：`register(_:)`、`registerGrammarProvider(_:)`、`unregister(languageId:)`、`unregisterGrammarProvider(grammarId:)`、`descriptor(for:)`、`grammar(for:)`、`lspLanguageId(forExtension:)`、`detectLanguage(url:prefixBuffer:suffixBuffer:)`、`context(for:)`、`context(forHighlightGrammarId:)`、`treeSitterLanguage(for:)`、`highlightQuery(for:)`、`availableLanguageIDs`、`reset()`；另有 `shared` 单例 |
| `LanguageGrammarProviding` | 语法提供协议（由语言插件实现）：`grammarId`、`treeSitterLanguage()`、`highlightQueryURLs()`、`injectionQueryURL()`、`localsQueryURL()`、`foldsQueryURL()` |
| `BundledGrammarProvider` | 协议的开箱实现：从插件资源 bundle 读取 `highlights.scm` / `injections.scm` / `locals.scm` / `folds.scm` |
| `LanguageQueryRegistry` | 高亮查询缓存：`query(for:highlightURLs:parentHighlightURLs:language:)`、`invalidate(grammarId:)`、`reset()`；`shared` 单例 |
| `LanguageDetection` | 纯函数识别：`detect(descriptors:url:prefixBuffer:suffixBuffer:)` |
| `LanguageResourceLocator` | 资源定位：`resourceURL(in:grammarFolderName:fileName:)`、`highlightURLs(in:grammarFolderName:additionalStems:)` |
| `EditorLanguageRuntimeLocalization` | 本地化取值入口 |

### 行为要点

- 识别优先级：**URL（文件名 / 扩展名）→ shebang → modeline**，都不命中时回退 `.plainText`。
- shebang 采用 token 级匹配（按非字母数字切分），避免「扩展名 `h` 命中 `#!/bin/bash`」这类误判。
- modeline 同时支持 Vim（`vim: ft=swift`）与 Emacs（`-*- mode: swift -*-`）两种写法，
  并用 `\b` 边界避免 `soft=` 之类被误解析成 `ft=`。
- `LanguageRegistry` 与 `LanguageQueryRegistry` 内部用锁保护状态，公开为 `@unchecked Sendable`，
  可在后台线程安全使用；`LanguageRegistry` 同时是 `ObservableObject`，便于 SwiftUI 观察。
- 高亮查询缓存按 grammar id 存放；父语言（`parentHighlightLanguageId`）的查询会先拼接再编译，
  使 Swift 这类继承语法的子类共享父类高亮规则。
- `LanguageResourceLocator` 会在 `<bundle>/<folder>` 与 `<bundle>/Resources/<folder>` 两个位置查找，
  兼容不同的资源打包方式。

### 目录结构

```
Sources/KitEditorLanguageRuntime/
├── EditorLanguageDescriptor.swift   # 语言描述符模型
├── EditorLanguageContext.swift      # 运行时语言上下文
├── LanguageRegistry.swift           # 语言与 grammar 注册表
├── LanguageDetection.swift          # 语言识别（URL / shebang / modeline）
├── BundledGrammarProvider.swift     # 从 bundle 加载的 grammar 提供实现
├── LanguageQueryRegistry.swift      # 高亮查询缓存
├── LanguageResourceLocator.swift    # 资源定位
└── EditorLanguageRuntimeLocalization.swift
```

## 依赖与集成

- `SwiftTreeSitter` → `SwiftTreeSitter`：tree-sitter `Language` / `Query` 类型。
- `LumiLocalization` → `LumiLocalizationKit`：本地化文案。

```swift
dependencies: [
    .package(path: "../KitEditorLanguageRuntime"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["EditorLanguageRuntime"]),
]
```

### 使用示例

```swift
import EditorLanguageRuntime

// 语言插件注册描述符与 grammar
LanguageRegistry.shared.register(
    EditorLanguageDescriptor(
        languageId: "swift",
        displayName: "Swift",
        fileExtensions: ["swift"],
        lineComment: "//",
        rangeCommentOpen: "/*",
        rangeCommentClose: "*/",
        highlightLanguageId: "swift",
        lspLanguageId: "sourcekit"
    )
)

// 编辑器打开文件时识别语言
let context = LanguageRegistry.shared.detectLanguage(
    url: URL(fileURLWithPath: "/tmp/main.swift"),
    prefixBuffer: "#!/usr/bin/env swift\n"
)
print(context.languageId, context.lineCommentString)

// 取 tree-sitter 语言与高亮查询
if let language = LanguageRegistry.shared.treeSitterLanguage(for: context),
   let query = LanguageRegistry.shared.highlightQuery(for: context) {
    print("grammar 已就绪：\(language)")
}
```

## Testing

From this package directory:

```sh
swift test
```
