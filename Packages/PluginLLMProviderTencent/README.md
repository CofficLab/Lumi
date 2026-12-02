# PluginLLMProviderTencent

腾讯云 TokenHub 供应商插件：把腾讯云 TokenHub 注册为可选的 LLM 供应商，走其 OpenAI Chat Completions 兼容端点。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderTencent`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把腾讯云 TokenHub 接入 Lumi 的供应商体系：注册一个 OpenAI 兼容供应商，模型清单覆盖混元、Kimi、DeepSeek、GLM、MiniMax、Qwen 等腾讯云在售模型。

### 核心类型

| 类型 | 说明 |
|------|------|
| `TencentProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `TokenHubProvider` | 供应商实现，继承 `KitLLM` 的 `VendorLLMProvider`，覆写 `openAIConfiguration` 提供 base URL |

### 供应商元信息

| 项 | 值 |
|----|----|
| provider id | `tencent` |
| 显示名 | 腾讯云 TokenHub |
| 描述 | Tencent Cloud TokenHub |
| 默认模型 | `hy4-preview` |
| 协议 | `.openAI`（Chat Completions 兼容） |
| base URL | `https://tokenhub.tencentmaas.com/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_Tencent` |
| 官网 | https://cloud.tencent.com/product/tokenhub |

模型清单：

| 分组 | 模型 id（显示名） |
|------|------------------|
| 文本生成 | `hy4-preview`、`hy3` (Hy3)、`kimi-k3` (Kimi K3)、`kimi-k2.7-code`、`kimi-k2.7-code-highspeed`、`kimi-k2.5`、`deepseek-v4-pro-202606`、`deepseek-v4-pro-0813`、`deepseek-v3.2`、`glm-5.3`、`glm-5.2`、`glm-5.1`、`glm-5`、`glm-5-turbo`、`minimax-m3`、`minimax-m2.7`、`qwen3.5-plus`、`deepseek-v4-flash`、`deepseek-v4-flash-0731`、`hy-mt2-pro` |
| 多模态理解 | `deepseek/deepseek-v4-flash-vision-exp`、`hy-vision-2.0-instruct`、`glm-5.3-flash` |

其中 `kimi-k3`、`minimax-m3` 与多模态理解分组的三个模型声明 `supportsVision: true`；`hy-vision-2.0-instruct` 上下文为 44K，其余多为 128K / 256K / 1M。

> 清单只收录支持 Chat Completions 的模型：图像、视频、3D、语音等模型走各自专用协议，放入聊天供应商清单会继承流式 / 工具默认能力，选中后请求发往 Chat Completions 必然报协议或能力错误。

### 装配流程

`TencentProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.tencent`，`order = 100`，`policy = .alwaysOn`，描述为「注册 TokenHubProvider 到 LLM 管理器。」）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `TokenHubProvider`。

### 目录结构

```text
Sources/PluginLLMProviderTencent/
├── TencentProviderPlugin.swift           # 装配插件
└── LLMProviders/
    └── TokenHubProvider.swift            # 腾讯云 TokenHub 供应商元信息
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderTencent"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderTencent"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、`VendorAPIService` |

（本包未依赖 `LumiLogging`，插件日志直接使用 `os.Logger`。）

### 使用示例

```swift
import KernelCore
import PluginLLMProviderTencent

// 注册插件
kernel.registerPlugin(TencentProviderPlugin())

// onBoot 之后查询供应商
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "tencent"))   // ["hy4-preview", "hy3", "kimi-k3", ...]

// 切换到腾讯云 TokenHub
manager.select(providerID: "tencent", model: nil, reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
