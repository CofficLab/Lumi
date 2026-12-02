# PluginLLMProviderAiRouter

AiRouter（airouter.org）LLM 网关的供应商插件：把 AiRouter 注册为可选的 LLM 供应商，让聊天链路可以直接走 AiRouter 的 OpenAI 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderAiRouter`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包只做一件事：把一个 OpenAI 兼容的第三方网关（AiRouter）作为 LLM 供应商注册进内核的 LLM 管理器。

### 核心类型

| 类型 | 说明 |
|------|------|
| `AiRouterProviderPlugin` | 装配插件，`onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 并注册供应商 |
| `AiRouterProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，通过覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `airouter` |
| 显示名 | AiRouter |
| 默认模型 | `gpt-5` |
| 协议 | `.openAI`（OpenAI 兼容） |
| 类型 | `.relay`（中转网关） |
| base URL | `https://api.airouter.org/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_AiRouter` |
| 官网 | https://airouter.org |

模型清单（全部 `supportsVision: true`，上下文 400K；`gpt-5.4` 为 1M）：
`gpt-5.1-codex-max`、`gpt-5.2-codex`、`gpt-5.4-mini`、`gpt-5`、`gpt-5.1-codex-mini`、
`gpt-5.2`、`gpt-5.3-codex`、`gpt-5.4`、`gpt-5-codex`、`gpt-5.1`、`gpt-5.1-codex`。

### 装配流程

`AiRouterProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.airouter`，`order = 1000`，`policy = .alwaysOn`）在 `onBoot` 中：

1. 从内核解析 `LLMManaging`（LLM 供应商管理器），解析不到则记录 error 并直接返回；
2. 解析 `LLMNetworkProviding`，用其构造 `VendorAPIService`（统一走宿主网络栈，便于测试与代理）；
3. 创建 `AiRouterProvider` 并通过 `manager.register(_:)` 注册，注册失败不影响插件其它逻辑。

### 目录结构

```text
Sources/PluginLLMProviderAiRouter/
├── AiRouterProviderPlugin.swift          # 装配插件：解析内核依赖并注册供应商
└── LLMProviders/
    └── AiRouterProvider.swift            # AiRouter 供应商元信息与 OpenAI 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderAiRouter"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderAiRouter"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata` 与内核容器 `KernelCoreContainer` |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议（注册 / 查询 / 选中） |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、请求适配与 `VendorAPIService` |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |

### 使用示例

```swift
import KernelCore
import PluginLLMProviderAiRouter

// 1. 在应用启动时注册插件
let plugin = AiRouterProviderPlugin()
kernel.registerPlugin(plugin)

// 2. 插件 onBoot 完成后，AiRouter 已进入 LLM 管理器
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }

// 查看已注册的供应商与模型
print(manager.allProviders().map(\.providerInfo.id))   // [..., "airouter"]
print(manager.models(for: "airouter"))                 // ["gpt-5.1-codex-max", "gpt-5", ...]

// 3. 切换到 AiRouter（model 传 nil 表示使用默认模型）
manager.select(providerID: "airouter", model: nil, reason: .userSelected)
```

API Key 由设置界面写入 `DevAssistant_ApiKey_AiRouter` 槽位，供应商在发起请求时从 Keychain 解析。

## Testing

From this package directory:

```sh
swift test
```
