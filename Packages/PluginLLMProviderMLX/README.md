# PluginLLMProviderMLX

MLX 本地模型供应商插件：在 Apple Silicon 上从 Hugging Face 下载并运行 MLX 量化模型，作为「本地供应商」接入 Lumi 的 LLM 体系。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderMLX`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包实现完整的本地模型能力：**模型注册表**（哪些模型可下载）、**下载管理**（断点续传、限速、暂停、删除）、**运行时推理**（MLXLLM / MLXVLM 本地生成与流式输出），并按模型系列注册多个本地供应商。

### 核心类型

| 类型 | 说明 |
|------|------|
| `MLXProviderPlugin` | 装配插件（`PluginDataMigrating`）：绑定存储目录、注册 11 个本地供应商、`onShutdown` 注销与卸载 |
| `MLXProviderCatalog` | 模型注册表：`registrations` 全量清单 + 按供应商 / 系列 / 内存筛选 |
| `MLXModelRegistration` | 单个模型元信息：Hugging Face id、显示名、系列、供应商 id、上下文窗口、最低内存、下载体积、视觉 / 工具能力 |
| `MLXProviderBase` | 本地供应商基类：统一模型列表、非流式收敛、流式会话复用 |
| `MLXRuntime` | 推理运行时：模型容器、交互会话与 KV 缓存复用、驻留判定 |
| `MLXDownloadManager` | 下载管理器：进度、暂停 / 续传 / 取消、限速、删除已下载模型 |
| `MLXModelPaths` | 模型目录布局（`models/<org>/<name>`） |
| `MLXProviderRuntime` | 插件运行时配置（存储目录注入，测试进程下未注入即失败） |
| `MLXProviderError` | 错误类型：平台不支持、模型未注册、下载 / 加载 / 生成失败、工具调用被拒绝 |
| `MLXTokenizerAdapter` | 分词器适配 |
| `MLXPhaseText` | 阶段文案本地化（加载模型 / 处理提示词），绑定本包资源 bundle |
| `MLXChatMessages` / `MLXSessionContinuation` / `MLXSessionImageStore` / `MLXModelSession` | 消息转换、会话续写、图片存储与模型容器管理 |

### 本地供应商

`MLXProviderPlugin.onBoot` 注册 11 个供应商，每个对应一个系列：

| 供应商类 | provider id | 系列 |
|----------|-------------|------|
| `QwenMLXProvider` | `mlx-qwen` | Qwen |
| `LlamaMLXProvider` | `mlx-llama` | Llama |
| `MistralMLXProvider` | `mlx-mistral` | Mistral |
| `GemmaMLXProvider` | `mlx-gemma4` | Gemma |
| `DeepSeekMLXProvider` | `mlx-deepseek` | DeepSeek |
| `CoderMLXProvider` | `mlx-coder` | Coder |
| `MicrosoftMLXProvider` | `mlx-microsoft` | Microsoft |
| `GPTOSSMLXProvider` | `mlx-gptoss` | GPT-OSS |
| `GLMMLXProvider` | `mlx-glm` | GLM |
| `OrnithMLXProvider` | `mlx-ornith` | Ornith |
| `NemotronMLXProvider` | `mlx-nemotron` | Nemotron |

供应商统一继承 `MLXProviderBase`：`providerInfo` 的 `isLocal` 为 `true`，`models` 取自 `MLXProviderCatalog.models(for:)`，并把最低内存换算为 `minimumMemoryBytes`。

### 模型注册表

`MLXProviderCatalog.registrations` 收录来自 `mlx-community` 的量化模型（架构需为当前 `mlx-swift-lm` 版本支持），每个条目带最低内存与下载体积，例如：

| 模型 id | 系列 | 最低内存 | 视觉 | 工具 |
|---------|------|----------|------|------|
| `mlx-community/Qwen3-0.6B-4bit` | Qwen | 8G | 否 | 是 |
| `mlx-community/Qwen3-30B-A3B-Instruct-2507-4bit` | Qwen | 24G | 否 | 是 |
| `mlx-community/Qwen3.5-122B-A10B-4bit` | Qwen | 96G | 是 | 是 |
| `mlx-community/Qwen3-VL-2B-Instruct-4bit` | Qwen | 8G | 是 | 否 |
| `mlx-community/Llama-3.3-70B-Instruct-4bit` | Llama | 64G | 否 | 是 |
| `mlx-community/Ministral-3-14B-Instruct-2512-4bit` | Mistral | 24G | 否 | 是 |
| `mlx-community/gemma-4-31B-it-4bit` | Gemma | 32G | 是 | 是 |
| `mlx-community/DeepSeek-R1-Distill-Qwen-14B-4bit` | DeepSeek | 24G | 否 | 是 |
| `mlx-community/Qwen3-Coder-30B-A3B-Instruct-4bit` | Coder | 32G | 否 | 是 |
| `mlx-community/Phi-4-mini-instruct-4bit` | Microsoft | 8G | 否 | 是 |
| `mlx-community/gpt-oss-20b-MXFP4-Q8` | GPT-OSS | 24G | 否 | 是 |
| `mlx-community/GLM-4.7-Flash-4bit` | GLM | 32G | 否 | 是 |
| `mlx-community/Ornith-1.5-9B-OptiQ-4bit` | Ornith | 16G | 否 | 是 |
| `mlx-community/NVIDIA-Nemotron-3.5-Bolt-E4B-OptiQ-4bit` | Nemotron | 16G | 是 | 是 |

`availableRegistrations` 与 `models(for:)` 会按机器物理内存（`systemRAMGB`）过滤，避免列出装不下的模型。

### 下载与推理

- 下载由 `MLXDownloadManager` 统一管理：对外暴露 `downloadState`（`MLXDownloadStatus` / `MLXDownloadProgress`）与 `downloadStatePublisher`，并提供 `download` / `pause` / `resume` / `cancel` / `deleteDownloadedModel` / `updateDownloadSpeed`；
- `MLXProviderBase` 通过 `LLMModelDownloadProviding` 与 `LLMModelResidencyProviding` 把下载状态与模型驻留状态暴露给设置界面；
- 交互式回合复用 `MLXRuntime` 的 `ChatSession`（KV 缓存常驻，只保留最近一个会话），标题 / 摘要等辅助调用走一次性会话，避免改写交互会话缓存；
- 生成过程中工具调用可能被拒绝，`MLXProviderError.rejectedToolCall` 只携带安全诊断信息。

### 数据迁移

`MLXProviderPlugin` 实现了 `PluginDataMigrating`：把旧目录 `LLMProviderMLX` 拷贝到插件数据目录，把更早的 Application Support 目录合并进来，并从 `UserDefaults` 导入旧的下载限速设置。

### 目录结构

```text
Sources/PluginLLMProviderMLX/
├── MLXProviderPlugin.swift            # 装配插件：绑定目录、注册供应商、注销与卸载
├── MLXProviderCatalog.swift           # 模型注册表与内存过滤
├── MLXModelRegistration.swift         # 单模型元信息结构
├── MLXProviderBase.swift              # 本地供应商基类（位于 LLMProviders/）
├── MLXRuntime.swift                   # 推理运行时与会话复用
├── MLXModelSession.swift              # 模型容器管理
├── MLXSessionContinuation.swift       # 会话续写
├── MLXSessionImageStore.swift         # 会话图片存储
├── MLXChatMessages.swift              # 消息到 MLX 格式的转换
├── MLXGenerationConsumer.swift        # 生成结果消费
├── MLXTokenizerAdapter.swift          # 分词器适配
├── MLXPhaseText.swift                  # 阶段文案本地化
├── MLXSendableJSON.swift              # 可发送的 JSON 封装
├── MLXDownloadManager.swift           # 下载管理器
├── MLXDownloadTypes.swift             # 下载状态与进度类型
├── MLXDownloadCacheIndex.swift        # 下载缓存索引
├── MLXModelDownloader.swift           # 下载器
├── MLXModelPaths.swift                # 模型目录布局
├── MLXProviderRuntime.swift           # 运行时目录注入
├── MLXProviderPluginLocalStore.swift  # 插件本地设置存储
├── MLXProviderError.swift             # 错误类型
├── MLXVLMFactoryLinkage.swift         # 显式引用 VLM factory，保证链接进二进制
└── LLMProviders/
    ├── MLXProviderBase.swift          # 本地供应商基类
    ├── QwenMLXProvider.swift          # mlx-qwen
    ├── LlamaMLXProvider.swift         # mlx-llama
    ├── MistralMLXProvider.swift       # mlx-mistral
    ├── GemmaMLXProvider.swift         # mlx-gemma4
    ├── DeepSeekMLXProvider.swift      # mlx-deepseek
    ├── CoderMLXProvider.swift         # mlx-coder
    ├── MicrosoftMLXProvider.swift     # mlx-microsoft
    ├── GPTOSSMLXProvider.swift        # mlx-gptoss
    ├── GLMMLXProvider.swift           # mlx-glm
    ├── OrnithMLXProvider.swift        # mlx-ornith
    └── NemotronMLXProvider.swift      # mlx-nemotron
Resources/Localizable.xcstrings          # 阶段文案（20 种语言）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderMLX"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderMLX"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、数据迁移协议、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `LLMProviderInfo` / `LLMModelInfo`、`SuperLLMProvider`、下载与驻留能力协议 |
| `LumiProviders` → `ProviderStorage` | 插件数据目录（模型、下载缓存、设置） |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |
| `KitDownload`（本地 `../KitDownload`） | 模型下载基础设施 |
| `mlx-swift-lm` → `MLXLLM` / `MLXLMCommon` / `MLXVLM` | MLX 运行时与模型加载；`MLXVLM` 必须链接，否则 `qwen2_vl` / `qwen3_vl` 等只在 VLM 注册表提供的架构无法加载 |
| `swift-transformers` → `Tokenizers` | 分词器 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离（未注入目录即失败，杜绝写入真实数据目录） |

### 使用示例

```swift
import KernelCore
import PluginLLMProviderMLX

// 注册插件（onBoot 中会绑定插件数据目录并注册 11 个本地供应商）
kernel.registerPlugin(MLXProviderPlugin())

guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }

// 查看某个本地供应商可用的模型（按机器内存过滤）
print(manager.models(for: "mlx-qwen"))

// 下载模型后再切换
let provider = manager.provider(id: "mlx-qwen")
if let downloader = provider as? any LLMModelDownloadProviding {
    await downloader.download(modelID: "mlx-community/Qwen3-4B-Instruct-2507-4bit")
    print(downloader.downloadState)
}

manager.select(providerID: "mlx-qwen", model: "mlx-community/Qwen3-4B-Instruct-2507-4bit", reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
