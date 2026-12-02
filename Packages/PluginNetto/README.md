# PluginNetto

Manage network permissions for macOS applications.

基于 NetworkExtension 的按应用网络权限管理插件：借助系统内容过滤器（content filter）扩展，
拦截应用的出站连接并按应用粒度放行或拒绝。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginNetto`（target `NettoPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`NettoPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.netto"` |
| `order` | `99` |
| `metadata` | `category: .system`、`stage: .preview`、`policy: .disabled`（旧插件本就是刻意禁用的，V2 目录保留同样的禁用策略：插件存在以兼容与诊断，但在宿主显式启用前不发布工作区） |
| `onRegister(kernel:)` | 注册「关于」与「手册」文档条目 |
| `onBoot(kernel:)` | 创建 ViewModel 与观察器，隐藏内容头并把内容视图切换为 `NettoDashboardView` |
| `onShutdown(kernel:)` | 恢复内容头、清空内容视图、取消观察者并释放 ViewModel |
| `onUnregister(kernel:)` | 撤回文档条目 |

### 模型

| 类型 | 说明 |
|------|------|
| `SmartApp` | 应用模型（`id` / `name` / `isSystemApp` / `hidden` / `isSample` / `isProxy` / `bundleURL`），提供 `runningApps()`、`fromRunningApp(_:)`、`getApp(_:verbose:)`、`isProxyApp(_:)` 与图标渲染 |
| `AppSetting` | 单个应用的放行设置（`appId` + `allowed`） |
| `FirewallEvent` | 防火墙事件（时间、地址、端口、来源应用、状态、方向），带 `isAllowed` 与本地化描述 |

### 服务层

| 类型 | 说明 |
|------|------|
| `FirewallService` | `ObservableObject` 单例：过滤器状态刷新、`startFilter()` / `stopFilter()`、安装系统扩展（`OSSystemExtensionRequest`）、向用户询问放行、接收扩展日志 |
| `FilterStatus` | 过滤器状态枚举（`indeterminate` 等） |
| `AppSettingRepo` | `ObservableObject` 单例：按应用持久化放行设置（`load` / `save` / `getSetting(for:)` / `updateSetting(_:)` / `isAllowed(appId:)` / `setAllowed(appId:allowed:)`） |

### IPC 桥

| 类型 | 说明 |
|------|------|
| `IPCConnection` | App 与系统扩展之间的 IPC：`startListener()`、`register(withExtension:delegate:completionHandler:)`、`promptUser(flow:responseHandler:)`、`log(_:)` |
| `ProviderCommunication` | App → Provider 的 IPC 协议（`register(_:)`） |
| `AppCommunication` | Provider → App 的 IPC 协议（`promptUser(id:hostname:port:direction:responseHandler:)`、`needApproval()`、`extensionLog(_:)`） |
| `NEFilterFlowExt` | `NEFilterFlow` 扩展：按流量方向选择与主机名配对的目标端口，并提取主机名与应用标识（`getLocalPort` / `getRemotePort` / `getTargetPort` / `getHostname` / `getAppId` / `getAppUniqueId`） |

### ViewModel 与观察者

| 类型 | 说明 |
|------|------|
| `NettoViewModel` | 工作区状态：`status` / `events` / `settings`，并提供 `isAllowed(appId:)`、`setAllowed(appId:allowed:)`、`toggleFilter()`、`applyServiceState(...)` / `applySettings(...)` |
| `NettoObserver` | 订阅服务状态变化并转发给 ViewModel |
| `NettoRunningAppsStore` | Dashboard 的可刷新应用列表，读取闭包可注入，便于测试「启动 / 退出后重新计算」 |

### 视图

| 视图 | 说明 |
|------|------|
| `NettoDashboardView` | 防火墙主面板（状态徽标 + 应用列表 + 事件流） |
| `StatusBadge` | 过滤器状态徽标 |
| `NettoAppRow` | 应用行（含放行开关） |
| `EventRow` | 事件行 |
| `NettoAboutView` | 关于页 |
| `NettoManualView` | 说明书（编号章节 / 步骤 / 线框示意图） |

### 能力要点

- **按应用粒度**：通过系统内容过滤器扩展拦截出站连接，结合 `AppSettingRepo` 的持久化放行表，
  逐应用决定放行或拒绝。
- **需要用户确认的流量**：扩展侧通过 IPC 回调 App，由 `FirewallService.promptUser(id:hostname:port:direction:responseHandler:)`
  询问用户，再把结果回传给扩展。
- **端口方向正确**：`NEFilterFlowExt` 按流量方向（上行 / 下行）选择与主机名配对的目标端口，避免记错对端端口。
- **默认禁用**：`policy: .disabled`，插件只用于兼容与诊断，不主动发布工作区。

### 目录结构

```
Sources/PluginNetto/
├── NettoPlugin.swift             # 插件入口
├── Bridge/
│   ├── IPCConnection.swift       # App ↔ 系统扩展 IPC
│   ├── Protocols.swift           # ProviderCommunication / AppCommunication
│   └── NEFilterFlowExt.swift     # 流量方向与主机名 / 端口提取
├── Models/
│   ├── SmartApp.swift            # 应用模型与运行中应用枚举
│   ├── AppSetting.swift          # 放行设置
│   └── FirewallEvent.swift       # 防火墙事件
├── Services/
│   ├── FirewallService.swift     # 过滤器启停、扩展安装、用户询问
│   ├── AppSettingRepo.swift      # 放行设置持久化
│   └── PluginLocalization.swift  # 本地化
├── Observers/NettoObserver.swift # 服务状态订阅
├── ViewModels/
│   ├── NettoViewModel.swift
│   └── NettoRunningAppsStore.swift
└── Views/
    ├── NettoDashboardView.swift
    ├── NettoAboutView.swift
    └── NettoManualView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviders` → `ProviderContentView` / `ProviderRootView` / `ProviderDocsView` | 内容视图、根视图与文档页 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` | UI 组件、本地化与日志 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离 |

```swift
dependencies: [
    .package(path: "../PluginNetto"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginNetto"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginNetto

// 注册插件（默认禁用，需宿主显式启用）
let plugin = NettoPlugin()
kernel.registerPlugin(plugin)

// 直接使用设置仓库读写按应用的放行状态
let repo = AppSettingRepo.shared
repo.setAllowed(appId: "com.apple.Safari", allowed: true)
print(repo.isAllowed(appId: "com.apple.Safari"))
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖目录隔离、模型与设置仓库、插件生命周期、ViewModel 状态与运行中应用列表刷新等行为。
