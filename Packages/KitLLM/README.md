# KitLLM

Lumi 的 LLM 供应商接入 Kit 包：定义供应商协议、请求/响应模型、流式协议与 API Key 管理，
并内置 OpenAI 兼容 / Anthropic 兼容两套适配器，供各供应商插件继承复用。

> 说明：本包的实现已迁移到远程仓库 `lumi-softworks/LumiKitLLM`（当前消费版本 1.4.0），
> Lumi 仓库中通过 SwiftPM 远程依赖引入；本目录仅保留本文档。

## Package

- Product: `KitLLM`（远程 package 名 `LumiKitLLM`）
- Platform: macOS 14+, iOS 17+, visionOS 1+
- Swift tools: 6.0

## 提供什么

### 契约层（Contracts）

| 类型 | 职责 |
| --- | --- |
| `SuperLLMProvider` | 供应商协议：`providerID`、`providerInfo`、`availableModels`、`refreshModels()`、`usesRemoteModelList`、`lastModelSyncDate`、`complete(_:)`、`hasApiKey()`、`getApiKey()`、`resolveAPIKey()`、`setApiKey(_:)`、`setApiKeyReportingErrors(_:)`、`removeApiKey()` |
| `LLMProviderInfo` | 供应商元数据：`id`、`displayName`、`description`、`defaultModel`、`models`、`isLocal`、`providerType`、`websiteURL`、`apiFormat`、`apiKeyStorageKey`、`recommendedUtilityModel` |
| `LLMModelInfo` | 模型信息：`id`、`displayName`、`contextWindowSize`、`minimumMemoryBytes`、`downloadSizeBytes`、`supportsStreaming` / `supportsVision` / `supportsTools`、`isRetired`、`reasoning` |
| `LLMModelID` | 「供应商 + 模型」复合标识（`RawRepresentable`，形如 `provider/model`） |
| `LLMProviderType` / `LLMProviderAPIFormat` | 供应商类型与 API 形态枚举 |
| `LLMReasoningCapability` | 推理能力：`supportedEfforts`、`offStrategy`、`supportsDisabling`、`degradesToLowestEffort`、`lowestEffort` |
| `LLMModelResidencyProviding` | 模型驻留协议（本地模型所在位置） |
| `LLMModelDownloadProviding` | 模型下载协议：`LLMModelDownloadStatus`、`LLMModelDownloadProgress`、`LLMModelDownloadState` |

### 核心层（Core）

| 类型 | 职责 |
| --- | --- |
| `LLMRequest` / `LLMResponse` / `LLMMessage` / `LLMToolCall` / `LLMFunctionSchema` / `MessageRole` | 请求与响应模型（含工具调用、思考块、图片、token 统计） |
| `LLMStreamChunk` / `LLMStreamingProviding` | 流式响应模型与流式协议 |
| `LLMStreamTiming` / `LLMStreamTimingRecorder` | 流式时延统计（首 token 时延、总时长） |
| `LLMErrorRenderInfo` | 错误渲染信息 |
| `LLMProviderError` | 供应商错误类型 |
| `DefaultLLMProviding` | 默认实现（测试与占位用） |

### 基类与适配器（Base / Adapters）

| 类型 | 职责 |
| --- | --- |
| `VendorLLMProvider` | 供应商基类（`SuperLLMProvider` + `LLMStreamingProviding`），内置 API Key 存取、请求体构造、模型列表与重试策略 |
| `OpenAICompatibleProviderAdapter` / `OpenAICompatibleProviderConfiguration` / `OpenAICompatibleResponseModels` / `OpenAICompatibleProviderError` | OpenAI 兼容协议适配 |
| `AnthropicCompatibleProviderAdapter` / `AnthropicCompatibleProviderConfiguration` / `AnthropicCompatibleResponseModels` / `AnthropicCompatibleProviderError` | Anthropic 兼容协议适配 |
| `VendorAPIService` | HTTP 发送层：`sendChatRequest`、`sendJSON`、`send(request:)`、`sendStreamingChatRequest` |
| `LLMNetworkProviding` | 网络层协议（便于测试注入） |
| `VendorAPIKeyTools` | API Key 存取：`resolve(storageKey:displayName:)`、`has`、`get`、`set`、`setReportingErrors`、`remove`；错误 `VendorAPIKeyStorageError` |
| `APIKeyMemoryCache` / `ImageBase64Cache` | 内存缓存 |
| `ProviderHTTPErrorParser` / `VendorLLMHTTPErrorParsing` / `HTTPRetryAfter` / `ProviderRetryDecision` / `ProviderRetryBackoff` | HTTP 错误解析与重试决策 |
| `ToolCallArgumentsParser` / `LLMToolNameSanitizer` / `LLMToolSchemaProviding` / `NormalizedSchemaProviding` | 工具调用参数解析、工具名清洗与 schema 归一化 |
| `VisionMessageContentBuilder` / `MessageImage` | 视觉消息内容构造 |
| `LLMGenerationOptionsApplier` / `LLMConfig` / `ResponseTokenUsage` / `CoreModels` | 生成选项、配置与用量模型 |

### 行为要点

- **模型列表绝不置空**：静态供应商用 `providerInfo.models`；远程供应商返回
  「远程快照 / 缓存 / 静态基线」的合并结果，实现约定是不用空列表覆盖已有模型池。
- **API Key 三态**：默认实现把 Key 存在 Keychain（`VendorAPIKeyTools`），
  `resolveAPIKey()` 对未配置抛出 `VendorAPIError.missingAPIKey`；
  `setApiKeyReportingErrors` 用于把「凭据未落盘」如实报告给用户。
- **协议要求 vs 扩展默认**：`SuperLLMProvider` 的关键方法声明为协议要求，
  保证对存在类型调用时能动态派发到具体供应商的实现。
- **重试策略集中**：HTTP 错误解析、`Retry-After` 解析、退避时长计算都在 Adapters 层，
  供应商只覆盖配置。
- **流式时延可观测**：`LLMStreamTimingRecorder` 记录首输出时延与流式总时长。

### 目录结构

```
Sources/KitLLM/
├── Contracts/    # 供应商协议与元数据模型
├── Core/         # 请求/响应模型、流式协议、时延统计
├── Base/         # VendorLLMProvider 基类与请求体构造
├── Adapters/     # OpenAI / Anthropic 兼容适配、错误解析、重试、工具 schema
└── Support/      # HTTP 发送、API Key 存取、缓存
```

## 依赖与集成

- `LumiKitKeychain` → `KitKeychain`：API Key 的钥匙串存取。
- `LumiKitAgentTool` → `KitAgentTool`：工具挂起载荷的契约判据（`ToolSuspensionKind`）。

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiKitLLM.git", from: "1.4.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "KitLLM", package: "LumiKitLLM"),
    ]),
]
```

### 使用示例

```swift
import KitLLM

// 1) 定义供应商元数据
let info = LLMProviderInfo(
    id: "my-vendor",
    displayName: "My Vendor",
    description: "自建网关",
    defaultModel: "my-model",
    models: [
        LLMModelInfo(
            id: "my-model",
            displayName: "My Model",
            contextWindowSize: 128_000,
            supportsStreaming: true,
            supportsVision: false,
            supportsTools: true
        )
    ],
    isLocal: false,
    providerType: .cloudService,
    apiFormat: .openAI,
    apiKeyStorageKey: "my-vendor-key"
)

// 2) 继承基类实现一个供应商
final class MyVendorProvider: VendorLLMProvider {
    override var openAIConfiguration: OpenAICompatibleProviderConfiguration? {
        OpenAICompatibleProviderConfiguration(baseURL: "https://api.example.com/v1")
    }
    override func resolveAPIKey() throws -> String {
        try VendorAPIKeyTools.resolve(storageKey: providerInfo.apiKeyStorageKey, displayName: providerInfo.displayName)
    }
}

let provider = MyVendorProvider(info: info)

// 3) 发起一次非流式请求
let response = try await provider.complete(
    LLMRequest(conversationID: conversationID, messages: [LLMMessage(role: .user, content: "你好")])
)
print(response.content)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiKitLLM.git
cd LumiKitLLM && swift test
```
