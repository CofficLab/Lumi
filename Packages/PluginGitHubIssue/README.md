# PluginGitHubIssue

让 LLM 在运行过程中把发现的 **Lumi 自身问题**提交到 Lumi 的 GitHub 仓库（`CofficLab/Lumi`）issue 列表。

## Package

- Product: `PluginGitHubIssue`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`GitHubIssuePlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.github-issue"` |
| `order` | `290` |
| `metadata` | `category: .integration`、`stage: .preview`、`policy: .enabledByDefault`（默认开启；工具在 `gh` 不可用时优雅返回错误文本，LLM 据此放弃提交） |
| `onBoot(kernel:)` | 向 `ToolManagerProviding` 注册 `github_create_issue` |
| `onShutdown(kernel:)` | 撤回该工具 |

### Agent 工具

`CreateGitHubIssueTool` 实现 `SuperAgentTool`。

| 成员 | 说明 |
|------|------|
| `toolName` / `name` | `"github_create_issue"` |
| `defaultRepository` | `"CofficLab/Lumi"` |
| 入参 | `title`（必填）、`body`（必填，Markdown）、`labels`（可选） |
| `permissionRiskLevel` | `.medium`（访问网络并向外部仓库创建内容，属跨边界写操作，但不修改本地文件） |
| `requiresExplicitApproval` | `true`——`.medium` 在 Build 模式会自动批准，因此每次调用都要求用户确认标题与正文，避免未审阅内容公开发布 |
| `executeResult(context:arguments:)` | 带上下文的执行入口，返回 `ToolCallResult` |

### 支撑类型

| 类型 | 说明 |
|------|------|
| `GitHubCLI` | 本地 `gh` CLI 封装：`locate(timeout:)` 探测 `gh`、`isAuthenticated(ghPath:timeout:)` 检查登录状态、`createIssue(...)` 创建 issue；所有方法都不抛错，只返回「成功 / 失败 + 原因」 |
| `GitHubCLI` 内部 `Outcome` | `.success` / `.failure` / `.timedOut` / `.cancelled` 四种执行结果 |
| `EnglishLanguageGuard` | 强制英文校验：`nonLatinCharacterCount(in:)`、`containsNonEnglishContent(_:)` |

### 能力要点

- **目标仓库固定**：`CofficLab/Lumi`。本工具的目的是让 Lumi 把 Lumi 的 bug 反馈给维护者，
  不是给用户项目提 issue，因此不接受仓库参数。
- **强制英文**：title / body 必须是英文，由工具层强制校验（CJK 字形检测）。
  非英文内容在调用 `gh` 之前即被拒绝，并返回**英文**提示让 LLM 改写后重试。
  自动追加的环境诊断表同样全英文。
- **双重判据**：绝对阈值（CJK 字形数 ≥ 3，避免单个标点或表情误判）+ 占比阈值（非拉丁字符占比 ≥ 20%，
  防止把中文拆到 title 与 body 各 2 个字符绕过绝对阈值）。字形覆盖 CJK 表意文字、假名、谚文及 CJK 标点。
- **不做 REST 直连、不存 token**：认证由用户已配置的本地 `gh` CLI 管理，插件不碰 token / Keychain。
- **可用性前置检查**：先 `which gh` + `gh auth status`，任一失败则返回明确的「gh 不可用 / 未登录」提示，
  LLM 据此放弃提交，不会把失败伪装成「issue 已创建」。
- **不冻结主线程**：`gh auth status` 与 `gh issue create` 都会访问网络，外部进程一律在后台线程等待，
  每次执行都带超时并响应 Task 取消（终止子进程后返回 `.cancelled`）。
- **诊断信息自动追加**：issue body 自动追加 Lumi 版本、macOS 版本、架构等诊断信息，便于维护者复现。

### 目录结构

```
Sources/PluginGitHubIssue/
├── GitHubIssuePlugin.swift        # 插件入口（工具注册）
├── Tools/
│   └── CreateGitHubIssueTool.swift # Agent 工具实现
├── Services/
│   └── GitHubCLI.swift             # gh 命令的 locate / auth / create 封装
└── Support/
    └── EnglishLanguageGuard.swift  # 英文校验（按 CJK 字形计数与占比）
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 / 撤回 Agent 工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议与 `ToolExecutionContext` |
| `LumiLogging` → `LumiLoggingKit` | 日志 |

```swift
dependencies: [
    .package(path: "../PluginGitHubIssue"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginGitHubIssue"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginGitHubIssue

// 注册插件（默认开启）
let plugin = GitHubIssuePlugin()
kernel.registerPlugin(plugin)

// 工具调用示例（模型侧）：
// title = "Crash when opening a workspace with an empty terminal panel"
// body  = "Steps to reproduce: ...\nExpected: ...\nActual: ..."
// 工具会自动追加 Lumi / macOS / 架构诊断信息，并拒绝非英文内容。
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖英文校验判据、插件注册与撤回、`gh` 命令执行结果（含超时 / 取消）处理。
