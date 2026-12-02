# PluginACP

ACP（Agent Client Protocol）客户端插件：把 Lumi 内核暴露为 ACP Agent，并通过 stdio 与外部编辑器通信。

协议契约与传输抽象定义在 `ProviderACP`；本包负责装配、桥接与设置引导，宿主装配根在 `FactoryLumiACP`。

## Package

- Product: `PluginACP`
- Platform: macOS 14+
- Swift tools: 6.0

## 提供什么

### 插件入口

`PluginACP` 是 `SuperPlugin`，作为插件注册进内核，复用内核的 Provider 装配与生命周期管理。

| 成员 | 说明 |
|------|------|
| `PluginACP.id` | `"acp"` |
| `PluginACP.order` | `250`，晚于 ConversationManager(7)、AgentLoop(8)、ToolManager，保证依赖的 Provider 已就绪 |
| `PluginACP.metadata` | `PluginMetadata(id: "acp", name: "ACP", …)` |
| `init(config:autoStartsServer:)` | `autoStartsServer` 默认 `false`：GUI 进程不得抢占 stdin（编辑器需要它） |
| `onBoot(kernel:)` | 注册设置页入口；仅当 `autoStartsServer == true` 时启动 stdio 服务 |
| `onShutdown(kernel:)` | 撤回设置页入口 |
| `startACPServer(transport:)` | 由 headless 入口（`lumi-acp`）显式调用，启动 stdio 服务 |
| `stopACPServer()` | 停止服务并撤回 fs 桥接工具，恢复内核自带文件工具 |
| `onEOF` | 输入 EOF 回调，宿主可据此退出进程 |
| `PluginACP.settingsEntryID` | `"com.coffic.lumi.plugin.acp.settings"` |
| `PluginACP.ACPPluginError` | `kernelNotBooted` / `missingProvider(_:)` 等装配错误 |

### 协议与传输

| 类型 | 说明 |
|------|------|
| `ACPConfig` | ACP Agent 身份配置（`agentName` / `agentTitle` / `agentVersion`），headless 进程无 App Bundle，由装配层显式注入 |
| `ACPProtocolHandler` | JSON-RPC 方法分发器：同步方法（`initialize` / `session/new`）直接返回；异步方法（`session/prompt`）交给 coordinator；通知（`session/cancel`）转发；权限回执转交 coordinator |
| `ACPStdioServer` | stdio 服务器：收帧 → 分发 → 回写；协议外诊断输出必须走 stderr，不得污染 stdout |
| `ACPClientRequester` | Agent → Client 出站请求收发器（`session/request_permission`、`fs/read_text_file`、`fs/write_text_file`）；每个请求分配自增 `id` 并挂起等待响应，响应 / 错误 / 超时 / 会话取消四条路径都恰好 resume 一次 |
| `ACPClientCapabilitiesStore` | Client 能力登记簿：`readTextFile` / `writeTextFile` 默认 `false`（未在 `initialize` 声明即视为不支持），能力是**连接级**的 |

### 会话与回合

| 类型 | 说明 |
|------|------|
| `ACPSessionManager` | ACP `sessionId`（`sess_<hex>`）↔ Lumi `conversationID`（UUID）双向映射，记录 `cwd` 作为文件系统操作边界 |
| `ACPSessionManager.SessionRecord` | 单个会话记录（会话 ID、对话 ID、工作目录、标题） |
| `ACPTurnCoordinator` | 回合协调器：把 `session/prompt` 驱动的 Lumi agent 回合映射为 `session/update` 通知流与最终响应 |
| `ACPStreamingBridge` | 流式文本 → `session/update(agent_message_chunk)` 增量桥，只发新增尾部片段 |
| `ACPSessionUpdateParams` | `session/update` 通知参数（`sessionId` + `update` 载荷） |
| `ACPSessionCreating` / `ACPTurnRunning` / `ACPMessageReading` / `ACPStreamObserving` | 窄协议：分别由 `ConversationManaging`、`AgentLoopProviding`、`MessageManaging`、`MessageStreamingProviding` 满足，便于注入 mock 测试 |

### 回合事件映射

| Lumi AgentLoop 事件 | ACP 输出 |
|----------------------|----------|
| `toolCallsReceived` | `session/update(tool_call)`，回合末补发 `tool_call_update` |
| `suspended`（工具授权） | `session/request_permission`（allow_once / reject_once），允许后补发 `tool_call_update(in_progress)` 并恢复回合 |
| `suspended`（AskUser 交互） | `session/request_permission`（yes_no / choice），或降级为文本提示 + 结束回合（free_text / 非 JSON payload） |
| `completed` / `failed` | 整段文本 `agent_message_chunk` + `end_turn` |
| `cancelled` | `cancelled` |

### 文件系统桥接

| 类型 | 说明 |
|------|------|
| `ACPFileClient` | 编辑器文件系统桥：读写到编辑器环境，获得未保存缓冲区语义与编辑器原生 diff；只接受绝对路径，且路径必须位于会话 `cwd` 内 |
| `ACPFileBridge` | 运行时句柄，把「会话解析 + 文件读写」收敛为几个 MainActor 方法，供工具在非主线程调用 |
| `ACPReadFileTool` | 覆盖内置 `read_file` 的工具（`ToolExecutionCapability.parallelReadOnly`，风险级别 low） |
| `ACPWriteFileTool` | 覆盖内置 `write_file` 的工具（`ToolExecutionCapability.serialSideEffect`，风险级别 medium） |
| `ACPFileClientError` | 文件桥错误（能力未声明、路径越界、读取失败等） |

### 视图

| 视图 | 说明 |
|------|------|
| `ACPSettingsView` | 设置页：引导用户把 Lumi 接入外部编辑器 |
| `ACPGuideIllustration` | 设置页内的 ACP 接入示意插图 |

### 能力要点

- **显式启动**：GUI 下插件只注册设置入口，不自动启动 stdio 服务，避免抢占编辑器需要的 stdin；
  headless 入口在 `makeKernel(additionalPlugins:)` 之后显式调用 `startACPServer(transport:)`。
- **能力协商**：Client 能力只在 `initialize` 中声明，因此 fs 桥接挂在 `onClientCapabilitiesUpdated` 回调上，
  幂等安装，重复 `initialize` 只装一次。
- **工具覆盖而非新增**：模型仍调用 `read_file` / `write_file`，但读写改走编辑器环境，
  未保存缓冲区与 diff 视图天然正确。
- **重试生命周期共享**：协调器接入 `AgentLoopRetryLifecycleProviding`，避免自动重试仍在进行时提前返回 refusal。
- **本地化**：权限选项等文案会直接出现在外部编辑器 UI 中，走 `ACPLocalization` 跟随系统语言，不硬编码中文。

### 目录结构

```
Sources/PluginACP/
├── PluginACP.swift              # 插件入口（装配层）与内核 Provider 适配器
├── ACPConfig.swift              # Agent 身份与行为配置
├── ACPProtocolHandler.swift     # JSON-RPC 方法分发
├── ACPStdioServer.swift         # stdio 传输与帧处理
├── ACPClientRequester.swift     # Agent → Client 出站请求收发
├── ACPClientCapabilitiesStore.swift # Client 能力登记簿
├── ACPSessionManager.swift      # 会话 ↔ 对话映射
├── ACPTurnCoordinator.swift     # 回合协调与事件映射
├── ACPStreamingBridge.swift     # 流式增量桥
├── ACPFileClient.swift          # 编辑器文件系统桥
├── ACPFileBridgeTools.swift     # read_file / write_file 覆盖工具
├── ACPLocalization.swift        # 本地化查询
└── Views/
    ├── ACPSettingsView.swift
    └── ACPGuideIllustrations.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `ProviderACP` | ACP 协议契约与传输抽象（`ACPTransport` / `ACPMessage` / `ACPError` 等） |
| `LumiKernel` → `KernelCore` | 内核容器与 Provider 解析 |
| `LumiProviders` → `ProviderConversation` | 对话管理能力（`ConversationManaging`） |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | Agent 回合执行（`AgentLoopProviding`） |
| `LumiProviderMessage` → `ProviderMessage` | 消息读写（`MessageManaging`） |
| `LumiProviderMessageStreaming` → `ProviderMessageStreaming` | 流式消息观察（`MessageStreamingProviding`） |
| `LumiProviderToolManager` → `ProviderToolManager` | 注册 / 撤回 fs 桥接工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiSettings` → `ProviderSettingView` | 设置页入口注册 |
| `LumiUI` / `LumiLocalization` / `LumiKernel` | UI 组件、本地化与内核支撑 |

```swift
dependencies: [
    .package(path: "../PluginACP"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginACP"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginACP

// GUI 进程：只注册插件与设置入口
let plugin = PluginACP(config: .default, autoStartsServer: false)
kernel.registerPlugin(plugin)

// headless 入口（lumi-acp）：内核 Boot 完成后显式启动 stdio 服务
try plugin.startACPServer(transport: StdioTransport())
plugin.onEOF = { exit(0) }
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖协议分发、出站请求、会话管理、回合协调与文件桥参数解析，均以窄协议注入 mock，不依赖真实编辑器或网络。
