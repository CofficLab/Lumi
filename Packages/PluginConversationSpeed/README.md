# PluginConversationSpeed

会话流式速度插件：在聊天工具栏显示当前会话的输出速度（tokens/s）与历史趋势。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationSpeed`。宿主通过
> `.product(name: "PluginConversationSpeed", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationSpeed`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话速度插件（插件 ID `com.coffic.lumi.plugin.conversation-speed`，`order = 86`，
`policy = .alwaysOn`）。它把「模型答得多快」显式化：工具栏显示当前 TPS，
弹窗里给出速度折线图、首 token 延迟、输出 token 数与模型信息。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationSpeedPlugin` | 插件入口：创建 ViewModel、注册工具栏条目、装配观察者 |
| `ConversationSpeedViewModel` | 展示状态：`cachedTPS`、不可用原因、速度历史、模型与计时信息、请求数 |
| `SpeedSample` | 单条 assistant 消息的速度样本（时间戳 + tokens/s + 原消息） |
| `SpeedSample` / `SpeedUnavailability` | `Message` 上的速度扩展：`speedDurationMs` / `speedTokensPerSecond` / `speedTimeToFirstTokenMs` |
| `SpeedToolbarView` | 工具栏徽标视图 |
| `SpeedPopover` / `SpeedLineChart` / `SpeedChartGeometry` | 弹窗与折线图渲染 |
| `SpeedConversationObserver` / `SpeedMessageObserver` | 选中会话与消息变更 → ViewModel |

### 目录结构

```text
Sources/PluginConversationSpeed/
├── ConversationSpeedPlugin.swift      # 插件入口
├── SpeedModels.swift                  # Message 速度扩展 + SpeedSample
├── SpeedToolbarView.swift             # 工具栏徽标
├── SpeedPopover.swift                 # 详情弹窗
├── SpeedLineChart.swift               # 折线图
├── SpeedChartGeometry.swift           # 折线图几何计算
├── Observers/
│   ├── SpeedConversationObserver.swift
│   └── SpeedMessageObserver.swift
├── ViewModels/
│   └── ConversationSpeedViewModel.swift
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **TPS 口径**：优先用 `streamingDurationMs`（首个 token 到生成结束的时长）作分母，
  只衡量**生成速度**，不含排队 / 预填充（TTFT）。仅当 streaming 缺失或为零
  （供应商缓冲整个响应再一次性发送）时，才回退到 `latencyMs`。
  两者不能取 `max`——`latency = TTFT + streaming`，取 max 会让完整延迟恒胜，
  把预填充算进生成时长，系统性低估 TPS。
- **历史数据兼容**：强类型计时字段缺失时回退到旧版写在 `metadata` 里的计时，
  否则升级后历史响应的样本会被整体丢弃。
- **按需计算历史**：`SpeedSample.samples` 的排序 / 遍历是 O(M log M)，
  因此趋势历史只在弹窗打开时构建；关闭时跳过，避免每条消息插入都在主线程重建整段历史。
- **刷新代次**：每次选择变化 / 消息插入时递增 `refreshGeneration`，
  异步快照写回前再次比对，期间出现过更新的事件就丢弃，
  防止旧选择快照覆盖新插入的统计。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册工具栏条目）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：消息快照、计时与 token 字段 |
| `LumiKernel` / `LumiLocalization` / `LumiLogging` | 内核、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationSpeed", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationSpeedPlugin()`。

### 使用示例

```swift
import PluginConversationSpeed

// 宿主装配插件：注册 Chat 工具栏的速度徽标
try kernel.registerPlugin(ConversationSpeedPlugin())

// 单条 assistant 消息的速度（插件内部使用）：
// message.speedTokensPerSecond   // tokens/s
// message.speedTimeToFirstTokenMs // 首 token 延迟
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：速度口径（streaming 优先、metadata 回退、不取 max）、
样本构建与排序、按需历史、刷新代次丢弃过期快照。
