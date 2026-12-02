# PluginCodeEditorLanguages

为编辑器提供**内置语言的语法高亮**：把 Tree-sitter 语法与查询文件打包成编辑器语言贡献，安装到 `EditorProviding` 的扩展包里。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginCodeEditorLanguages`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `CodeEditorLanguagesPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.editor-languages`，`order = 2`，分类 `.editor`，策略 `.required` |
| `BuiltInGrammarProvider` | `LanguageGrammarProviding` 实现：提供 Tree-sitter 语言指针与 `highlights` / `injections` / `locals` / `folds` 查询文件 URL（包内可见） |
| `CodeEditorLanguagesPlugin.descriptors` | 内置语言描述符表（`EditorLanguageDescriptor`） |

### 支持的语言

| languageId | 显示名 | 文件扩展名 | 高亮语法 |
|------------|--------|-----------|----------|
| `swift` | Swift | `.swift` | swift |
| `javascript` | JavaScript | `.js` `.jsx` `.mjs` `.cjs` | javascript |
| `typescript` | TypeScript | `.ts` `.mts` `.cts` | typescript |
| `typescriptreact` | TypeScript React | `.tsx` | tsx |
| `json` | JSON | `.json` `.jsonc` | json |
| `markdown` | Markdown | `.md` `.markdown` `.mdown` `.mkd` | markdown |
| `python` | Python | `.py` `.pyi` `.pyw` | python |
| `shellscript` | Shell Script | `.sh` `.bash` `.zsh` | bash |
| `yaml` | YAML | `.yaml` `.yml` | yaml |

每个描述符还携带 shebang 别名、行注释符、区间注释符与 LSP 语言 ID。

### 行为要点

- **安装与卸载**：`onBoot` 解析 `EditorProviding`，把语言描述符与对应语法组装成 `EditorContributionBundle`（`languages:` 字段）并 `installBundle(for: id, with:)`；`onShutdown` 用 `nil` 撤回。
- **语法指针**：`BuiltInGrammarProvider` 以闭包形式持有 Tree-sitter 语言函数指针（`tree_sitter_swift()` 等），按需调用，避免初始化期就加载全部语法。
- **查询文件**：从模块资源包的 `Resources/tree-sitter-<grammarId>/` 目录读取 `highlights.scm`、`injections.scm`、`locals.scm`、`folds.scm`；缺失的查询返回空而不报错。
- **依赖声明**：插件依赖 `com.coffic.lumi.plugin.editor-host`。
- **必备插件**：`policy = .required`，随宿主一同装配，保证编辑器一启动就有基础高亮。

### 目录结构

```
Sources/PluginCodeEditorLanguages/
├── CodeEditorLanguagesPlugin.swift  # 插件入口：语言描述符表 + 语法 Provider 装配
└── BuiltInGrammarProvider.swift     # LanguageGrammarProviding 实现，读取 .scm 查询文件
```

语言查询文件（`highlights.scm` 等）随包资源 `../../Resources` 一并拷贝进模块。

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `ProviderEditor`（本地 `../ProviderEditor`） | `EditorProviding`、`EditorLanguageDescriptor`、`EditorLanguageContribution`、`EditorContributionBundle`、`LanguageGrammarProviding` |
| `PluginCodeEditorHost`（本地 `../PluginCodeEditorHost`） | 编辑器宿主插件（被依赖的编辑器实现） |
| `KitEditorLanguageRuntime`（本地 `../KitEditorLanguageRuntime`） | 编辑器语言运行时支撑 |
| `LumiKitTreeSitterGrammars` | 预编译语法：JavaScript、Python、YAML |
| `tree-sitter-swift`（固定 revision） | Swift 语法 |
| `tree-sitter-typescript`（固定 revision） | TypeScript / TSX 语法 |
| `tree-sitter-json`（exact 0.24.8） | JSON 语法 |
| `tree-sitter-bash`（exact 0.25.1） | Bash 语法 |
| `tree-sitter-markdown`（exact 0.5.4） | Markdown 语法 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginCodeEditorLanguages"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginCodeEditorLanguages"]),
]
```

### 使用示例

```swift
import PluginCodeEditorLanguages
import ProviderEditor

// 注册插件（由 Factory* 统一装配；policy 为 .required）
let plugin = CodeEditorLanguagesPlugin()
kernel.registerPlugin(plugin)

// 安装后即可通过编辑器契约看到语言贡献
let editor = kernel.resolveProvider(EditorProviding.self)!
let descriptors = CodeEditorLanguagesPlugin.descriptors
print(descriptors.map(\.languageId))   // swift / javascript / typescript / ...
```

## Testing

From this package directory:

```sh
swift test
```
