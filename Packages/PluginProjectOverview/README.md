# PluginProjectOverview

项目概览插件。

提供 Agent 工具，返回项目类型、顶层结构、Git 信息、清单文件、README 预览和关键文件。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginProjectOverview`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `ProjectOverviewPlugin` | 插件主体（`SuperPlugin`）。注册 Agent 工具与「查看项目概览」提示词建议 |
| `ProjectOverviewV2Tool` | Agent 工具 `project_overview`，输出 Markdown 形式的项目概览 |

### 概览分区

`ProjectOverviewV2Tool` 按固定顺序拼接以下分区，每个分区是一个独立的渲染器：

| 分区 | 类型 | 说明 |
|------|------|------|
| 项目类型 | `ProjectTypeSection` | 依据清单文件推断项目类型。判定规则由 `KitProjectDetect` 的 `ProjectTypeDetector` 提供（与聊天空态的项目卡共用同一份映射） |
| 目录结构 | `StructureSection` | 渲染根目录 + 一级子目录结构；根目录最多 25 项、每个子目录最多 30 项，隐藏文件跳过 |
| Git | `GitSection` | 是否为仓库、当前分支、origin 远端、工作区是否干净 |
| 清单与配置 | `ManifestSection` | 扫描根目录常见清单文件（`package.json`、`Cargo.toml`、`Package.swift`、`Podfile`、`pyproject.toml`、`go.mod`、`Gemfile`、`pom.xml`、`pubspec.yaml`、`mix.exs`、`build.zig` 等）以及 `.xcodeproj` / `.sln` / `.csproj` / `.cabal` |
| README 预览 | `ReadmePreviewSection` | 读取 `README.md` / `README.markdown` / `README` 的前 500 字符预览；为空则整节省略 |
| 关键文件 | `KeyFilesSection` | README / `LICENSE` / `.gitignore` 是否存在（与 README 预览共用同一份候选文件列表） |

### 行为要点

- **工具契约**：工具名 `project_overview`，入参只有可选的 `path`；
  风险等级为 `.low`。路径解析优先级为「显式参数 → 工具调用所属会话绑定的项目 → UI 当前项目 → 当前工作目录」。
- **路径处理**：只有首尾空白被裁剪用于判空，实际路径保留原字节（空白是合法文件名字符）。
  路径不存在或不是目录时抛 `ToolExecutionError.executionFailed`。
- **Git 调用全部走 async/await**：不使用 `DispatchSemaphore` 把异步调用桥回同步，
  避免阻塞协作线程导致线程池饿死。
- **Git 调用有超时**：单次 git 调用 10 秒上限，避免大仓库上的 `git status` 无限期挂住。
  `git status --porcelain` 失败与「成功且输出为空」严格区分，前者报「无法读取 Git 状态」。
- **仓库检测交给 Git**：`git rev-parse --is-inside-work-tree` 由 Git 正常向上发现工作树，
  因此仓库子目录、worktree、submodule 不会被误判为「非仓库」。
- **README 预览的健壮性**：读取块可能切在多字节字符中间，
  此时逐字节丢弃最多 3 个尾字节恢复完整前缀，而不是整段放弃；
  同时额外检查文件是否还有未读字节，避免「恰好截在字符边界」被当成完整文件。

## 目录结构

```
Sources/PluginProjectOverview/
├── ProjectOverviewPlugin.swift      # 插件主体 + project_overview 工具实现
├── Sections/
│   ├── ProjectTypeSection.swift     # 项目类型
│   ├── StructureSection.swift      # 目录结构
│   ├── GitSection.swift            # Git 信息
│   ├── ManifestSection.swift       # 清单文件
│   ├── ReadmePreviewSection.swift  # README 预览
│   └── KeyFilesSection.swift       # 关键文件
└── Services/
    └── PluginLocalization.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `KitAgentTool` | `SuperAgentTool` 协议与工具执行上下文 |
| `LumiLocalizationKit` | 多语言文案 |
| `LumiLoggingKit` | 日志 |
| `KitShell`（本地路径依赖） | 执行 `git` 命令 |
| `KitProjectDetect`（本地路径依赖） | `ProjectTypeDetector`：清单文件 → 项目类型的统一判定 |
| `LumiProviders` | `ProviderProject`（当前项目）、`ProviderPromptSuggestion`（提示词建议） |
| `LumiProviderToolManager` | `ProviderToolManager`：Agent 工具注册表 |

```swift
dependencies: [
    .package(path: "../PluginProjectOverview"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginProjectOverview"]),
]
```

### 使用示例

```swift
import PluginProjectOverview

// 插件在宿主中注册（onBoot 时自动注册 project_overview 工具）
let plugin = ProjectOverviewPlugin()
kernel.registerPlugin(plugin)

// 也可以直接调用工具实现
let tool = ProjectOverviewV2Tool(project: kernel.resolveProvider((any ProjectProviding).self))
let markdown = try await tool.execute(arguments: ["path": ToolArgument("/path/to/project")])
print(markdown)
```

## Testing

From this package directory:

```sh
swift test
```
