# ProviderWebServer

本地 Web 服务能力的契约包：定义「插件贡献路由 → 宿主聚合 → 本地 HTTP 服务对外暴露」的协议与数据模型。

## Package

- Product: `ProviderWebServer`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

插件把自己的能力（如切换主题）暴露成本地 HTTP 端点，由宿主聚合成一个只监听回环地址的服务。本包定义路由模型、请求 / 响应结构、鉴权与 CORS 策略、分页与错误信封，以及路由注册表的线程安全实现。

### 核心协议

| 协议 | 说明 |
|------|------|
| `WebServerProviding` | 基础能力：`register(_:forPlugin:)`、`unregister(pluginID:)`、`start()` / `stop()`、`port`、`isRunning`、`addWebServerObserver(_:)` |
| `WebServerExtendedProviding` | 扩展能力：在基础之上提供鉴权策略、请求日志接收端与路由自描述摘要 |
| `WebRequestLogSink` | 请求日志接收端协议 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `WebRoute` | 路由模型：`id`、`method`、`path`（支持 `:param` 占位符）、`description`、处理器闭包 |
| `WebRouteRequest` | 请求模型：方法、路径、路径参数、查询参数、请求头、请求体；`decodeBody(as:)`、`requirePathParameter(_:)`、`pagination` |
| `WebRouteResponse` | 响应模型：状态码、响应头、响应体；`json` / `text` / `api` / `apiPage` / `apiError` 等构造器 |
| `WebRouteBuilder` | 声明式路由构建器（`get` / `post` / `put` / `patch` / `delete` + `build()`） |
| `HTTPMethod` | HTTP 方法枚举 |
| `WebAPIError` | 统一错误集：`badRequest`、`unauthorized`、`forbidden`、`notFound`、`methodNotAllowed`、`conflict`、`payloadTooLarge`、`unsupportedMediaType`、`internalError`、`unavailable`、`timeout` |
| `WebErrorResponse` / `WebAPIEnvelope` / `WebAPIDecodableEnvelope` | 统一 JSON 错误体与响应信封（带 `requestID` 与 `version`） |
| `WebAPIVersion` | API 版本枚举（`prefix` 形如 `/api/v1`），`current` 为当前版本 |
| `WebAuthPolicy` / `WebAuthScheme` / `WebCredentialStore` | 鉴权策略：`required` / `optional` / `none`，凭据校验与存储 |
| `WebCORSPolicy` | CORS 策略：允许的来源、方法、请求头、是否允许凭证、预检缓存时长 |
| `WebPagination` / `WebPageResult` | 分页模型：offset / limit（默认 50，上限 500）与分页结果 |
| `WebRequestActivity` | 一次已处理请求的活动记录（插件、方法、路径、状态码、时间） |
| `WebRequestLog` | 请求日志条目 |
| `WebRouteSummary` | 路由摘要，供自描述端点返回 |
| `WebRouteRegistry` | 线程安全的路由表（按插件分组、幂等替换、快照匹配） |
| `WebServerEvent` | 事件枚举：`started(port:)`、`stopped`、`routesChanged(pluginID:)` |
| `WebServerObserverHandle` | 观察者句柄协议 |
| `DefaultWebServerProviding` | 内存骨架实现：路由聚合 + `:param` 匹配，不真实绑定套接字 |

### 行为要点

- `WebServerProviding` 刻意**不**标 `@MainActor`：套接字监听与连接处理在后台线程进行；路由注册由宿主在主线程同步发起，实现需自行保证路由表线程安全（`WebRouteRegistry` 已内置锁）。
- 同一 `pluginID` 再次 `register` 会整体替换其旧路由（幂等替换）；传入空数组等效于注销，便于插件热卸载。
- `WebAPIError` 一律映射到正确的 HTTP 状态码，未识别的错误按 500 处理且**不回显内部细节**。
- `WebAuthPolicy.validate(headers:)` 在派发前统一校验，插件处理器无需各自实现鉴权。
- `WebRequestActivity.isMutation` 对 `POST` / `PUT` / `PATCH` / `DELETE` 为真，`isSuccess` 对 2xx 为真。

### 目录结构

```
Sources/ProviderWebServer/
├── WebServerProviding.swift        # 基础协议、事件与句柄
├── WebServerExtendedProviding.swift # 扩展协议、路由摘要与 WebRouteRegistry
├── WebRoute.swift                  # 路由 / 请求 / 响应模型
├── WebRouteBuilder.swift           # 声明式路由构建器
├── HTTPMethod.swift                # HTTP 方法枚举
├── WebAPIError.swift               # 统一错误集与响应信封
├── WebAuthPolicy.swift             # 鉴权策略与凭据存储
├── WebCORSPolicy.swift             # CORS 策略
├── WebPagination.swift             # 分页模型与请求日志
├── WebRequestActivity.swift        # 请求活动记录
└── DefaultWebServerProviding.swift # 内存骨架实现
```

## 依赖与集成

无外部依赖。

```swift
dependencies: [
    .package(path: "../ProviderWebServer"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderWebServer"]),
]
```

### 使用示例

```swift
import ProviderWebServer

// 通过内核解析 Provider
guard let server = kernel.resolveProvider((any WebServerProviding).self) else {
    return
}

// 插件贡献一组路由（id 形如 "<prefix>.<method>.<path>"）
let routes = WebRouteBuilder(prefix: "theme-manager")
    .get("/themes", description: "列出全部主题") { _ in
        try .json(["ok": true])
    }
    .post("/themes/:id/select", description: "切换主题") { request in
        try .json(["id": request.pathParameters["id"] ?? ""])
    }
    .build()

server.register(routes, forPlugin: "plugin-theme-manager")

// 启动本地服务
try await server.start()
print("监听端口：\(server.port)")

// 插件停用时注销自己的路由
server.unregister(pluginID: "plugin-theme-manager")
```

## Testing

From this package directory:

```sh
swift test
```
