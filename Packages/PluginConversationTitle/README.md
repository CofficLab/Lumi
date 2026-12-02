# PluginConversationTitle

会话标题插件：自动生成会话标题、注册标题更新 Agent 工具，并在聊天头部展示当前标题。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginConversationTitle`。宿主通过
> `.product(name: "PluginConversationTitle", package: "LumiChat")` 引用。

## Package

- Product: `PluginConversationTitle`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话标题插件（插件 ID `com.coffic.lumi.plugin.conversation-title`，`order = 77`，
`policy = .alwaysOn`）。一条会话最初只有一条用户消息，标题缺失会让侧边栏列表出现空条目；
本插件负责自动补标题，并允许 LLM 主动改标题。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationTitlePlugin` | 插件入口：装配自动标题服务、注册 Agent 工具、注册聊天头部 |
| `TitleService` | 自动标题服务：监听消息插入，对「第一条用户消息」调用 LLM 生成标题；并负责回填无标题会话 |
| `TitleUpdateTool` | Agent 工具 `update_conversation_title`：让 LLM 主动设置标题 |
| `ConversationTitleViewModel` | 头部视图的数据源（当前标题） |
| `ConversationTitleHeaderObserver` | 会话事件 → 头部 ViewModel |
| `HeaderView` | 聊天头部标题视图 |

### 目录结构

```text
Sources/PluginConversationTitle/
├── ConversationTitlePlugin.swift            # 插件入口
├── Observers/
│   ├── TitleService.swift                   # 自动标题 + 回填
│   └── ConversationTitleHeaderObserver.swift # 头部数据刷新
├── Tools/
│   └── TitleUpdateTool.swift                # update_conversation_title 工具
├── ViewModels/
│   └── ConversationTitleViewModel.swift     # 标题状态
└── Views/
    └── HeaderView.swift                     # 聊天头部视图
```

### 能力要点

- **自动标题**：以会话的**第一条用户消息**为触发条件，用当前模型生成简短标题并写入；
  同一会话不会重复触发。
- **回填无标题会话**：标题生成失败过的会话会永久停在无标题状态（没有新事件触发重试）。
  启动时 `backfillUntitledConversations()` 用**首条用户消息**作为占位标题回填——
  用户自己说过的话一定比通用占位符有用，而且零成本、零延迟，不消耗模型额度。
- **headless 进程禁用**：`LUMI_ACP_HEADLESS=1` 时自动标题整体关闭。
  ACP 客户端（编辑器）自行管理会话标题，且该进程无人应答系统对话框，
  额外的标题请求会与用户回合争抢额度并可能阻塞。
- **工具写入的是冻结的会话 ID**：工具在后台 detached Task 中执行，期间用户可能切换会话。
  因此写入目标取 `ToolExecutionContext.conversationID`（宿主提交工具时冻结的 ID），
  而不是「当前选中会话」——否则 A 会话的工具调用会把标题写到 B 会话上。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册头部）、`ProviderConversation`、`ProviderMessage` |
| `LumiProviderMessage` | `ProviderMessage` |
| `LumiProviderLLMManager` | `LLMManaging`：自动标题使用的模型 |
| `LumiProviderLLMContext` | `ProviderLLMContext`：构造标题请求的上下文 |
| `LumiProviderAgentLoop` | `ProviderAgentLoop` |
| `LumiProviderToolManager` | 注册 / 注销 `update_conversation_title` |
| `LumiKitAgentTool` / `LumiKitLLM` | 工具协议与模型类型 |
| `LumiKernel` / `LumiUI` / `LumiLogging` | 内核、UI 与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginConversationTitle", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationTitlePlugin()`。

### 使用示例

```swift
import PluginConversationTitle

// 宿主装配插件：注册聊天头部 + update_conversation_title 工具
try kernel.registerPlugin(ConversationTitlePlugin())

// LLM 侧工具参数示例：
// update_conversation_title(title: "修复登录页的崩溃")
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：标题生成触发条件、无标题会话回填、工具的会话 ID 冻结语义、头部状态刷新。
