# PluginAgentPlanStorage

为 Agent 提供一块**专属的、持久的计划（plan）文件存储区**，让模型可以把规划、任务拆解以 Markdown/文本形式落盘，并通过工具随时读写、列举与删除。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAgentPlanStorage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `AgentPlanStoragePlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），`pluginID = com.coffic.lumi.plugin.agent-plan-storage` |
| `PlanFileStorageService` | `actor` 隔离的计划文件存储服务，负责读写、列举、删除与过期清理 |
| `PlanFileInfo` | 计划文件元信息：`name` / `path` / `size` / `modifiedAt` |
| `PlanFileStorageError` | 存储层错误枚举：文件名非法、首尾空白、路径穿越、文件不存在、非普通文件、读失败、列举失败 |
| `AgentPlanStorageRuntime`（internal） | 运行时目录注入点：插件在 `onBoot` 中把 `StorageProviding` 给出的插件数据目录注入进来 |

### 提供的工具

工具实现均遵循 `KitAgentTool` 的 `SuperAgentTool` 协议，在 `onBoot` 时注册到 `ToolManagerProviding`：

| 工具名 | 类型 | 参数 | 说明 |
|--------|------|------|------|
| `write_plan` | `WritePlanTool` | `filename`、`content` | 写入 UTF-8 计划内容，返回落盘路径 |
| `read_plan` | `ReadPlanTool` | `filename` | 读取计划文件 UTF-8 内容 |
| `list_plans` | `ListPlansTool` | 无 | 列出计划文件、修改时间、存储目录与保留天数 |
| `delete_plan` | `DeletePlanTool` | `filename` | 删除计划文件 |

四个工具的 `permissionRiskLevel` 均为 `.low`。

### 行为要点

- **独立存储区**：计划文件放在插件数据目录下的 `plans/` 子目录，不污染用户项目目录。
- **路径安全**：`resolveSafeURL` 拒绝绝对路径、拒绝 `..` 路径穿越、拒绝首尾空白文件名（避免 ` plan.md ` 静默覆盖 `plan.md`），并在**解析符号链接后**再次校验必须仍位于根目录内。
- **符号链接语义**：读取/删除只作用于目录项本身；列举时会把解析后越出根目录的链接排除，保证 `list` 列出的条目一定是 `read`/`delete` 能成功处理的。
- **保留期清理**：每次读/写/列举/删除前都会先执行一次过期清理；插件另有后台任务每 6 小时清理一次（`cleanupInterval`）。
- **保留天数配置**：由 `AgentPlanStoragePluginLocalStore` 以二进制 plist 持久化在插件专属目录（默认 30 天，最小 1 天），不再写入 `UserDefaults`。
- **数据迁移**：实现 `PluginDataMigrating`，`migrateData(context:)` 会拷贝旧目录 `AgentPlanStorage`；旧 `UserDefaults` 里的 `AgentPlanStorage.retentionDays` 仅在插件存储尚无该键时导入。

### 目录结构

```
Sources/PluginAgentPlanStorage/
├── AgentPlanStoragePlugin.swift          # 插件入口：onBoot 注册工具、onShutdown 摘除工具、迁移
├── AgentPlanStorageRuntime.swift         # 运行时目录注入（测试隔离）
├── Tools/
│   ├── WritePlanTool.swift               # write_plan
│   ├── ReadPlanTool.swift                # read_plan
│   ├── ListPlansTool.swift               # list_plans
│   └── DeletePlanTool.swift              # delete_plan
├── Services/
│   └── PlanFileStorageService.swift      # 存储服务 + PlanFileInfo + PlanFileStorageError
└── Store/
    └── AgentPlanStoragePluginLocalStore.swift  # 保留天数等本地配置（Binary Plist）
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，获取插件专属数据目录 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除四个计划工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议、`LanguagePreference`、`ToolArgument`、`CommandRiskLevel` |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离目录守卫（`IsolatedDirectoryGuard`） |

```swift
dependencies: [
    .package(path: "../PluginAgentPlanStorage"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAgentPlanStorage"]),
]
```

### 使用示例

```swift
import KitAgentTool
import PluginAgentPlanStorage

// 直接使用存储服务（目录由插件 onBoot 注入）
let service = try PlanFileStorageService(
    directory: storage.pluginDataDirectory(for: AgentPlanStoragePlugin.pluginID)
        .appendingPathComponent("plans")
)

try await service.write(filename: "plan.md", content: "# 计划\n- 第一步")
let content = try await service.read(filename: "plan.md")
let files = try await service.listFiles()   // 按修改时间倒序
try await service.delete(filename: "plan.md")
```

工具定义也可以独立构造（例如在测试中直接调用 `execute`）：

```swift
let tool = WritePlanTool(storage: service)
let output = try await tool.execute(arguments: [
    "filename": ToolArgument("tasks/current.md"),
    "content": ToolArgument("当前任务"),
])
print(output)  // "Wrote plan to .../tasks/current.md"
```

## Testing

From this package directory:

```sh
swift test
```
