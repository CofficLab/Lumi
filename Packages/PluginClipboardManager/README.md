# PluginClipboardManager

剪贴板历史与片段管理插件：后台轮询系统剪贴板，落库历史，提供历史面板、置顶、搜索与回贴。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginClipboardManager`（target `ClipboardManagerPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`ClipboardManagerPlugin` 是 `SuperPlugin`，同时实现 `PluginDataMigrating` 与 `SuperLog`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.clipboard-manager"` |
| `order` | `270` |
| `metadata` | `category: .system`、`stage: .preview`、`policy: .disabledByDefault`（默认关闭，需用户在设置中启用） |
| `legacyDataDirectoryNames` | `["ClipboardManager"]`，用于旧数据目录迁移 |
| `onRegister(kernel:)` | 向 `DocsViewProviding` 注册「关于」与「手册」条目 |
| `onBoot(kernel:)` | 从 `StorageProviding` 注入插件数据目录、启动监控、创建 ViewModel、注册活动栏项与设置项 |
| `onDisable(kernel:)` | 运行时禁用：立即停止剪贴板采集（内核禁用插件时不会调用 `onShutdown`） |
| `onShutdown` / `onUnregister` | 停止采集并清理观察者 |

激活活动栏项时，插件切换到全屏历史视图（隐藏聊天区与侧边栏），取消激活时恢复原布局。

### 核心类型

| 类型 | 说明 |
|------|------|
| `ClipboardManagerViewModel` | 面板状态：加载 / 过滤 / 刷新 / 删除 / 置顶 / 清空 / 回贴到剪贴板；`scheduleFilter()` 做防抖搜索 |
| `ClipboardMonitor` | `@MainActor` 剪贴板监控，负责轮询 `changeCount` 与内容采集 |
| `ClipboardMonitorObserver` | 拥有轮询定时器（100ms），把变化转发给 `ClipboardMonitor` |
| `ClipboardHistoryChangeCenter` / `ClipboardHistoryChangeToken` | 类型化变更广播通道，观察者用 token 注销 |
| `ClipboardHistoryObserver` | 订阅历史变更并通知 ViewModel 刷新 |
| `ClipboardHistoryManager` | `actor`，SwiftData 历史数据管理：增删改查、按时间 / 类型 / 关键字查询、置顶、清理、按上限裁剪、JSON 迁移 |
| `ClipboardStorage` | `actor`，存储门面（`ClipboardHistoryManager` 之上的读写接口） |
| `ClipboardHistoryItem` | `@Model` SwiftData 实体：时间戳、类型、内容、置顶、来源应用、搜索关键字、富文本 RTF / HTML |
| `ClipboardItem` | 值类型剪贴板条目（文本 / HTML / 图片 / 文件），含 `maxRichTextPayloadBytes` 上限 |
| `ClipboardItemType` | 条目类型枚举 |
| `ClipboardManagerRuntime` | 运行时目录持有者：`databaseDirectory()`（`history.sqlite`）与 `imageDirectory()`（图片 PNG） |
| `ClipboardManagerPluginLocalStore` | 插件本地设置存储（`settings.plist`），支持旧键迁移 |
| `ClipboardSettings` | 对外设置项键与默认值：监控开关、历史条数上限（100 / 500 / 1000 / 不限） |

### 能力要点

- **轮询采集**：macOS 没有公开的剪贴板变更通知，只能按 100ms 间隔轮询 `changeCount`（每次约 1 微秒，开销可忽略）；
  两次轮询之间的多次复制会被覆盖，因此间隔只用于压缩丢失窗口。
- **生命周期代次**：`ClipboardLifecycleGeneration` 保证插件被运行时禁用后，在途处理（尤其是跑在 detached Task 上的图片编码）
  在写 PNG 与数据库前先确认监控仍然有效，避免停用后仍写入数据。
- **持久化**：历史落在插件数据目录下的 `history.sqlite`（SwiftData），图片单独落盘；
  目录由 `StorageProviding` 注入，测试进程未注入即失败，杜绝静默写入本机真实数据目录。
- **富文本**：文本 / HTML / RTF 载荷有 1MB 上限；`searchKeywords` 支持关键字检索。
- **数据迁移**：支持 `PluginDataMigrating` 的旧目录迁移与 JSON 历史迁移。

### 视图

| 视图 | 说明 |
|------|------|
| `ClipboardHistoryView` | 历史面板（主视图） |
| `ClipboardSettingsView` | 设置视图：监控开关与历史条数上限 |
| `ClipboardManagerAboutView` | 关于页 |
| `ClipboardManagerManualView` | 手册页 |

### 目录结构

```
Sources/PluginClipboardManager/
├── ClipboardManagerPlugin.swift        # 插件入口（组装层）
├── ClipboardManagerRuntime.swift       # 运行时目录持有
├── ClipboardManagerPluginLocalStore.swift # 本地设置存储
├── ClipboardSettings.swift             # 设置项键与默认值
├── Models/
│   ├── ClipboardItem.swift             # 值类型剪贴板条目
│   └── ClipboardHistoryItem+SwiftData.swift # SwiftData 历史实体与谓词
├── Observers/
│   ├── ClipboardHistoryObserver.swift  # 历史变更广播通道
│   └── ClipboardMonitorObserver.swift  # 轮询定时器
├── Services/
│   ├── ClipboardHistoryManager.swift   # 历史数据管理（actor）
│   ├── ClipboardStorage.swift          # 存储门面（actor）
│   ├── ClipboardMonitor.swift          # 剪贴板监控
│   ├── ClipboardLifecycleGeneration.swift # 生命周期代次
│   └── PluginLocalization.swift        # 本地化
├── ViewModels/
│   └── ClipboardManagerViewModel.swift # 面板状态
└── Views/
    ├── ClipboardHistoryView.swift
    ├── ClipboardSettingsView.swift
    ├── ClipboardManagerAboutView.swift
    └── ClipboardManagerManualView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` | 活动栏、内容视图、文档页、侧边栏与插件数据目录 |
| `LumiSettings` → `ProviderSettingView` | 设置页入口 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` | UI 组件、本地化与日志 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离（仅测试与运行时目录保护） |

```swift
dependencies: [
    .package(path: "../PluginClipboardManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginClipboardManager"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginClipboardManager

// 注册插件（默认 disabledByDefault，需在设置中启用监控）
let plugin = ClipboardManagerPlugin()
kernel.registerPlugin(plugin)

// 直接使用存储层读写历史
let storage = ClipboardStorage.shared
let latest = await storage.getLatest(limit: 50)
for item in latest {
    print("\(item.timestamp) \(item.type): \(item.content)")
}

// 搜索与置顶
let matched = await storage.search(keyword: "invoice")
await storage.togglePin(id: matched.first?.id ?? UUID())
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖排除内容规则、历史管理器、监控生命周期、置顶窗口、图片复制与落盘清理、搜索与刷新、存储层等行为。
