# PluginToolActivity

**工具活动插件**：在 Chat 工具栏展示当前会话的工具调用活动——排队、运行中、等待授权、已完成、失败等状态与耗时。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginToolActivity`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginToolActivity` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginToolActivity`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `ToolActivityPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.tool-activity`，`order = 87`，分类 `.chat`，阶段 `.stable`，策略 `.enabledByDefault` |
| `ToolActivityViewModel` | 工具活动视图模型：订阅工具作业事件、维护作业列表与失败标记、推进耗时计时 |
| `ToolActivityToolbarView` | 工具栏按钮与弹出面板，展示作业状态、输出与耗时 |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| Chat 工具栏条目 `com.coffic.lumi.plugin.tool-activity.toolbar` | `ChatSectionProviding` | `placement: .toolbarTrailing`，`order = 87` |

### 行为要点

- **只读视图层**：工具执行与持久化由 `PluginToolManager` 负责，本插件只订阅 `ToolManagerProviding` 的公开快照与事件，不做任何工具调用。
- **会话跟随**：订阅 `selectedConversationObserver`，切换会话时重读该会话的作业列表，并清掉不属于当前会话的错误标记。
- **失败态区分**：`.completed` 只表示执行过程没抛异常；工具返回结构化失败结果（`ToolCallResult.isError == true`）时单独记录失败态。
- **耗时刷新**：存在运行中作业时启动每秒定时器推进「当前时间」，静默期耗时也能持续增长；全部进入终态后定时器立即停止。
- **高频事件优化**：以 `id → 下标` 索引表 O(1) 命中既有作业，就地更新；仅在创建时间变化时才重排并重建索引（#1260）。
- **可停用**：`onDisable` 复用 `onShutdown` 移除工具栏按钮并停止观察器，避免界面残留已停用插件的入口。

### 目录结构

```
Modules/PluginToolActivity/Sources/PluginToolActivity/
├── ToolActivityPlugin.swift      # 插件入口
├── ToolActivityViewModel.swift   # 作业列表与状态维护
├── ToolActivityToolbarView.swift # 工具栏按钮与面板
└── PluginLocalization.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`：作业快照、事件、显示名 |
| `LumiProviders` → `ProviderChatSection` / `ProviderConversation` | 工具栏条目、当前会话 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核契约、UI 组件、本地化、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginToolActivity", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import ProviderToolManager

// 插件把工具活动入口挂到 Chat 工具栏
guard let tools = kernel.resolveProvider((any ToolManagerProviding).self) else { return }
let jobs = tools.jobs(forConversationID: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
