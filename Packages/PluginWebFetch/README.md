# PluginWebFetch

网页抓取插件：提供 `web_fetch` Agent 工具，抓取 URL 内容并转换为 Markdown（JSON、纯文本与二进制文件各有处理策略）。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginWebFetch`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `WebFetchPlugin` | 插件入口（`SuperPlugin`）：注入网络能力并向 `ToolManagerProviding` 注册工具 |
| `WebFetchTool` | Agent 工具 `web_fetch`：抓取 URL 并返回 Markdown 化内容 |
| `WebFetchService` | 抓取与内容处理的核心：按 Content-Type 分派、拼装结果头 |
| `WebFetchFetching` | 抓取协议：`data(for:)` 返回数据与 HTTP 响应 |
| `KernelWebFetchFetcher` | 基于 `NetworkProviding` 的抓取实现 |
| `WebFetchRuntime` | 运行时持有：主插件在 `onBoot` 注入 fetcher，工具在 `execute` 时读取 |
| `HTMLToMarkdownConverter` | HTML → Markdown 转换器（标题、链接、图片、列表、代码块、引用、表格） |
| `WebFetchCache` | 线程安全缓存（`NSLock`），默认 50 条 / 15 分钟 TTL |
| `CachedContent` | 缓存条目：内容、Content-Type、状态码、大小、耗时、抓取时间 |
| `WebFetchError` | 错误枚举：URL 无效、协议不支持、HTTP 状态、解码失败等 |

### 工具参数

| 参数 | 类型 | 说明 |
|------|------|------|
| `url` | string（必填） | 待抓取的 HTTP/HTTPS URL |
| `prompt` | string（可选） | 按关键词从正文中提取相关段落 |

### 行为要点

- **工具风险等级 `medium`**：只读外部内容，但会发起网络请求。
- **可并行**：`executionCapability` 为 `.parallelReadOnly`；缓存有锁保护，可并发访问。
- **只支持 HTTP/HTTPS**：`file://`、`ftp://` 等一律拒绝；重定向目标同样校验协议，
  协议相对地址（`//host/path`）按原协议补全。
- **重定向不自动跟随**：返回一段说明（含新 URL），提示 Agent 用新 URL 再调用一次；
  跨域重定向会显式标注。
- **编码按声明解析**：先试 UTF-8，再试 Content-Type 声明的 charset，最后 ASCII，
  避免合法声明 GBK/GB18030 的正文被判为不可解码。
- **相对链接以最终响应 URL 为基准**：`URLSession` 自动跟随重定向后若仍用请求 URL
  解析，子目录文档里的相对地址会指向错误位置。
- **缓存全量结果**：缓存的是完整渲染内容而非 prompt 过滤后的子集，
  否则后续不同 prompt 的请求只能在一开始过滤剩下的内容里再过滤，永久丢失其余正文。
- **内容分派**：`text/html` → Markdown；`application/json` → 格式化代码块；
  `text/plain` → 原样；PDF / 图片 / 其它二进制 → 落盘到临时目录并返回路径。
- **失败必须抛错**：参数缺失、网络不可用都抛 `ToolExecutionError`，不返回 `"Error: ..."` 文本。

### 目录结构

```text
Sources/PluginWebFetch/
├── WebFetchPlugin.swift            # 插件入口：装配 fetcher 与工具
├── Internal/
│   ├── WebFetchService.swift       # 抓取、内容分派、prompt 提取、错误定义
│   ├── WebFetchCache.swift         # 缓存与缓存条目
│   └── HTMLToMarkdownConverter.swift # HTML → Markdown
├── Tools/
│   └── WebFetchTool.swift          # web_fetch 工具
└── Services/
    ├── WebFetchRuntime.swift       # 运行时 fetcher 持有
    └── PluginLocalization.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginWebFetch"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginWebFetch"]),
]
```

依赖说明：

- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议与 `ToolExecutionError`。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiProviders` → `ProviderNetwork`：实际 HTTP 请求。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。
- `LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

### 使用示例

```swift
import PluginWebFetch

// 宿主装配
kernel.registerPlugin(WebFetchPlugin())

// 直接调用核心服务（工具之外的用法）
let fetcher = KernelWebFetchFetcher(network: network)
let service = WebFetchService(fetcher: fetcher)
let markdown = try await service.fetch(urlString: "https://example.com")
```

## Testing

From this package directory:

```sh
swift test
```
