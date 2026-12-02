# PluginServerManager

远程服务器管理插件：通过 SSH 管理远程服务器——查看状态指标、进程列表与 Docker 容器，
并执行远程命令；同时提供对应的 Agent 工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginServerManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ServerManagerPlugin` | 插件入口（`SuperPlugin`）：装配后端、ViewModel、工具、Rail 标签与 ActivityBar 入口 |
| `ServerManagerViewModel` | 界面状态：服务器列表、指标、进程、容器、控制台 |
| `ServerBackend`（actor） | 服务器配置持久化 + 远程命令执行 + 指标探测 |
| `ServerConfig` | 一台服务器的 SSH 连接配置（名称、主机、端口、用户、分组、可选私钥路径） |
| `ServerMetrics` | 一次探测得到的结构化指标（OS / 主机名 / 负载 / 核数 / 内存 / 磁盘 / CPU） |
| `ServerProcess` / `ServerContainer` | 进程条目与 Docker 容器条目 |
| `SSHClient` | 系统 SSH 命令行封装 |
| `RemoteScripts` | 固定的远端采集脚本常量（不接受用户输入拼接，避免命令注入） |
| `ServerMetricsParser` | 解析 `===SECTION===` 分段输出为结构化指标 |
| `ServerExecRisk` | 远程命令的风险分级（只读白名单 / shell 元字符升级） |
| `SSHError` / `ServerBackendError` | 错误类型 |
| `ConsoleEntry` | 控制台输出条目 |

### Agent 工具（5 个）

| 工具名 | 作用 | 风险 |
|--------|------|------|
| `server_list` | 列出已配置的服务器 | low |
| `server_status` | 读取某台服务器的系统指标 | low |
| `server_processes` | 读取某台服务器的进程列表 | low |
| `server_container` | 管理 Docker 容器（`list` / 启停 / 删除等） | `list` 为 low，其余为 high 且需显式批准 |
| `server_exec` | 在远端执行 shell 命令 | 只读命令 medium，其余 high 且需显式批准 |

### 风险分级策略（`ServerExecRisk`）

- 含 shell 元字符（`;`、`&&`、`||`、`|`、`` ` ``、`$(`、`>`、`<`、换行）→ 一律 `.high`，
  因为只读前缀后面可以接任意写操作。
- 首个词落在只读白名单（或只读子命令组合，如 `docker ps`、`git status`）→ `.medium`。
- 其余 → `.high`。

### 行为要点

- **不存秘密**：`ServerConfig` 只保存连接参数；密钥口令由 ssh-agent / Keychain 托管，
  认证默认走 `~/.ssh` 现有配置。
- **actor 隔离**：`ServerBackend` 是 actor，UI（MainActor）与 Agent 工具（任意 executor）
  共享同一份配置与持久化文件，无需额外加锁。
- **配置持久化**：服务器列表存放在插件数据目录下的 `servers.json`。
- **注入防护**：所有远端脚本都是常量，`kill` 的 pid 与容器名在调用前已校验。
- **禁用即撤回**：运行时禁用插件时同步撤回 Agent 工具，避免禁用后仍可被 LLM 调用。

### 目录结构

```text
Sources/PluginServerManager/
├── ServerManagerPlugin.swift   # 插件入口：SuperPlugin 装配
├── ServerManagerLocalization.swift
├── Models/
│   ├── ServerConfig.swift      # SSH 连接配置
│   └── ServerMetrics.swift     # 指标 / 进程 / 容器模型
├── Services/
│   ├── ServerBackend.swift     # actor 后端：持久化 + 远程执行
│   ├── SSHClient.swift         # SSH 命令行封装
│   ├── RemoteScripts.swift     # 固定远端脚本
│   ├── ServerMetricsParser.swift
│   ├── ServerExecRisk.swift    # 命令风险分级
│   └── PluginLocalization.swift
├── Tools/                      # server_list / status / processes / container / exec
├── ViewModels/
│   └── ServerManagerViewModel.swift
└── Views/                      # 主视图、侧边栏、添加服务器表单、关于与说明书
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginServerManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginServerManager"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` /
  `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` /
  `ProviderStorage`：入口、主内容、侧边栏、文档与配置持久化。
- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

### 使用示例

```swift
import PluginServerManager

// 宿主装配
kernel.registerPlugin(ServerManagerPlugin())

// 服务器配置
let config = ServerConfig(
    name: "prod",
    host: "10.0.0.5",
    port: 22,
    user: "deploy"
)
config.destination   // "deploy@10.0.0.5"

// 风险分级
ServerExecRisk.level(for: "ls -la")   // .medium
ServerExecRisk.level(for: "ls; rm -rf /")  // .high
```

## Testing

From this package directory:

```sh
swift test
```
