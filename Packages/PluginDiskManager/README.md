# PluginDiskManager

磁盘清理与空间分析插件：扫描磁盘占用、大文件、缓存目录、Xcode 派生数据与项目产物，
并提供对应的 Agent 工具，让 LLM 也能查看与清理磁盘。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDiskManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

`DiskManagerPlugin` 是插件入口（`SuperPlugin`），在 `onBoot` 中注册 Agent 工具、
Rail 侧边栏标签、ActivityBar 入口与文档条目；`onDisable` / `onShutdown` 对称撤回。

### Agent 工具（10 个）

| 工具名 | 作用 | 风险 |
|--------|------|------|
| `disk-manager.disk-usage` | 报告启动盘总量 / 已用 / 可用 | low |
| `disk-manager.scan-large-files` | 扫描目录下大于 50 MB 的文件并按大小排序 | low |
| `disk-manager.scan-directory-tree` | 扫描目录树的体积分布 | low |
| `disk-manager.scan-caches` | 扫描用户缓存目录 | low |
| `disk-manager.clean-caches` | 清理用户缓存 | 视内容而定 |
| `disk-manager.scan-xcode-caches` | 扫描 Xcode 缓存分类 | low |
| `disk-manager.clean-xcode-caches` | 清理 Xcode 缓存分类 | 视内容而定 |
| `disk-manager.scan-projects` | 扫描项目可清理产物 | low |
| `disk-manager.clean-projects` | 清理项目产物 | 视内容而定 |
| `disk-manager.delete-files` | 删除指定路径下的文件 | high（破坏性） |

破坏性工具通过 `permissionRiskLevel == .high` 触发用户显式授权。

### 核心类型

| 类型 | 职责 |
|------|------|
| `DiskManagerPlugin` | 插件入口：工具 / Rail / ActivityBar / Docs 的装配与撤回 |
| `DiskService` | 磁盘用量读取与路径体积计算（`getDiskUsage()` / `calculateSize(for:)`） |
| `LargeFilesService` | 大文件扫描 |
| `DirectoryTreeService` | 目录树扫描与体积聚合 |
| `CacheCleanerService` / `DiskCleanupWorkspace` | 缓存目录枚举与清理 |
| `XcodeCleanService` | Xcode 派生数据 / Archives / Device Support 等分类清理 |
| `ProjectCleanerService` | 按项目类型（Node / Rust / Swift / Python）识别可清理产物 |
| `ScanCacheService` | 扫描结果缓存（`actor`） |
| `DiskCleanupCategoryStore` | 侧边栏与主视图共享的清理类型选中状态 |
| `DiskCleanupWorkspace` | 多个清理类型共享的 ViewModel 容器，切换类型不丢扫描结果 |

### 数据模型

- `DiskUsage`（总量 / 已用 / 可用）、`LargeFileEntry`、`DirectoryEntry`、`ScanResult`、
  `ScanProgress`、`ScanStats`、`ScanCache`。
- `CacheCategory` / `CachePath` / `CleanupResult` / `CacheCleanupError`。
- `XcodeCleanCategory`（Derived Data / Archives / iOS·watchOS·tvOS Device Support /
  Simulator Caches / Logs）、`XcodeCleanItem`、`XcodeCategorySummary`。
- `ProjectInfo` / `ProjectType`（Node.js / Rust / Swift·Xcode / Python / Generic）/
  `CleanableItem`。
- `SafetyLevel`（safe / medium / risky）用于标注清理项风险等级与颜色。

### 目录结构

```text
Sources/PluginDiskManager/
├── DiskManagerPlugin.swift      # 插件入口：SuperPlugin 装配
├── Internal/
│   ├── Models/                  # 缓存 / 磁盘 / Xcode / 项目清理的数据模型
│   ├── Services/                # 各类扫描与清理服务
│   └── WorkspaceIconCache.swift
├── Services/
│   └── PluginLocalization.swift # 本地化入口
├── Tools/
│   └── DiskManagerTools.swift   # 10 个 Agent 工具 + 共享参数解析支持
├── ViewModels/                  # 各清理类型的 ViewModel
└── Views/                       # 主视图与 CacheCleaner / DirectoryTree / LargeFiles /
                                 # Project / Xcode / Sidebar 各分区视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginDiskManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDiskManager"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` /
  `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` /
  `ProviderStorage`：入口、主内容、侧边栏、文档与持久化贡献点。
- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginDiskManager

// 宿主装配
kernel.registerPlugin(DiskManagerPlugin())

// 工具清单可静态读取
DiskManagerPlugin.agentTools.map(\.name)
// ["disk-manager.disk-usage", "disk-manager.scan-large-files", ...]
```

## Testing

From this package directory:

```sh
swift test
```
