# PluginLLMManager

**LLM 供应商管理器插件**：用自研的 `CustomLLMManager` 替换内核默认的 `DefaultLLMManager`，统一管理供应商注册、模型列表、全局选中模型与请求路由，并为「API Key 缺失 / Keychain 读取失败」提供专用消息渲染。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `PluginLLMManager` | 插件入口（`SuperPlugin`），插件 ID `com.coffic.lumi.plugin.llm-manager`，`order = 5`，分类 `.core`，策略 `.alwaysOn` |
| `CustomLLMManager` | `LLMManaging` 实现，同时实现 `SuperLLMProvider`、`LLMStreamingProviding`：供应商注册表、模型查询、全局选中与请求路由 |
| `LLMManagerCapability` / `LLMManagerCapabilityAdapter` | 收敛后的最小能力协议与适配器，供 ViewModel / 渲染器使用（包内可见） |
| `ProviderAPIKeyViewModel` | API Key 面板状态源：Key 输入、可读性、保存结果、供应商信息 |
| `LLMProviderAPIKeyMessage` | API Key 类错误消息的判定规则与渲染类型常量 |
| `ProviderAPIKeyMissingView` / `ProviderAPIKeyAccessFailedView` | API Key 缺失 / 读取失败的提示视图 |
| `APIKeyMissingRenderer` / `APIKeyAccessFailedRenderer` | 消息渲染器（order 350 / 340，优先于 core-error-message 的 300） |

### 装配与执行顺序

`onBoot` 中完成三件事：

1. `kernel.unregisterProvider((any LLMManaging).self)`——注销 `DefaultProviderFactory` 预注册的默认实现，避免 `providerAlreadyRegistered`。
2. `kernel.registerProvider((any LLMManaging).self, manager)`——注册 `CustomLLMManager`，后续所有解析 `LLMManaging` 的插件（AgentLoop `order = 8`、各供应商插件 `order = 100`、模型选择 UI）统一使用本实现。
3. 向 `MessageRenderingProviding` 注册两个 API Key 渲染器。

`order = 5` 的原因：**必须早于 `PluginAgentLoop`**（`order = 8`，其 `onBoot` 会解析 `LLMManaging` 注入 AgentLoop），也**必须早于各供应商插件**（`order = 100`，供应商需要注册进本管理器）。

### 行为要点

- **供应商注册表**：`register(_:)` / `unregister(id:)` / `provider(id:)` / `allProviders()` / `models(for:)`；重复注册同一 provider ID 视为替换。
- **模型路由**：`modelID(providerID:model:)` 归一化模型 ID，`modelRoute(for:)` 返回所属供应商，`routedModel` 在请求的模型不属于目标供应商时回退到供应商默认模型。
- **全局选中持久化**：选中的 `LLMModelID` 写在 `UserDefaults`（键 `com.coffic.lumi.llmProviderManager.selectedModelID` 等），启动时恢复。
- **请求路由**：`complete(_:)` 与 `streamComplete(_:)` 支持 `routingOverride` 自定义路由；流式供应商缺失时回退到非流式 `complete`。请求里的 `providerID` 显式传递，避免切换对话时改写全局选中状态。
- **降级策略**：选中的供应商不可用时回退到第一个已注册供应商并记录日志；请求的供应商不存在时直接报错。
- **API Key 渲染**：`LLMProviderAPIKeyMessage` 判定三类错误——显式 `renderKind`、后缀匹配 `api-key-missing`、裸错误前缀 `Missing API key for:`，并兼容历史落库的 `missingAPIKey("...")` 文本。

### 目录结构

```
Sources/PluginLLMManager/
├── PluginLLMManager.swift                # 插件入口：替换 LLMManaging、注册渲染器
├── Managers/CustomLLMManager.swift       # 供应商注册、模型路由、选中持久化
├── Capabilities/LLMManagerCapability.swift  # 最小能力协议与适配器
├── ViewModels/ProviderAPIKeyViewModel.swift # API Key 面板状态
├── Messages/LLMProviderAPIKeyMessage.swift   # API Key 错误消息判定
├── Renderers/
│   ├── APIKeyMissingRenderer.swift
│   └── APIKeyAccessFailedRenderer.swift
├── Views/
│   ├── ProviderAPIKeyMissingView.swift
│   └── ProviderAPIKeyAccessFailedView.swift
├── Observers/
│   ├── SelectedConversationObserver.swift
│   └── ConversationProviderObserver.swift
└── Support/PluginLocalization.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 协议、`LLMModelID`、`LLMModelRoute`、`ModelSelectionReason`、`LLMManagerEvent` |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，对话与选中模型 |
| `LumiProviders` → `ProviderMessage` | `Message` 类型、`LLMErrorRenderKind` |
| `LumiProviderMessageRendering` → `ProviderMessageRendering` | `MessageRenderingProviding`，注册 API Key 渲染器 |
| `LumiKitLLM` → `KitLLM` | `SuperLLMProvider`、`LLMRequest`、`LLMResponse`、流式契约 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalization` / `LumiLogging` / `LumiKernel` | 本地化、日志、内核契约 |

```swift
dependencies: [
    .package(path: "../PluginLLMManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMManager"]),
]
```

### 使用示例

```swift
import PluginLLMManager

// 注册插件（由 Factory* 统一装配）
let plugin = PluginLLMManager()
kernel.registerPlugin(plugin)

// 之后所有插件都通过 LLMManaging 契约访问供应商
let manager = kernel.resolveProvider((any LLMManaging).self)!
let providers = manager.allProviders()
manager.select(providerID: providers[0].providerInfo.id, model: nil)
```

供应商插件把自己的实现注册进管理器：

```swift
try manager.register(MyProvider())
```

## Testing

From this package directory:

```sh
swift test
```
