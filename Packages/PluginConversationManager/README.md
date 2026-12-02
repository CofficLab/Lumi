# PluginConversationManager

Lumi 插件：用 SwiftData 持久化会话，替换内核默认的内存实现，并提供会话存储设置页。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginConversationManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

会话管理插件（插件 ID `com.coffic.lumi.plugin.conversation-store`，`order = 7`，
`policy = .required`）。它是会话数据的**生产实现**：在 `onBoot` 里创建 SwiftData 存储、
构造 `ConversationManager`，然后替换内核默认的 `ConversationManaging` Provider。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ConversationManagerPlugin` | 插件入口：建库、替换 Provider、注册设置页、后台启动 v4 历史迁移 |
| `ConversationManager` | `ConversationManaging` 的生产实现：增删改查、分页、选中态、观察者 |
| `ConversationStore` | SwiftData 持久化 actor：会话与消息的落盘、统计查询 |
| `ConversationModel` | 会话记录模型：标题、预览、时间戳、模型 / 供应商 / 项目绑定、偏好字段 |
| `ConversationStoreCapability` / `ConversationStoreCapabilityAdapter` | 设置页所需的收窄能力边界 |
| `ConversationStoreSettingsViewModel` | 设置页数据源：分页加载、每日计数、消息数、迁移状态 |
| `ConversationStoreSettingsView` | 「Conversations」设置页视图 |
| `ConversationDailyCountChart` | 每日会话数折线图 |
| `ConversationStoreObserver` | 把会话 / 消息事件桥接进设置页 ViewModel |
| `ConversationMigrationProgressStore` | v4 历史迁移进度（共享单例） |
| `ConversationLegacyMigration` | v4 旧版会话目录 → 新库的迁移 |
| `V4ConversationReader` | 旧版会话文件读取器 |
| `ConversationCountLedger` | 会话计数账本（总数 / 每日） |
| `ConversationStoreError` | 存储层错误类型 |
| `ConversationDidCreateEvent` 等 | 类型化内核事件：`ConversationsDidChangeEvent` / `ConversationDidCreateEvent` / `SelectedConversationDidChangeEvent` / `ConversationTitleDidChangeEvent` |

### 目录结构

```text
Sources/PluginConversationManager/
├── ConversationManagerPlugin.swift        # 插件入口
├── Capabilities/
│   └── ConversationStoreCapability.swift  # 设置页能力边界 + Adapter
├── Errors/
│   └── ConversationStoreError.swift       # 存储错误
├── Managers/
│   ├── ConversationManager.swift          # 主实现
│   ├── ConversationManager+CRUD.swift     # 创建 / 删除 / 改名 / 选中
│   ├── ConversationManager+Fetch.swift    # 分页与统计查询
│   ├── ConversationManager+Observation.swift # 观察者注册与转移
│   └── ConversationManager+Preferences.swift # 会话级偏好
├── Models/
│   ├── ConversationModel.swift            # 会话记录模型
│   └── LegacyV4Conversation.swift         # 旧版会话结构
├── Observers/
│   └── ConversationStoreObserver.swift    # 事件 → 设置页 ViewModel
├── Service/
│   ├── ConversationStore.swift            # SwiftData 存储
│   ├── ConversationCountLedger.swift      # 计数账本
│   ├── ConversationLegacyMigration.swift  # v4 迁移
│   └── V4ConversationReader.swift         # v4 读取器
├── Support/
│   ├── ConversationEvents.swift           # 类型化事件 + 旧 NotificationName 桥接
│   └── PluginLocalization.swift
├── ViewModels/
│   ├── ConversationStoreSettingsViewModel.swift
│   └── ConversationMigrationProgressStore.swift
└── Views/
    ├── ConversationStoreSettingsView.swift
    └── ConversationDailyCountChart.swift
```

### 能力要点

- **Provider 替换与观察者转移**：注册新 `ConversationManager` 前先 `unregisterProvider`，
  再 `registerProvider`，并调用 `previousManager?.transferObservers(to: manager)`
  把旧实现的观察者搬到新实现，避免已有视图失去更新。
- **动态解析生产实例**：删除 / 统计不再使用创建时捕获的默认 Provider，而是通过
  `messageManagerResolver` / `agentTurnResolver` 动态解析——`order = 8` 的
  Message / AgentLoop 插件会在本插件之后替换默认实现。
- **数据目录**：`storage.pluginDataDirectory(for: id)`，即 `<数据根目录>/<插件 ID>`；
  `ConversationStore` 初始化失败时保留默认内存实现，不阻塞内核启动。
- **数据迁移**：`PluginDataMigrating` + `legacyDataDirectoryNames = ["ConversationStore"]`，
  旧目录数据在迁移流程中被接管；v4 历史会话的迁移在后台启动（`onBoot` 不 await）。
- **事件双通道**：类型化 `KernelEvent` 广播 + 桥接为旧 NotificationCenter 通知
  （`lumiConversationsDidChange` 等），未迁移的消费者仍能刷新。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderConversation`、`ProviderStorage`、`ProviderProject` |
| `LumiProviderMessage` | `ProviderMessage`：消息读取与变更事件 |
| `LumiProviderToolManager` | `ProviderToolManager` |
| `LumiProviderAgentLoop` | `ProviderAgentLoop` |
| `LumiProviderLLMManager` | `LLMManaging`：默认模型 / 供应商回填 |
| `LumiSettings` | `ProviderSettingView`：注册「Conversations」设置入口 |
| `LumiKitLLM` | `KitLLM`：模型标识类型 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginConversationManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginConversationManager"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ConversationManagerPlugin()`。

### 使用示例

```swift
import PluginConversationManager

// 宿主装配插件：内部会替换内核默认的 ConversationManaging
try kernel.registerPlugin(ConversationManagerPlugin())

// 之后所有会话读写都走 SwiftData 持久化实现
let conversations = kernel.resolveProvider((any ConversationManaging).self)
let page = await conversations?.fetchConversationPage(
    limit: 50,
    beforeUpdatedAt: nil,
    beforeID: nil
)
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：CRUD 与乐观删除、分页查询与统计、观察者转移与 Provider 替换、
会话偏好（推理强度 / 语言 / 自动化等级）持久化、项目绑定、
v4 旧数据迁移与迁移进度、空标题一致性、标题 hydration。
