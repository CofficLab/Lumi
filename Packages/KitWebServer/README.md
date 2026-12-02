# KitWebServer

Lumi 的本地 HTTP 服务 Kit 包：基于 Hummingbird 实现一个只监听回环地址的 Web 服务，
聚合各插件通过 `WebServerProviding` 注册的路由，并提供鉴权、CORS 与请求日志能力。

- 路由表由服务端统一维护，插件增删路由只改表、不重建 Hummingbird 路由器。
- 请求管线完整：请求 ID → Host 校验 → CORS 预检 → 鉴权 → 跨源写保护 →
  路由匹配 → 错误映射 → 请求日志。

## Package

- Product: `KitWebServer`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `LumiWebServer` | 本地 Web 服务实现（`WebServerExtendedProviding`）：`port`、`boundPort`、`isRunning`、`uptime`、`registeredRouteCount`、`authPolicy`、`hasAuthentication`、`requestLogSink`、`onActivity`；`register(_:forPlugin:)`、`unregister(pluginID:)`、`setAuthPolicy(_:)`、`setRequestLogSink(_:)`、`registeredRouteSummaries()`、`start()`、`stop()` |
| `RouteMatcher` | 路由路径模板匹配器：`init(template:)`、`match(_:)`，支持字面量、`:param`、`*`、`**` |
| `LumiWebServerError` | 服务错误：`.failedToStart(underlying:)` |

### 行为要点

- **只监听回环**：监听地址固定为 `127.0.0.1`，默认端口 7310；实际绑定端口写入 `boundPort`。
- **Host 白名单校验**：`Host` 不在回环白名单内直接 403，挡住 DNS rebinding 攻击。
- **鉴权**：构造时传入 `authToken` 即启用 Bearer 鉴权；也可通过 `setAuthPolicy(_:)` 运行时调整。
- **跨源写保护**：浏览器发起的跨源写请求直接 403；无 `Origin` 的原生客户端放行。
- **CORS**：`OPTIONS` 预检直接返回允许的方法与请求头；未配置 `WebCORSPolicy` 时不返回 CORS 头。
- **路由匹配**：命中执行 handler（`@MainActor`，派发到主线程执行）；未命中 404；
  路径匹配但方法不符 405。handler 的 `WebAPIError` 会映射为对应状态码与统一 JSON 错误体。
- **自描述端点**：`GET /api/plugins` 返回所有已注册路由的清单（插件、方法、路径、描述）。
- **请求体上限**：默认 1 MiB，防止超大请求耗尽内存。
- **请求 ID**：生成或透传 `X-Request-ID` 并写回响应头，便于日志关联。
- **生命周期串行化**：`start` / `stop` 重叠调用由生命周期阶段机串行化；
  启动结果可能早于等待者挂起，`StartGate` 会缓存早期结果避免 `start` 永久挂起。
- **插件热卸载**：路由按 `pluginID` 分组保存，`unregister(pluginID:)` 可整组移除。

### 目录结构

```
Sources/KitWebServer/
├── LumiWebServer.swift  # 服务实现、请求管线、生命周期
└── RouteMatcher.swift   # 路径模板匹配器
```

## 依赖与集成

- `ProviderWebServer`（本地 path 依赖）：`WebServerProviding` / `WebServerExtendedProviding` 协议、
  `WebRoute`、`WebAuthPolicy`、`WebCORSPolicy`、`WebRequestActivity`、`WebRouteSummary`。
- `hummingbird` → `Hummingbird`：HTTP 服务框架。
- `swift-service-lifecycle` → `ServiceLifecycle`：服务组生命周期管理。

```swift
dependencies: [
    .package(path: "../KitWebServer"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitWebServer"]),
]
```

### 使用示例

```swift
import KitWebServer
import ProviderWebServer

// 1) 启动本地服务（只监听 127.0.0.1:7310）
let server = LumiWebServer(port: 7310, authToken: "local-token")
try await server.start()
print("listening on \(server.boundPort ?? server.port)")

// 2) 插件注册自己的路由（handler 在主线程执行）
server.register([
    WebRoute(
        id: "myplugin.status",
        method: .get,
        path: "/api/myplugin/status",
        description: "查询插件状态"
    ) { request in
        try WebRouteResponse.json(["ok": true])
    }
], forPlugin: "myplugin")

// 3) 插件被禁用时整组注销
server.unregister(pluginID: "myplugin")

// 4) 运行时调整鉴权策略
server.setAuthPolicy(WebAuthPolicy(schemes: [.bearer], allowsAnonymous: false))

// 5) 停止
await server.stop()
```

## Testing

From this package directory:

```sh
swift test
```
