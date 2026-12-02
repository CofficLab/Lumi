# PluginMessageListChatGPT

V5 ChatGPT 风格消息列表插件。插件 ID 为 `com.coffic.lumi.plugin.message-list.chatgpt`，通过 `ResponseVerbosity.chatGPT`（持久化值 `v5`）参与 `message-list` 互斥槽位。

本包不依赖其他消息列表插件或 `PluginMessageRenderer`。消息渲染继续走 `MessageRenderingProviding`，Factory 是唯一装配入口。

## Package

- Product: `PluginMessageListChatGPT`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`PluginMessageListChatGPTPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.message-list.chatgpt"` |
| `order` | `82` |
| `metadata` | `category: .chat`、`stage: .preview`、`policy: .alwaysOn` |
| `onBoot(kernel:)` | 解析 Provider、收窄为插件的最小能力协议、创建自己的 `ChatGPTListViewModel`（开启真实流式）、通过 `VerbosityObservationBox` 注册到 `message-list` 槽位，并订阅消息变更 / 会话状态 / 流式 / 选中会话观察者 |
| `onShutdown(kernel:)` | 取消全部观察者并释放 ViewModel |

装配要点：

- **独立包**：与 V1–V4 一样是独立 Package，拥有独立的插件 ID、独立的 observer、独立的
  `ChatGPTListViewModel` 实例与独立的 shutdown；不与其它消息列表包共享任何可变单例。
- **不依赖插件**：本包**不依赖**任何其它消息列表包（插件不得依赖插件）。
  `ChatGPTListViewModel`、分页、轮次投影、流式事件、工具组合、`List` cell 复用、初始定位与滚动协调底座都在本包内**各自实现一份**。
- **槽位互斥**：`message-list` 是 `exclusiveGroup`，同一时刻只渲染一个贡献者；
  本插件通过 `VerbosityObservationBox`（`expectedVerbosity: .chatGPT`）参与该槽位。
  `ResponseVerbosity.chatGPT` 的持久化值为 `v5`。
- **渲染走 Provider**：消息渲染继续走 `MessageRenderingProviding`，本包不 import `PluginMessageRenderer`。
  渲染器由能力注入，未注入时给出降级提示。
- **Factory 唯一装配入口**：本包只提供插件与视图，槽位仲裁与装配由 `FactoryLumi` 统一完成。

### 视图层

| 视图 | 说明 |
|------|------|
| `ChatGPTListView` | V5 主视图。与 V1–V3 的差异：V5 把消息按**轮次**组织而非按行组织——一轮里的用户气泡、助手正文与工作历史被包进同一个 `ChatGPTTurnView`，轮尾操作因此只出现一次 |
| `ChatGPTTurnView` | 一轮对话的视图外壳：响应式内容列宽与 turn 间距、注入轮次上下文、维护**两个独立的 hover 域**（用户段 / 助手段）。助手正文没有气泡、卡片背景、头像与名称，占满阅读列 |
| `MessageRowView` | 单条消息行：通过注入的渲染器分发到具体视图；`verbosity` 由上层计算并显式传入，再经 `MessageRendererItem.render` 闭包转发 |
| `ChatGPTBackToBottomButton` | 「回到底部」按钮：32×32、底部偏移 16、水平居中；只在用户脱离跟随且列表确有内容时出现 |
| `ChatGPTConversationLayout` | 响应式内容列宽布局 |
| `MessageLoadingView` | 首屏遮罩，只在首屏定位完成前显示 |
| `ScrollViewBottomTracker` | 观察底层 `NSScrollView` 的滚动位置判断「是否停在底部」，替代 `GeometryReader` + `PreferenceKey` 方案 |
| `ChatGPTAccessibilityIdentifiers` | 无障碍标识符清单——UI 测试的**唯一**定位锚点，与视觉规格一样视为契约 |

### 服务层

| 类型 | 说明 |
|------|------|
| `ChatGPTListViewModel` | V5 视图模型：分页数据、行合并、轮次投影、渲染器分发；带**异步身份保护**（每个 `await` 之后比较 `activationSequence` 与 `conversationID`，不匹配直接返回） |
| `MessageListPaginationService` | 分页服务：首屏加载、向上翻页、尾部刷新、窗口回收；取数前剔除独立的 `.tool` 结果行 |
| `MessageListRowBuilder` | 行合并规则：**纯数据库驱动**，只输入真实落库消息；无条件剔除独立 `.tool` 行，并把连续多条「只含工具调用的助手消息」合并成一条合成消息（`tool-step-group` / `turn-activity`） |
| `ChatGPTTurnProjector` / `ChatGPTTurnProjectionStore` | 轮次投影器与投影缓存。投影身份必须**确定性**（禁止随机 UUID）；缓存保证只有历史变化才做 O(n) 重建，流式 / 活动行更新只重做 live tail |
| `ChatGPTTurn` / `ChatGPTTurnRow` / `ChatGPTTurnProjection` | 轮次投影结果（纯值类型，只做 UI 投影，**不写回** `Message` / SwiftData） |
| `ChatGPTScrollAnchor` | 滚动所有权 reducer：底部容差固定 48pt；`following` 表示**用户滚动权**而非瞬时几何快照；只有真实用户滚动输入能改变 `following` |
| `ChatGPTScrollSourceClassifier` | 滚动来源分类器（纯逻辑，无 AppKit 依赖）：显式 programmatic > 真实用户输入 > layout；程序化作用域用**嵌套计数**标记 |
| `ChatGPTScrollAnchorBox` | `ChatGPTScrollAnchor` 的 `ObservableObject` 外壳；reducer 本身是纯值类型，不实现 `ObservableObject` |
| `MessageListScrollCoordinator` | 滚动协调器：底部滚动、流式跟随滚到底（无动画）、prepend 后的 post-layout 锚点回钉 |
| `MessageListScrollingTarget` | 滚动协调器所需的最小滚动目标协议，使滚动策略可脱离 SwiftUI 运行时单测 |
| `MessageListRuntime` | 列表运行时状态容器（`atBottomBox`、底部滚动控制器、滚动协调器），必须是 `@StateObject` |
| `ChatGPTMotion` | 动效开关：Reduced Motion 下关闭 shimmer、淡入与位移动画；判定逻辑是纯函数 |
| `MessageListChatGPTUITestingSupport` | UI 测试夹具（`#if DEBUG`）：植入 5 个固定会话（Visual / Reasoning / Tool / Scroll / Error Target），内容与时间戳完全确定 |

### 能力要点

- **不抢阅读位置**：用户向上滚动后立即脱离跟随；流式 delta、异步测高、reasoning / tool 折叠、窗口 resize
  都**不得**把用户拉回底部；用户回到底部 48pt 内或点击「回到底部」后恢复跟随。
  滚动所有权由 `ChatGPTScrollAnchor` reducer 独占决定。
- **反馈环切断**：`ScrollViewBottomTracker` 把「是否在底部」的判定从 SwiftUI 布局 / 偏好系统里完全剥离，
  改由 `NSClipView.boundsDidChangeNotification` 驱动；`atBottomBox` 刻意不实现 `ObservableObject`。
- **仍然用 SwiftUI `List`**：`LazyVStack` 在富文本长列表下会触发 AttributeGraph 活锁（主线程 100% CPU），
  普通 `VStack` 会 eager materialize 全部行；macOS 上 `List` 底层是 `NSTableView`，有真正的 cell 复用。
  禁止改成 `ScrollView + LazyVStack` 或 eager `VStack`。
- **V5 是唯一开启真实流式的档位**（ADR-4）：流式尾行让助手回复逐字显现，并逐帧合并更新；
  其它档位的默认 `false` 保持不变。
- **工具信息不重复展示**：独立 `.tool` 结果行从不入 UI；工具信息通过助手消息内联的 toolCalls 呈现，
  连续 tool-only 助手消息合并为一条合成消息。

### 目录结构

```
Sources/PluginMessageListChatGPT/
├── PluginMessageListChatGPTPlugin.swift  # 插件入口（Provider 装配 / 槽位注册 / 观察者）
├── MessageListChatGPTUITestingSupport.swift # DEBUG 下的 UI 测试夹具
├── Models/ChatGPTTurn.swift              # 轮次投影结果模型
├── Services/
│   ├── MessageListPaginationService.swift # 分页服务
│   ├── MessageListRowBuilder.swift        # 行合并规则
│   ├── ChatGPTTurnProjector.swift         # 轮次投影器
│   ├── ChatGPTTurnProjectionStore.swift   # 轮次投影缓存
│   ├── ChatGPTScrollAnchor.swift          # 滚动所有权 reducer
│   ├── ChatGPTScrollAnchorBox.swift       # reducer 的 ObservableObject 外壳
│   ├── ChatGPTScrollSourceClassifier.swift # 滚动来源分类器
│   ├── MessageListScrollCoordinator.swift  # 滚动协调器
│   ├── MessageListScrollingTarget.swift   # 最小滚动目标协议与生产实现
│   ├── ChatGPTMotion.swift                # 动效开关
│   └── PluginLocalization.swift           # 本地化
├── ViewModels/ChatGPTListViewModel.swift  # V5 视图模型
└── Views/
    ├── ChatGPTListView.swift
    ├── ChatGPTTurnView.swift
    ├── MessageRowView.swift
    ├── ChatGPTBackToBottomButton.swift
    ├── ChatGPTConversationLayout.swift
    ├── ChatGPTAccessibilityIdentifiers.swift
    ├── MessageListRuntime.swift
    ├── ScrollViewBottomTracker.swift
    └── Guide/MessageLoadingView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKitMessageList` → `KitMessageList` | 消息列表共享底座与 `VerbosityObservationBox`（`exclusiveGroup: "message-list"` 槽位注册） |
| `LumiProviders` → `ProviderChatSection` / `ProviderConversation` | 聊天区与对话管理（`ConversationManaging`） |
| `LumiProviderConversationState` → `ProviderConversationState` | 会话状态观察 |
| `LumiProviderMessage` → `ProviderMessage` | 消息读写与消息变更观察 |
| `LumiProviderMessageRendering` → `ProviderMessageRendering` | 消息渲染能力（`MessageRenderingProviding`） |
| `LumiProviderMessageStreaming` → `ProviderMessageStreaming` | 流式消息观察 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginMessageListChatGPT"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginMessageListChatGPT"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginMessageListChatGPT

// 注册插件：由 FactoryLumi 统一装配并参与 message-list 槽位仲裁
let plugin = PluginMessageListChatGPTPlugin()
kernel.registerPlugin(plugin)

// 插件 ID 与档位对应关系：
//   plugin.id == "com.coffic.lumi.plugin.message-list.chatgpt"
//   ResponseVerbosity.chatGPT 的持久化值为 "v5"
//   两者通过 exclusiveGroup == "message-list" 参与互斥槽位
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖轮次投影与投影缓存、滚动锚点与来源分类器、分页与 prepend 锚点回钉、首屏定位门控、
流式行为、档位观察、无障碍标识符、底部发现与 UI 测试夹具等行为。
