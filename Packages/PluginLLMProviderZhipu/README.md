# PluginLLMProviderZhipu

智谱（BigModel / GLM）供应商插件：同时注册「智谱 Coding Plan」与「智谱 API」两个供应商，分别走 Anthropic 兼容与 OpenAI 兼容协议。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderZhipu`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把智谱 GLM 接入 Lumi 的供应商体系：一次注册两个供应商，覆盖 GLM 编程套餐（Anthropic 兼容端点）与标准开放平台 API（OpenAI 兼容端点）。

### 核心类型

| 类型 | 说明 |
|------|------|
| `ZhipuProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册两个供应商 |
| `ZhipuCodingPlanProvider` | Coding Plan 供应商，`.anthropic` 协议 |
| `ZhipuProvider` | 标准 API 供应商，`.openAI` 协议 |

### 供应商元信息

| 项 | `ZhipuCodingPlanProvider` | `ZhipuProvider` |
|----|--------------------------|-----------------|
| provider id | `zhipu` | `zhipu-api` |
| 显示名 | 智谱 Coding Plan | 智谱 API |
| 描述 | Zhipu AI GLM (Anthropic-compatible) | Zhipu AI GLM (OpenAI-compatible) |
| 默认模型 | `glm-4.7` | `glm-4.7` |
| 协议 | `.anthropic` | `.openAI` |
| base URL | `https://open.bigmodel.cn/api/anthropic/v1/messages` | `https://open.bigmodel.cn/api/paas/v4/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_Zhipu` | `DevAssistant_ApiKey_ZhipuAPI` |
| 官网 | https://www.bigmodel.cn/ | https://www.bigmodel.cn/ |

模型清单：

| 模型 id | Coding Plan | API |
|---------|-------------|-----|
| `glm-5.2` | 1M，视觉 | 1M，视觉 |
| `glm-5.1` | 1M，视觉 | 1M，视觉 |
| `glm-5-turbo` | 1M，视觉 | 1M，视觉 |
| `glm-5` | 1M，视觉 | 1M，视觉 |
| `glm-4.7` | 128K | 128K |
| `glm-4.6` | 200K，视觉 | 200K，视觉 |
| `glm-4.5` | 128K，视觉 | 128K，视觉 |
| `glm-4.5-air` | 128K，视觉 | 128K，视觉 |

两个供应商使用不同的 Keychain 槽位，API Key 需要分别配置。

### 装配流程

`ZhipuProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.zhipu`，`order = 100`，`policy = .alwaysOn`，描述为「注册 ZhipuProvider 和 ZhipuCodingPlanProvider 到 LLM 管理器。」）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `ZhipuProvider` 与 `ZhipuCodingPlanProvider`。

### 目录结构

```text
Sources/PluginLLMProviderZhipu/
├── ZhipuProviderPlugin.swift             # 装配插件
└── LLMProviders/
    ├── ZhipuCodingPlanProvider.swift     # Coding Plan（Anthropic 兼容）
    └── ZhipuProvider.swift               # 标准 API（OpenAI 兼容）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderZhipu"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderZhipu"]),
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
import PluginLLMProviderZhipu

// 注册插件
kernel.registerPlugin(ZhipuProviderPlugin())

// onBoot 之后查询两个通道
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "zhipu"))      // Coding Plan 通道
print(manager.models(for: "zhipu-api"))  // 标准 API 通道

// 切换到 Coding Plan 通道的 GLM-5
manager.select(providerID: "zhipu", model: "glm-5", reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
