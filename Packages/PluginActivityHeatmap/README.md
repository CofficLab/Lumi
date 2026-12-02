# PluginActivityHeatmap

Lumi 插件：在设置页提供「活动热力图」仪表盘，展示每日对话条数与 token 消耗，并叠加当前 Git 仓库的本地提交活动。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginActivityHeatmap`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

活动热力图插件（插件 ID `com.coffic.activity-heatmap`，`order = 9`，`policy = .alwaysOn`）。
它把「聊了多少」和「写了多少代码」放在同一张日历热力图里，并在设置页注册入口。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ActivityHeatmapPlugin` | 插件入口：装配 Provider、注册设置项与文档页、持有缓存与观察者 |
| `ActivityHeatmapViewModel` | 仪表盘数据源：维护 `period` / `days` / `heatmapDays` / `isLoading`，负责跨天滚动与缓存失效 |
| `ActivityHeatmapPeriod` | 时间范围枚举：`days30` / `days90` / `year` |
| `ActivityDay` | 单日聚合值：`date` / `messages` / `tokens` |
| `ActivityHeatmapSettingsView` | 设置页 SwiftUI 视图（热力网格 + 汇总指标 + Token 趋势图） |
| `ActivityHeatmapManualView` | 文档/使用手册页 |
| `ActivityHeatmapIdleTimeState` | 包装 `IdleTimeProviding` 快照，驱动「活跃/闲置」展示 |
| `ActivityHeatmapPreferences` | 偏好读写（时间范围等），落盘在插件 `settings/` 目录 |
| `ActivityHeatmapCache` | 历史每日计数的磁盘缓存（actor，避免阻塞主线程） |
| `TokenCountFormat` | Token 总数的紧凑格式化（`43_982_407 → "44M"`） |

### 目录结构

```text
Sources/PluginActivityHeatmap/
├── ActivityHeatmapPlugin.swift                 # 插件入口 + ViewModel + 设置视图
├── Observers/
│   ├── ActivityHeatmapIdleTimeObserver.swift   # 闲置时间变化 → 刷新状态
│   ├── MessageObserver.swift                   # 消息插入 → 调度重载
│   └── MessageRemovalObserver.swift            # 消息删除/截断/清空 → 缓存失效
├── Providers/
│   └── LocalGitActivityHeatmapProvider.swift   # 本地 Git 提交活动（ProviderActivityHeatmap 实现）
├── Support/
│   ├── ActivityHeatmapPreferences.swift        # 偏好存取与旧版偏好迁移
│   ├── PluginLocalization.swift                # 本地化入口
│   └── TokenCountFormat.swift                  # token 紧凑格式化
└── Views/
    ├── ActivityHeatmapManualView.swift         # 使用手册
    └── ActivityTokenTrendChart.swift           # Token 趋势图
```

### 能力要点

- **会话侧统计**：从 `MessageManaging` 拉取每日消息条数与 token 数；历史数据走
  `ActivityHeatmapCache` 缓存，只补算缺失日期。
- **Git 侧活动**：`LocalGitActivityHeatmapProvider` 实现 `ProviderActivityHeatmap`
  的 `ActivityHeatmapProviding` 契约，产出 `ActivityHeatmapSnapshot` / `ActivityHeatmapDay`；
  通过 `GitRepositoryWatching` 订阅仓库事件，只有 `refsChanged` / `headChanged`
  才重算提交历史，index/stash/workingTree 变化不触发重算。
- **缓存失效策略**：消息删除、截断、清空会让整段历史缓存失效（因为这些事件只带
  ID，无法定位到具体某一天）；插入与流式更新只做增量重载。
- **跨天处理**：`runDayRolloverMonitor` 轮询日期边界，跨天后自动刷新；
  `restoreLegacyPeriodIfNeeded` 兼容旧版写在 `UserDefaults` 的时间范围偏好。
- **设置项与文档**：通过 `SettingViewProviding` 注册设置页，通过 `DocsViewProviding`
  注册 About / Manual 页。

## 依赖与集成

只依赖 Provider / Kit 契约包，不依赖任何其他插件包：

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderIdleTime`、`ProviderDocsView`、`ProviderStorage` |
| `ProviderActivityHeatmap` | Git 活动热力图契约 `ActivityHeatmapProviding` |
| `ProviderGit` / `ProviderGitRepositoryWatch` | 仓库路径与仓库事件监听 |
| `LumiProviderMessage` | `MessageManaging`：每日消息 / token 统计 |
| `LumiSettings` | `ProviderSettingView`：注册设置页入口 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginActivityHeatmap"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginActivityHeatmap"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ActivityHeatmapPlugin()`；
插件自身声明依赖 `com.coffic.lumi.plugin.projects` 与 `com.coffic.lumi.plugin.git-repository-watch`。

### 使用示例

```swift
import PluginActivityHeatmap

// 宿主启动时装配插件
let plugin = ActivityHeatmapPlugin()
try kernel.registerPlugin(plugin)

// 读取某个范围的每日聚合数据（宿主通过 Provider 契约读取 Git 侧快照）
if let heatmap = kernel.resolveProvider((any ActivityHeatmapProviding).self) {
    heatmap.refresh(for: repositoryURL)
    let snapshot = heatmap.currentSnapshot
    let commits = snapshot?.days.reduce(0) { $0 + $1.commitCount } ?? 0
}
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：热力图视图模型与跨天刷新、Git 活动提供者的刷新与事件门控、
消息删除观察者的缓存失效、Token 紧凑格式化。
