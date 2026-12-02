# PluginLLMProviderMegaLLM

MegaLLM（megallm.io）聚合网关的供应商插件：把 MegaLLM 注册为可选的 LLM 供应商，走其 OpenAI 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderMegaLLM`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 MegaLLM 聚合网关接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，供聊天链路路由使用。该网关同时代理多家上游模型，因此模型清单里混有 OpenAI、Claude、DeepSeek、Grok、Llama、Qwen 等系列。

### 核心类型

| 类型 | 说明 |
|------|------|
| `MegaLLMProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `MegaLLMProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `megallm` |
| 显示名 | MegaLLM |
| 默认模型 | `gpt-5-mini` |
| 协议 | `.openAI`（OpenAI 兼容） |
| 类型 | `.relay`（中转网关） |
| base URL | `https://ai.megallm.io/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_MegaLLM` |
| 官网 | https://megallm.io |

模型清单：

| 模型 id | 上下文 | 视觉 |
|---------|--------|------|
| `alibaba-qwen3.5-397b` | 131K | 否 |
| `claude-haiku-4-5-20251001` | 200K | 是 |
| `claude-opus-4-5-20251101` | 200K | 是 |
| `claude-opus-4-6` | 200K | 是 |
| `claude-sonnet-4-5-20250929` | 200K | 是 |
| `claude-sonnet-4-6` | 200K | 是 |
| `deepseek-ai/deepseek-v3.1` | 128K | 否 |
| `grok-4.1-fast-reasoning` | 1M | 是 |
| `gpt-5-mini` | 400K | 是 |
| `gpt-5.3-codex` | 400K | 是 |
| `llama3.3-70b-instruct` | 131K | 否 |
| `minimaxai/minimax-m2.1` | 200K | 否 |
| `newclaude-opus-4-6` | 200K | 是 |

### 装配流程

`MegaLLMProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.megallm`，`order = 1000`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `MegaLLMProvider`。

### 目录结构

```text
Sources/PluginLLMProviderMegaLLM/
├── MegaLLMProviderPlugin.swift           # 装配插件
└── LLMProviders/
    └── MegaLLMProvider.swift             # 供应商元信息与 OpenAI 兼容配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderMegaLLM"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderMegaLLM"]),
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
import PluginLLMProviderMegaLLM

// 注册插件
kernel.registerPlugin(MegaLLMProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "megallm"))   // ["gpt-5-mini", "gpt-5.3-codex", ...]

// 切换到 MegaLLM
manager.select(providerID: "megallm", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
