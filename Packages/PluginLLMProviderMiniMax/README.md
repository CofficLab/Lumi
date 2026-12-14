# PluginLLMProviderMiniMax

MiniMax Token Plan 供应商插件：注册 MiniMax 的 OpenAI 兼容供应商，支持远程模型列表刷新，并在聊天工具栏提供 Token Plan 配额 chip。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderMiniMax`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 MiniMax 接入 Lumi 的供应商体系，除注册供应商外还负责两件事：**动态模型池**（远程 `/v1/models` + 磁盘缓存 + 静态兜底）和 **Token Plan 配额展示**（聊天工具栏 chip）。

### 核心类型

| 类型 | 说明 |
|------|------|
| `MiniMaxProviderPlugin` | 装配插件：注册供应商、绑定存储、注册工具栏配额 chip |
| `MiniMaxOpenAIProvider` | 当前启用的供应商：OpenAI 兼容协议 + 远程模型列表 |
| `MiniMaxVendorModels` | 静态模型清单（三个模型的完整元信息） |
| `MiniMaxModelFamily` | 按模型 id 推断家族（M4.x / M3.x 1M、M2.x 204.8K）与上下文、视觉能力 |
| `MiniMaxRemoteModelListLoader` | 远程 `/v1/models` 拉取与合并逻辑 |
| `MiniMaxLocalStore` | 远程模型快照的内存 + 磁盘缓存（`models.json`，TTL 24h） |
| `TokenPlanService` | 配额查询：请求 `GET https://www.minimaxi.com/v1/token_plan/remains` |
| `TokenPlanStatus` / `TokenPlanData` | 配额状态与解析结果（`loading` / `success` / `authError` / `unavailable`） |
| `MiniMaxQuotaCapabilityAdapter` | 把 `LLMManaging` + `ConversationManaging` 收窄成「生效供应商」能力 |
| `MiniMaxSelectionGate` / `MiniMaxSelectionObserver` | 仅当选中 MiniMax 时渲染 chip，并驱动首刷 / 取消 |
| `TokenPlanViewModel` | chip 的视图模型，按 TTL 决定是否需要拉取 |
| `TokenPlanQuotaCard` / `TokenPlanQuotaList` / `TokenPlanQuotaGateView` / `TokenPlanToolbarView` / `TokenPlanDetailView` | 配额 chip 与详情 UI |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `minimax-tokenplan` |
| 显示名 | MiniMax |
| 描述 | MiniMax Token Plan via OpenAI-compatible API |
| 默认模型 | `MiniMax-M3.1-Flash` |
| 协议 | `.openAI` |
| base URL | `https://api.minimaxi.com/v1/chat/completions` |
| 额外推理档位 | `xhigh`、`max`（MiniMax 的 effort 档位比 OpenAI 兼容基线多两档，不透传会被静默丢弃） |
| 推荐工具模型 | `MiniMax-M3.1-Flash`（对话标题、上下文摘要等幕后调用用它，约为 M3 价格的 2.1 分之一） |
| API Key 槽位 | `DevAssistant_ApiKey_MiniMax` |

静态清单（`MiniMaxVendorModels.all`）只有三个模型，均 `supportsVision: true`、上下文 1M：
`MiniMax-M4`（2026-12-03 发布的旗舰）、`MiniMax-M3.1-Flash` 与 `MiniMax-M3`。上游 `/v1/models` 不返回上下文窗口与视觉能力，因此远程拉到的模型由 `MiniMaxModelFamily` 按 id 补全，避免退化成 32K 兜底预算。

### 动态模型池

模型来源按优先级分三层：

1. **远程模型池**：国内站 `GET /v1/models`，需 API Key，可手动刷新；
2. **磁盘缓存**：`models.json`，跨启动保留，拉取失败时兜底（TTL 24h，过期不删除旧值）；
3. **静态清单**：`MiniMaxVendorModels.all`，完全无网时兜底。

`availableModels` 覆写为静态清单与远程快照的合并（以静态清单为准），`usesRemoteModelList` 为 `true`，`refreshModels()` 拉取失败时抛错但保留旧模型池。

### Token Plan 配额 chip

- 配额查询端点 `GET https://www.minimaxi.com/v1/token_plan/remains`，超时 5 秒；任何失败都归类为 `authError` / `unavailable`，不向上抛错，不影响聊天主链路；
- chip 常驻注册在 `ChatSectionBarPlacement.toolbarTrailing`，但仅在「生效供应商」为 MiniMax 时渲染；
- 「生效供应商」= 对话钉选优先、否则回落到全局选中（与 AgentLoop 路由同一口径），由 `MiniMaxQuotaCapabilityAdapter` 收窄实现；
- `onShutdown` 中取消观察者、释放 ViewModel 并撤回工具栏条目。

### 协议变体

仓库中另有两个协议变体 `MiniMaxAnthropicProvider` 与 `MiniMaxResponsesProvider`，整份源码被注释停用（与 OpenAI 变体共享同一批模型与 API Key），需要时取消注释并在插件中重新注册即可。

### 目录结构

```text
Sources/PluginLLMProviderMiniMax/
├── MiniMaxProviderPlugin.swift            # 装配插件：注册供应商 + 工具栏配额 chip
├── MiniMaxLocalStore.swift                # 远程模型快照的内存 / 磁盘缓存
├── MiniMaxUITestingSupport.swift          # --lumi-ui-testing 下的桩网络与固定假 Key
├── Capabilities/
│   └── MiniMaxQuotaCapability.swift       # 「生效供应商」能力与适配器
├── LLMProviders/
│   ├── MiniMaxProviders.swift             # 供应商实现与协议变体（含停用变体）
│   ├── MiniMaxModelFamily.swift           # 家族推断：上下文窗口与视觉能力
│   └── MiniMaxRemoteModelList.swift       # 远程模型列表拉取 / 合并
├── Models/
│   ├── TokenPlanStatus.swift              # 配额状态、时段解析
│   └── TokenPlanModelDisplayConfig.swift  # 配额展示配置
├── Observers/
│   └── MiniMaxSelectionObserver.swift     # 选中 MiniMax 时驱动首刷 / 取消
├── Services/
│   └── TokenPlanService.swift             # 配额查询服务
├── Support/
│   ├── MiniMaxSharedConstants.swift       # API Key 槽位等共享常量
│   ├── PluginLocalization.swift           # 本地化入口
│   ├── TokenPlanPreviewFixtures.swift     # 预览用假数据
│   └── TokenPlanToolbarMetrics.swift      # 工具栏尺寸常量
├── ViewModels/
│   └── TokenPlanViewModel.swift           # chip 视图模型（TTL 判定）
└── Views/
    ├── TokenPlanQuotaGateView.swift       # chip 入口视图
    ├── TokenPlanQuotaCard.swift           # 单个配额卡片
    ├── TokenPlanQuotaList.swift           # 配额列表
    ├── TokenPlanToolbarView.swift         # 工具栏 chip
    └── TokenPlanDetailView.swift          # 配额详情
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderMiniMax"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderMiniMax"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、`VendorAPIService` |
| `LumiProviders` → `ProviderChatSection` / `ProviderConversation` / `ProviderStorage` | 聊天区工具栏条目（`ChatSectionProviding`）、对话钉选模型（`ConversationManaging`）、插件存储目录 |
| `LumiLocalization` → `LumiLocalizationKit` | 多语言文案 |
| `LumiUI` | SwiftUI 组件与样式 |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |

本包还打包了共享的 `../../Resources/Localizable.xcstrings` 资源。

### 使用示例

```swift
import KernelCore
import PluginLLMProviderMiniMax

// 注册插件
kernel.registerPlugin(MiniMaxProviderPlugin())

guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }

// 静态 + 远程合并后的模型池
print(manager.models(for: "minimax-tokenplan"))   // ["MiniMax-M4", "MiniMax-M3.1-Flash", "MiniMax-M3", ...]

// 切换到 MiniMax
manager.select(providerID: "minimax-tokenplan", model: nil, reason: .userSelected)

// 手动刷新远程模型列表
let provider = manager.provider(id: "minimax-tokenplan")
try await provider?.refreshModels()
```

## Testing

From this package directory:

```sh
swift test
```
