# PluginLLMProviderAnthropic

Anthropic（Claude AI）官方供应商插件：把 Anthropic 注册为可选的 LLM 供应商，走 Anthropic 原生 Messages 协议。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderAnthropic`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 Anthropic 官方 API 接入 Lumi 的供应商体系：注册一个 `.anthropic` 协议的供应商，并开启 prompt caching（提示词缓存），降低长会话的重复前缀开销。

### 核心类型

| 类型 | 说明 |
|------|------|
| `AnthropicProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `AnthropicProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `anthropicConfiguration` 提供 base URL 与 prompt caching 开关 |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `anthropic` |
| 显示名 | Anthropic |
| 描述 | Claude AI by Anthropic |
| 默认模型 | `claude-sonnet-4-20250514` |
| 协议 | `.anthropic`（Anthropic Messages） |
| base URL | `https://api.anthropic.com/v1/messages` |
| Prompt Caching | 开启（`enablesPromptCaching: true`） |
| API Key 槽位 | `DevAssistant_ApiKey_Anthropic` |
| 官网 | https://www.anthropic.com/ |

模型清单（均 `supportsVision: true`，上下文 200K）：
`claude-sonnet-4-20250514`、`claude-opus-4-20250514`、`claude-3-5-sonnet-20241022`、
`claude-3-5-sonnet-20240620`、`claude-3-opus-20240229`、`claude-3-sonnet-20240229`、
`claude-3-haiku-20240307`。

### 装配流程

`AnthropicProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.anthropic`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `AnthropicProvider`。

### 目录结构

```text
Sources/PluginLLMProviderAnthropic/
├── AnthropicProviderPlugin.swift         # 装配插件
└── LLMProviders/
    └── AnthropicProvider.swift           # 供应商元信息与 Anthropic 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderAnthropic"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderAnthropic"]),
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
import PluginLLMProviderAnthropic

// 注册插件
kernel.registerPlugin(AnthropicProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "anthropic"))   // ["claude-sonnet-4-20250514", "claude-opus-4-20250514", ...]

// 切换到 Anthropic
manager.select(providerID: "anthropic", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
