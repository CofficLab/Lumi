# ProviderConversationState

会话状态投影的契约包：把 Agent 回合、工具执行、授权等待等瞬时状态收敛成一份可被会话列表 / 输入区读取的快照。

## Package

- Product: `ProviderConversationState`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包只描述「一个会话当前处于什么状态」，不负责产生这些状态。真正的来源是 `ProviderAgentLoop` 的回合状态，本包在其上叠加工具阶段、授权状态、瞬时活动与 Job 汇总，供 UI 轻量读取。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ConversationStateProviding` | 会话状态查询与订阅：`state(for:)`、`states`、`addConversationStateObserver(_:)` |
| `ConversationStateObserverHandle` | 观察者句柄协议，调用 `cancel()` 取消订阅 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ConversationStateSnapshot` | 单个会话的状态快照：会话 ID、回合 ID、Agent 状态、工具状态、授权状态、瞬时活动、Job 汇总、最后一次错误 |
| `ConversationStateEvent` | 事件枚举：`updated(UUID)` / `removed(UUID)` |
| `ConversationToolState` | 工具阶段：`idle`、`executing`、`suspended`、`completed` |
| `ConversationAuthorizationState` | 授权状态：`none` / `required` |
| `ConversationActivity` | 瞬时活动：`sending`、`thinking`、`executingTool`、`waitingForUser` |
| `ConversationJobActivity` | 当前回合的 Tool Job 轻量汇总（数量、运行中数量、最近一条描述与时间） |
| `NoopConversationStateObserverHandle` | 空实现句柄 |

### 行为要点

- `isSending` 只表示「正在产出」（`agentLoopState == .running`）。
- `canStop` 表示「还有没干完的活」：运行中或挂起（等工具授权、等 `ask_user` 回答）都为真。输入区的发送 / 停止按钮互斥由 `canStop` 决定。
- 协议为 `addConversationStateObserver(_:)` 提供了默认空实现，自定义实现无需强制实现订阅能力。

### 目录结构

```
Sources/ProviderConversationState/
├── ConversationStateProviding.swift       # 快照、事件、协议
└── NoopConversationStateObserverHandle.swift  # 空实现句柄
```

## 依赖与集成

- `ProviderAgentLoop` → 复用 `AgentLoopState` 作为快照中的回合状态来源。

```swift
dependencies: [
    .package(path: "../ProviderConversationState"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderConversationState"]),
]
```

### 使用示例

```swift
import ProviderConversationState

// 通过内核解析 Provider
guard let state = kernel.resolveProvider((any ConversationStateProviding).self) else {
    return
}

// 读取某个会话的当前状态
let snapshot = state.state(for: conversationID)
if snapshot.canStop {
    print("回合未结束：\(snapshot.agentLoopState.rawValue)")
}

// 订阅状态变化
let handle = state.addConversationStateObserver { event in
    guard case .updated(let id) = event else { return }
    print("会话 \(id) 状态更新")
}
defer { handle.cancel() }
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderConversationState.git
cd LumiProviderConversationState && swift test
```
