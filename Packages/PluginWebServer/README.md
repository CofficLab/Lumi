# PluginWebServer

本地 HTTP 服务插件：为本地工具提供一个仅回环地址（127.0.0.1）可访问的 HTTP API，
默认端口 7310，提供状态、插件、会话与 Agent Tool 四组核心端点，并允许其它插件声明式贡献自己的路由。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginWebServer`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `WebServerPlugin` | 插件入口（`SuperPlugin`）：创建服务、注册 Provider、装配核心路由与工具桥接 |
| `registrar(for:)` | 为其它插件取得 `WebRouteRegistrar`，声明自己的 HTTP 端点 |
| `WebServerSettingsView` | 设置页：展示服务状态、端口与请求日志 |

### 核心端点

| 路径 | 说明 |
|------|------|
| `/api/v1/status` | 服务与插件概览：版本、运行时长、路由数、是否启用鉴权、监听地址与端口 |
| `/api/v1/plugins` | 插件列表与启停，含每个插件贡献的路由数量 |
| `/api/v1/conversations` | 会话与消息的读取 |
| `/api/v1/tools` | Agent Tool 的列表、schema 与调用 |
| `/api/plugins/theme-manager/themes` | 列出全部主题及当前选中 |
| `/api/plugins/theme-manager/themes/:id/select` | 切换到指定主题 |

### 行为要点

- **只绑定回环地址**：服务监听 `127.0.0.1`，默认端口 7310，不对外暴露。
- **启动失败不阻断主应用**：监听异常只记录日志，主应用照常运行。
- **控制面与工具桥接必须一次注册**：`LumiWebServer.register` 对同一插件是整体替换语义，
  分两次注册会让后一组路由覆盖前一组，因此核心路由与工具路由合并成一次 `register`。
- **声明式路由贡献**：其它插件登记的端点由宿主在全部插件启动后统一下发，
  并随插件启停自动上下线；登记与下发分离，插件不必关心服务何时就绪。
- **主题端点以主题插件名义贡献**：随主题管理插件的启停同步上下线。
- **工具桥接的存在性校验**：没有会话管理器时任何会话 ID 都无法证实存在，一律拒绝，
  避免虚构会话被策略层当成有效目标。
- **请求日志与 Toast 反馈**：服务保留最近若干条请求日志供设置页诊断；
  成功的写操作会通过 `ToastProviding` 弹出提示。

### 目录结构

```text
Sources/PluginWebServer/
├── WebServerPlugin.swift      # 插件入口：服务创建、路由装配、设置项
└── WebServerSettingsView.swift # 设置页
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginWebServer"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginWebServer"]),
]
```

依赖说明：

- `ProviderWebServer`（本地包）：`WebServerProviding` 契约，服务实现注册进内核 Provider 容器。
- `KitWebServer`（本地包）：基于 Hummingbird 的真实 HTTP 监听与动态路由。
- `KitWebAPI`（本地包）：控制面路由（状态 / 插件 / 会话）与 Agent Tool 桥接路由。
- `LumiProviders` → `ProviderTheme` / `ProviderToast` / `ProviderPluginControl` / `ProviderPluginManaging`：主题切换、提示与插件启停。
- `LumiProviders` → `ProviderConversation` / `ProviderMessage`：会话与消息访问。
- `LumiProviderToolManager` → `ProviderToolManager`：Agent Tool 列表与调用。
- `LumiSettings` → `ProviderSettingView`：贡献设置页入口。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。

### 使用示例

```swift
import PluginWebServer

// 宿主装配
kernel.registerPlugin(WebServerPlugin())

// 其它插件声明自己的端点
let registrar = webServerPlugin.registrar(for: "com.example.my-plugin")
registrar.contribute {
    WebRouteBuilder(prefix: "my-plugin")
        .get("/api/plugins/my-plugin/status", description: "状态") { _ in
            try .json(["ok": true] as [String: Bool])
        }
        .build()
}
```

## Testing

From this package directory:

```sh
swift test
```
