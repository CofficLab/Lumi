# PluginLLMProviderHyperAPI

HyperAPI（hyperapi.cc）LLM 路由的供应商插件：把 HyperAPI 注册为可选的 LLM 供应商，走其 OpenAI 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderHyperAPI`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 HyperAPI 路由接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，供聊天链路路由使用。

### 核心类型

| 类型 | 说明 |
|------|------|
| `HyperAPIProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `HyperAPIProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `hyperapi` |
| 显示名 | HyperAPI |
| 默认模型 | `gpt-5` |
| 协议 | `.openAI`（OpenAI 兼容） |
| 类型 | `.relay`（中转网关） |
| base URL | `https://hyperapi.cc/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_HyperAPI` |
| 官网 | https://hyperapi.cc |

模型清单（均 `supportsVision: true`；除 `gpt-5.4` 为 1M 外，其余为 400K）：
`gpt-5.1-codex-max`、`gpt-5.2-codex`、`gpt-5.4-mini`、`gpt-5`、`gpt-5.1-codex-mini`、
`gpt-5.2`、`gpt-5.3-codex`、`gpt-5.4`、`gpt-5-codex`、`gpt-5.1`、`gpt-5.1-codex`。

### 装配流程

`HyperAPIProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.hyperapi`，`order = 1000`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `HyperAPIProvider`。

### 目录结构

```text
Sources/PluginLLMProviderHyperAPI/
├── HyperAPIProviderPlugin.swift          # 装配插件
└── LLMProviders/
    └── HyperAPIProvider.swift            # 供应商元信息与 OpenAI 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderHyperAPI"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderHyperAPI"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、`VendorAPIService` |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |

### 使用示例

```swift
import KernelCore
import PluginLLMProviderHyperAPI

// 注册插件
kernel.registerPlugin(HyperAPIProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "hyperapi"))   // ["gpt-5.1-codex-max", "gpt-5", ...]

// 切换到 HyperAPI
manager.select(providerID: "hyperapi", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
