# PluginModelSelector

**模型选择器插件**：在 Chat 分区 Action Bar 提供「供应商 + 模型」选择按钮，弹出云端 / 本地模型浏览器，支持搜索、用量排序、自定义模型编辑与切换记录。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginModelSelector`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginModelSelector` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginModelSelector`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `ModelSelectorPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.model-selector`，`order = 82`，分类 `.core`，阶段 `.stable`，策略 `.alwaysOn` |
| `ModelSelectionCapability` / `ModelSelectionCapabilityAdapter` | 选择能力契约：按供应商+模型或模型 ID 选择、订阅会话事件、记录切换轨迹 |
| `ModelSelectorViewModel` | 选择器视图模型：供应商/模型列表、搜索过滤、当前选中项、下载状态、自定义模型增删、刷新模型列表 |
| `LLMProviderManagerBox` | SwiftUI 友好的观察包装器，同时订阅 LLM 注册表与选择能力的变化 |
| `ProviderUsageStore` / `ProviderUsageRecord` | 供应商使用次数与最近使用时间的持久化存储 |
| `ModelSwitchTimelineRecorder` / `ModelSwitchTimeline` | 模型切换事件的记录与消息摘要生成 |
| `ModelDownloadStatus` | 本地模型下载进度状态 |
| `ActionBarButton` | Action Bar 上的模型选择按钮（标签实时显示当前供应商 + 模型） |
| `ModelListView` / `ModelListItem` / `ProviderListView` / `ProviderListItem` | 模型与供应商列表视图 |
| `PopoverContent` / `ModelSelectorLayout` | 弹层内容与布局 |
| `UserModelsEditorView` | 自定义模型编辑视图 |
| `ModelSelectorToastCapabilityAdapter` | 轻量提示（Toast）能力适配 |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| Action Bar 条目 `com.coffic.lumi.plugin.model-selector.action-bar-button` | `ChatSectionProviding` | `placement: .actionLeading` |

### 行为要点

- **选择作用域**：有选中会话时写入该会话，无会话时落到全局设置；切换后记录时间线并向消息流插入切换摘要。
- **存储可降级**：缺少 `StorageProviding` 时供应商使用记录不持久化（仅内存），插件仍可用。
- **列表策略**：模型数量较多时才显示搜索栏；本地模型按 `ModelDownloadStatus` 展示下载进度；被标记为「工具模型」的条目有专门徽标。
- **自定义模型**：通过 `UserModelListProviding` 增删用户自定义模型，并支持重置回供应商默认列表。
- **模型速度**：弹窗每次打开时通过 `MessageManaging.modelSpeedStats(since:)` 聚合最近 30 天跨会话的 token 加权平均速度；有样本的模型在列表中显示 `tok/s` 标签（与 Chat 工具栏速度统计同口径，剔除一次性下发的不可信样本），无样本不显示。
- **可卸载**：`onShutdown` 取消视图模型订阅、移除 Action Bar 条目。

### 目录结构

```
Modules/PluginModelSelector/Sources/PluginModelSelector/
├── ModelSelectorPlugin.swift          # 插件入口
├── Capabilities/
│   ├── ModelSelectionCapability.swift
│   └── ModelSelectorToastCapability.swift
├── ViewModels/ModelSelectorViewModel.swift
├── Observers/LLMProviderManagerBox.swift
├── Support/
│   ├── ModelSwitchTimeline.swift / ModelSwitchTimelineRecorder.swift
│   ├── ModelDownloadStatus.swift / ProviderListLocalization.swift
├── ProviderUsageStore.swift
└── Views/
    ├── ActionBarButton.swift / PopoverContent.swift / ModelSelectorLayout.swift
    ├── ModelListView.swift / ModelListItem.swift
    ├── ProviderListView.swift / ProviderListItem.swift
    └── UserModelsEditorView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviders` → `ProviderChatSection` / `ProviderConversation` / `ProviderMessage` / `ProviderStorage` / `ProviderToast` | Action Bar 条目、会话、消息（切换摘要）、插件数据目录、提示 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging`：供应商与模型目录、当前选择 |
| `LumiKitLLM` → `KitLLM` | `LLMProviderInfo` / `LLMModelInfo` 模型 |
| `LumiKitUserModels` → `KitUserModels` | 用户自定义模型列表契约 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核契约、UI 组件、本地化、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginModelSelector", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import ProviderLLMManager

// 插件把模型选择按钮挂到 Chat 的 Action Bar
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
let providers = manager.allProviders()
let models = manager.models(for: manager.selectedProviderID ?? "")
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
