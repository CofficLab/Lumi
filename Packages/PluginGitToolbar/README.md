# PluginGitToolbar

在**标题栏**放一枚 Git 分支胶囊：显示当前分支名，点击弹出分支列表，可切换分支或新建分支；当前项目不是 Git 仓库时胶囊自动消失。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginGitToolbar`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `GitToolbarPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.git-toolbar`，`order = 12`，分类 `.project`，策略 `.alwaysOn` |
| `GitBranchToolbarViewModel` | 分支胶囊的唯一数据源：当前分支、分支列表、是否 Git 仓库、忙碌态与错误 |
| `GitBranchCapability` | 插件所需的最小 Git 能力协议（收窄自 `GitBranchManaging`，包内可见） |
| `GitBranchCapabilityAdapter` | 把 `GitBranchManaging` 适配到 `GitBranchCapability`（包内可见） |
| `GitBranchProjectObserver` | 监听项目切换与仓库 HEAD/refs 变化，写入 ViewModel（包内可见） |
| `GitBranchToolbarButton` | 标题栏胶囊按钮 |
| `GitBranchPopoverView` | 分支弹层：分支列表 + 新建分支入口 |
| `GitBranchRow` | 分支列表行（本地分支 / 远端分支图标、上游信息） |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 工具栏条目 `com.coffic.lumi.plugin.git-toolbar.branch` | `ToolbarProviding` | `placement: .center`、`category: .project`、`order = 12`，落在 Projects 胶囊（order 0）右侧 |

工具栏条目按 `viewModel.$isGitRepository` **动态增删**：当前路径不是 Git 仓库时移除条目，标题栏不出现任何分支相关控件。

### 行为要点

- **依赖的 Provider**：`ProjectProviding`（当前项目）、`GitBranchManaging`（分支读写，由 `PluginGit` 发布）、`ToolbarProviding`（工具栏条目）。
- **仓库监听是可选能力**：未注册 `GitRepositoryWatching` 时胶囊仍可用，只是不跟随外部变动刷新；`GitBranchCapability.addRepositoryObserver` 返回 `nil` 表示没有监听能力。
- **跟随外部分支变动**：终端 `git checkout`、IDE 切分支、Agent 调用 git 工具都不经过本插件，只能靠 `GitRepositoryWatching` 的 `headChanged` / `refsChanged` 事件感知；`indexChanged` / `stashChanged` / `workingTreeChanged` 与分支无关，不触发刷新。
- **加载代次**：仓库 watch 事件可能连续到达（切分支同时改 HEAD 与 refs），ViewModel 用 `loadGeneration` 保证只有最新一次加载的结果能写入状态，过期结果被丢弃。
- **错误区分来源**：加载失败与「切换/新建分支」失败分别记录（`errorCameFromLoad`），用户操作失败的信息保留到用户手动关闭，不会被随后的自动刷新覆盖（回归 #914）。
- **detached HEAD**：此时 `currentBranch` 为 `nil`，胶囊标题显示状态标注与短 commit 哈希，不把 40 位 OID 当作分支名展示。
- **远端分支只读**：远端分支在列表中以云图标区分，不能直接切换。

### 目录结构

```
Sources/PluginGitToolbar/
├── GitToolbarPlugin.swift              # 插件入口：解析 Provider、动态增删工具栏条目
├── Capabilities/GitBranchCapability.swift  # 最小能力协议 + 契约适配器
├── ViewModels/GitBranchToolbarViewModel.swift  # 分支状态唯一数据源
├── Observers/GitBranchProjectObserver.swift     # 项目切换 + 仓库变化观察
├── Views/
│   ├── GitBranchToolbarButton.swift    # 标题栏胶囊
│   ├── GitBranchPopoverView.swift      # 分支弹层
│   └── GitBranchRow.swift              # 分支行
└── Support/PluginLocalization.swift    # 本地化
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `ProviderGit`（本地 `../ProviderGit`） | `GitBranchManaging` 契约、`GitBranchInfo`、`GitBranchError` |
| `ProviderGitRepositoryWatch`（本地 `../ProviderGitRepositoryWatch`） | `GitRepositoryWatching` 契约与事件，用于感知外部分支变动 |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，当前项目与项目切换事件 |
| `LumiProviders` → `ProviderToolbar` | `ToolbarProviding`，标题栏工具栏条目 |
| `LumiUI` | 胶囊、弹层与列表行的通用 UI 组件 |
| `LumiLocalization` / `LumiLogging` / `LumiKernel` | 本地化、日志、内核契约 |

```swift
dependencies: [
    .package(path: "../PluginGitToolbar"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGitToolbar"]),
]
```

### 使用示例

```swift
import PluginGitToolbar

// 注册插件（由 Factory* 统一装配）
let plugin = GitToolbarPlugin()
kernel.registerPlugin(plugin)

// 插件依赖 GitBranchManaging（由 PluginGit 发布）与可选的 GitRepositoryWatching
let git = kernel.resolveProvider((any GitBranchManaging).self)!
let branches = try await git.listBranches(atPath: "/path/to/repo", includeRemote: true)
try await git.checkout(branch: "main", atPath: "/path/to/repo")
```

## Testing

From this package directory:

```sh
swift test
```
