# ProviderLifecycleHooks

Agent 回合生命周期钩子的契约包：定义插件可以挂载的时刻、上下文模型与可取消的注册句柄。

## Package

- Product: `ProviderLifecycleHooks`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

插件需要在「LLM 请求发出前」「回合开始」「工具执行前」等时刻插入自己的逻辑。本包把这些时刻定义成契约：插件在 `onBoot` 里注册钩子，宿主在 AgentLoop / LLM 调用链上触发对应钩子。

### 核心协议

| 协议 | 说明 |
|------|------|
| `LifecycleHooksProviding` | 钩子管理器协议：注册（`addWillSendToLLMHook` 等）与触发（`runWillSendToLLM` / `notify*`）两侧 |
| `LifecycleHookHandle` | 可取消的注册句柄，调用 `cancel()` 注销 |

### 钩子点与上下文

| 钩子点 | 上下文类型 | 说明 |
|--------|------------|------|
| `willSendToLLM` | `WillSendToLLMContext` | **可变**钩子：可改写 `messages`（如注入 system 指令） |
| `didReceiveLLMResponse` | `DidReceiveLLMResponseContext` | 只读通知：响应 + 请求消息快照 |
| `turnStarted` / `turnFinished` | `TurnLifecycleContext` | 回合开始 / 结束（`endReason` 仅结束时有效） |
| `willExecuteTool` / `didExecuteTool` | `ToolExecutionContext` | 工具执行前后（`result` / `isError` 仅执行后有效） |

### 主要类型

| 类型 | 说明 |
|------|------|
| `LifecycleHookPoint` | 钩子点枚举（每个 case 关联一个上下文值） |
| `WillSendToLLMContext` | 消息历史、会话 ID、注入内容可用的 token 预算 `injectedContentTokenBudget` |
| `DidReceiveLLMResponseContext` | `LLMResponse`、请求消息快照、会话 ID |
| `TurnLifecycleContext` | 会话 ID、回合 ID、结束原因 |
| `TurnEndReason` | 回合结束原因：`completed`、`failed`、`cancelled`、`suspended` |
| `ToolExecutionContext` | 会话 / 回合 / 工具调用 ID、工具名、参数、结果与错误标记 |
| `WillSendToLLMHook` 等类型别名 | `@MainActor @Sendable` 的钩子闭包类型 |
| `DefaultLifecycleHooksProvider` | 默认实现：开箱即用的钩子注册与触发 |

### 行为要点

- `willSendToLLM` 的多个钩子**按注册顺序串行执行**，后一个拿到前一个的结果；调用方用返回的 `messages` 替换原始历史。
- 钩子注入的内容不参与压缩与兜底裁剪，因此必须把自己注入的部分控制在 `injectedContentTokenBudget` 之内。
- 协议为所有 `notify*` 与 `runWillSendToLLM` 提供了默认空实现，自定义实现可只实现需要的能力。

### 目录结构

```
Sources/ProviderLifecycleHooks/
├── LifecycleHooksProviding.swift      # 协议、上下文、闭包类型别名
└── DefaultLifecycleHooksProvider.swift # 默认实现
```

## 依赖与集成

- `KitLLM` → 提供 `LLMMessage` / `LLMResponse`。
- `ProviderMessage` → 消息历史与工具调用模型。

```swift
dependencies: [
    .package(path: "../ProviderLifecycleHooks"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderLifecycleHooks"]),
]
```

### 使用示例

```swift
import KitLLM
import ProviderLifecycleHooks

// 注册一个「发送前注入指令」的钩子
let handle = hooks.addWillSendToLLMHook { context in
    var context = context
    context.messages.append(
        LLMMessage(role: .system, content: "回答请使用简体中文。")
    )
    return context
}
defer { handle.cancel() }

// 宿主侧触发：串行跑完全部钩子并取回最终上下文
let updated = await hooks.runWillSendToLLM(
    WillSendToLLMContext(messages: history, conversationID: conversationID)
)
print("注入后消息数：\(updated.messages.count)")
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderLifecycleHooks.git
cd LumiProviderLifecycleHooks && swift test
```
