# PluginLLMProviderOpenAI

OpenAI 官方供应商插件：把 OpenAI 注册为可选的 LLM 供应商，走其 OpenAI 兼容端点，并把 `gpt-4o-mini` 设为轻量任务的推荐工具模型。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **仓库状态**：本包的源码已随 `refactor(chat): move shared chat plugins to LumiChat` 迁移到 LumiChat 仓库的 `Modules/PluginLLMProviderOpenAI/`，本目录当前只保留依赖解析产物 `Package.resolved`。下述内容依据迁移前的实现整理。

## Package

- Product: `PluginLLMProviderOpenAI`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 OpenAI 官方 API 接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，聊天链路即可经 LLM 管理器路由到 OpenAI。

### 核心类型

| 类型 | 说明 |
|------|------|
| `OpenAIProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `OpenAIProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL 与流式选项 |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `openai` |
| 显示名 | OpenAI |
| 描述 | GPT by OpenAI |
| 默认模型 | `gpt-4o` |
| 协议 | `.openAI` |
| base URL | `https://api.openai.com/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_OpenAI` |
| 推荐工具模型 | `gpt-4o-mini`（对话标题、上下文摘要等幕后调用用它） |
| 官网 | https://openai.com/ |

模型清单：

| 模型 id | 上下文 | 视觉 |
|---------|--------|------|
| `gpt-5` | 400K | 是 |
| `gpt-5-mini` | 400K | 是 |
| `gpt-4o` | 128K | 是 |
| `gpt-4o-mini` | 128K | 是 |
| `gpt-4-turbo` | 128K | 是 |
| `gpt-4` | 8K | 否 |
| `gpt-3.5-turbo` | 16K | 否 |

### 请求配置要点

`openAIConfiguration` 显式声明了几个与 OpenAI 官方行为相关的开关：

| 配置 | 值 | 含义 |
|------|----|------|
| `additionalHeaders` | `[:]` | 不额外注入请求头 |
| `includeUsageInStreamOptions` | `true` | 流式请求带上 usage 选项，以便统计 token |
| `returnsEmptyChunkWhenNoDelta` | `false` | 无增量时不产出空 chunk |
| `acceptsFunctionScopedToolCallID` | `false` | 不接受函数作用域的 tool call id |

### 装配流程

`OpenAIProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.openai`，`order = 100`，`policy = .alwaysOn`，描述为「注册 OpenAIProvider 到 LLM 管理器。」）在 `onBoot` 中：

1. 从内核解析 `LLMManaging`，解析不到则记 error 并返回；
2. 解析 `LLMNetworkProviding`，用其构造 `VendorAPIService`；
3. 创建 `OpenAIProvider` 并调用 `manager.register(_:)`。

### 目录结构

```text
Sources/PluginLLMProviderOpenAI/
├── OpenAIProviderPlugin.swift            # 装配插件
└── LLMProviders/
    └── OpenAIProvider.swift              # OpenAI 供应商元信息与请求配置
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderOpenAI"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderOpenAI"]),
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
import PluginLLMProviderOpenAI

// 注册插件
kernel.registerPlugin(OpenAIProviderPlugin())

guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "openai"))   // ["gpt-5", "gpt-5-mini", "gpt-4o", ...]

// 切换到 OpenAI
manager.select(providerID: "openai", model: nil, reason: .userSelected)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
