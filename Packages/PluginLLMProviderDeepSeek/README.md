# PluginLLMProviderDeepSeek

DeepSeek 官方供应商插件：把 DeepSeek 注册为可选的 LLM 供应商，并预留了一个 Anthropic 兼容协议的变体。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderDeepSeek`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 DeepSeek 接入 Lumi 的供应商体系：默认注册 OpenAI 兼容协议的供应商；仓库里另有一个 Anthropic 兼容变体 `DeepSeekAnthropicProvider`，源码保留但当前在插件里注释停用。

### 核心类型

| 类型 | 说明 |
|------|------|
| `DeepSeekProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `DeepSeekProvider` | 当前启用的供应商：OpenAI 兼容协议 |
| `DeepSeekAnthropicProvider` | Anthropic 兼容变体（注册行被注释，需要时取消注释启用） |

### 供应商元信息

**`DeepSeekProvider`（启用中）**

| 项 | 值 |
|----|----|
| provider id | `deepseek` |
| 显示名 | DeepSeek |
| 默认模型 | `deepseek-flash` |
| 协议 | `.openAI` |
| base URL | `https://api.deepseek.com/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_DeepSeek` |

模型清单：
- `deepseek-flash`（显示名 `DeepSeek-V4.1-Flash`，上下文 1M，支持视觉）
- `deepseek-v4-pro`（显示名 `DeepSeek-V4-Pro-0813`，上下文 1M）

**`DeepSeekAnthropicProvider`（当前停用）**

| 项 | 值 |
|----|----|
| provider id | `deepseek-anthropic` |
| 显示名 | DeepSeek (Anthropic Format) |
| 默认模型 | `deepseek-flash` |
| 协议 | `.anthropic` |
| base URL | `https://api.deepseek.com/anthropic` |
| API Key 槽位 | `DevAssistant_ApiKey_DeepSeek` |

模型清单：`deepseek-v4-flash`（1M）、`deepseek-v4-pro`（1M）。

两个变体共用同一个 Keychain 槽位，因此 API Key 只需配置一次。

### 装配流程

`DeepSeekProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.deepseek`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册供应商数组；数组中 Anthropic 变体当前被注释。

### 目录结构

```text
Sources/PluginLLMProviderDeepSeek/
├── DeepSeekProviderPlugin.swift          # 装配插件
└── LLMProviders/
    ├── DeepSeekProvider.swift            # OpenAI 兼容供应商（启用中）
    └── DeepSeekAnthropicProvider.swift   # Anthropic 兼容供应商（注释停用）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderDeepSeek"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderDeepSeek"]),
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
import PluginLLMProviderDeepSeek

// 注册插件
kernel.registerPlugin(DeepSeekProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "deepseek"))   // ["deepseek-flash", "deepseek-v4-pro"]

// 切换到 DeepSeek
manager.select(providerID: "deepseek", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
