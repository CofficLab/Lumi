# PluginOpenInGitHubDesktop

用 GitHub Desktop 打开项目：既在标题栏提供一键按钮，也向 Agent 暴露 `open_in_github_desktop` 工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginOpenInGitHubDesktop`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

在 GitHub Desktop 中打开当前项目或指定路径。插件本身不含打开逻辑，实际的「打开」能力来自
`KitOpenIn` 的 `OpenInTool`，本包负责把该工具挂到 Agent 工具注册表与标题栏上。

### 目标应用与打开方式

| 项 | 值 |
|------|------|
| Agent 工具名 | `open_in_github_desktop` |
| 显示名 | GitHub Desktop |
| SF Symbol | `chevron.left` |
| Bundle ID | `com.github.GitHubClient` |
| 回退应用路径 | `/Applications/GitHub Desktop.app` |

- **安装检测**：先用 `NSWorkspace.urlForApplication(withBundleIdentifier:)` 按 Bundle ID 解析应用；
  解析不到（未安装或装在非标准位置）时回退到 `fallbackPath`。
- **打开方式**：`NSWorkspace.open([url], withApplicationAt:configuration:)`——把目标 URL 交给
  GitHub Desktop 处理；GitHub Desktop 以仓库为单位工作，通常传入仓库根目录。
- **路径解析优先级**：显式 `path` 参数 > 会话绑定的项目路径 > 当前打开项目路径；
  三者都没有时抛出 `ToolExecutionError.executionFailed`。

### 插件生命周期行为

| 回调 | 行为 |
|------|------|
| `onRegister` | 向 `DocsViewProviding` 贡献「关于」与「手册」条目（`OpenInAboutView` / `OpenInManualView`） |
| `onBoot` | 解析 `ProjectProviding`、`ToolbarProviding`、`ToastProviding`、`ToolManagerProviding`；注册标题栏按钮与 Agent 工具 |
| `onEnable` | 运行时启用：等价于重新 `onBoot`，恢复按钮与工具 |
| `onDisable` | 运行时禁用：立即撤回工具栏按钮与 Agent 工具（否则 Agent 仍可执行已禁用插件的工具） |
| `onShutdown` | 撤回文档条目、工具栏按钮与 Agent 工具 |

标题栏按钮 id 为 `"\(id).toolbar"`，`placement = .leading`、`category = .project`，
与系统类工作区（如系统测速）互不干扰。

### 核心类型

| 类型 | 说明 |
|------|------|
| `OpenInGitHubDesktopPlugin` | 插件入口（`SuperPlugin`），id `com.coffic.lumi.plugin.open-in-github-desktop`，order 615，策略 `.disabledByDefault` |
| `OpenInGitHubDesktopToolbarView` | 标题栏按钮（SwiftUI），无项目或打开中时禁用并降低不透明度 |
| `OpenInGitHubDesktopToolbarViewModel` | 维护 `currentProjectPath` / `isOpening`，触发打开并在失败时上报 |
| `OpenInProjectCapability` | 插件自有的窄项目能力协议（当前项目路径 + 订阅项目变化） |
| `OpenInProjectCapabilityAdapter` | 把内核 `ProjectProviding` 收窄为 `OpenInProjectCapability` |
| `OpenInProjectEvent` / `OpenInProjectObserverHandle` | 插件自有事件与订阅句柄，不泄漏内核类型 |
| `OpenInGitHubDesktopLocalization` | 运行时本地化入口（绑定 `.module` 资源包） |

打开失败不静默：写日志的同时通过 `OpenInFailureReporting`（宿主注入 `OpenInFailureToastReporter`）
弹出错误 Toast，提示具体原因。

### 目录结构

```
Sources/PluginOpenInGitHubDesktop/
├── OpenInGitHubDesktopPlugin.swift                     # 插件入口：生命周期与 Provider 装配
├── OpenInGitHubDesktopLocalization.swift              # 运行时本地化
├── Capabilities/OpenInProjectCapability.swift         # 窄项目能力协议 + ProjectProviding 适配器
├── ViewModels/OpenInGitHubDesktopToolbarViewModel.swift # 标题栏按钮的 ViewModel
└── Views/OpenInGitHubDesktopToolbarView.swift          # 标题栏按钮视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginOpenInGitHubDesktop"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginOpenInGitHubDesktop"]),
]
```

依赖说明：

| 依赖 | 用途 |
|------|------|
| `KitOpenIn`（本地 `../KitOpenIn`） | `OpenInTool`（打开逻辑）、`OpenInFailureReporting`、关于/手册视图 |
| `LumiKernel` → `KernelCore` | `SuperPlugin`、`KernelCoreContainer` 插件生命周期契约 |
| `LumiProviders` → `ProviderProject` / `ProviderToolbar` / `ProviderToast` / `ProviderDocsView` | 项目能力、标题栏、错误提示、文档条目 |
| `LumiProviderToolManager` → `ProviderToolManager` | Agent 工具注册与撤回 |
| `LumiLocalization` → `LumiLocalizationKit` | 插件内运行时本地化 |
| `LumiLogging` → `LumiLoggingKit` | 结构化日志 |

### 使用示例

宿主装配插件：

```swift
import KernelCore
import PluginOpenInGitHubDesktop

let kernel = KernelCoreContainer()
// 先注册 Project / Toolbar / Toast / ToolManager 等 Provider，再注册插件
let plugin = OpenInGitHubDesktopPlugin()
try kernel.registerPlugin(plugin)
```

Agent 侧调用（工具名 `open_in_github_desktop`，`path` 可省略，省略时使用当前项目）：

```json
{ "name": "open_in_github_desktop", "arguments": { "path": "/Users/me/Demo" } }
```

## Testing

From this package directory:

```sh
swift test
```

## 能力边界

标题栏 ViewModel 只关心「当前项目路径」和「项目切换事件」，因此插件声明自己的窄能力
`OpenInProjectCapability`，由 `OpenInProjectCapabilityAdapter` 收窄内核的 `ProjectProviding`：

- `currentProjectPath: String?`
- `addProjectObserver(_:)` → 返回插件自有的 `OpenInProjectObserverHandle`

内核的 `ProjectProvidingEvent` 与 `ProjectProvidingObserverHandle` 不泄漏给 ViewModel，
Adapter 内部把 `currentProjectChanged(ProjectInfo?, reason:)` 映射为
`OpenInProjectEvent.currentProjectChanged(String?)`。

Provider 允许为 `nil`（未注册项目能力时）；此时能力退化为「无项目」语义，标题栏按钮保持禁用。

Provider 解析与 Adapter 构造都在插件入口 `onBoot(kernel:)` 完成；ViewModel 以强引用持有
Adapter，`onDisappear` 时调用 `cancel()` 释放观察订阅。
