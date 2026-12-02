# KitWebAPI

Lumi 的外部 HTTP API 基础层 Kit 包：把内核里已注册的 Agent Tool 暴露成 HTTP 端点，
并提供插件路由贡献机制与核心控制面（服务状态、插件启停、会话与消息）。

- **Agent Tool → HTTP 桥接**：外部调用方（IDE 插件、脚本、网页控制台）用统一方式触达 Lumi 能力，
  不必为每个工具手写一个端点。
- **控制面**：服务状态、插件列表与启停、会话列表 / 详情 / 消息 / 选中 / 重命名 / 删除。
- **路由贡献**：插件用一行代码登记自己的端点，由宿主统一下发，插件不与服务产生启动顺序耦合。

## Package

- Product: `KitWebAPI`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 工具桥接

| 类型 | 职责 |
| --- | --- |
| `WebToolBridge` | 工具桥接器（`@MainActor`）：`toolDescriptors()`、`toolDescriptor(named:)`、`invoke(tool:arguments:conversationID:)`、`refresh()` |
| `WebToolDescriptor` | 工具描述：`name`、`pluginID`、`description`、`schema`（`JSONValue`）、`executionCapability` |
| `WebToolExecutionResult` | 执行结果：`tool`、`content`、`isError`、`duration`、`awaitingUserResponse`、`images` |
| `JSONValue` | 可编码 JSON 值类型（`null` / `bool` / `number` / `integer` / `string` / `array` / `object`），提供 `init(schema: [String: Any])` 与 `anyValue` |
| `WebToolInvokeRequest` | `POST /api/v1/tools/:name/invoke` 的请求体：`arguments`、`conversationID` |
| `WebToolRoutes` | 工具路由集合：`makeRoutes(bridge:prefix:)` |

### 路由贡献

| 类型 | 职责 |
| --- | --- |
| `WebRouteRegistrar` | 插件侧登记器：`contribute(_ routes:)` / `contribute(_ builder:)` / `revoke()` / `registeredRoutes` |
| `WebRouteContributionTable` | 登记表：`registrar(for:)`、`remove(pluginID:)`、`snapshot()`、`pluginCount`、`routeCount` |
| `WebRouteContributionHost` | 宿主侧下发器：`contribute(_:forPlugin:)`、`revoke(pluginID:)`、`publish()`、`unpublishAll()`、`startObserving()` / `stopObserving()`、`contributedPluginCount`、`activeRouteCount` |

### 控制面

| 类型 | 职责 |
| --- | --- |
| `WebControlContext` | 控制面依赖集合：`conversations`、`messages`、`toolManager`、`pluginControl`、`pluginManager` |
| `WebControlRoutes` | 控制面路由集合：`makeRoutes(context:routeCounts:serviceInfo:prefix:)` |
| `WebStatusResponse` | 状态响应：`service`（版本 / uptime / routeCount / 鉴权状态 / host / port）、`plugins`（total / enabled）、`selectedConversationID`、`toolCount` |
| `WebPluginSummary` | 插件摘要：`id`、`name`、`description`、`category`、`stage`、`enabled`、`configurable`、`routeCount` |
| `WebPluginToggleRequest` / `WebPluginToggleResponse` | 插件启停请求体与响应体 |
| `WebConversationSummary` | 会话摘要：`id`、`title`、`preview`、`createdAt`、`updatedAt`、`projectPath`、`modelID`、`automationLevel` |
| `WebMessageSummary` | 消息摘要：`id`、`role`、`content`、`createdAt` 等 |
| `WebTitleRequest` | 会话重命名请求体：`title` |

### 行为要点

- **工具端点**：`GET /api/v1/tools` 列出全部工具（含参数 schema）；
  `GET /api/v1/tools/:name` 查看单个工具；`POST /api/v1/tools/:name/invoke` 调用工具。
- **归属索引会刷新**：工具注册表随插件启停与 MCP 连接变化，
  查询描述前会重建「工具名 → 插件 ID」索引，避免把后注册的工具误报为 `Built-in`。
- **会话上下文必需**：调用工具必须能解析出 `conversationID`（请求体指定 / 兜底值 / 解析器），
  否则返回 400。
- **会话必须真实存在**：提供 `conversationExists` 校验器时，不存在的会话在授权之前被拒绝（404），
  防止用虚构 UUID 绕过当前会话的自动化边界。
- **沿用会话授权策略**：调用前走 `authorizationDecision`——Chat 直接拒绝（403），
  需要用户确认的调用不执行（HTTP 侧无法弹窗），与正常 Agent 路径保持一致。
- **状态码语义**：工具自身返回错误时仍用 200，由 body 里的 `isError` 表达；
  HTTP 状态码只表示「调用是否送达」。
- **控制面端点**：`/status`、`/plugins`、`/plugins/:id/enable`、`/plugins/:id/disable`、
  `/conversations`、`/conversations/:id`、`/conversations/:id/messages`、
  `/conversations/:id/select`、`/conversations/:id/title`（DELETE 删除会话）。
- **登记与下发分离**：插件在 `onBoot` 里只登记路由，宿主在插件全部就绪后 `publish()` 统一下发；
  插件被禁用时路由自动下线，重新启用时自动恢复。
- **只下发已启用插件**的路由；拿不到插件管理器时假定为启用——无法判定状态不应阻断端点上线。

### 目录结构

```
Sources/KitWebAPI/
├── WebToolBridge.swift          # 工具桥接器、工具描述、JSONValue、执行结果
├── WebToolRoutes.swift           # 工具 HTTP 路由
├── WebRouteRegistrar.swift       # 插件侧登记器与登记表
├── WebRouteContributionHost.swift # 宿主侧下发器
├── WebControlRoutes.swift        # 控制面路由
└── WebControlModels.swift        # 控制面响应模型
```

## 依赖与集成

- `LumiKitAgentTool` → `KitAgentTool`：`ToolCall`、`ToolExecutionCapability` 等工具契约。
- `LumiProviders` → `ProviderConversation` / `ProviderPluginControl` / `ProviderPluginManaging`：
  会话管理、插件控制与插件启用状态。
- `LumiProviderMessage` → `ProviderMessage`：消息查询。
- `LumiProviderToolManager` → `ProviderToolManager`：`ToolManagerProviding`（工具列表、执行、授权判定）。
- `ProviderWebServer`（本地 path 依赖）：`WebRoute`、`WebRouteBuilder`、`WebAPIError`、`WebPageResult`。

```swift
dependencies: [
    .package(path: "../KitWebAPI"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitWebAPI"]),
]
```

### 使用示例

```swift
import KitWebAPI
import ProviderWebServer

// 1) 工具桥接：把内核里的 Agent Tool 暴露成 HTTP 端点
let bridge = WebToolBridge(
    toolManager: toolManager,
    fallbackConversationID: selectedConversationID,
    conversationExists: { id in await conversationStore.exists(id) }
)
server.register(WebToolRoutes.makeRoutes(bridge: bridge), forPlugin: "lumi-core")

// 2) 控制面
let controlRoutes = WebControlRoutes.makeRoutes(
    context: WebControlContext(
        conversations: conversationManager,
        messages: messageManager,
        toolManager: toolManager,
        pluginControl: pluginControl,
        pluginManager: pluginManager
    ),
    serviceInfo: { WebStatusResponse.Service(version: "1.0", uptime: server.uptime, routeCount: server.registeredRouteCount, authenticationEnabled: server.hasAuthentication, host: "127.0.0.1", port: server.port) }
)
server.register(controlRoutes, forPlugin: "lumi-core")

// 3) 插件侧登记自己的端点（登记与下发分离）
let registrar = WebRouteRegistrar(pluginID: "my-plugin")
registrar.contribute {
    WebRouteBuilder(prefix: "my-plugin")
        .get("/api/v1/my-plugin/state") { _ in try .api(["ready": true]) }
        .build()
}
```

## Testing

From this package directory:

```sh
swift test
```
