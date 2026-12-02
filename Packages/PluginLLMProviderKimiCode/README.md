# PluginLLMProviderKimiCode

Kimi Code（Moonshot 编程订阅套餐）供应商插件：把 Kimi Code 注册为可选的 LLM 供应商，默认走 OpenAI 兼容协议。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderKimiCode`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 Kimi Code 接入 Lumi 的供应商体系：默认注册 OpenAI 兼容协议的供应商；仓库里另有一个 Anthropic 兼容变体 `KimiCodeAnthropicProvider`，整个文件当前被注释停用。

### 核心类型

| 类型 | 说明 |
|------|------|
| `KimiCodeProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `KimiCodeProvider` | 当前启用的供应商：OpenAI 兼容协议 |
| `KimiCodeAnthropicProvider` | Anthropic 兼容变体（整份源码被 `/* ... */` 注释，需要时取消注释启用） |

### 供应商元信息

**`KimiCodeProvider`（启用中）**

| 项 | 值 |
|----|----|
| provider id | `kimi-code-openai` |
| 显示名 | Kimi Code (OpenAI) |
| 描述 | Kimi Code API via OpenAI-compatible endpoint. |
| 默认模型 | `k3` |
| 协议 | `.openAI` |
| base URL | `https://api.kimi.com/coding/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_KimiCode` |
| 官网 | https://www.moonshot.cn/ |

模型清单（均 `supportsVision: true`）：

| 模型 id | 显示名 | 上下文 |
|---------|--------|--------|
| `k3` | Kimi K3 | 1M |
| `k3-256k` | Kimi K3 256K | 256K |
| `kimi-for-coding` | Kimi K2.7 Code | 256K |
| `kimi-for-coding-highspeed` | Kimi K2.7 Code High Speed | 256K |

**`KimiCodeAnthropicProvider`（当前停用）**：provider id `kimi-code-anthropic`，协议 `.anthropic`，base URL `https://api.kimi.com/coding/v1/messages`，模型清单与 OpenAI 变体相同。

两个变体共用同一个 Keychain 槽位 `DevAssistant_ApiKey_KimiCode`，因此 API Key 只需配置一次。

### 装配流程

`KimiCodeProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.kimicode`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `KimiCodeProvider`；Anthropic 变体的注册行以注释保留。

### 目录结构

```text
Sources/PluginLLMProviderKimiCode/
├── KimiCodeProviderPlugin.swift          # 装配插件
└── LLMProviders/
    ├── KimiCodeProvider.swift            # OpenAI 兼容供应商（启用中）
    └── KimiCodeAnthropicProvider.swift   # Anthropic 兼容供应商（注释停用）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderKimiCode"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderKimiCode"]),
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
import PluginLLMProviderKimiCode

// 注册插件
kernel.registerPlugin(KimiCodeProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "kimi-code-openai"))   // ["k3", "k3-256k", "kimi-for-coding", ...]

// 切换到 Kimi Code
manager.select(providerID: "kimi-code-openai", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
