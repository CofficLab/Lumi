# PluginAskUser

Lumi 插件：注册 `ask_user` 工具，让 LLM 在回合中途向用户提问并等待回答。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginAskUser`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

「让 AI 反问用户」的交互能力。LLM 调用 `ask_user` 工具后，工具返回一个
「等待用户响应」的结果，AgentLoop 据此创建 suspension 并**暂停回合**；
用户在聊天区底部作答后，回合被恢复，答案作为 tool result 回传给 LLM。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `AskUserPlugin` | 插件入口：注册 `AskUserTool`、注册聊天区底部的问题卡片 |
| `AskUserTool` | `SuperAgentTool` 实现，工具名 `ask_user`，`executionCapability = .interactive` |
| `AskUserOption` | 单个候选项：`label` / `description` / `badge`（`badge` 仅用于展示） |
| `AskUserPendingResponse` | 挂起载荷：`toolCallId` / `question` / `options` / `mode` / `conversationId` / `verbosity` |
| `AskUserChatViewModel` | 维护当前待回答交互（`interaction`）与选中会话 |
| `AskUserPendingInteraction` | 交互数据 + `viewIdentity`（会话 ID + tool call ID 组合） |
| `AskUserChatSectionView` | 聊天区底部的提问卡片视图 |
| `AskUserPendingView` | 提问视图的具体渲染实现 |
| `AskUserBridge` | UI ↔ AgentLoop 的恢复桥：把答案交给 `MessageSendingProviding.resumeTurn` |

### 目录结构

```text
Sources/PluginAskUser/
├── AskUserPlugin.swift        # 插件入口：工具注册 + ChatSection 注册
├── AskUserTool.swift          # ask_user 工具 + AskUserOption / AskUserPendingResponse
├── AskUserChatSection.swift   # 待回答交互模型、ViewModel 与聊天区视图
├── AskUserPendingView.swift   # 提问卡片视图
├── AskUserBridge.swift        # resumeTurn 桥接
└── Support/
    └── PluginLocalization.swift
```

### 能力要点

- **三种交互模式**：`mode` 是**必填**参数，LLM 必须先声明意图：
  - `yes_no`：是非题，固定渲染「是 / 否」两个选项，不接受 `options`；
  - `choice`：固定选项集，必须传非空 `options`，且标签必须互异
    （重复标签会让 ACP 用标签构造字典时崩溃）；
  - `free_text`：开放式问题，不接受 `options`，用户自由输入。
- **挂起语义**：工具覆写 `executeResult`，返回
  `ToolCallResult(awaitingUserResponse: true, interactionState: .waiting)`，
  由 AgentLoop 识别并创建 kind 为 `userInput` 的 suspension。
- **恢复路径**：`AskUserBridge.resume` 组装 `AgentTurnResumeRequest(suspensionID: "userInput:<toolCallID>")`，
  交给 `MessageSendingProviding.resumeTurn(in:request:)`。
- **视图身份**：`AskUserPendingInteraction.viewIdentity` 组合 `conversationID` 与
  `toolCallID`。只用 `toolCallID` 会让跨会话切换时 SwiftUI 复用旧视图的
  `@State`（草稿甚至「已回答」状态被错误继承）。
- **UI 位置**：提问卡片注册在 `ChatSectionItem.placement == .bottomFixed`、`order = 90`，
  即消息列表与输入框之间，不嵌入消息列表。

## 依赖与集成

只依赖 Provider / Kit 契约包，不依赖任何其他插件包：

| 依赖 | 用途 |
| --- | --- |
| `LumiKitAgentTool` | `KitAgentTool`：`SuperAgentTool` 协议与工具参数类型 |
| `LumiProviders` | `ProviderConversation`、`ProviderChatSection` |
| `LumiProviderMessage` | `ProviderMessage` |
| `LumiProviderAgentLoop` | `ProviderAgentLoop`：suspension 事件与回合状态 |
| `LumiProviderMessageSender` | `ProviderMessageSender`：恢复回合 |
| `LumiProviderToolManager` | `ProviderToolManager`：注册 / 注销工具 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginAskUser"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginAskUser"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `AskUserPlugin()`。

### 使用示例

```swift
import PluginAskUser

// 宿主装配插件（内部会向 ToolManager 注册 ask_user）
try kernel.registerPlugin(AskUserPlugin())

// 工具调用示例（LLM 侧参数）
// ask_user(question: "继续构建吗？", mode: "yes_no")
// ask_user(question: "选哪种构建？", mode: "choice",
//          options: [["label": "Debug"], ["label": "Release"]])

// 用户作答后，插件内部通过恢复桥继续回合：
// messageSender.resumeTurn(in: conversationID,
//                          request: AgentTurnResumeRequest(
//                              suspensionID: "userInput:<toolCallID>",
//                              answer: answer))
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：工具参数解析（mode / options 校验与去重）、交互生命周期（挂起 → 作答 → 恢复）、
视图身份（跨会话切换不复用旧状态）与插件的注册 / 卸载流程。
