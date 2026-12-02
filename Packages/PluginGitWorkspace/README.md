# PluginGitWorkspace

提供一个 **Git 工作区面板**：从活动栏打开，查看当前仓库的概览、工作区状态（staged / modified / untracked / renamed / deleted）和最近提交记录。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginGitWorkspace`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `GitWorkspacePlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.git-workspace`，`order = 12`，分类 `.project`，策略 `.disabledByDefault` |
| `GitWorkspaceView` | 工作区主面板：头部 + 状态区 + 工作树区 + 提交区 |
| `GitWorkspaceViewModel` | 面板数据源：`status`、`commits`、加载态与错误 |
| `GitWorkspaceGitProviding` | 插件内部的窄 Git 协议（`getStatus` / `getLog`，包内可见） |
| `ContractGitWorkspaceGitProvider` | 把 `GitRepositoryReading` 契约适配到窄协议（包内可见） |
| `UnavailableGitWorkspaceGitProvider` | 宿主未装配 Git 能力时的降级实现：面板照常渲染，操作返回明确错误（包内可见） |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 活动栏条目 `com.coffic.lumi.plugin.git-workspace.entry` | `ActivityBarProviding` | 图标 `point.3.connected.trianglepath.dotted`；激活时只显示 `.global` / `.project` 工具栏类别与 `.project` 侧栏，隐藏侧栏视图、内容区头部与 Chat 区，并把 `GitWorkspaceView` 设为内容视图 |
| 内容视图 | `ContentViewProviding` | 宿主没有活动栏时（精简专用 App）直接显示面板 |

插件声明依赖 `com.coffic.lumi.plugin.git` 与 `com.coffic.lumi.plugin.git-repository-watch`。

### 行为要点

- **数据全部来自契约**：Git 数据来自 `ProviderGit` 的 `GitRepositoryReading` 契约（由 `PluginGit` 发布），本插件**不直接依赖** `PluginGit`；仓库变化事件来自 `ProviderGitRepositoryWatch` 的 `GitRepositoryWatching`。
- **自动刷新**：`GitWorkspaceProjectObserver` 观察项目切换与任意仓库事件，递增 `revision`；视图以 `"\(revision):\(path)"` 作为 `reloadKey` 触发重新加载。
- **切换项目立即清空旧数据**：切到新项目时立刻丢弃上一个项目的 `status` / `commits`，避免新项目加载失败时旧数据顶着新项目的标题与路径继续展示、错误页永远不出现（回归 #389）；同路径刷新不清空，避免面板闪烁。
- **并发保护**：`requestGeneration` 保证只有最新一次加载的结果写入状态；同一路径正在加载时重复刷新会被忽略（`force` 可强制）。
- **工作树标签预计算**：文件列表去重排序后缓存，变更标签（`S` staged > `A` added > `D` deleted > `R` renamed > `?` untracked > `M` modified）用字典预计算，`changeLabel(for:)` 从 O(N) 降为 O(1)（回归 #1283）。
- **降级不崩溃**：未装配 `PluginGit` 时使用 `UnavailableGitWorkspaceGitProvider`，面板正常渲染并显示「无法加载 Git」错误页。
- **面板状态**：无项目时显示空状态；加载中显示进度；出错显示错误状态；正常时展示状态区、工作树区与提交区（最多 50 条提交）。

### 目录结构

```
Sources/PluginGitWorkspace/
├── GitWorkspacePlugin.swift     # 插件入口：活动栏条目与内容视图装配
├── GitWorkspaceView.swift       # 面板 UI：头部 / 状态 / 工作树 / 提交
└── GitWorkspaceViewModel.swift  # 数据源：status、commits、加载态、错误
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `ProviderGit`（本地 `../ProviderGit`） | `GitRepositoryReading` 契约、`GitStatus`、`GitCommitLog`、`GitReadError` |
| `ProviderGitRepositoryWatch`（本地 `../ProviderGitRepositoryWatch`） | `GitRepositoryWatching`，仓库变化事件 |
| `PluginRootView`（本地 `../PluginRootView`） | 根视图插件（被依赖的装配方） |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，当前项目 |
| `LumiProviders` → `ProviderActivityBar` / `ProviderContentView` / `ProviderRootView` / `ProviderRailView` / `ProviderToolbar` / `ProviderChatSection` | 活动栏、内容视图、根视图、侧栏、工具栏与 Chat 区的可见性控制 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginGitWorkspace"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGitWorkspace"]),
]
```

### 使用示例

```swift
import PluginGitWorkspace

// 注册插件（由 Factory* 统一装配；默认禁用，需要用户在设置中开启）
let plugin = GitWorkspacePlugin()
kernel.registerPlugin(plugin)

// 面板也可脱离插件单独使用
let view = GitWorkspaceView(
    project: kernel.resolveProvider((any ProjectProviding).self)!,
    gitWatch: kernel.resolveProvider((any GitRepositoryWatching).self),
    git: kernel.resolveProvider((any GitRepositoryReading).self)
)
```

## Testing

From this package directory:

```sh
swift test
```
