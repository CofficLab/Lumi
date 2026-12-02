# ProviderMCP

MCP（Model Context Protocol）的贡献契约包。

本包只定义「其他插件如何把自己的 MCP Server 配置贡献给 MCP 宿主」的协议入口，
不包含 MCP 连接管理、进程拉起或工具桥接的实现。

## Package

- Product: `ProviderMCP`
- Platform: macOS 13.1+
- Swift tools: 6.0

## 提供什么

### 核心协议

```swift
@MainActor
public protocol MCPServerContributionProviding: AnyObject, Sendable {
    /// 贡献一个 MCP 服务器模板（用户可在设置里编辑、启用或删除）。
    func contribute(_ server: MCPServerConfig)
}
```

| 协议 | 说明 |
|------|------|
| `MCPServerContributionProviding` | 其他插件贡献 MCP 服务器配置的入口。`PluginMCP` 在启动时实现它并注册到 Kernel |

### 工作方式

- `PluginMCP` 实现本协议并作为 MCP Server 的宿主；其他插件（如 `PluginGithubMCP`、
  `PluginXcodeMCP`）通过实现同一协议，把各自需要的 MCP Server 配置贡献进来，
  无需依赖 `PluginMCP` 本体。
- 贡献方在 `onBoot` 中解析 provider 并调用 `contribute(_:)`；
  `PluginMCP` 收到贡献后将其 seed 到本地注册表（**禁用态**，用户在设置里启用）。
- 贡献的模板类型是 `KitMCP` 中的 `MCPServerConfig`：`id` / `name` / `command` /
  `arguments` / `environment` / `transport` / `url` / `autoStart` / `enabled`。
  其中 `id` 同时作为工具命名空间前缀（`{id}.{toolName}`）。

## 目录结构

```
Sources/ProviderMCP/
└── MCPServerContributionProviding.swift   # 贡献协议定义
```

## 依赖与集成

- `KitMCP`（本地路径依赖）→ 提供 `MCPServerConfig` 与 `MCPTransport` 数据类型。

```swift
dependencies: [
    .package(path: "../ProviderMCP"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderMCP"]),
]
```

### 使用示例

```swift
import KernelCore
import KitMCP
import ProviderMCP

@MainActor
final class MyMCPPlugin: SuperPlugin {
    public func onBoot(kernel: KernelCoreContainer) throws {
        // 解析宿主提供的收集器，把本插件需要的 MCP Server 模板贡献进去
        kernel.resolveProvider((any MCPServerContributionProviding).self)?.contribute(
            MCPServerConfig(
                name: "My Server",
                command: "npx",
                arguments: ["-y", "my-mcp-server"]
            )
        )
    }
}
```

## Testing

From this package directory:

```sh
swift test
```
