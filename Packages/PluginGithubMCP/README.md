# PluginGithubMCP

向 Lumi 的 MCP Server 贡献 GitHub 官方 MCP Server（docker / github-mcp-server）。

## Package

- Product: `PluginGithubMCP`
- Platform: macOS 14+
- Swift tools: 6.0

## 提供什么

### 插件入口

`PluginGithubMCP` 是 `SuperPlugin`，实现 `SuperLog`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.github-mcp"` |
| `order` | `281`（`PluginMCP` 的 order 为 270，先启动并注册贡献收集器，本插件再 resolve 并贡献） |
| `metadata` | `category: .integration`、`stage: .preview`、`policy: .required` |
| `onBoot(kernel:)` | 解析 `MCPServerContributionProviding` 并 `contribute(MCPServerTemplate.github)` |
| `onShutdown(kernel:)` | 无需撤回（贡献物由 `PluginMCP` 持久化在本地注册表中） |

### 工作方式

本插件实现的是**贡献者**角色：在 `onBoot` 中把 GitHub 官方 `github/github-mcp-server`
（docker stdio）的服务器配置交给 `PluginMCP` 托管。

- 贡献物是 `KitMCP` 中的 `MCPServerTemplate.github`：
  `command: "docker"`，
  `arguments: ["run", "-i", "--rm", "-e", "GITHUB_PERSONAL_ACCESS_TOKEN", "ghcr.io/github/github-mcp-server"]`，
  并预留 `environment["GITHUB_PERSONAL_ACCESS_TOKEN"]`。
- 该模板覆盖仓库、issues、PR、code search、Actions 等约 130 个工具；
  用户需在 `PluginMCP` 设置里填写 `GITHUB_PERSONAL_ACCESS_TOKEN` 后启用。
- 自身**不直接管理 MCP 连接**，也不 import `PluginMCP` 的实现类型——
  连接与工具桥接由 `PluginMCP` 负责。
- `PluginMCP` 收到贡献后会把模板 seed 到本地注册表（初始为禁用态），用户可编辑、启用或删除。

### 能力要点

- **零 UI**：本插件不带设置界面，一切配置在 `PluginMCP` 设置中完成。
- **不接触凭据**：token 只写在 MCP 服务器的环境变量里，由 `PluginMCP` 与 `KitMCP` 的会话层持有。
- **仅贡献不接管**：本插件只调用 `contribute(_:)`，不 spawn 进程、不注册工具，
  因此插件启停不会影响已有 MCP 连接。

### 目录结构

```
Sources/PluginGithubMCP/
└── PluginGithubMCP.swift   # 插件入口：向 MCPServerContributionProviding 贡献 GitHub 服务器模板
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `ProviderMCP` → `MCPServerContributionProviding` | MCP 服务器贡献入口协议（由 `PluginMCP` 实现） |
| `KitMCP` → `MCPServerConfig` / `MCPServerTemplate.github` | MCP 服务器配置模型与 GitHub 内置模板 |
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |

```swift
dependencies: [
    .package(path: "../PluginGithubMCP"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGithubMCP"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginGithubMCP

// 注册插件：启动时把 GitHub MCP 服务器模板贡献给 PluginMCP
let plugin = PluginGithubMCP()
kernel.registerPlugin(plugin)
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖插件注册与贡献行为：启动后内核中应能解析到 `MCPServerContributionProviding`，
并收到 GitHub 服务器模板贡献。
