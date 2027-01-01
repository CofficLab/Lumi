# PluginToolManager

**工具管理插件**：注册 LLM 可调用的内置工具（读写文件、目录列举、glob、图片读取、Shell 命令、后台任务停止），提供工具执行调度、调用记录持久化、后台任务登记表与设置界面。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginToolManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `PluginToolManager` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.tool-manager`，`order = 6`，分类 `.core`，策略 `.alwaysOn` |
| `ToolManager` | `ToolManagerProviding` 实现：工具注册表 + 执行调度入口（`ToolManager+Run`） |
| `ToolExecutionManager` | 工具执行调度：作业（Job）生命周期、并发/屏障规则、结果与事件、持久化 |
| `BackgroundTaskRegistry` | `actor`：跨回合存活的后台进程登记表（状态迁移、输出落盘、观察者） |
| `BackgroundTaskNotificationCoordinator` | 后台任务完成通知的投递协调（唤醒模型） |
| `ToolManagerCapability` / `ToolManagerCapabilityAdapter` | 收敛后的最小能力协议与适配器（包内可见） |
| `ToolManagerViewModel` | 设置页数据源 |
| `ToolCallsObserver` | 订阅 AgentLoop 的工具调用事件并写入记录（包内可见） |
| `WorkspacePathResolver` | 工作区路径解析（包内可见） |

### 内置工具

| 工具名 | 类型 | 说明 |
|--------|------|------|
| `ls` | `ListDirectoryTool` | 列目录 |
| `glob` | `GlobTool` | 按模式匹配文件 |
| `read_file` | `ReadFileTool` | 读文本文件 |
| `write_file` | `WriteFileTool` | 写文件 |
| `edit_file` | `EditFileTool` | 编辑文件 |
| `read_image` | `ReadImageTool` | 读图片并作为附件返回 |
| `run_command` | `ShellTool` | 执行 Shell 命令（前台 / 后台） |
| `stop_background_task` | `StopBackgroundTaskTool` | 停止后台任务 |

配套的 `ShellCommandRiskAnalyzer` 对 Shell 命令做风险分级，`ShellDesktopSandbox` 约束桌面环境的命令执行范围。

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| `ToolManager` 实现 | `ToolManagerProviding` | 先 `unregisterProvider` 再 `registerProvider`，替换默认实现 |
| `BackgroundTaskRegistry` | 内核 Provider（`BackgroundTaskRegistry.self`） | 兄弟插件（如 `PluginSubagent` 的后台子代理）经内核复用同一套登记与通知机制 |
| 后台任务卡片渲染器 | `MessageRenderingProviding` | `order = 插件 order + 300`，确保通知消息不被通用渲染器接管 |
| 设置页入口 `com.coffic.lumi.plugin.tool-manager.tools` | `SettingViewProviding` | 工具列表 / 调用记录 / 统计页面 |

### 行为要点

- **执行顺序**：`order = 6`，必须早于消费工具的插件（`PluginAgentLoop` `order = 8`、`PluginSubagent` `order = 9`）的 `onBoot`。
- **持久化**：`ToolCallRecordStore`（调用记录）与 `ToolJobRecordStore`（作业记录）都落在插件数据目录；`recordStore` / `jobRecordStore` 由插件注入到 `ToolManager`。
- **退出保数据**：`onShutdownAsync`（`AsyncSuperPlugin`，不阻塞 MainActor）先 `await drainPersistenceAsync()` 等待作业持久化合并队列落盘（否则快速重启会把已成功的 Job 恢复成 failed，回归 #1164），再 `await` 冲刷调用记录缓冲（不足一批的记录会永久丢失，回归 #1163）。`onShutdown` 保留同步 `drainPersistenceOnShutdown()` 兼容回退。
- **后台任务清理**：退出时 `registry.stopAll()` 终止仍在运行的后台任务，避免留下孤儿进程。
- **事件接线**：`onReady` 中建立 AgentLoop → ToolManager 的工具调用订阅（`ToolCallsObserver`），并把后台任务完成事件接到通知协调器；回合结束（`endReason == .completed`）时排空排队中的通知（忙路径）。
- **并发与屏障**：工具执行由 `ToolExecutionManager` 调度，只读作业按作用域并发执行，屏障语义保证需要串行的作业等待更早的未完成作业。
- **可降级**：`MessageRenderingProviding` 或 `SettingViewProviding` 缺失时只记录警告，不影响工具注册与执行。

### 目录结构

```
Sources/PluginToolManager/
├── PluginToolManager.swift            # 插件入口：存储、工具、Provider 替换、设置页
├── Managers/
│   ├── ToolManager.swift              # 工具注册表
│   ├── ToolManager+Run.swift          # 工具执行入口
│   ├── ToolExecutionManager.swift     # 作业调度与持久化
│   ├── ToolExecutionRuntime.swift
│   ├── ToolManagerEventManager.swift
│   ├── BackgroundTaskRegistry.swift   # 后台任务登记表（actor）
│   ├── BackgroundTaskNotificationCoordinator.swift  # 完成通知协调
│   └── BackgroundTaskOutputWriter.swift
├── Tools/
│   ├── ListDirectoryTool.swift / GlobTool.swift
│   ├── ReadFileTool.swift / WriteFileTool.swift / EditFileTool.swift
│   ├── ReadImageTool.swift
│   ├── ShellTool.swift
│   ├── ShellCommandRiskAnalyzer.swift / ShellDesktopSandbox.swift
│   ├── StopBackgroundTaskTool.swift
│   └── ArgumentAccess.swift
├── Capabilities/ToolManagerCapability.swift
├── ViewModels/ToolManagerViewModel.swift
├── Observers/ToolCallsObserver.swift
├── Renderers/BackgroundTaskCardRenderer.swift
├── Views/                              # 设置页：工具列表 / 调用记录 / 统计 / 后台任务卡片
└── Support/                            # 本地化与工作区路径解析
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`、`ToolCallRecordStore`、`ToolJobRecordStore`、`ToolJob` |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolCallResult`、`ToolArgument`、风险等级 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | `AgentLoopProviding`、工具调用事件 |
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | 回合结束钩子（排空后台通知） |
| `LumiProviders` → `ProviderProject` | `ProjectProviding`，工作区根路径 |
| `LumiProviders` → `ProviderConversation` / `ProviderMessage` | 会话与消息（后台通知、工具调用记录） |
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，插件数据目录 |
| `LumiProviders` → `ProviderMessageRendering` | `MessageRenderingProviding`，后台任务卡片渲染器 |
| `LumiSettings` → `ProviderSettingView` | `SettingViewProviding`，注册工具设置页 |
| `KitFileSystem` / `KitShell`（本地） | 文件系统与 Shell 执行 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` / `LumiKernel` | UI 组件、本地化、日志、内核契约 |

```swift
dependencies: [
    .package(path: "../PluginToolManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginToolManager"]),
]
```

### 使用示例

```swift
import PluginToolManager

// 注册插件（由 Factory* 统一装配）
let plugin = PluginToolManager()
kernel.registerPlugin(plugin)

// 其它插件通过 ToolManagerProviding 契约注册自己的工具
let toolManager = kernel.resolveProvider((any ToolManagerProviding).self)!
toolManager.add(MyTool(), pluginID: "com.coffic.lumi.plugin.my-plugin")

// 后台任务登记表同样作为内核 Provider 暴露
let registry = kernel.resolveProvider(BackgroundTaskRegistry.self)
let records = await registry?.tasks(forConversationID: conversationID) ?? []
```

## Testing

From this package directory:

```sh
swift test
```
