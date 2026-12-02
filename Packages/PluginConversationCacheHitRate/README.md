# PluginConversationCacheHitRate

会话缓存命中率插件：在聊天工具栏显示当前会话的 prompt 缓存命中率与趋势。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationCacheHitRate`。宿主通过
> `.product(name: "PluginConversationCacheHitRate", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationCacheHitRate`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

缓存命中率插件（插件 ID `com.coffic.lumi.plugin.conversation-cache-hit-rate`，
`order = 86`，`policy = .alwaysOn`）。工具栏显示当前会话的平均缓存命中率，
弹窗里给出命中率趋势曲线、累计命中率与最小 / 最大值。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationCacheHitRatePlugin` | 插件入口：装配观察者、注册工具栏条目 |
| `CacheHitRateToolbarState` | 工具栏状态中枢：选中会话 + 消息变化事件，自带 `ObserverHandle` |
| `CacheHitRateObserver` | 观察选中会话与消息变更，转成状态事件 |
| `CacheHitRateRequestMetrics` | 单次请求的缓存用量（归一化后）：命中 token、总输入 token、命中率 |
| `CacheHitRateSample` | 采样点：单次命中率 + 截至该次的 token 加权累计命中率 |
| `CacheHitRateHistory` | 命中率历史：采样序列、平均 / 最小 / 最大 / 最新累计命中率 |
| `CacheHitRateToolbarView` / `CacheHitRatePopover` | 工具栏徽标与详情弹窗 |
| `CacheHitRateLineChart` / `CacheHitRateTrendView` | 趋势曲线渲染 |

### 目录结构

```text
Sources/PluginConversationCacheHitRate/
├── ConversationCacheHitRatePlugin.swift  # 插件入口
├── CacheHitRateToolbarView.swift         # 工具栏徽标
├── CacheHitRatePopover.swift             # 详情弹窗
├── CacheHitRateLineChart.swift           # 折线图
├── CacheHitRateTrendView.swift           # 趋势视图
├── Models/
│   └── CacheHitRateHistory.swift         # 请求指标 / 采样点 / 历史
├── Observers/
│   └── CacheHitRateObserver.swift        # Provider 事件 → 状态
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **单次 vs 累计**：采样点同时携带 `hitRate`（该次请求的即时表现，会话首条必然偏低、
  波动大）与 `cumulativeHitRate`（截至该次的 token 加权累计值，单调平滑，
  更能反映缓存是否真正生效）。
- **总输入的取值顺序**：强类型 `cacheTotalInputTokenCount` → metadata
  `cacheTotalInputTokens` → 最后才回退 `inputTokenCount`。旧版 DeepSeek 数据把
  **未命中缓存的输入**写进强类型 `inputTokenCount`、把**完整总输入**写进 metadata；
  若让 `inputTokenCount` 参与首选，它会掩盖 metadata 里的真实总量，
  再把 cached 钳到偏小的分母上，历史命中率被算成虚假的 100%。
- **缓存 token 钳制**：`cachedTokens` 会被 clamp 到不超过总输入 token。
- **历史不持久化**：与速度 / 上下文插件一致，采样点每次从会话消息现算，
  采样点即每条上报了缓存用量的 assistant 消息。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：消息快照与缓存 token 字段 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationCacheHitRate", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationCacheHitRatePlugin()`。

### 使用示例

```swift
import PluginConversationCacheHitRate

// 宿主装配插件：注册 Chat 工具栏的缓存命中率徽标
try kernel.registerPlugin(ConversationCacheHitRatePlugin())

// 聚合口径（插件内部使用）：
// CacheHitRateHistory.build(from: snapshot).averageHitRate        // 平均命中率
// CacheHitRateHistory.build(from: snapshot).latestCumulativeHitRate // 累计命中率
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：请求指标解析（字段优先级、clamp、缺失返回 nil）、
历史构建与累计命中率计算、Provider 事件到工具栏状态的转发链路。
