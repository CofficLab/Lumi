# ProviderACP

ACP（Agent Client Protocol）的契约包：类型定义、传输抽象、会话与权限模型。

本包只定义协议契约与数据类型，不包含任何具体实现（进程管理、Agent 宿主、
会话调度等），因此可以被主应用、ACP 客户端插件或测试桩共同依赖。

## Package

- Product: `ProviderACP`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 消息信封与 JSON 值

| 类型 | 说明 |
|------|------|
| `ACPMessage` | JSON-RPC 2.0 消息信封，四种形态：`request` / `response` / `error` / `notification`；请求与响应携带 `id`，通知无 `id` 且不响应 |
| `JSONValue` | 任意 JSON 值类型（`null` / `bool` / `number` / `integer` / `string` / `array` / `object`），带 `stringify` / `decoded` 便捷方法；`integer` 保留 64 位精度以便原样回显请求 ID |
| `ACPError` | JSON-RPC 错误对象（`code` + `message` + 可选 `data`） |
| `ACPErrorCode` | 标准错误码常量：`-32700` 解析错误、`-32600` 非法请求、`-32601` 方法不存在、`-32602` 参数无效、`-32603` 内部错误，以及自定义的 `-32800` 请求取消、`-32801` 请求超时 |

消息信封提供类型化构造与编解码便捷方法：

```swift
let request = try ACPMessage.makeRequest(id: 1, method: ACPMethod.sessionPrompt, params: params)
let data = try request.encodedData()
let decoded = try ACPMessage.decode(data)
```

### 传输层

`ACPTransport` **只搬运字节帧，不做协议语义处理**；收到完整帧后回调 `onMessage`。

```swift
public protocol ACPTransport: AnyObject {
    var onMessage: ((Data) -> Void)? { get set }
    var onEOF: (() -> Void)? { get set }
    func start() throws
    func send(_ data: Data) throws
    func stop()
}
```

- `StdioTransport`：本地模式实现。从 stdin 逐帧读取、向 stdout 写入，帧格式为 newline-delimited JSON（每行一条消息，与 MCP stdio 约定一致），兼容 CRLF。
- 协议外输出（日志、诊断）必须走 stderr，禁止污染 stdout 协议流。
- `onEOF` 用于感知输入流关闭（例如 stdin 关闭），宿主可借此退出进程；不感知 EOF 的传输用默认空实现即可。
- 远程模式（三期）计划通过 HTTP / WebSocket，传输抽象已为此预留。

### 方法名常量

`ACPMethod` 集中定义全部方法名（snake_case，与官方 schema 一致）：

| 分类 | 方法 |
|------|------|
| Agent 端基线 | `initialize`、`session/new`、`session/prompt` |
| Agent 端可选 | `session/load`、`session/resume`、`session/close`、`session/set_mode`、`logout` |
| 通知 | `session/cancel`（Client → Agent）、`session/update`（Agent → Client） |
| Client 端方法 | `session/request_permission`、`fs/read_text_file`、`fs/write_text_file` |

`ACPVersion.current` 为当前协议主版本（`1`），仅在引入破坏性变更时递增。

### 会话模型

| 类型 | 说明 |
|------|------|
| `ACPSessionId` | 会话 ID（`sess_...` 风格字符串） |
| `ACPSessionNewParams` / `ACPSessionNewResult` | 创建会话的请求参数（`cwd`、`mcpServers`）与结果（`sessionId`、`modes`） |
| `ACPPromptParams` / `ACPPromptResult` | 发送提示的参数（`sessionId` + 内容块列表）与结果（`stopReason`） |
| `ACPCancelParams` | 取消回合的通知参数 |
| `ACPSessionLoadParams` / `ACPSessionCloseParams` / `ACPSetModeParams` | 加载/恢复、关闭、切换模式的参数 |
| `ACPSessionMode` / `ACPSessionModeState` | 会话操作模式及其可用列表 |
| `ACPMCPServer` | 会话可挂载的 MCP server 传输配置：`stdio` / `http` / `sse`（附 `ACPMCPEnvVariable`、`ACPMCPHttpHeader`） |

### 内容块、计划与工具调用

| 类型 | 说明 |
|------|------|
| `ContentBlock` | 内容块：`text` / `image` / `audio` / `resource` / `resource_link`，结构与 MCP 的 ContentBlock 对齐，便于直接转发工具输出 |
| `Annotations` / `EmbeddedResource` | 内容块元数据与内嵌资源（文本或 blob 二选一） |
| `PlanEntry` / `PlanEntryPriority` / `PlanEntryStatus` | Agent 执行计划条目（内容、优先级、状态） |
| `ToolKind` / `ToolCallStatus` | 工具类别（`read` / `edit` / `delete` / `move` / `search` / `execute` / `think` / `fetch` / `switch_mode` / `other`）与执行状态 |
| `ToolCallContent` | 工具调用展示内容：内容块 / 文件 diff / 终端输出引用 |
| `ToolCallUpdate` | 工具调用报告（`tool_call` 与 `tool_call_update` 共用结构） |
| `ToolCallLocation` | 工具影响的文件位置（路径 + 可选行号） |
| `StopReason` | 回合停止原因：`end_turn` / `max_tokens` / `max_turn_requests` / `refusal` / `cancelled` |
| `SessionUpdate` | `session/update` 通知载荷：计划、消息增量、思考增量、工具调用、可用斜杠命令、模式切换 |
| `SlashCommand` | 斜杠命令描述 |

### 权限与文件系统

| 类型 | 说明 |
|------|------|
| `ACPRequestPermissionParams` / `ACPRequestPermissionResult` | Agent 请求用户授权一次工具调用的参数与结果 |
| `ACPPermissionOption` / `ACPPermissionOptionKind` | 可选授权方案（允许一次 / 允许始终 / 拒绝） |
| `ACPRequestPermissionOutcome` | 授权结果（选中方案或取消） |
| `ACPReadTextFileParams` / `ACPReadTextFileResult` / `ACPWriteTextFileParams` | Client 端文件读写方法的参数与结果 |

### 能力协商

`ACPCapabilities.swift` 定义初始化阶段的握手数据结构：`ACPImplementationInfo`、`ACPClientCapabilities`、`ACPAgentCapabilities`、`ACPFSClientCapabilities`、`ACPPromptCapabilities`、`ACPMCPCapabilities`、`ACPAuthCapabilities`、`ACPLogoutCapabilities`、`ACPSessionCapabilities`、`ACPEmptyCapability`，以及 `ACPInitializeParams` / `ACPInitializeResult`。

## 目录结构

```
Sources/ProviderACP/
├── ACPTransport.swift      # 传输抽象 + StdioTransport 实现
├── ACPMessage.swift        # JSON-RPC 2.0 消息信封与编解码
├── ACPTypes.swift          # 内容块、计划、工具调用、StopReason、SessionUpdate
├── ACPSession.swift        # 会话 ID、MCP server 配置、会话模式与各方法参数
├── ACPPermission.swift     # 权限请求模型
├── ACPCapabilities.swift   # 初始化握手与能力协商结构
├── ACPMethods.swift        # 协议版本号与方法名常量
├── ACPFileSystem.swift     # fs/read_text_file、fs/write_text_file 参数与结果
├── ACPError.swift          # JSON-RPC 错误对象与错误码常量
└── JSONValue.swift         # 任意 JSON 值类型
```

## 依赖与集成

无外部依赖（纯 Foundation）。

```swift
dependencies: [
    .package(path: "../ProviderACP"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderACP"]),
]
```

### 使用示例

```swift
import ProviderACP

// 1) 通过内核或宿主解析需要实现的传输
let transport = StdioTransport()

// 2) 收到一帧完整消息后解码
transport.onMessage = { data in
    guard let message = try? ACPMessage.decode(data) else { return }
    switch message {
    case .request(let id, let method, _):
        // 应答一个成功响应
        let reply = ACPMessage.response(id: id, result: .object(["ok": .bool(true)]))
        try? transport.send(reply.encodedData())
    case .notification(let method, _):
        print("notification:", method)
    default:
        break
    }
}

transport.onEOF = { print("stdin 已关闭") }
try transport.start()
```

## Testing

From this package directory:

```sh
swift test
```
