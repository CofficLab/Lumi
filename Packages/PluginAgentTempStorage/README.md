# PluginAgentTempStorage

为 Agent 提供一块**会自动过期的临时文件区**：模型可以写入中间产物（草稿、导出数据、日志片段），读取或列举，并在保留期（默认 7 天）后自动删除。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAgentTempStorage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

除插件入口外，下表类型都是**包内可见**（internal），仅供插件内部与同包测试使用；对外的唯一入口是 `AgentTempStoragePlugin`。

| 类型 | 说明 |
|------|------|
| `AgentTempStoragePlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.agent-temp-storage`，`order = 80`，策略 `.alwaysOn` |
| `TempFileStorageService` | `actor` 隔离的临时文件服务：写、读、列举、过期清理 |
| `TempFileInfo` | 临时文件元信息：`name` / `path` / `size` / `modifiedAt` |
| `TempFileStorageError` | 错误枚举：文件名非法、路径穿越、文件不存在、读失败、列举失败、配置不可用、清理失败 |
| `ExpiredTempFilePurgeScheduler` | 定时清理调度器：启动即清理一次，之后按周期巡检 |
| `AgentTempStoragePluginLocalStore` | 保留天数等本地配置（Binary Plist 落盘在插件专属目录） |
| `AgentTempStoragePluginRuntimeBridge` | 运行时桥接：持有 `onBoot` 注入的插件数据目录 |

### 提供的工具

| 工具名 | 类型 | 风险等级 | 参数 | 说明 |
|--------|------|----------|------|------|
| `list_temp_files` | `ListTempFilesTool` | `.low` | 无 | 列出临时文件、路径、修改时间、存储目录与保留天数 |
| `read_temp_file` | `ReadTempFileTool` | `.low` | `filename` | 读取 UTF-8 文本 |
| `write_temp_file` | `WriteTempFileTool` | `.low` | `filename`、`content` | 写入 UTF-8 文本，返回落盘路径 |

### 行为要点

- **存储位置**：文件位于插件专属数据目录的 `files/` 子目录，不进入用户项目。
- **嵌套相对路径**：写入支持 `exports/data.json` 这类子目录，创建父目录；列举与清理都递归枚举，保证「可写可读」的文件一定「可见」（回归 #200）。
- **隐藏文件合法**：`.audit.txt` 这类点文件是合法临时文件，列举与清理都不跳过隐藏文件（回归 #327）。
- **路径安全**：`resolveSafeURL` 拒绝绝对路径与 `..`；解析符号链接后再次校验目标仍在根目录内（回归 #232）。`resolvedDestination` 会回退到最近的存在祖先再解析，避免新建文件时中间符号链接目录被漏解析。
- **不做 trim**：文件名首尾空格在 macOS 上是合法字符，` report.md ` 与 `report.md` 是两个文件，不做裁剪以免静默覆盖。
- **配置读取失败即中止清理**：保留天数配置存在但不可读时抛 `settingsUnavailable`，宁可保留全部文件也不按错误策略提前删除。
- **清理失败上抛**：删除失败会记录并继续清理其他条目，最终抛 `purgeFailed`，避免把本应过期的数据当作有效结果返回。
- **定时清理**：`ExpiredTempFilePurgeScheduler` 在插件启动时立即清理一次，之后每 3600 秒巡检（回归 #509）。
- **数据迁移**：`migrateData(context:)` 拷贝旧目录 `AgentTempStorage`；旧 `UserDefaults` 中的 `AgentTempStorage.retentionDays` 仅在插件存储尚无该键时导入（回归 #811）。

### 目录结构

```
Sources/PluginAgentTempStorage/
├── AgentTempStoragePlugin.swift           # 插件入口：注入目录、注册工具、启动清理调度器
├── AgentTempStoragePluginRuntimeBridge.swift  # 运行时目录桥接与生产兜底路径
├── Tools/
│   ├── ListTempFilesTool.swift            # list_temp_files
│   ├── ReadTempFileTool.swift             # read_temp_file
│   └── WriteTempFileTool.swift            # write_temp_file
├── Services/
│   ├── TempFileStorageService.swift       # 读写、列举、过期清理
│   ├── ExpiredTempFilePurgeScheduler.swift# 定时清理调度
│   └── PluginLocalization.swift
└── Store/
    └── AgentTempStoragePluginLocalStore.swift  # 保留天数（Binary Plist）
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，获取插件专属数据目录 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除三个临时文件工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiLocalization` → `LumiLocalizationKit` | 工具描述本地化 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离目录守卫 |

```swift
dependencies: [
    .package(path: "../PluginAgentTempStorage"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAgentTempStorage"]),
]
```

### 使用示例

```swift
import PluginAgentTempStorage

// 在宿主中注册插件（由 Factory* 统一装配）
let plugin = AgentTempStoragePlugin()
kernel.registerPlugin(plugin)

// 插件在 onBoot 中向 ToolManagerProviding 注册三个工具，
// 也可以直接拿到工具集合用于自检：
for tool in AgentTempStoragePlugin.agentTools {
    print(tool.name)   // list_temp_files / read_temp_file / write_temp_file
}
```

工具的实际调用发生在 Agent 回合内，模型传入 `filename` / `content` 参数后，
插件内部的 `TempFileStorageService` 会完成路径校验、写入与过期清理。

## Testing

From this package directory:

```sh
swift test
```
