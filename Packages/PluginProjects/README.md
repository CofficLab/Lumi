# PluginProjects

项目管理插件，提供项目的添加、切换、持久化及与 LLM 上下文的集成。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginProjects`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心功能

| 功能 | 说明 |
|------|------|
| 项目管理 | 添加、列出、切换、删除项目，支持项目持久化 |
| 应用恢复 | 启动时自动恢复上次打开的项目 |
| 对话联动 | 切换对话时自动切换到该对话绑定的项目 |
| LLM 上下文注入 | 通过 `willSendToLLM` 钩子将当前项目路径注入 LLM 上下文 |
| 后台索引开关 | 在设置页顶部提供全局暂停后台索引的开关（对所有项目生效） |

### Agent 工具

| 工具 | 说明 |
|------|------|
| `list_projects` | 列出已保存的项目（名称、路径、最后使用时间） |
| `add_project` | 添加本地目录到项目列表（不切换当前项目） |
| `get_current_project` | 获取当前选中的项目名称和路径 |

### UI 贡献

| 位置 | 说明 |
|------|------|
| 标题栏 | 项目选择控件（`ControlView`） |
| 设置页 | 项目列表管理页 |
| 输入提示 | 无项目时显示「添加项目」提示胶囊 |

## 目录结构

```
Sources/PluginProjects/
├── ProjectsPlugin.swift        # 插件入口
├── Capabilities/               # 能力边界协议 + Adapter
│   ├── ProjectsProjectCapability.swift
│   └── ProjectRAGIndexingCapability.swift
├── Hooks/                      # 生命周期钩子
│   └── ProjectPathInjectionHook.swift
├── Models/                     # 数据模型
│   ├── ProjectEntry.swift
│   ├── LumiProject.swift
│   ├── ProjectStorageKind.swift
│   └── ProjectsStoreError.swift
├── Observers/                  # 事件订阅
│   ├── ProjectProvidingObserver.swift
│   ├── ProjectOpenedFilesPersistence.swift
│   ├── ProjectStorageActivationObserver.swift
│   └── ConversationProjectSyncObserver.swift
├── Services/                   # 业务服务
│   ├── ProjectsStore.swift
│   ├── ProjectsRuntime.swift
│   ├── ProjectsLegacyMigration.swift
│   └── ProjectStorageDetector.swift
├── Support/                    # 辅助
│   └── PluginLocalization.swift
├── Tools/                      # Agent 工具
│   ├── ListProjectsTool.swift
│   ├── AddProjectTool.swift
│   ├── GetCurrentProjectTool.swift
│   └── ProjectToolSupport.swift
├── ViewModels/                 # 视图模型
│   ├── ProjectsViewModel.swift
│   └── ProjectRAGIndexingViewModel.swift
└── Views/                      # SwiftUI 视图
    ├── ControlView.swift
    ├── SettingsView.swift
    ├── ListView.swift
    ├── RowView.swift
    ├── PopoverView.swift
    ├── ProjectStorageIcon.swift
    ├── ProjectStorageHint.swift
    └── ProjectRAGIndexingSection.swift
```

## 依赖

| 包 | 用途 |
|-----|------|
| `ProviderProject` | 项目管理的内核协议 |
| `ProviderProjectRAG` | RAG 检索能力协议 |
| `ProviderConversation` | 会话管理协议 |
| `ProviderStorage` | 存储能力协议 |
| `ProviderToolbar` | 标题栏控件协议 |
| `ProviderToolManager` | Agent 工具管理协议 |
| `ProviderSettingView` | 设置页协议 |
| `ProviderPromptSuggestion` | 输入提示协议 |
| `ProviderLifecycleHooks` | 生命周期钩子协议 |
| `KitAgentTool` | Agent 工具基础 |
| `KitLLM` | LLM 相关类型 |
| `KernelCore` | 内核容器 |
| `LumiUI` | UI 组件 |
| `LumiSettings` | 设置页组件 |
| `LumiLoggingKit` | 日志 |
| `LumiLocalizationKit` | 本地化 |

## 数据持久化

项目列表持久化在插件专属目录下：

```
~/Library/Application Support/com.coffic.Lumi/db_{debug|production}_v6/
└── com.coffic.lumi.plugin.projects/
    └── projects.plist
```

- 插件 ID：`com.coffic.lumi.plugin.projects`
- 历史目录名：`Projects`（通过 `PluginDataMigrating` 自动迁移）

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginProjects"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginProjects"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
