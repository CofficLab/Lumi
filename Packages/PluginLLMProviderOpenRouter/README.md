# PluginLLMProviderOpenRouter

OpenRouter 多供应商聚合路由的供应商插件：把 OpenRouter 注册为可选的 LLM 供应商，走其 OpenAI 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderOpenRouter`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 OpenRouter 接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，模型 id 使用 OpenRouter 的 `厂商/模型` 命名（如 `anthropic/claude-opus-4-5-20251101`），因此可以在一个供应商下访问多家上游模型。

### 核心类型

| 类型 | 说明 |
|------|------|
| `OpenRouterProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `OpenRouterProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `openrouter` |
| 显示名 | OpenRouter |
| 默认模型 | `alibaba/qwen3.5-397b` |
| 协议 | `.openAI`（OpenAI 兼容） |
| 类型 | `.relay`（聚合路由） |
| base URL | `https://openrouter.ai/api/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_OpenRouter` |
| 官网 | https://openrouter.ai/ |

模型清单（`支持视觉` 标注为「是」的条目支持图片输入）：

| 模型 id | 上下文 | 视觉 |
|---------|--------|------|
| `alibaba/qwen3.5-397b` | 131K | 否 |
| `anthropic/claude-haiku-4-5-20251001` | 200K | 是 |
| `anthropic/claude-opus-4-5-20251101` | 200K | 是 |
| `anthropic/claude-sonnet-4-5-20250929` | 200K | 是 |
| `bytedance-seed/seedream-4.5` | 32K | 是 |
| `deepseek/deepseek-v3.1` | 1M | 否 |
| `google/gemma-3-27b-it:free` | 131K | 是 |
| `google/gemini-pro-2.5` | 1M | 是 |
| `meta-llama/llama-3.3-70b-instruct` | 131K | 否 |
| `minimax/minimax-m2.1` | 204K | 否 |
| `minimax/minimax-m2.5:free` | 204K | 否 |
| `nvidia/nemotron-3-super-120b-a12b:free` | 131K | 否 |
| `openai/gpt-4o` | 128K | 是 |
| `openai/gpt-5` | 400K | 是 |
| `openai/gpt-5-mini` | 400K | 是 |
| `openai/gpt-oss-20b:free` | 131K | 否 |
| `qwen/qwen3.6-plus` | 1M | 是 |
| `stepfun/step-3.5-flash:free` | 256K | 是 |
| `z-ai/glm-4.5-air:free` | 131K | 是 |

### 装配流程

`OpenRouterProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.openrouter`，`order = 100`，`policy = .alwaysOn`，描述为「注册 OpenRouterProvider 到 LLM 管理器。」）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `OpenRouterProvider`。

### 目录结构

```text
Sources/PluginLLMProviderOpenRouter/
├── OpenRouterProviderPlugin.swift        # 装配插件
└── LLMProviders/
    └── OpenRouterProvider.swift          # 供应商元信息与 OpenAI 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderOpenRouter"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderOpenRouter"]),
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
import PluginLLMProviderOpenRouter

// 注册插件
kernel.registerPlugin(OpenRouterProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "openrouter"))   // ["alibaba/qwen3.5-397b", "anthropic/...", ...]

// 切换到 OpenRouter 并指定模型
manager.select(
    providerID: "openrouter",
    model: "anthropic/claude-opus-4-5-20251101",
    reason: .userSelected
)
```

## Testing

From this package directory:

```sh
swift test
```
