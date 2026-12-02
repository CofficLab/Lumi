# PluginLLMProviderFeifeimiao

Feifeimiao（feifeimiao.top）LLM API 网关的供应商插件：把 Feifeimiao 注册为可选的 LLM 供应商，走其 OpenAI 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderFeifeimiao`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 Feifeimiao 这个第三方中转网关接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，聊天链路即可通过 LLM 管理器路由到它。

### 核心类型

| 类型 | 说明 |
|------|------|
| `FeifeimiaoProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `FeifeimiaoProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `feifeimiao` |
| 显示名 | Feifeimiao |
| 默认模型 | `gpt-5.5` |
| 协议 | `.openAI`（OpenAI 兼容） |
| 类型 | `.relay`（中转网关） |
| base URL | `https://api.feifeimiao.top/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_Feifeimiao` |
| 官网 | https://feifeimiao.top |

模型清单（均 `supportsVision: true`）：`gpt-5.5`（1M）、`gpt-5.4`（1M）、`gpt-5.4-mini`（400K）、`gpt-5.3`（400K）、`gpt-5.2`（400K）。

### 装配流程

`FeifeimiaoProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.feifeimiao`，`order = 1000`，`policy = .alwaysOn`）在 `onBoot` 中：

1. 从内核解析 `LLMManaging`，解析不到则记 error 并返回；
2. 解析 `LLMNetworkProviding`，构造 `VendorAPIService`；
3. 创建 `FeifeimiaoProvider` 并调用 `manager.register(_:)`。

### 目录结构

```text
Sources/PluginLLMProviderFeifeimiao/
├── FeifeimiaoProviderPlugin.swift        # 装配插件
└── LLMProviders/
    └── FeifeimiaoProvider.swift          # 供应商元信息与 OpenAI 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderFeifeimiao"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderFeifeimiao"]),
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
import PluginLLMProviderFeifeimiao

// 注册插件
kernel.registerPlugin(FeifeimiaoProviderPlugin())

// onBoot 之后即可在管理器里查到 Feifeimiao
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.provider(id: "feifeimiao")?.providerInfo.displayName)  // "Feifeimiao"
print(manager.models(for: "feifeimiao"))                            // ["gpt-5.5", "gpt-5.4", ...]

// 切换到 Feifeimiao
manager.select(providerID: "feifeimiao", model: "gpt-5.5", reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
