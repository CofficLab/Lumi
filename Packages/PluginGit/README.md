# PluginGit

Git 集成插件：向编辑器发布 SCM 能力（状态、基线、暂存、提交），并提供一组会话范围的 Agent Git 工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginGit`（target `GitPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`GitSourceControlPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `pluginID` | `"com.coffic.lumi.plugin.git"` |
| `order` | `11` |
| `onBoot(kernel:)` | 注册三个 Provider、7 个 Agent 工具，并向 `SkillProviding` 贡献 Git 技能 |
| `onShutdown(kernel:)` | 注销 Provider、移除全部 Git 工具、撤回技能贡献 |

在 `onBoot` 中注册的 Provider：

| Provider | 实现 | 说明 |
|----------|------|------|
| `SourceControlProviding` | `GitSourceControlAdapter` | 编辑器侧的仓库状态、基线内容、暂存 / 取消暂存、提交 |
| `GitRepositoryReading` | `GitService.shared` | 只读 Git 契约，供不依赖本插件的其他插件消费（协议在 `ProviderGit`） |
| `GitBranchManaging` | `GitBranchProvider` | 分支读写契约，供标题栏分支胶囊等 UI 插件消费 |

### Agent 工具

工具统一经 `ConversationScopedGitTool` 包装（会话范围执行），注册名集中在 `GitV2ToolNames.all`：

| 工具名 | 说明 |
|--------|------|
| `git_status` | 仓库与工作区状态 |
| `git_diff` | 变更 diff |
| `git_log` | 提交历史 |
| `git_show` | 指定提交的详情与文件变更 |
| `git_branch` | 分支列举 / 切换 / 创建 |
| `git_commit` | 提交变更 |
| `git_unpushed` | 未推送提交状态 |

工具实现位于 `Tools/`：`GitStatusV2Tool` / `GitDiffV2Tool` / `GitLogTool` / `GitShowV2Tool` / `GitBranchV2Tool` /
`GitCommitV2Tool` / `GitUnpushedV2Tool`，公共入参解析在 `GitV2ToolSupport`，项目路径通过
`GitProjectCapability` / `GitProjectCapabilityAdapter` 从 `ProjectProviding` 取得。

### 服务层

| 类型 | 说明 |
|------|------|
| `GitService` | 核心 Git 服务（`GitRepositoryReading` 实现）：状态、diff、log、提交详情、变更文件、文件内容前后对比、远程地址、未推送提交状态 |
| `GitService.UnpushedCommitsState` | 未推送提交状态枚举 |
| `GitBranchService` | 分支操作（当前分支、本地 / 远程分支列表、检出、创建、名称校验、工作区是否脏） |
| `GitBranchProvider` | `GitBranchManaging` 实现：异步读取当前分支、游离 HEAD 提交哈希、分支列表、检出与创建 |
| `GitCommitDetailService` | 提交详情装载、日期格式化、文件图标与配色、哈希复制、项目 Git 信息、文件 diff 装载 |
| `GitAccessCoordinator` | 仓库访问协调（串行化对同一仓库的 libgit2 访问） |
| `GitAsyncBridge` | 同步 libgit2 调用到 async 的桥接 |
| `GitProjectCapability` / `GitProjectCapabilityAdapter` | 「当前项目路径」的窄协议与适配器 |

### 功能特性模块

| 模块 | 类型 | 说明 |
|------|------|------|
| 贮藏 | `GitStashService` / `GitStashError` | 列出 / 计数 / push / pop / apply / drop / clear / branch |
| 冲突 | `GitConflictService` / `GitConflictService.Conflict` | 检测冲突、列出冲突文件、ours / theirs 解决、标记已解决、中止合并、继续合并 |
| LFS | `GitLFSService` / `LFSFile` | 是否启用、跟踪文件列表、安装 / fetch / prune / track |
| 子模块 | `GitSubmoduleService` | 列出子模块、初始化、更新、diff |
| .gitignore | `GitIgnoreService` | 读取 / 写入 `.gitignore`、规则解析与序列化、内置模板（Node / macOS / Swift / Python / Java / VSCode） |
| 自动推送 | `AutoPushConfig` / `AutoPushService` | 周期自动推送（启用开关、间隔秒数、最少未推送提交数、远程名、要求干净工作区） |

### 模型

| 类型 | 说明 |
|------|------|
| `GitStatus` | 仓库状态（分支、远程、修改 / 新增 / 删除 / 重命名 / 暂存 / 未跟踪），定义在 `ProviderGit` |
| `GitDiff` / `GitDiffStats` | diff 内容与统计（改动文件数、增删行数），`countInsertionsDeletions(in:)` 统计行数 |
| `GitChangeType` | 变更类型（新增 / 修改 / 删除 / 重命名等），带展示标签与颜色 |
| `GitChangedFile` | 变更文件条目 |
| `GitCommitDetail` | 提交详情（哈希、作者、邮箱、日期、标题、正文、统计、变更文件） |
| `GitCommitLog` | 提交日志条目，定义在 `ProviderGit` |
| `GitBranch` / `GitBranchInfo` | 分支模型 |
| `GitError` | Git 错误类型 |
| `AppGitVM` | 应用层状态（选中提交、未推送提交哈希集合） |

### 能力要点

- **三层契约分离**：编辑器侧 SCM（`SourceControlProviding`）、只读 Git 契约（`GitRepositoryReading`）、
  分支读写（`GitBranchManaging`）各自独立发布，其他插件只依赖协议。
- **libgit2 驱动**：底层使用 `LibGit2Swift`（精确锁版 `1.1.1`），仓库访问经 `GitAccessCoordinator` 串行化。
- **Agent 工具会话范围**：所有工具经 `ConversationScopedGitTool` 包装，避免跨会话串扰。
- **技能贡献**：`GitSkillContributor` 从插件资源目录 `Resources/Skills/git/` 加载 Git 技能；
  Package.swift 中必须用 `.copy` 保留目录结构，不能用 `.process`（否则目录遍历失败）。
- **UI 与工具并行**：`Views/` 提供改动文件行、变更预览、手册与关于页。

### 目录结构

```
Sources/PluginGit/
├── GitSourceControlPlugin.swift     # 插件入口（Provider / 工具 / 技能装配）
├── GitSkillContributor.swift         # Git 技能贡献者
├── AppGitVM.swift                   # 应用层状态
├── Models/                          # 状态、diff、提交、分支模型与错误
├── Services/                        # 核心服务、分支、提交详情、访问协调、异步桥
├── Providers/GitSourceControlAdapter.swift # SourceControlProviding 实现
├── Capabilities/GitProjectCapability.swift  # 当前项目路径窄协议
├── Features/
│   ├── Stash/                       # 贮藏
│   ├── Conflict/                    # 冲突解决
│   ├── LFS/                         # Git LFS
│   ├── Submodule/                   # 子模块
│   ├── GitIgnore/                   # .gitignore
│   └── AutoPush/                    # 自动推送
├── Tools/                           # 7 个 Agent 工具与公共支持
└── Views/                           # 改动文件行、手册、关于等视图
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LibGit2Swift`（`nookery/LibGit2Swift.git`，精确 `1.1.1`） | libgit2 的 Swift 封装，底层 Git 操作 |
| `ProviderGit` | 只读 Git 契约 `GitRepositoryReading` 与分支契约 `GitBranchManaging` 的协议定义 |
| `ProviderEditor` | `SourceControlProviding` 等编辑器侧 SCM 契约 |
| `LumiProviders` → `ProviderProject` / `ProviderSkill` | 当前项目路径、技能贡献 |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 / 撤回 Agent 工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `KitShell` | 需要 shell 的 Git 操作（stash、冲突、LFS、子模块等） |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginGit"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGit"]),
]
```

### 使用示例

```swift
import KernelCore
import ProviderGit   // 消费方需同时声明 ProviderGit 依赖
import PluginGit

// 注册插件：编辑器立即获得仓库状态 / 基线 / 暂存 / 提交能力
let plugin = GitSourceControlPlugin()
kernel.registerPlugin(plugin)

// 通过内核读取 Git 只读契约
if let git = kernel.resolveProvider((any GitRepositoryReading).self) {
    let status = try await git.status(atPath: "/path/to/repo")
    print("当前分支：\(status.branch)")
}

// 通过内核读取分支契约
if let branches = kernel.resolveProvider((any GitBranchManaging).self) {
    let list = try await branches.listBranches(atPath: "/path/to/repo", includeRemote: true)
    print(list.map(\.name))
}
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖 Git 工具契约、Provider 注册与撤回等行为。
