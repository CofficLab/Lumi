# PluginGitRepositoryWatch

监听当前 Git 仓库的变化，并把 **HEAD / 暂存区 / stash / refs / 工作区** 的变化以可复用事件广播给其它插件——真实实现基于 FSEvents + 快照比对。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginGitRepositoryWatch`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `GitRepositoryWatchPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.git-repository-watch`，`order = 10`，分类 `.project`，策略 `.alwaysOn` |
| `GitRepositoryWatchProvider` | `GitRepositoryWatching` 的真实实现：基于 FSEventStream 的仓库监听与事件广播 |
| `GitDirectorySnapshot` | 快照模型：`head` / `headRef` / `index` / `stash` / `refs` 指纹（包内可见） |
| `GitDirectoryResolver` | `.git` 目录解析与快照读取工具（包内可见） |
| `GitDirectoryWatcher` | 基于 `FSEventStream` 的 `.git` 目录监听器（包内可见） |
| `WorkingTreeWatcher` | 基于 FSEvents 的工作区文件监听器（包内可见） |

### 提供的事件

事件类型定义在 `ProviderGitRepositoryWatch` 的 `GitRepositoryWatchingEvent`：

| 事件 | 含义 |
|------|------|
| `started(repositoryURL:)` | 开始监听某个仓库 |
| `stopped` | 停止监听 |
| `headChanged(previousHead:head:)` | HEAD 变化（提交、切分支、detached） |
| `indexChanged` | 暂存区（index）变化 |
| `stashChanged` | stash 变化 |
| `refsChanged` | 引用（分支 / 远端 / tag / packed-refs）变化 |
| `workingTreeChanged` | 工作区文件变化 |

### 行为要点

- **注册为 Provider**：插件在 `onBoot` 中创建 `GitRepositoryWatchProvider` 并通过 `kernel.registerProvider((any GitRepositoryWatching).self, provider)` 注册，其它插件只需依赖 `ProviderGitRepositoryWatch` 即可订阅；`onShutdown` 摘除。
- **跟随当前项目**：通过 `ProjectProviding` 观察 `currentProjectChanged`，切换项目即切换监听目标；没有当前项目时停止监听。插件声明依赖 `com.coffic.lumi.plugin.projects`。
- **向上查找 `.git`**：`GitDirectoryResolver.resolveGitDirectory` 与 git 一致地向上查找仓库根（最多 128 层），把仓库子目录当项目打开也能正确监听（回归 #913）。`.git` 存在但格式非法时立即抛错，不越过仓库边界。
- **快照比对而非事件语义**：FSEvents 只给出「有变化」，具体维度由快照比较判定。对 `index` 做逐字节 FNV 指纹、对 `refs/heads` / `refs/remotes` / `refs/tags` / `packed-refs` 做内容指纹。
- **同 commit 切分支可感知**：HEAD 的 hash 与符号引用（`headRef`）分开记录，同一 commit 切换分支只改 `headRef`，两者任一变化都判定为 HEAD 变化（回归 #213）。
- **linked worktree 支持**：分支 ref 与 packed-refs 位于 common dir，通过 `commondir` 文件解析（回归 #156）。
- **后台计算快照**：初始基线与变更快照都在 `Task.detached` 中计算，回主线程时用 `watchGeneration` 身份令牌校验，旧仓库的迟到快照不会覆盖新仓库状态（回归 #1271）。
- **工作区节流与尾随广播**：工作区变更默认 2 秒节流；窗口内的变更合并成一次尾随广播，避免 Changes 面板停在旧状态（回归 #357）。
- **订阅句柄弱引用**：Provider 弱引用持有订阅令牌，外部释放令牌即视为自动注销，下次广播时清理。

### 目录结构

```
Sources/PluginGitRepositoryWatch/
├── GitRepositoryWatchPlugin.swift   # 插件入口：注册 Provider、跟随当前项目
├── Providers/GitRepositoryWatchProvider.swift  # 监听、快照比对、事件广播
├── GitDirectorySnapshot.swift        # .git 目录解析与快照读取
├── GitDirectoryWatcher.swift         # .git 目录的 FSEventStream 监听
└── WorkingTreeWatcher.swift          # 工作区文件的 FSEvents 监听
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `ProviderGitRepositoryWatch`（本地 `../ProviderGitRepositoryWatch`） | `GitRepositoryWatching` 协议、`GitRepositoryWatchingEvent`、`GitRepositoryWatchingObserverHandle` |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，当前项目与项目切换事件 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 注册/解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginGitRepositoryWatch"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGitRepositoryWatch"]),
]
```

### 使用示例

其它插件通过 Provider 契约订阅仓库变化：

```swift
import ProviderGitRepositoryWatch

guard let watching = kernel.resolveProvider((any GitRepositoryWatching).self) else { return }

let handle = watching.addObserver { event in
    switch event {
    case .headChanged(let previous, let current):
        print("HEAD: \(previous ?? "-") → \(current ?? "-")")
    case .indexChanged:
        print("暂存区变化")
    case .workingTreeChanged:
        print("工作区变化")
    default:
        break
    }
}
// 句柄释放即自动注销，也可显式 handle.cancel()
```

注册本插件：

```swift
import PluginGitRepositoryWatch

let plugin = GitRepositoryWatchPlugin()
kernel.registerPlugin(plugin)
```

## Testing

From this package directory:

```sh
swift test
```
