# ProviderAgentLoop

Agent 回合（turn）管理能力的契约包：定义一次「模型 → 工具 → 模型」循环的生命周期、状态机与挂起 / 恢复机制。

## Package

- Product: `ProviderAgentLoop`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

Agent 回合是 Lumi 对话的主执行单元：流式调用 LLM、解析工具调用、执行工具、遇授权或提问时挂起、用户作答后恢复，直到终态。本包把这套行为的协议与数据结构定义出来，具体实现由宿主装配（`DefaultAgentLoopProvider`）。

### 核心协议

| 协议 | 说明 |
|------|------|
| `AgentLoopProviding` | 回合管理能力：`runTurn(in:)`、`resumeTurn(in:request:)`、`cancelTurn(in:)`、`retryTurn(in:after:)`、状态 / 挂起 / 失败查询、观察者注册 |
| `AgentLoopObserverHandle` | 回合观察者句柄协议 |
| `AgentLoopRetryLifecycleProviding` | 自动重试的生命周期查询与订阅（由重试插件实现） |

### 主要类型

| 类型 | 说明 |
|------|------|
| `AgentLoopState` | 回合状态：`idle`、`running`、`suspended`、`completed`、`failed`、`cancelled` |
| `AgentLoopOutcome` | 回合结果：`completed` / `failed(String)` / `cancelled` / `suspended(String)`；`isTerminal` 判定是否为终态 |
| `AgentLoopEvent` | 回合事件：`started`、`toolCallsReceived`、`llmResponseReceived`、`suspended`、`resumed`、`completed`、`failed`、`cancelled` |
| `AgentLoopSuspension` | 挂起点：挂起 ID、会话 / 工具调用 ID、`kind` 与 JSON `payload`；`isAskUserSuspension` 与 `isAuthorizationSuspension` 区分提问与授权 |
| `AgentTurnResumeRequest` | 恢复请求：挂起 ID + 用户答案 |
| `AgentLoopFailure` | 结构化失败快照：`kind`（网络 / 超时 / 限流 / 服务端 / 鉴权 / 上下文超限等）、消息、供应商 / 模型、HTTP 状态码、`retryAfterSeconds`；`isRetryable` 判定是否适合自动重试 |
| `AgentLoopError` | 错误集：`invalidResumeRequest`、`invalidRetryRequest`、`unsupportedStreaming` |
| `AgentLoopRetryLifecycleEvent` | 重试事件：`scheduled`、`gaveUp` |
| `SubagentToolPolicy` | 子代理委托的共享契约：委托工具名 `run_subagent` 与 `childTools(from:)` 过滤规则 |
| `DefaultAgentLoopProvider` | 默认实现：回合循环、并发保护、挂起 / 恢复、失败归类 |

### 行为要点

- `AgentLoopOutcome.suspended` **不是终态**：回合还活着，只是停在等用户回答或等工具授权处，恢复后会继续跑；只有终态才允许排空待发队列。
- `AgentLoopEvent.toolCallsReceived` 表示一个 LLM step 结束，不表示整个回合完成。
- 工具授权挂起（`kind == "permission"` 等）与 `ask_user` 提问语义相反：授权必须继续排队，提问可以被用户新消息跳过。
- `AgentLoopFailure.isRetryable` 为真的类型包括网络、超时、限流、服务端、流不完整、解码失败与空响应；鉴权、配置、上下文超限不重试。
- `AgentLoopFailure.from(error:providerID:modelName:)` 把供应商错误统一归类，消费方不需要做文本匹配。
- `retryTurn(in:after:)` 用 `failedTurnID` 校验回合身份，避免延迟重试覆盖用户发起的新回合。

### 目录结构

```
Sources/ProviderAgentLoop/
├── AgentLoopProviding.swift          # 协议与默认扩展
├── AgentLoopState.swift              # 回合状态枚举
├── AgentLoopOutcome.swift            # 回合结果与 isTerminal
├── AgentLoopObservation.swift        # 回合事件与观察句柄
├── AgentLoopSuspension.swift         # 挂起点模型与分类判定
├── AgentTurnResumeRequest.swift      # 恢复请求
├── AgentLoopFailure.swift            # 结构化失败与错误归类
├── AgentLoopRetryLifecycle.swift     # 自动重试生命周期契约
├── SubagentToolPolicy.swift          # 子代理工具表过滤规则
├── DefaultAgentLoopProvider.swift    # 默认实现
└── DefaultAgentLoopObserverHandle.swift
```

## 依赖与集成

- `KitAgentTool` → 工具授权与交互类型（`ToolSuspensionKind` 等）。
- `KitLLM` → `LLMRequest` / `LLMResponse` 与供应商错误类型。
- `LumiProviders` → `ProviderConversation`。
- `ProviderMessage` → 消息与工具调用模型。
- `ProviderMessageStreaming` → 流式输出存储。
- `ProviderLLMManager` → 模型选择与请求发送。
- `ProviderToolManager` → 工具注册与执行。
- `ProviderLifecycleHooks` → 回合各阶段触发生命周期钩子。

```swift
dependencies: [
    .package(path: "../ProviderAgentLoop"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderAgentLoop"]),
]
```

### 使用示例

```swift
import ProviderAgentLoop

// 通过内核解析 Provider
guard let agentLoop = kernel.resolveProvider((any AgentLoopProviding).self) else {
    return
}

// 订阅回合事件
let handle = agentLoop.addAgentLoopObserver { event in
    switch event {
    case .toolCallsReceived(_, _, _, let calls):
        print("收到 \(calls.count) 个工具调用")
    case .suspended(_, _, let suspension):
        print("回合挂起：\(suspension.kind)")
    case .completed:
        print("回合完成")
    default:
        break
    }
}
defer { handle.cancel() }

// 启动一个回合
let outcome = try await agentLoop.runTurn(in: conversationID)
if case .suspended = outcome, let suspension = agentLoop.suspension(for: conversationID) {
    // 用户作答后恢复
    _ = try await agentLoop.resumeTurn(
        in: conversationID,
        request: AgentTurnResumeRequest(suspensionID: suspension.suspensionID, answer: "允许")
    )
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderAgentLoop.git
cd LumiProviderAgentLoop && swift test
```
