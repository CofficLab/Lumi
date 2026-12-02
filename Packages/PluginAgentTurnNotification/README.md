# PluginAgentTurnNotification

在 Agent 回合结束时发送**系统通知**：回合完成、失败或被取消时推送横幅与声音；点击通知可把应用带到前台并直接选中对应会话。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAgentTurnNotification`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `AgentTurnNotificationPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.turn-notification`，`order = 99`，策略 `.alwaysOn` |
| `TurnFinishedNotificationHook` | 回合结束钩子：按结束原因生成通知文案并交给发送器（包内可见） |
| `TurnNotificationTapHandler` | `UNUserNotificationCenterDelegate`：处理通知点击、恢复会话、前台展示选项（包内可见） |
| `pluginLocalization` | 绑定本模块资源 bundle 的本地化服务 |

### 通知文案

`TurnFinishedNotificationHook.presentation(for:resolve:)` 是纯函数，按结束原因返回本地化后的标题与正文：

| 结束原因 | 标题 | 正文 |
|----------|------|------|
| `completed` | Task Completed | Agent turn finished |
| `failed` | Task Failed | Agent turn failed |
| `cancelled` | Task Cancelled | Agent turn cancelled |
| 其它 | Turn Finished | Agent turn finished |

### 行为要点

- **挂起不是终态**：`endReason == .suspended` 时不发通知。挂起只是回合停在等用户回答或等工具授权，宣告结束属于误报，且恢复后同一回合还会再发一次真正的终态通知（回归 #787）。
- **按需请求授权**：不在插件启动时请求系统通知授权，而是首次真正发送时才请求，授权通过才投递，避免启动即弹窗；确认过授权后不再重复弹窗（回归 #456）。
- **无 bundle 环境跳过**：`isNotificationDeliveryAvailable` 以「存在 bundle identifier」为判据。命令行工具、headless agent 等没有 bundle 的进程会跳过通知，避免 `UNUserNotificationCenter.current()` 抛 `NSInternalInconsistencyException` 直接终止进程。
- **前台也展示**：不实现 `willPresent` 时系统会静默抑制前台通知，应用在前台时「回合结束」完全不出现；本插件返回 `[.banner, .sound]`（回归 #457）。
- **点击回到会话**：通知的 `userInfo` 携带 `conversationId`，点击后把应用激活到前台（macOS）并调用 `ConversationManaging.selectConversation(id:)` 选中该会话；缺少或非法字段时只完成回调，不改变当前选中会话。
- **可注入替身**：`notifier` / `requestAuthorization` / `deliverNotification` / `activateApplication` / `installTapHandler` / `uninstallTapHandler` 都是可替换的闭包，测试可注入 no-op 绕过系统 API。
- **生命周期**：`onBoot` 注册 `turnFinished` 钩子并安装通知中心 delegate；`onShutdown` 卸载 delegate、置 `isActive = false`，此后不再发送通知。

### 目录结构

```
Sources/PluginAgentTurnNotification/
├── AgentTurnNotificationPlugin.swift  # 插件入口：注册 turnFinished 钩子、发送与投递通知
├── TurnNotificationTapHandler.swift   # 点击通知 → 激活应用 + 选中会话；前台展示选项
├── Hooks/TurnFinishedNotificationHook.swift  # 按结束原因生成文案并发送
└── Support/PluginLocalization.swift    # 插件作用域本地化
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | `LifecycleHooksProviding`，注册回合结束（`turnFinished`）钩子 |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，点击通知后选中会话 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | 回合生命周期相关契约 |
| `LumiLocalization` → `LumiLocalizationKit` | 通知文案本地化 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |
| `LumiKernel` → `KernelCore` | 内核容器、Provider 解析、插件生命周期 |

```swift
dependencies: [
    .package(path: "../PluginAgentTurnNotification"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAgentTurnNotification"]),
]
```

### 使用示例

```swift
import PluginAgentTurnNotification

// 注册插件（由 Factory* 统一装配）
let plugin = AgentTurnNotificationPlugin()
kernel.registerPlugin(plugin)

// 测试或特殊场景可替换通知发送入口
plugin.notifier = { title, body, conversationID in
    print("[\(title)] \(body) \(conversationID)")
}
```

通知内容由内核在回合结束时自动触发：钩子拿到 `TurnLifecycleContext`，
按 `endReason` 生成文案并携带 `conversationID` 投递。

## Testing

From this package directory:

```sh
swift test
```
