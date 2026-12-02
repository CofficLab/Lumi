# PluginChatPanel

Lumi 插件：把「聊天」装配成应用默认工作台，并负责 Chat 激活期间的 Rail 标签、宽度与可见性管理。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginChatPanel`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

聊天面板插件（插件 ID `com.coffic.lumi.plugin.chat-panel`，`order = 1`，`policy = .alwaysOn`）。
它是应用最外层的工作台开关：点击活动栏的「Chat」图标即进入聊天工作台，
离开时恢复内容视图与完整工具栏。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ChatPanelPlugin` | 插件入口：注册活动栏条目、切换 Chat / Rail 可见性、管理宽度 profile 与持久化 |
| `ChatPanelRailObserver` | 监听 Rail 事件：保存当前标签、结构变化时触发恢复 |
| `FileRailActiveTabStore` | Rail 当前标签的二进制 plist 持久化（key `activeTabID`） |

### 目录结构

```text
Sources/PluginChatPanel/
├── ChatPanelPlugin.swift              # 插件入口与活动栏条目
├── Observers/
│   └── ChatPanelRailObserver.swift    # Rail 标签持久化观察者
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **默认工作台**：启动即 `activityBar.activateItem(id:)`，Chat 可见、Rail 可见、
  内容区头部隐藏，宽度 profile 激活为 `.standard`。
- **工作台切换**：Chat 激活时，工具栏可见类别收窄为 `[.global, .chat, .project]`，
  Rail 可见类别收窄为 `[.chat, .fileTree]`；失活时恢复全部类别并隐藏内容区。
- **宽度 profile**：Chat 与 Rail 各自有 `activateWidthProfile` / `deactivateWidthProfile`，
  宽度落在插件数据目录下的 `chat-section-width.plist` 与 `rail-view-width.plist`。
- **Rail 标签记忆**：`FileRailActiveTabStore` 保存 `activeTabID`；
  `ChatPanelRailObserver` 在 `activeTabChanged` 时写盘，在 `tabsChanged` / `didAppear` 时触发恢复。
- **恢复顺序（有严格约束）**：必须**先**恢复保存的标签，**再**收窄可见类别。
  `setVisibleCategories` 内部会同步调用 `reconcileActiveTab()`，把不可见的旧标签回退到
  `visibleTabs[0]` 并立即发出 `activeTabChanged`；若顺序颠倒，偏好里存下的就是被覆盖的临时回退项，
  用户选择永久丢失。
- **Rail 可见性守卫**：宿主在插件启动后按 `hasVisibleTabs` 初始化 Rail 可见性，
  插件通过 `RootViewProviding` 的观察器在 Rail 被隐藏时重新拉起，保证 Chat 拥有工作台时 Rail 始终可用。

## 依赖与集成

只依赖 `LumiProviders` / `LumiKernel` / `LumiLocalization` / `LumiLogging`，不依赖任何其他插件包：

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderActivityBar`（活动栏条目）、`ProviderToolbar`、`ProviderChatSection`、`ProviderRootView`、`ProviderRailView`、`ProviderStorage` |
| `LumiKernel` | `SuperPlugin` / `PluginMetadata` / Kernel 容器 |
| `LumiLocalization` / `LumiLogging` | 本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginChatPanel"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginChatPanel"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ChatPanelPlugin()`。

### 使用示例

```swift
import PluginChatPanel

// 宿主装配插件：注册活动栏「Chat」条目并激活默认工作台
try kernel.registerPlugin(ChatPanelPlugin())

// 活动栏回调里由插件自己完成切换：
// chat.setVisible(isChatActive)
// chat.setContextActive(isChatActive)
// chat.setActiveContext(isChatActive ? .defaultChat : nil)
// railView?.setVisibleCategories(isChatActive ? [.chat, .fileTree] : Set(RailViewCategory.allCases))
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：活动栏条目注册 / 移除、工作台切换时的可见性收窄与恢复、
Rail 当前标签的持久化与恢复顺序。
