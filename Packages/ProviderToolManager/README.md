# ProviderToolManager

Agent 工具注册与执行的契约包：定义工具表、授权判定、批量执行策略与可观察的工具 Job 模型。

## Package

- Product: `ProviderToolManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

插件通过 `SuperAgentTool` 贡献工具，AgentLoop 负责发起调用、判定授权、拿回结果。本包把这套机制的协议、执行策略与运行快照定义出来，包含工具 Job（长时间运行工具的独立执行状态）与调用记录存储。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ToolManagerProviding` | 工具管理能力：注册表、查找、风险评估、授权决策、执行 / 批量执行、Job 查询与取消、调用记录查询 |
| `ToolJobObserverHandle` | 工具 Job 生命周期观察者句柄协议 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ToolManagerEvent` | 事件枚举：`toolsChanged`、`started`、`authorizationRequired`、`completed`、`authorizedCompleted`、`batchCompleted` |
| `ToolManagerObserverHandle` | 工具执行观察者句柄协议 |
| `ToolExecutionPolicy` | 执行策略：`blockAll`（Chat 模式）、`autoExecute`（Autonomous 模式）、`requireApprovalForHighRisk`（Build 模式） |
| `BatchToolResult` | 批量执行中单个调用的结果：`executed` / `blocked` / `needsUserResponse` |
| `ToolAuthorizationDecision` | 授权决策：`blocked(reason:)` / `autoApproved` / `requiresUserApproval` |
| `ToolJob` | 工具调用的可观察运行快照：状态、时间戳、最新输出、进度、输出字节数、退出码、错误信息 |
| `ToolJobStatus` | Job 状态：`queued`、`running`、`waitingForUser`、`cancelling` 及四个终态；`canTransition(to:)` 校验状态迁移 |
| `ToolJobEvent` | Job 事件：`restored`、`created`、`started`、`output`、`progress`、`waitingForUser`、`completed`、`failed`、`cancelled`、`timedOut` |
| `ToolJobProgress` | 进度快照：消息、已完成数 / 总数、比例 |
| `ToolOutputStream` | 输出流：`stdout` / `stderr` |
| `ToolCallRecord` | 一次工具调用的**持久化历史日志**（纯数据副本，与 SwiftData 模型隔离） |
| `ToolJobRecord` | 可恢复 Job 的**运行状态快照**（执行期间与终态都需保留） |
| `ToolCallRecordStore` / `ToolJobRecordStore` | 两个 actor 存储：调用记录与 Job 记录 |
| `ToolArgumentCoding` | 工具参数的 JSON 编解码 |
| `DefaultToolManagerProviding` | 默认实现：内存工具表 + 执行 + 记录存储 |

### 行为要点

- `authorizationDecision(for:conversationID:)` 是授权判断的**唯一入口**；UI 不应自行推断自动化级别或风险。工具或参数无法解析时按高风险处理。
- `executeBatch(_:policy:conversationID:turnID:)` 返回与输入等长、位置一一对应的结果数组。
- `ToolJob.id` 是宿主内部执行 ID，与模型协议中的 `toolCall.id` 分开，避免模型跨回合复用同一 ID 时命中旧 Job。
- `ToolJobStatus.canTransition(to:)` 拒绝从终态再迁移，同状态重复事件视为合法。
- `toolCalls(forTurnIDs:)` 提供批量查询，默认实现退化为逐 turn 查询（N+1 IO），真实实现应覆写。
- `ToolCallRecordStore` 与 `ToolJobRecordStore` 是 actor，磁盘 IO 不阻塞主线程。

### 目录结构

```
Sources/ProviderToolManager/
├── ToolManagerProviding.swift      # 主协议与默认实现
├── ToolManagerObservation.swift    # 事件与观察句柄
├── ToolExecutionPolicy.swift        # 执行策略与批量结果
├── ToolAuthorizationDecision.swift  # 授权决策
├── ToolJob.swift                   # Job 快照与状态机
├── ToolJobEvent.swift              # Job 事件、进度与输出流
├── ToolJobObserver.swift           # Job 观察句柄
├── ToolCallRecord.swift            # 调用记录模型
├── ToolCallRecordModel.swift       # 调用记录查询模型
├── ToolCallRecordStore.swift       # 调用记录 actor 存储
├── ToolJobRecord.swift             # Job 记录模型
├── ToolJobRecordModel.swift        # Job 记录查询模型
├── ToolJobRecordStore.swift        # Job 记录 actor 存储
├── ToolArgumentCoding.swift        # 参数编解码
├── DefaultToolManagerProviding.swift # 默认实现
└── DefaultToolManagerObserverHandle.swift
```

## 依赖与集成

- `KitAgentTool` → `SuperAgentTool`、`ToolCall`、`ToolCallResult`、`CommandRiskLevel` 等工具基础类型。

```swift
dependencies: [
    .package(path: "../ProviderToolManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderToolManager"]),
]
```

### 使用示例

```swift
import ProviderToolManager

// 通过内核解析 Provider
guard let toolManager = kernel.resolveProvider((any ToolManagerProviding).self) else {
    return
}

// 插件注册自己的工具
toolManager.add(myTool, pluginID: "my-plugin")

// 判定授权并执行
let toolCall = ToolCall(id: "call_1", name: "write_file", arguments: #"{"path":"a.txt"}"#)
switch toolManager.authorizationDecision(for: toolCall, conversationID: conversationID) {
case .autoApproved:
    let result = await toolManager.execute(toolCall, conversationID: conversationID, turnID: turnID)
    print(result.content)
case .requiresUserApproval:
    print("需要用户授权")
case .blocked(let reason):
    print("已阻止：\(reason)")
}

// 订阅执行事件
let handle = toolManager.addToolManagerObserver { event in
    if case .completed(_, _, let call, let result) = event {
        print("\(call.name) 完成，错误：\(result.isError)")
    }
}
defer { handle.cancel() }
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderToolManager.git
cd LumiProviderToolManager && swift test
```
