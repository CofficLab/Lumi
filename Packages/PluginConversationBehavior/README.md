# PluginConversationBehavior

会话行为控制插件：提供「回复语言」与「推理强度」两个选择器，分别通过工具栏 chip 与生命周期钩子生效。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationBehavior`。宿主通过
> `.product(name: "PluginConversationBehavior", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationBehavior`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话行为插件，一个包内含两个独立插件：

| 插件 | 插件 ID | order | 作用 |
| --- | --- | --- | --- |
| `ConversationLanguagePlugin` | `com.coffic.lumi.plugin.conversation-language` | 83 | 中文 / English 回复语言选择器 |
| `ConversationReasoningPlugin` | `com.coffic.lumi.plugin.conversation-reasoning` | 81 | 推理强度档位选择器 |

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationLanguagePlugin` | 语言插件入口：注册工具栏 chip、注册 `willSendToLLM` 钩子 |
| `ConversationLanguageHook` | 钩子实现：把语言指令作为**瞬态** system 消息插到请求最前（不落库） |
| `ConversationReasoningPlugin` | 推理插件入口：注册 Action Bar 按钮 |
| `ReasoningMenuOptions` | 按模型思考能力裁剪后的弹层选项（档位集合 + 「关闭」项的可用性） |
| `ReasoningEffortTimeline` | 构造「用户中途调整推理强度」的时间线消息（不进入 LLM 上下文） |
| `ConversationBehaviorToast` | 变更后的轻提示 |
| `ReasoningChipLabel` / `ToolbarMetrics` | 档位文案与工具栏尺寸 |

### 目录结构

```text
Sources/PluginConversationBehavior/
├── ConversationLanguagePlugin.swift   # 语言插件入口
├── ConversationReasoningPlugin.swift  # 推理插件入口
├── Hooks/
│   └── ConversationLanguageHook.swift # willSendToLLM 语言注入
├── Support/
│   ├── ConversationBehaviorToast.swift
│   ├── ReasoningEffortLocalization.swift
│   ├── ReasoningEffortTimeline.swift   # 档位变更时间线消息
│   ├── ReasoningMenuOptions.swift      # 按模型能力裁剪菜单
│   └── PluginLocalization.swift
└── ToolbarMetrics.swift
```

### 能力要点

- **语言注入不落库**：`ConversationLanguageHook` 在 `willSendToLLM` 钩子里
  把「请用中文回复用户。」/「Please respond in English.」作为 system 消息
  插到请求最前面。这条消息是**瞬态**的，不写入会话历史。
- **推理档位按模型能力裁剪**：`ReasoningMenuOptions.make(capability:)` 依据
  `LLMReasoningCapability` 推导菜单——
  - 能真关的模型：关闭项直接生效；
  - 强制思考的模型：关闭项降为最低档位（`degradedToEffort`）；
  - 既不能关也不认档位的模型：只保留关闭项并说明原因（`unsupported`）；
  - 模型未声明能力时：档位全开、关闭可用（通用行为）。

  UI 与请求构建读同一份能力声明，避免出现「关了思考却仍有思考过程」。
- **推理档位写入会话**：写入 `ConversationManaging.reasoningEffort`，
  AgentLoop 每轮请求读取后传给 LLM（`LLMRequest.reasoningEffort`）。
- **档位变更时间线**：用户中途改档位会写一条带时间线事件元数据的 system 消息，
  由 `core-reasoning-effort-changed` 渲染器展示，
  且 `MessageTimelineEvent.isTimelineEvent` 会把它过滤出 LLM 上下文。
  「关闭」用显式 `off` 哨兵表达，因此 off 与 off 之间的语义也可区分。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`、`ProviderConversation`、`ProviderToast` |
| `LumiProviderLifecycleHooks` | `ProviderLifecycleHooks`：注册 `willSendToLLM` 钩子 |
| `LumiProviderLLMManager` | `LLMManaging`：查询模型思考能力 |
| `LumiProviderAgentLoop` | `ProviderAgentLoop` |
| `LumiProviderMessage` | `ProviderMessage`：时间线消息 |
| `LumiKitLLM` | `KitLLM`：`ReasoningEffort` 等模型类型 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationBehavior", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中分别装配两个插件。

### 使用示例

```swift
import PluginConversationBehavior

// 宿主装配两个子插件
try kernel.registerPlugin(ConversationLanguagePlugin())
try kernel.registerPlugin(ConversationReasoningPlugin())

// 语言钩子在请求前注入瞬态 system 消息：
// "## 语言偏好\n请用中文回复用户。"
// "## Language Preference\nPlease respond in English."

// 推理档位写入会话后由 AgentLoop 每轮读取：
// conversations.setReasoningEffort(.high, for: conversationID)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：语言钩子的注入内容与不落库语义、推理菜单按模型能力裁剪、
档位应用与时间线消息构造。
