# PluginAppUpdate

Lumi 宿主级更新插件：基于 Sparkle 提供应用内检查更新、预发布通道切换与更新源探测。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `AppUpdatePlugin`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

应用内更新能力。它**不是**注册进 Kernel 插件目录的普通插件，而是由宿主显式启动的
「宿主自有组件」——App Store 构建不得内嵌更新器，因此 Sparkle 的引入与调用都由宿主决定。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `AppUpdateBootstrap` | 入口：`start(kernel:)` / `stop()`；注入存储目录、注册 `AppUpdateChannelProviding`、挂接更新请求通知 |
| `UpdateService` | 核心服务：持有 `SPUStandardUpdaterController`，对外提供 `checkForUpdates()`、`setupFeedURLIfNeeded()`、`ensureUpdaterInitialized()` |
| `UpdateServiceStateMachine` | 更新生命周期状态机（actor）：`idle / checking / downloading / readyToInstall / installing / error` |
| `UpdateLifecycleState` | 上表状态集合的枚举 |
| `UpdateFeedURLProvider` | Sparkle feed 地址集合：主源（自有服务器）与 GitHub 兜底，按通道 + 架构分支 |
| `FeedURLDetector` | feed 可达性探测（actor，网络探测离开主线程） |
| `FeedURLReachabilityChecker` | 可达性检查协议 + `ProviderNetworkReachabilityChecker` 实现 |
| `AppUpdatePluginLocalStore` | 通道偏好的落盘存储（`settings.plist`） |
| `AppUpdateRuntime` / `AppUpdateRuntimeEnvironment` | 运行时配置（设置目录、Sparkle 校验上下文） |
| `UpdateRequestObserver` | 监听「检查更新」「安装已就绪更新」两类系统通知 |
| `AppUpdateAboutView` | 「关于」页中的更新入口视图 |

### 目录结构

```text
Sources/PluginAppUpdate/
├── AppUpdatePlugin.swift                      # AppUpdateBootstrap：宿主启动/停止入口
├── Events/
│   └── AppUpdateNotifications.swift           # 更新相关 Notification 名称与扩展
├── Observers/
│   └── UpdateRequestObserver.swift            # 系统更新请求通知 → 服务调用
├── Services/
│   ├── UpdateService.swift                    # Sparkle 集成主服务
│   ├── UpdateServiceStateMachine.swift        # 生命周期状态机
│   ├── UpdateFeedURLProvider.swift            # feed URL 常量与分支
│   ├── FeedURLDetector.swift                  # feed 可达性探测
│   ├── FeedURLReachabilityChecker.swift       # 可达性协议与实现
│   ├── AppUpdatePluginLocalStore.swift        # 通道偏好存储
│   ├── AppUpdateRuntime.swift                 # 运行时环境配置
│   └── AppUpdateRuntimeEnvironment.swift      # Sparkle 运行时环境
└── Views/
    └── AppUpdateAboutView.swift               # 关于页更新入口
```

### 能力要点

- **通道（Channel）**：稳定版 / 预览版两条发布线，`AppUpdateChannel` 定义在
  `ProviderAppUpdate` 中，通道偏好独立持久化，切换通道不会改动 Sparkle 内部偏好。
- **feed 源策略**：主源为自有服务器（按 `arm64` / `x86_64` 区分 appcast 文件），
  兜底为 GitHub Releases；预览通道始终指向 `pre` 分支，避免兜底串到稳定通道。
- **迟到的暂存更新**：`channelAtLastFeedURLRequest` 记录 Sparkle 请求 feed 时的通道，
  安装前与当前通道比对，识别「检查 → 暂存」窗口内切换通道导致的错配。
- **宿主自有注册**：`UpdateService` 以 host provider 形式注册
  `AppUpdateChannelProviding`，设置页可以直接使用类型化契约而不必 import Sparkle。
- **旧偏好一次性导入**：更新通道过去存在 `UserDefaults`，`AppUpdateBootstrap`
  在插件存储尚无记录时导入一次，并保留原 key 以便回退。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `Sparkle` | macOS 原地更新框架 |
| `LumiProviders` | `ProviderNetwork`（可达性探测）、`ProviderAppUpdate`（通道契约）、`ProviderStorage`（插件数据目录） |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |
| `LumiKitTestSupport` | 测试隔离（`KitTestIsolation`） |

```swift
dependencies: [
    .package(path: "../PluginAppUpdate"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["AppUpdatePlugin"]),
]
```

宿主在启动后显式调用 `AppUpdateBootstrap.start(kernel:)`，卸载时调用 `stop()`。

### 使用示例

```swift
import AppUpdatePlugin

// 宿主启动：注入存储目录、注册通道 Provider、准备 feed
AppUpdateBootstrap.start(kernel: kernel)

// 用户触发「检查更新」
UpdateService.shared.checkForUpdates()

// 读取当前发布通道
if let channel = kernel.resolveProvider((any AppUpdateChannelProviding).self)?.channel {
    print("当前通道：\(channel.rawValue)")
}
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：通道偏好持久化、feed URL 分支（通道 × 架构）、可达性探测、生命周期状态机、
更新请求通知的触发门控，以及更新服务的端到端替身（Sparkle 初始化 / 检查替身）。
