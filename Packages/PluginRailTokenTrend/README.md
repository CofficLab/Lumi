# PluginRailTokenTrend

Rail 侧边栏底部的 token 用量趋势插件：展示最近 30 天的 token 消耗折线图与总量。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginRailTokenTrend`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `RailTokenTrendPlugin` | 插件入口（`SuperPlugin`）：解析 `RailViewProviding` 与 `MessageManaging`，在 Rail 底部注册折线图项 |
| `RailTokenTrendViewModel` | 数据模型：加载最近 30 天 token 用量，发布每日数据点与总量 |
| `RailTokenTrendView` | 折线图视图（复用 `AppLineChart`） |
| `TokenCountFormat`（internal） | token 总数的紧凑展示格式（`999` / `44M` / `1.2B`） |

### 行为要点

- **数据来源**：`MessageManaging.dailyTokenCountsAsync(since:)`，返回按天聚合的 token 计数。
- **时间窗口**：`RailTokenTrendViewModel.dayCount = 30`，从今天往前推 30 天，
  缺失的天补 0，保证折线图 X 轴连续。
- **可取消加载**：加载任务保存在 `loadTask` 中，重新加载前先取消旧任务，
  取消后迟到结果不会写回。
- **紧凑格式规则**：小于 1000 原样输出；依次使用 K / M / B，取「不超过量级」的最大单位；
  单位值小于 100 保留 1 位小数否则取整；四舍五入跨过 1000 时提升到更大单位
  （`999_999` → `"1M"`）。
- **降级**：未解析到 `RailViewProviding` 或 `MessageManaging` 时记录错误并直接返回，
  不影响插件其它部分。

### 目录结构

```text
Sources/PluginRailTokenTrend/
├── RailTokenTrendPlugin.swift   # 插件入口：SuperPlugin 装配
├── Support/
│   ├── PluginLocalization.swift
│   └── TokenCountFormat.swift   # token 数量紧凑格式化
├── ViewModels/
│   └── RailTokenTrendViewModel.swift
└── Views/
    └── RailTokenTrendView.swift # 折线图视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginRailTokenTrend"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginRailTokenTrend"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderRailView`：Rail 底部条目注册。
- `LumiProviderMessage` → `ProviderMessage`：按天 token 统计。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginRailTokenTrend

// 宿主装配
kernel.registerPlugin(RailTokenTrendPlugin())

// 数据模型可单独使用
let viewModel = RailTokenTrendViewModel(messages: messages)
viewModel.loadTrend()
// viewModel.totalTokens / viewModel.days
```

## Testing

From this package directory:

```sh
swift test
```
