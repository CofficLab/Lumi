# PluginConversationList

Lumi 插件：会话列表（Rail 侧栏 + 标题栏按钮 + 统计面板），并提供 `get_recent_conversations` Agent 工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginConversationList`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话列表插件（插件 ID `com.coffic.lumi.plugin.conversation-list`，`order = 81`，
`policy = .required`）。它在三个位置呈现会话列表：

1. **Rail 侧栏**：`chats`（全部）与 `project-chats`（当前项目）两个动态标签页；
2. **标题栏按钮**：`.trailing` 位置的「Chats」按钮，点开 popover，里面同样有
   「全部 / 当前项目」两份列表；
3. **统计面板**：popover 内的统计页（每日对话折线图 + 批量清理）。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationListPlugin` | 插件入口：装配上下文、ViewModel、Rail 标签控制器、工具栏条目与 Agent 工具 |
| `ConversationListContext` | 插件内聚合层：统一扇出项目 / 回合 / 会话状态 / 聊天区可见性，并提供 typed `Event` 与 `ObserverHandle` |
| `ConversationListViewModel` | 列表数据源：分页加载、排序、关注标记、空态 / 加载态 / 错误态 |
| `ConversationListToolbarViewModel` | 标题栏按钮的显隐与 popover 状态 |
| `ConversationStatsViewModel` | 统计面板数据：每日计数序列、清理阈值 |
| `ConversationAttentionStore` | 「需要关注」标记：后台回合结束时标记，选中时标记已读 |
| `ConversationAttentionScanner` | 纯函数式扫描：把「running → 非 running」的边缘识别为回合结束 |
| `ConversationStableOrder` | 稳定顺序：已显示对话相对位置固定，仅新建对话插入顶部，切换项目作用域时重建基准 |
| `ConversationRailTabController` | 动态注册 / 注销 Rail 标签页 |
| `GetRecentConversationsTool` | Agent 工具 `get_recent_conversations` |
| `ConversationListAccessibility` / `ConversationRowTitle` | 列表行的可访问性与空标题兜底 |

### 目录结构

```text
Sources/PluginConversationList/
├── ConversationListPlugin.swift          # 插件入口
├── ConversationListContext.swift         # 聚合上下文与 typed 事件
├── Capabilities/
│   ├── ConversationListQueryCapability.swift  # 工具所需的查询能力边界
│   ├── ConversationStatsCapability.swift      # 统计面板所需能力边界
│   └── ConversationStopCapability.swift       # 停止回合所需能力边界
├── Helpers/                              # 稳定顺序、相对时间、通知名
├── Models/                               # 关注扫描 / 关注存储 / 分页游标
├── Observers/                            # 上下文观察者、Rail 标签控制器
├── Support/                              # 可访问性、行标题、本地化
├── Tools/
│   └── GetRecentConversationsTool.swift # Agent 工具
├── ViewModels/                           # 列表 / 工具栏 / 统计 ViewModel
└── Views/                                # HeaderBar、ListView、RailView、Stats、Toolbar
```

### 能力要点

- **稳定顺序**：已显示对话的相对位置一旦排定就不再改变——新消息、后台回合开始/结束、
  点击查看都不会让行移动；只有**新建对话**会插入到顶部（多个新建按最新在前）。
  切换项目作用域时按存储层顺序重建基准；分页游标始终跟随存储层 `lastMessageAt` 顺序。
- **行状态与未读指示**：运行中显示蓝色呼吸点；回合结束时未选中对话标记 `needsAttention`
  显示未读绿点（失败/待授权/挂起显示对应状态图标），选中后清除。

- **关注（attention）标记**：回合结束时，若该会话未被选中则标记「需要关注」，
  选中则标记已读。除了 500ms 轮询 `AgentLoop` 状态，还订阅 `AgentLoopEvent`
  事件——短回合可能整个生命周期都落在两次轮询之间，事件本身就是完成信号。
- **跟踪表不按缓存求交集**：后台会话被有界缓存挤出去后回合可能仍在运行，
  只有删除事件才应该让它停止被跟踪。
- **两种作用域**：`.all`（全部会话）与 `.currentProject`（当前项目会话）。
- **可停止判定**：`canStop` 与 `ConversationStateSnapshot.canStop` 口径一致，
  回合处于 `.running` 或 `.suspended` 时才算「还有没干完的活」；
  `cancelTurn` 自身幂等，调用方无需先判断。
- **统计与清理**：`ConversationStatsCapability` 提供每日计数序列、
  「删除 N 天前的对话」与对应计数（可限定项目、是否含子 Agent 会话）。

### 能力边界

ViewModel 与 Agent 工具对外的依赖分两类：

**ViewModel → `ConversationListContext`（插件自有聚合类型）**
工具栏、Rail、Popover 的 ViewModel 全部只面向 `ConversationListContext` 编程，由它统一扇出
项目 / 回合 / 会话状态 / 聊天区可见性，并提供自己的 `Event` 与 `ObserverHandle`。
这是插件内部的聚合层，不涉及内核 Provider。

**Tool → `ConversationListQueryCapability`（收窄内核 Provider）**
`GetRecentConversationsTool` 原本直接持有 `ConversationManaging` 与 `ProjectProviding`，
现改为只依赖三个查询操作：

- `fetchRecentConversations(limit:)`
- `conversationCount(projectPath:)`
- `currentProjectPath`

Adapter 在插件入口构造并注入，Tool 不再 import `ProviderProject`。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderConversation`、`ProviderChatSection`、`ProviderRailView`、`ProviderRootView`、`ProviderProject`、`ProviderToolbar` |
| `LumiProviderToolManager` | 注册 / 注销 `get_recent_conversations` |
| `LumiProviderAgentLoop` | `ProviderAgentLoop`：回合状态与事件 |
| `LumiProviderConversationState` | `ProviderConversationState`：会话状态快照 |
| `LumiKitAgentTool` | `KitAgentTool`：Agent 工具协议 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginConversationList"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginConversationList"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationListPlugin()`。

### 使用示例

```swift
import PluginConversationList

// 宿主装配插件：注册 Rail 标签页、标题栏按钮与 Agent 工具
try kernel.registerPlugin(ConversationListPlugin())

// 插件公开关注标记存储，宿主可直接读取：
// let plugin = ConversationListPlugin()
// plugin.attentionStore   // 关注标记存储
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：关注扫描与关注存储、列表 ViewModel 的分页与排序稳定性、上下文事件分发、
Rail 标签控制器、统计 ViewModel、停止能力判定、`get_recent_conversations` 工具、
行可访问性与空标题兜底、本地化完整性。
