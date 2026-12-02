# PluginLLMProviderXiaomi

小米 MiMo 供应商插件：同时注册「小米 TokenPlan」与「小米 API」两个 OpenAI 兼容供应商，共享同一批 MiMo 模型。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderXiaomi`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把小米 MiMo 接入 Lumi 的供应商体系，一次注册两个 OpenAI 兼容供应商：TokenPlan（订阅套餐）与 API（按量计费），两者模型一致、计费通道不同。

### 核心类型

| 类型 | 说明 |
|------|------|
| `XiaomiProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册两个供应商 |
| `XiaomiProvider` | TokenPlan 供应商（套餐通道） |
| `XiaomiAPIProvider` | API 供应商（按量通道） |

### 供应商元信息

| 项 | `XiaomiProvider` | `XiaomiAPIProvider` |
|----|------------------|--------------------|
| provider id | `xiaomi` | `xiaomi-api` |
| 显示名 | Xiaomi TokenPlan | Xiaomi API |
| 描述 | Xiaomi TokenPlan AI Models | Xiaomi API AI Models |
| 默认模型 | `mimo-v2.6-pro` | `mimo-v2.6-pro` |
| 协议 | `.openAI` | `.openAI` |
| base URL | `https://token-plan-cn.xiaomimimo.com/v1/chat/completions` | `https://api.xiaomimimo.com/v1/chat/completions` |
| API Key 槽位 | `DevAssistant_ApiKey_Xiaomi` | `DevAssistant_ApiKey_XiaomiAPI` |
| 官网 | https://www.mi.com | https://www.mi.com |

两个供应商使用不同的 Keychain 槽位，API Key 需要分别配置。

模型清单（两者相同）：

| 模型 id | 上下文 | 视觉 | 工具调用 |
|---------|--------|------|----------|
| `mimo-v2.6-pro` | 1M | 是 | 是 |
| `mimo-v2.6-flash` | 1M | 是 | 是 |
| `mimo-v2.5-pro` | 1M | 是 | 是 |
| `mimo-v2.5` | 1M | 否 | 是 |
| `mimo-v2.5-tts` | 131K | 否 | 否 |
| `mimo-v2.5-tts-voiceclone` | 131K | 否 | 否 |
| `mimo-v2.5-tts-voicedesign` | 131K | 否 | 否 |

后三个是语音（TTS）模型，不支持视觉输入，也不支持工具调用。

### 装配流程

`XiaomiProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.xiaomi`，`order = 100`，`policy = .alwaysOn`，描述为「注册 XiaomiProvider 和 XiaomiAPIProvider 到 LLM 管理器。」）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后依次注册两个供应商。

### 目录结构

```text
Sources/PluginLLMProviderXiaomi/
├── XiaomiProviderPlugin.swift            # 装配插件
└── LLMProviders/
    ├── XiaomiProvider.swift              # TokenPlan 通道供应商
    └── XiaomiAPIProvider.swift           # API 通道供应商
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderXiaomi"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderXiaomi"]),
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
import PluginLLMProviderXiaomi

// 注册插件
kernel.registerPlugin(XiaomiProviderPlugin())

// onBoot 之后查询两个通道
guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "xiaomi"))      // TokenPlan 通道
print(manager.models(for: "xiaomi-api"))  // API 通道

// 切换到 TokenPlan 通道的 MiMo
manager.select(providerID: "xiaomi", model: "mimo-v2.6-pro", reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
