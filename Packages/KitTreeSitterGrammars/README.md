# KitTreeSitterGrammars

Lumi 的 tree-sitter 语法包：内嵌 JavaScript / Python / YAML 三套语法，
供代码编辑器、Markdown 高亮等场景使用。

> 说明：本包的实现已迁移到远程仓库 `lumi-softworks/LumiKitTreeSitterGrammars`（当前消费版本 1.0.0），
> Lumi 仓库中通过 SwiftPM 远程依赖引入；本目录仅保留本文档。

## Package

- Product: `TreeSitterJavaScript`、`TreeSitterPython`、`TreeSitterYAML`
  （远程 package 名 `LumiKitTreeSitterGrammars`）
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

| Product | 内容 |
| --- | --- |
| `TreeSitterJavaScript` | JavaScript 语法的生成代码与头文件（`Sources/javascript`） |
| `TreeSitterPython` | Python 语法的生成代码与头文件（`Sources/python`） |
| `TreeSitterYAML` | YAML 语法的生成代码与头文件（`Sources/yaml`） |

每个 target 都是 C target：`publicHeadersPath` 指向 `bindings/swift`，
对外暴露 `tree_sitter_javascript` / `tree_sitter_python` / `tree_sitter_yaml` 解析器入口，
供 `SwiftTreeSitter` 的 `Language(language:)` 使用。

### 为什么不用上游 SPM 包

上游 tree-sitter-javascript v0.25.0、tree-sitter-python v0.25.0 与 tree-sitter-yaml v0.7.2
的 `Package.swift` 改成了「按文件是否存在决定是否编译 `scanner.c`」的写法：

```swift
var sources = ["src/parser.c"]
if FileManager.default.fileExists(atPath: "src/scanner.c") {
    sources.append("src/scanner.c")
}
```

这个 `FileManager` 调用在 xcodebuild 的 manifest 沙箱里恒返回 false，
于是 `scanner.c` 不会进入编译单元，链接期就会报
`_tree_sitter_<lang>_external_scanner_scan` 等符号未定义。
SwiftPM 命令行不受影响，但 Lumi 主工程走 xcodebuild，因此会构建失败。

本包直接 vendor 上游 v0.25.0 / v0.7.2 的生成代码与头文件，并**显式声明** `scanner.c`，
绕开 manifest 里的条件判断；语法内容与上游 tag 完全一致。

### 行为要点

- 语法内容与上游对应 tag 完全一致，不做任何裁剪或改写。
- `src/grammar.json`、`src/node-types.json`、`LICENSE` 不参与编译（`exclude`）。
- YAML 额外编译 `schema.core.c`、`schema.json.c`、`schema.legacy.c`。
- `cSettings: [.headerSearchPath("src")]` 保证生成代码能找到自己的头文件。

### 目录结构

```
Sources/
├── javascript/   # JavaScript 语法：src/parser.c、src/scanner.c、bindings/swift/TreeSitterJavaScript
├── python/       # Python 语法：src/parser.c、src/scanner.c、bindings/swift/TreeSitterPython
└── yaml/         # YAML 语法：src/parser.c、src/scanner.c、schema.*.c、bindings/swift/TreeSitterYAML
```

## 依赖与集成

本包零依赖（纯 C target），通常与 `SwiftTreeSitter` 搭配使用。

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiKitTreeSitterGrammars.git", from: "1.0.0"),
    .package(url: "https://github.com/ChimeHQ/SwiftTreeSitter.git", from: "0.25.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "TreeSitterJavaScript", package: "LumiKitTreeSitterGrammars"),
        .product(name: "SwiftTreeSitter", package: "SwiftTreeSitter"),
    ]),
]
```

### 使用示例

```swift
import SwiftTreeSitter
import TreeSitterJavaScript

let language = Language(language: tree_sitter_javascript())
let parser = Parser()
parser.setLanguage(language)

let tree = parser.parse("const a = 1")
print(tree?.rootNode?.nodeType ?? "nil")
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiKitTreeSitterGrammars.git
cd LumiKitTreeSitterGrammars && swift build
```
