# PluginPortManager

本机端口管理插件：扫描当前正在监听的 TCP 端口，展示占用进程，并支持结束占用进程。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginPortManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `PortManagerPlugin` | 插件主体（`SuperPlugin`）。注册 ActivityBar 入口、工具栏标题项，以及 About / Manual 文档条目 |
| `PortScanner` | 扫描与结束进程的服务（单例 `PortScanner.shared`），基于 `KitShell` 调用 `lsof` / `ps` / `kill` |
| `PortScanning` | 扫描能力的抽象协议（`scanPorts()` / `killProcess(_:)`），供测试注入桩实现 |
| `PortManagerViewModel` | 视图模型：持有端口列表、加载态与错误态，编排刷新与结束进程流程 |
| `PortInfo` | 单条监听记录：命令、PID、用户、协议、端口、地址，以及扫描时的进程启动时间 |
| `PortManagerView` / `PortRowView` | 端口列表界面（搜索框 + 刷新按钮 + 列表行） |
| `PortScannerError` | 扫描与结束进程的错误类型 |

### 能力要点

- **扫描**：执行 `lsof -iTCP -sTCP:LISTEN -n -P` 解析出监听列表，
  同时用 `ps -o pid=,lstart=` 批量记录各 PID 的进程启动时间，作为后续 kill 的身份基线。
- **正确的失败语义**：`lsof` 退出码为 1 且 stderr 为空才表示「无监听端口」；
  其他非零退出必须报 `scanFailed`，不能伪装成无端口。输出被截断时抛 `outputTruncated`，
  不静默丢端口（捕获上限放宽到 16 MiB）。
- **结束进程前复核身份**：kill 前重新读取目标进程的启动时间并确认它仍在监听该端口；
  启动时间不一致（PID 被复用）、进程已退出、端口归属变化或身份无法确认时，
  一律拒绝执行并抛出对应错误（fail-closed）。
- **并发安全**：每次刷新都会捕获一个 `scanGeneration`，只有最新一代允许写入列表、
  错误态与加载态；kill 成功后立即作废在途的旧扫描，避免被杀进程在界面上"复活"。
- **界面**：支持按端口号、PID、进程名过滤；加载中显示遮罩，无结果时显示空态，
  错误通过 alert 提示。

## 目录结构

```
Sources/PluginPortManager/
├── PortManagerPlugin.swift   # 插件主体：ActivityBar / Toolbar / Docs 注册
├── PortManagerView.swift     # 端口列表视图与行视图
├── PortManagerViewModel.swift # 列表状态、刷新与 kill 编排（代次控制）
├── PortScanner.swift         # lsof / ps / kill 实现与结果解析
├── PortScanning.swift        # PortScanning 抽象协议
├── Services/
│   └── PluginLocalization.swift
└── Views/
    ├── PortManagerAboutView.swift
    └── PortManagerManualView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiUI` | 搜索框、按钮、空态等通用组件 |
| `LumiLocalizationKit` | 多语言文案 |
| `LumiLoggingKit` | 日志 |
| `KitShell`（本地路径依赖） | `Shell.execute` 执行 `lsof` / `ps` / `kill` 并拿到退出码与 stdout/stderr |
| `LumiProviders` | `ProviderActivityBar` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderToolbar` —— 界面挂载点 |

```swift
dependencies: [
    .package(path: "../PluginPortManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginPortManager"]),
]
```

### 使用示例

```swift
import PluginPortManager

// 插件在宿主中注册
let plugin = PortManagerPlugin()
kernel.registerPlugin(plugin)

// 也可以直接使用扫描服务
let ports = try await PortScanner.shared.scanPorts()
for port in ports {
    print("\(port.port) ← \(port.command) (pid \(port.pid), \(port.user))")
}

// 结束占用进程（内部会先复核进程身份）
try await PortScanner.shared.killProcess(ports[0])
```

## Testing

From this package directory:

```sh
swift test
```
