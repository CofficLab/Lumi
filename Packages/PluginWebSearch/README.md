# PluginWebSearch

网页搜索插件：提供 `web_search` Agent 工具，通过 DuckDuckGo 的 HTML 端点检索并返回前 5 条结果。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginWebSearch`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `WebSearchPlugin` | 插件入口（`SuperPlugin`）：注入网络能力并向 `ToolManagerProviding` 注册工具 |
| `WebSearchTool` | Agent 工具 `web_search`：查询并渲染结果列表 |
| `WebSearchResult` | 搜索结果：`title` / `url` / `snippet` |
| `WebSearchError` | 错误枚举：后端返回非 200、响应不可读 |
| `WebSearchRuntime` | 运行时持有：主插件在 `onBoot` 注入 `NetworkProviding` |

### 工具参数

| 参数 | 类型 | 说明 |
|------|------|------|
| `query` | string（必填） | 搜索关键词，首尾空白会被裁剪；空串视为参数缺失 |

### 行为要点

- **工具风险等级 `low`**：只读检索，不改动本地状态。
- **可并行**：`executionCapability` 为 `.parallelReadOnly`，无共享可变状态。
- **只认 200**：非 200 响应（429/500 错误页、DuckDuckGo 反爬的 202 挑战页）都不含结果锚点，
  直接解析会把拦截伪装成"无结果"的成功，因此必须精确判断状态码为 200，
  否则抛出 `WebSearchError.badStatus`（区别于真正的"没搜到"）。
- **DuckDuckGo 链接解码**：结果 href 是 `//duckduckgo.com/l/?uddg=<encoded>`，
  解析出 `uddg` 参数还原成真实 URL。
- **结果上限 5 条**：渲染时取前 5 条，每条输出标题（Markdown 链接）与摘要。
- **HTML 实体与标签清理**：结果标题与摘要会去掉标签并解码 `&amp;`、`&quot;`、`&#x27;` 等实体。
- **可注入搜索客户端**：`WebSearchTool(searchClient:)` 允许替换检索实现，便于测试。

### 目录结构

```text
Sources/PluginWebSearch/
├── WebSearchPlugin.swift         # 插件入口：装配 network 与工具
├── Tools/
│   └── WebSearchTool.swift       # web_search 工具、DuckDuckGo 解析与错误定义
└── Services/
    ├── WebSearchRuntime.swift    # 运行时 network 持有
    └── PluginLocalization.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginWebSearch"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginWebSearch"]),
]
```

依赖说明：

- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议与 `ToolExecutionError`。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiProviders` → `ProviderNetwork`：向 DuckDuckGo 发起 HTTP 请求。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。
- `LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

### 使用示例

```swift
import PluginWebSearch

// 宿主装配
kernel.registerPlugin(WebSearchPlugin())

// 替换检索实现（测试或自定义后端）
let tool = WebSearchTool { query in
    [WebSearchResult(title: "示例", url: "https://example.com", snippet: "摘要")]
}
```

## Testing

From this package directory:

```sh
swift test
```
