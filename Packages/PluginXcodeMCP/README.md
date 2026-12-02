# PluginXcodeMCP

向 Lumi 的 MCP Server 贡献 Xcode MCP Server，让 Agent 可通过 MCP 驱动 Xcode。

本插件只负责在启动时把一条「Xcode 原生 MCP Server」配置交给 `PluginMCP` 托管，
自身不带设置 UI、不管理 MCP 连接。

## Package

- Product: `PluginXcodeMCP`
- Platform: macOS 14+
- Swift tools: 6.0

## 提供什么

### 主要类型

| 类型 | 说明 |
|------|------|
| `PluginXcodeMCP` | 插件主体（`SuperPlugin`）。在 `onBoot` 中解析 `MCPServerContributionProviding` 并贡献一条 MCP Server 配置 |

### 行为要点

- 插件 ID：`com.coffic.lumi.plugin.xcode-mcp`，`order = 280`（晚于 `PluginMCP` 的 270，
  保证宿主先 boot 并注册好贡献收集器）。
- 贡献的配置为 `MCPServerConfig(name: "Xcode (native)", command: "xcrun", arguments: ["mcpbridge"])`，
  传输方式沿用 `KitMCP` 的默认 `stdio`。
- 本插件实现 `MCPServerContributionProviding`（见 `ProviderMCP`），在 `onBoot` 中
  把 Xcode MCP Server 配置交给 `PluginMCP` 托管；自身不直接管理 MCP 连接，
  也不 import `PluginMCP` 的实现类型。
- 用户在 `PluginMCP` 设置里启用后，由 `PluginMCP` 负责连接和工具桥接。
- `onShutdown` 不做额外清理：贡献出去的模板由 `PluginMCP` 侧管理。

## 目录结构

```
Sources/PluginXcodeMCP/
└── PluginXcodeMCP.swift   # 插件主体：boot 时贡献 Xcode MCP Server 配置
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 `KernelCoreContainer` 依赖解析 |
| `KitMCP`（本地路径依赖） | `MCPServerConfig` / `MCPTransport` 数据类型 |
| `ProviderMCP`（本地路径依赖） | `MCPServerContributionProviding` 贡献契约 |
| `LumiLoggingKit` | 日志 |

```swift
dependencies: [
    .package(path: "../PluginXcodeMCP"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginXcodeMCP"]),
]
```

### 使用示例

```swift
import KernelCore
import KitMCP
import ProviderMCP

// 插件在宿主中注册
let plugin = PluginXcodeMCP()
kernel.registerPlugin(plugin)

// 插件自身的贡献逻辑等价于：
// kernel.resolveProvider((any MCPServerContributionProviding).self)?.contribute(
//     MCPServerConfig(name: "Xcode (native)", command: "xcrun", arguments: ["mcpbridge"])
// )
```

## Testing

From this package directory:

```sh
swift test
```
