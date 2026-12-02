# KitAgentTool

Lumi 的 Agent Tool 契约 Kit 包：定义 LLM 可调用工具的统一协议（`SuperAgentTool`）、
调用与结果模型、授权状态、风险等级、执行上下文，以及项目级配置目录约定。

> 说明：本包的实现已迁移到远程仓库 `lumi-softworks/LumiKitAgentTool`（当前消费版本 1.0.5），
> Lumi 仓库中通过 SwiftPM 远程依赖引入，不再保留本地源码副本；本目录仅保留本文档。

## Package

- Product: `KitAgentTool`（远程 package 名 `LumiKitAgentTool`）
- Platform: macOS 14+, iOS 17+, visionOS 1+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `SuperAgentTool` | 工具协议：`name`、`description(for:)`、`inputSchema(for:)`、`permissionRiskLevel(arguments:)`、`requiresExplicitApproval(arguments:)`、`executionCapability`、`contextOmittedArgumentKeys`、`displayDescription(for:)`、`execute(arguments:)`、`executeResult(arguments:)`、`executeResult(context:arguments:)`、`userResponseAction(for:arguments:)` |
| `ToolUserResponseAction` | 用户回答后的处理方式：`.returnAnswer` / `.reexecute` / `.reject(reason:)` |
| `ToolArgument` | 参数包装器（`value: Any`） |
| `ToolArgumentNumber` | 数字参数解析工具：`int(_:)`、`int(fromDouble:)`、`toolInt(_:)` 等 |
| `ToolCall` | 工具调用模型：`id`、`name`、`arguments`、`authorizationState`、`result`、`displayDescription` |
| `ToolCallResult` | 调用结果：`content`、`images`、`isError`、`executedAt`、`duration`、`awaitingUserResponse`、`interactionState` |
| `ToolCallInteractionState` | 挂起交互状态（含 `answer`） |
| `ToolCallAuthorizationState` | 授权状态枚举，`needsAuthorizationPrompt` 指示是否需要用户确认 |
| `ToolExecutionContext` | 执行上下文：`jobID`、`conversationID`、`turnID`、`isCancelled`、`reportOutput`、`reportProgress`、`conversationProjectPath()` |
| `ToolExecutionProgress` / `ToolExecutionOutputStream` | 进度上报模型与输出流类型 |
| `ToolExecutionCapability` | 调度能力：`.serialSideEffect` / `.parallelReadOnly` / `.interactive` |
| `ToolExecutionError` | 执行错误类型（`toolName` + `reason` 等） |
| `ToolError` | 通用工具错误（`LocalizedError`） |
| `ToolContextProviding` | 上下文提供协议 |
| `ToolInteractionPayload` | 挂起交互载荷：`permission(...)`、`encoded()`、`decodePermission(from:)`、`jsonObject(from:)` |
| `ToolSuspensionKind` | 挂起类型判据：`kind(of:)`、`isAuthorizationRequest(_:)`、`isPermissionRequest(_:)`、`hasStructuredPayload(_:)` |
| `ToolCallContextArguments` | 上下文裁剪：`omissionPlaceholder`、`scrubbed(_:omitting:)` |
| `ToolImageResultCodec` | 图片结果编解码：`encode(content:images:)`、`decode(_:)` |
| `ImageAttachment` | 图片附件：`id`、`data`、`mimeType`、`fileName` |
| `AgentPendingImageAttachment` | 待发送图片附件标识 |
| `CommandRiskLevel` | 风险等级：`safe` / `low` / `medium` / `high`，`requiresPermission`、`displayName`、`reason` |
| `LanguagePreference` | 描述语言偏好：`current`、`init(locale:)`、`localeIdentifier`、`locale`、`displayName`、`systemPromptDescription` |
| `ProjectConfigDirectory` | 项目级配置目录约定：`current`（`.lumi`）、`legacy`（`.agent`）、`writeURL(projectPath:component:)`、`readURLs(projectPath:component:)`、`locate(...)` |
| `KitAgentToolLocalization` | 本地化取值入口 |

### 行为要点

- **协议要求 vs 扩展默认**：`requiresExplicitApproval`、`contextOmittedArgumentKeys`、
  `executeResult(arguments:)`、`userResponseAction(for:arguments:)` 等必须声明为**协议要求**，
  否则对 `any SuperAgentTool` 存在类型调用时会静态分派到扩展里的默认实现，
  工具自身的覆盖版本永远不会被调用。
- **风险与授权分离**：`permissionRiskLevel` 表达常规风险；`requiresExplicitApproval`
  表达「风险等级覆盖不了、必须由用户确认」的场景（例如脱离沙箱执行命令）。
- **执行能力默认保守**：未显式声明的工具默认 `serialSideEffect`，需要并行只读的工具自行 opt-in。
- **上下文裁剪**：`contextOmittedArgumentKeys` 中的参数在后续回合会被替换为占位字符串，
  避免「参数只是展示载荷」的工具每轮重复消耗上下文窗口。
- **挂起交互**：工具可返回 `awaitingUserResponse` 让 Agent 循环暂停；
  `userResponseAction` 决定用户回答后是当作结果返回、重新执行，还是判失败。
- **项目配置目录**：写入一律落在 `.lumi/`，读取同时兼容历史目录 `.agent/`
  （`.lumi/` 全量 + `.agent/` 增量补充，同名以 `.lumi/` 为准），绝不改动历史内容。

### 目录结构

```
Sources/
├── SuperAgentTool.swift               # 工具协议与默认实现
├── ToolArgument.swift                 # 参数包装器
├── ToolArgumentNumber.swift           # 数字参数解析
├── ToolCall.swift                     # 调用模型
├── ToolCallResult.swift               # 结果模型
├── ToolCallAuthorizationState.swift   # 授权状态
├── ToolCallContextArguments.swift     # 上下文裁剪
├── ToolContextProviding.swift         # 上下文提供协议
├── ToolError.swift                    # 通用错误
├── ToolExecutionCapability.swift      # 调度能力
├── ToolExecutionContext.swift         # 执行上下文
├── ToolExecutionError.swift           # 执行错误
├── ToolImageResultCodec.swift         # 图片结果编解码
├── ToolInteractionPayload.swift       # 挂起交互载荷
├── ToolSuspensionKind.swift           # 挂起类型判据
├── ImageAttachment.swift              # 图片附件
├── AgentPendingImageAttachment.swift  # 待发送图片附件
├── CommandRiskLevel.swift             # 风险等级
├── LanguagePreference.swift           # 语言偏好
├── ProjectConfigDirectory.swift       # 项目配置目录约定
└── KitAgentToolLocalization.swift     # 本地化入口
```

## 依赖与集成

- `LumiLogging` → `LumiLoggingKit`；`LumiLocalization` → `LumiLocalizationKit`。

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiKitAgentTool.git", from: "1.0.5"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "KitAgentTool", package: "LumiKitAgentTool"),
    ]),
]
```

### 使用示例

```swift
import KitAgentTool

struct PingTool: SuperAgentTool {
    var name: String { "ping" }

    func description(for language: LanguagePreference) -> String { "测试连通性" }

    func inputSchema(for language: LanguagePreference) -> [String: Any] {
        ["type": "object", "properties": [:]]
    }

    func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }

    func displayDescription(for arguments: [String: ToolArgument]) -> String { "测试连通性" }

    func execute(arguments: [String: ToolArgument]) async throws -> String { "pong" }
}

// 在工具管理器中注册后即可被 LLM 调用
toolManager.register(PingTool())

// 项目级配置目录（写入 .lumi/，读取兼容 .agent/）
let writeURL = ProjectConfigDirectory.writeURL(projectPath: projectPath, component: "rules")
let readURLs = ProjectConfigDirectory.readURLs(projectPath: projectPath, component: "rules")
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiKitAgentTool.git
cd LumiKitAgentTool && swift test
```
