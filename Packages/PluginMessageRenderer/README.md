# PluginMessageRenderer

**核心消息渲染器插件**：决定 Chat 里每一条消息（用户 / 助手 / 系统 / 错误 / 状态 / 工具 / 步骤组）画成什么样，并提供工具授权确认行、重发、编辑、停止、重试等行内交互。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginMessageRenderer`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginMessageRenderer` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMessageRenderer`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `MessageRendererPlugin` | 插件入口（`SuperPlugin`），插件 ID `CoreMessageRenderer`，`order = 10`，分类 `.chat`，策略 `.required` |
| `MessageRendererCapability` / `MessageRendererCapabilityAdapter` | 渲染层能力集合：工具结果查询、重发、编辑用户消息、重试/停止回合、自定义工具行渲染器、开发者模式开关 |
| `CoreMessageRenderer` | 核心渲染器的 ID 清单与右键菜单挂载工具 |
| `CoreTurnCompletedRenderer` 等 14 个核心渲染器 | 按消息类型注册到 `MessageRenderingProviding`：`turn-completed`、`context-compaction`、`agent-loop-retry`、`goal-task-continuation`、`model-switched`、`reasoning-effort-changed`、`status-message`、`error-message`、`tool-message`、`user-message`、`tool-step-group`、`assistant-message`、`system-message`、`default-markdown`（兜底） |
| `ToolApprovalRowRenderer` | 工具授权确认行的渲染器（注册到 `ToolCallRenderingProviding`） |
| `ToolApprovalBridge` | 工具授权桥接：从工具结果解析授权请求，转发给回合状态机 |
| `RiskApprovalChatViewModel` / `RiskApprovalChatSection` | Chat 底部的待授权区块（`placement: .bottomFixed`，`order = 100`） |
| `MessageRendererStateViewModel` / `MessageRendererStateObserver` | 渲染状态（开发者模式等）集中管理与观察 |
| `MessageContextMenu` / `MessageViewChrome` | 统一右键菜单与消息外框 |
| `ToolCallGroupCollapsePolicy` / `ToolCallBriefSummaryFormatter` | 工具调用分组的折叠策略与摘要文案 |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 14 个核心消息渲染器 | `MessageRenderingProviding` | 优先级基数 `baseOrder = 10`，`default-markdown` order 最低作为兜底 |
| `ToolApprovalRowRenderer` | `ToolCallRenderingProviding` | 工具授权确认行 |
| Chat 区块 `CoreMessageRenderer.pending-risk-approval` | `ChatSectionProviding` | 底部固定位，展示待处理的高风险工具授权 |

### 行为要点

- **菜单挂在注册层**：所有核心渲染器的产出统一经 `MessageContextMenu.attach` 包一层，保证 V1–V5（含不使用 `MessageViewChrome` 的 ZCode / ChatGPT 气泡）行为一致。
- **可停止判定包含挂起态**：回合停在等工具授权（`.suspended`）时同样提供「停止」入口，口径与 `ConversationStateSnapshot.canStop` 一致。
- **重发保留附件**：重发时从 `UserAttachmentMetadata` 解出图片与文件附件一并送出，避免附件被悄悄丢弃（#372）。
- **编辑只对最新用户消息开放**：合成行、排队中、被抑制的自动回复不提供编辑入口。
- **可卸载**：`onShutdown` 撤回全部渲染器、移除 Chat 区块、注销工具行渲染器并停止授权桥接。

### 目录结构

```
Modules/PluginMessageRenderer/Sources/PluginMessageRenderer/
├── MessageRendererPlugin.swift      # 插件入口
├── Capabilities/MessageRendererCapability.swift
├── Renderers/Core/                   # 14 个核心渲染器
├── Renderers/ChatGPT/                # V5（ChatGPT 风格）渲染器
├── Renderers/                         # 默认视图（助手 / 用户 / 工具 / 错误 / 状态等）
├── Components/                        # 行内小组件（重试、重发、编辑、诊断条等）
├── Views/                             # 消息外框、右键菜单、工具分组折叠、作业弹层
├── Services/                          # 授权桥接、图片解码、本地化
├── Models/                            # 授权请求、审批动作、工具调用结果视觉状态
├── Observers/                         # 渲染状态观察者、工具作业活动模型
└── Helpers/                           # 排版、Markdown 主题、参数格式化、折叠策略
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderMessageRendering` | `MessageRenderingProviding` 渲染器注册表 |
| `LumiProviders` → `ProviderConversation` / `ProviderChatSection` / `ProviderDeveloperMode` | 会话、Chat 区块、开发者模式 |
| `LumiProviderMessage` → `ProviderMessage` | `Message` 模型、附件 metadata 编解码 |
| `LumiProviderMessageSender` → `ProviderMessageSender` | 重发、编辑入口 |
| `LumiProviderToolManager` → `ProviderToolManager` | 工具调用结果、风险等级 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | 回合状态机（重试 / 停止） |
| `LumiKitMarkdown` → `KitMarkdown` | 正文 Markdown 渲染 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核契约、UI 组件、本地化、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginMessageRenderer", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import KernelCore

let plugin = MessageRendererPlugin()
try plugin.onBoot(kernel: kernel)
// 插件会向 MessageRenderingProviding 注册 core-* 系列渲染器
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
