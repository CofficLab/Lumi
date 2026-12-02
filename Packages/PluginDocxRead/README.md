# PluginDocxRead

DOCX 文档读取插件：提供 `read_docx` Agent 工具，把本地 Word（.docx）文件转换成纯文本，
供 Agent 分析、总结或引用。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDocxRead`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `DocxReadPlugin` | 插件入口（`SuperPlugin`）：在 `onBoot` 注册工具、`onShutdown` 撤回 |
| `DocxReadTool` | Agent 工具 `read_docx`：校验 OOXML 包 → 调用 `/usr/bin/textutil` 转文本 → 返回正文 |

### 工具参数

| 参数 | 类型 | 说明 |
|------|------|------|
| `path` | string（必填） | DOCX 文件的绝对路径 |

### 行为要点

- **先校验、后转换**：直接调用 `textutil` 时，零字节文件、纯文本改名、截断文件同样
  以 0 退出并产出空文本。工具先用 `validateDocxPackage` 解析 ZIP 中央目录，
  确认同时存在 `[Content_Types].xml` 与 `word/document.xml`，否则报「不是有效的 DOCX」。
- **空文档可区分**：有效但无正文的 DOCX 转换后只剩空白，返回 `(empty DOCX)` 而不是错误。
- **可取消**：轮询进程运行状态代替阻塞等待；命中取消立即 `terminate()` 子进程并抛
  `CancellationError`，不会留下孤儿 `textutil`。
- **编码与管道**：`stderr` 经 `readabilityHandler` 增量回收，管道 fd 确定性关闭。

### 目录结构

```text
Sources/PluginDocxRead/
├── DocxReadPlugin.swift       # 插件入口：SuperPlugin 装配
├── Services/
│   └── PluginLocalization.swift
└── Tools/
    └── DocxReadTool.swift     # read_docx 工具与 OOXML 校验 / 文本提取
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginDocxRead"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDocxRead"]),
]
```

依赖说明：

- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议（`SuperAgentTool`）。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiLocalizationKit`：本地化。
- `LumiLoggingKit`：日志。

### 使用示例

```swift
import PluginDocxRead

// 宿主装配
kernel.registerPlugin(DocxReadPlugin())

// 工具清单
DocxReadPlugin.agentTools.map(\.name)   // ["read_docx"]
```

## Testing

From this package directory:

```sh
swift test
```
