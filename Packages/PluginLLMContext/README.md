# PluginLLMContext

**LLM 上下文插件**：为对话准备有界的 LLM 上下文（摘要 + 压缩块 + 微压缩），在 Chat 工具栏展示上下文占用，并提供上下文恢复工具。

> 说明：本包的实现已迁移到 `LumiChat` 包（`Modules/PluginLLMContext`），本目录仅保留文档；宿主通过 `LumiChat` 产品的 `PluginLLMContext` 依赖它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMContext`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `LLMContextPlugin` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.llm-context`，`order = 8`，分类 `.chat`，策略 `.alwaysOn` |
| `LLMContextProvider` | `LLMContextProviding` 实现：上下文准备、压缩块生成、历史查询、用量上报 |
| `AuxiliaryUsageLedger` | `LLMAuxiliaryUsageProviding` 实现：幕后用量账本 |
| `ContextSummaryStore` / `CompressionBlockStore` / `AuxiliaryUsageStore` | 摘要、压缩块与用量的持久化存储 |
| `CompressionBlock` | 压缩块模型：被折叠的上下文片段 |
| `ContextToolbarState` / `ContextToolbarData` | 工具栏状态与数据源（用量、历史、事件、幕后用量） |
| `ContextToolbarView` / `ContextPopover` | Chat 工具栏按钮与上下文详情弹层 |
| `ContextUsageRing` / `ContextUsageTrendView` / `ContextUsageHistory` | 上下文占用环、趋势图与历史曲线 |
| `ContextPopoverImageExporter` | 上下文弹层导出为图片 |
| `LLMContextTurnFinishedHook` | 回合结束钩子：后台刷新摘要 |
| `LLMContextConversationDeletionObserver` | 会话删除时清理压缩块、摘要与幕后用量 |
| `Microcompaction` | 微压缩：清理占位的大体积工具结果以省 token |

### 提供的工具

| 工具名 | 类型 | 说明 |
|--------|------|------|
| `context_status` | `ContextStatusTool` | 查看当前上下文占用与压缩状态 |
| `search_context` | `SearchContextTool` | 在被压缩的历史上下文里搜索 |
| `decompress_context` | `DecompressContextTool` | 按块解压被折叠的内容（解压产物写入插件目录的 `decompressed/`） |

### 装配的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| `LLMContextProvider` | `LLMContextProviding` | 先 `unregisterProvider` 再 `registerProvider` |
| `AuxiliaryUsageLedger` | `LLMAuxiliaryUsageProviding` | 幕后用量统计 |
| Chat 工具栏条目 `com.coffic.lumi.plugin.llm-context.context-toolbar-button` | `ChatSectionProviding` | `placement: .toolbarLeading`，`order = 85` |
| 三个上下文恢复工具 | `ToolManagerProviding` | 缺少 `ToolManagerProviding` 时只记日志、跳过注册，压缩本身照常工作 |

### 行为要点

- **持久化可降级**：从 `StorageProviding` 取插件数据目录建立摘要库、压缩块库与用量库；任一初始化失败就退化为内存实现并记录错误；缺少 `StorageProviding` 时三者都不持久化。
- **回合后刷新**：注册 `turnFinished` 钩子，在回合结束后后台刷新摘要（`scheduleBackgroundCompaction`），不阻塞当前回合。
- **上下文有界**：`prepareContext` 按 `LLMContextBudget` 准备上下文，超限时先折叠成压缩块，必要时再生成摘要；摘要路由优先使用轻量模型。
- **微压缩**：工具结果过大时清理部分结果并记录节省的 token 数。
- **会话删除清理**：会话被删除时 `purgeConversation` 清除压缩块与旧摘要，并移除对应会话的幕后用量（回归 #350）。
- **工具栏刷新策略**：弹层关闭时只做轻量刷新，弹层打开时才拉取完整历史与用量（回归 #1257）。

### 目录结构

```
Modules/PluginLLMContext/Sources/PluginLLMContext/
├── LLMContextPlugin.swift            # 插件入口
├── Providers/LLMContextProvider.swift # 上下文准备与压缩实现
├── Tools/
│   ├── ContextStatusTool.swift
│   ├── SearchContextTool.swift
│   └── DecompressContextTool.swift
├── Compression/
│   ├── CompressionEngine.swift / CompressionBlock.swift / CompressionBlockModel.swift
│   ├── CompressionBlockStore.swift
│   ├── ContextSummaryModel.swift / ContextSummaryStore.swift
│   └── Microcompaction.swift
├── AuxiliaryUsage/
│   ├── AuxiliaryUsageModel.swift / AuxiliaryUsageLedger.swift / AuxiliaryUsageStore.swift
├── UI/
│   ├── ContextToolbarView.swift / ContextToolbarState.swift / ContextToolbarData.swift
│   ├── ContextPopover.swift / ContextPopoverImageExporter.swift
│   ├── ContextUsageRing.swift / ContextUsageTrendView.swift / ContextUsageHistory.swift
│   └── ContextTokenFormatting.swift
├── Hooks/LLMContextTurnFinishedHook.swift
└── Observers/LLMContextConversationDeletionObserver.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderLLMContext` → `ProviderLLMContext` | `LLMContextProviding`、`LLMContextBudget`、`LLMAuxiliaryUsageProviding` 等契约 |
| `LumiProviders` → `ProviderConversation` / `ProviderChatSection` / `ProviderMessage` / `ProviderStorage` | 会话、Chat 工具栏条目、消息、插件数据目录 |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | 回合生命周期契约 |
| `LumiProviderLifecycleHooks` → `ProviderLifecycleHooks` | `turnFinished` 钩子 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging`，摘要与压缩使用的模型路由 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册三个恢复工具 |
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议 |
| `LumiKitLLM` → `KitLLM` | 模型描述与用量类型 |
| `LumiKernel` → `KernelCore` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核契约、UI 组件、本地化、日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginLLMContext", package: "LumiChat"),
    ]),
]
```

### 使用示例

```swift
import ProviderLLMContext

// 插件注册后，通过契约访问上下文能力
guard let context = kernel.resolveProvider((any LLMContextProviding).self) else { return }
let usage = await context.contextWindowUsage(for: conversationID)
print(usage?.usedTokens ?? 0, usage?.limit ?? 0)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
