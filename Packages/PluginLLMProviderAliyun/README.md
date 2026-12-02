# PluginLLMProviderAliyun

阿里云百炼（DashScope）供应商插件：注册「Coding Plan」与「Token Plan」两个 Anthropic 兼容供应商，并支持用户自定义模型列表。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderAliyun`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把阿里云百炼接入 Lumi 的供应商体系，登记两个计费套餐各自独立的 Anthropic 兼容入口，并允许用户在设置界面追加自定义模型。

### 核心类型

| 类型 | 说明 |
|------|------|
| `AliyunProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖、绑定存储并注册两个供应商 |
| `AliyunProvider` | Coding Plan 供应商（Anthropic 兼容），实现 `UserModelListProviding` |
| `AliyunTokenPlanProvider` | Token Plan 供应商（Anthropic 兼容），实现 `UserModelListProviding` |
| `AliyunUserModelsStore` | 自定义模型列表的落盘存储（CodingPlan / TokenPlan 各一份文件） |

### 供应商元信息

| 项 | `AliyunProvider` | `AliyunTokenPlanProvider` |
|----|------------------|--------------------------|
| provider id | `aliyun` | `aliyun-tokenplan` |
| 显示名 | 阿里云 CodingPlan | 阿里云 TokenPlan |
| 描述 | 阿里云 DashScope Coding Plan | 阿里云 DashScope Token Plan (Anthropic-compatible) |
| 默认模型 | `qwen3.7-plus` | `auto` |
| 协议 | `.anthropic` | `.anthropic` |
| base URL | `https://coding.dashscope.aliyuncs.com/apps/anthropic/v1/messages` | `https://token-plan.cn-beijing.maas.aliyuncs.com/apps/anthropic/v1/messages` |
| Prompt Caching | 开启 | 开启 |
| API Key 槽位 | `DevAssistant_ApiKey_Aliyun` | `DevAssistant_ApiKey_AliyunTokenPlan` |

> 两个套餐的 API Key 槽位刻意分开：`apiKeyStorageKey` 只按 service + account 寻址，与 provider id 无关，共用槽位时在任一边保存 Key 都会覆盖另一边。

模型清单：

- **Coding Plan**：`qwen3.7-plus`(1M)、`qwen3.6-plus`(1M)、`qwen3.5-plus`(131K)、`qwen3-max-2026-01-23`(1M)、`qwen3-coder-next`(1M，不支持工具调用)、`qwen3-coder-plus`(1M，不支持工具调用)、`kimi-k2.5`(262K)、`glm-5`(1M)、`glm-4.7`(128K)、`MiniMax-M2.5`(204K)。
- **Token Plan**：`auto`(1M)、`qwen4-max`(1M)、`qwen3.8-max`(1M)、`qwen3.8-flash`(1M)、`qwen3.7-plus`(1M)、`qwen3.7-max`(1M)、`qwen3.6-flash`(1M)、`qwen-image-3.0-pro`(32K)、`wan2.7-image`(32K)、`wan2.7-image-pro`(32K)、`decision-model-preview`(1M)、`deepseek-v4.1-flash-1017`(131K)、`deepseek-v4.1-flash`(131K)、`deepseek-v4-pro-0813`(131K)、`deepseek-v4-pro`(131K)、`deepseek-v4-flash-0731`(131K)、`glm-5.3`(1M)、`glm-5.2`(1M)。

其中 `qwen3.7-plus`、`qwen3.6-plus`、`qwen3.5-plus`、`kimi-k2.5` 以及 Token Plan 侧的 `qwen4-max`、`qwen3.8-max`、`qwen3.8-flash`、`qwen3.7-plus`、`qwen3.6-flash`、`qwen-image-3.0-pro`、`deepseek-v4.1-flash-1017`、`deepseek-v4.1-flash` 声明支持视觉输入。

### 用户自定义模型

两个供应商都实现 `KitUserModels` 的 `UserModelListProviding`：

| 成员 | 说明 |
|------|------|
| `userDefinedModelIDs` | 已添加的自定义模型 id 集合 |
| `userDefinedModels` | 已添加的自定义模型列表 |
| `addUserModel(_:)` / `removeUserModel(id:)` / `resetUserModels()` | 增删与重置自定义模型 |

`availableModels` 覆写为「内置模型 + 用户模型」：用户自定义模型优先级最高——同 id 覆盖内置条目，其余追加在列表末尾。

`AliyunUserModelsStore` 的落盘约定：

| 文件名 | 归属 |
|--------|------|
| `custom-models.json` | Coding Plan |
| `custom-models-tokenplan.json` | Token Plan |

落盘位置是 `<pluginID>/<fileName>`，与远程模型快照彼此独立，不会被任何模型刷新流程覆盖。写入策略是「先落盘再更新内存」，采用临时文件 + `replaceItemAt` 的原子写；磁盘内容损坏时只记日志并返回空列表，不删除文件。

### 装配流程

`AliyunProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.aliyun`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中：

1. 解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService`；
2. 解析 `StorageProviding`，注入给两个供应商的用户模型存储（`configureUserModels(storage:)`），存储缺失时降级为纯内存；
3. 注册 `AliyunProvider` 与 `AliyunTokenPlanProvider`。

### 目录结构

```text
Sources/PluginLLMProviderAliyun/
├── AliyunProviderPlugin.swift             # 装配插件
├── UserModelsStore.swift                  # 自定义模型列表存储（原子写、损坏容错）
└── LLMProviders/
    ├── AliyunProvider.swift               # Coding Plan 供应商
    └── AliyunTokenPlanProvider.swift      # Token Plan 供应商
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderAliyun"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderAliyun"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、`VendorAPIService` |
| `LumiProviders` → `ProviderNetwork` / `ProviderStorage` | 网络与存储能力（`StorageProviding` 用于落盘自定义模型） |
| `LumiKitUserModels` → `KitUserModels` | `UserModelListProviding` 协议与用户模型类型 |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |

### 使用示例

```swift
import KernelCore
import PluginLLMProviderAliyun

// 注册插件
kernel.registerPlugin(AliyunProviderPlugin())

guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "aliyun"))         // Coding Plan 通道
print(manager.models(for: "aliyun-tokenplan")) // Token Plan 通道

// 切换到 Token Plan 通道
manager.select(providerID: "aliyun-tokenplan", model: "auto", reason: .userSelected)
```

```swift
import KitUserModels

// 追加一个自定义模型（写入 custom-models.json）
let provider = AliyunProvider()
try provider.addUserModel(
    LLMModelInfo(id: "my-custom-qwen", contextWindowSize: 131_072, supportsVision: false)
)
// 内置模型 + 自定义模型
print(provider.availableModels)
```

## Testing

From this package directory:

```sh
swift test
```
