# PluginLLMProviderOpenCode

OpenCode 供应商插件：注册 OpenCode Go 订阅网关，按模型自动路由到 Responses / OpenAI / Anthropic 三种协议。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderOpenCode`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包把 OpenCode 的模型网关接入 Lumi 的供应商体系。与普通中转插件不同：同一个网关下不同模型走不同协议，因此 `GoProvider` 覆写了 `complete(_:)` 与 `streamComplete(_:onChunk:)`，按模型 id 分派到不同端点。

### 核心类型

| 类型 | 说明 |
|------|------|
| `OpenCodeProviderPlugin` | 装配插件，`onBoot` 中解析内核依赖并注册供应商 |
| `GoProvider` | OpenCode Go 供应商：同一网关三种协议，按模型路由 |
| `ZenProvider` | OpenCode Zen 供应商骨架（模型清单为空，注册行被注释停用） |
| `GoStreamingAccumulator` | 流式累积器：拼接正文、思考内容与工具调用分片 |

### 供应商元信息（`GoProvider`）

| 项 | 值 |
|----|----|
| provider id | `opencode-go` |
| 显示名 | OpenCode Go |
| 描述 | 低成本的开源编程模型订阅服务 |
| 默认模型 | `deepseek-v4-flash` |
| 协议 | `.openAI`（但按模型分派到三种协议） |
| 类型 | `.cloudService` |
| 网关根地址 | `https://opencode.ai/zen/go/v1` |
| API Key 槽位 | `DevAssistant_ApiKey_OpenCodeGo` |
| 官网 | https://opencode.ai/docs/zh-cn/go/ |

### 按模型路由协议

| 协议 | 端点 | 模型 id |
|------|------|--------|
| Responses | `/responses` | `grok-4.5`、`gpt-5.6-luna` |
| OpenAI 兼容 | `/chat/completions` | `glm-5.3`、`glm-5.2`、`glm-5.1`、`kimi-k3`、`kimi-k2.7-code`、`kimi-k2.6`、`mimo-v2.5`、`mimo-v2.5-pro`、`deepseek-v4-pro`、`deepseek-v4-flash`、`muse-spark-1.2-contributor`、`hy3`、`ox-alpha-free` |
| Anthropic 兼容 | `/messages` | `minimax-m3`、`minimax-m2.7`、`minimax-m2.5`、`qwen3.8-max`、`qwen3.7-max`、`qwen3.7-plus`、`qwen3.6-plus` |

模型清单覆盖 Qwen、GLM、Kimi、MiMo、DeepSeek、MiniMax 等开源系列，各模型的上下文窗口从 128K 到 1M 不等（如 `kimi-k3` 1,048,576、`gpt-5.6-luna` 1,050,000、`hy3` 256,000）。

### 关键实现要点

- **工具调用**：Responses 协议的 `tools` 采用平铺结构（不像 chat 那样套一层 `function`），工具名经 `LLMToolNameSanitizer` 清洗，解析时按 reverseMap 还原成注册名；
- **工具结果回传**：Responses 历史里工具结果必须以 `function_call_output`（带 `call_id`）回传，否则第二轮工具循环无法重建；
- **推理档位**：重建 `LLMConfig` 时必须带上 `request.reasoningEffort`，否则用户在 UI 选中的推理档位会被静默丢弃；
- **流式**：Responses 的 SSE 事件在 `response.output_text.delta` / `response.output_item.done` / `response.completed` 等类型上分别处理，工具调用只在 `output_item.done` 一次性收集完整参数；
- **Token 统计**：三种协议的 usage 字段名不同，统一转换为 Lumi 的 token 统计字段，缓存命中复用 OpenAI 适配器的解析口径。

### 装配流程

`OpenCodeProviderPlugin`（id `com.coffic.lumi.plugin.llm-provider.opencode`，`order = 100`，`policy = .alwaysOn`）在 `onBoot` 中解析 `LLMManaging` 与 `LLMNetworkProviding`，构造 `VendorAPIService` 后注册 `GoProvider`；`ZenProvider` 的注册行当前被注释。

### 目录结构

```text
Sources/PluginLLMProviderOpenCode/
├── OpenCodeProviderPlugin.swift           # 装配插件
└── LLMProviders/
    ├── GoProvider.swift                   # Go 网关：按模型路由三种协议
    └── ZenProvider.swift                  # Zen 网关骨架（当前停用）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginLLMProviderOpenCode"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderOpenCode"]),
]
```

### 依赖说明

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件基类 `SuperPlugin`、`PluginMetadata`、内核容器 |
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器协议 |
| `LumiKitLLM` → `KitLLM` | `VendorLLMProvider` 基类、`LLMProviderInfo` / `LLMModelInfo`、`VendorAPIService`、OpenAI / Anthropic 适配器 |
| `LumiLogging` → `LumiLoggingKit` | 插件日志（`SuperLog`） |

### 使用示例

```swift
import KernelCore
import PluginLLMProviderOpenCode

// 注册插件
kernel.registerPlugin(OpenCodeProviderPlugin())

guard let manager = kernel.resolveProvider((any LLMManaging).self) else { return }
print(manager.models(for: "opencode-go"))   // ["grok-4.5", "gpt-5.6-luna", "glm-5.3", ...]

// 切换到 OpenCode Go
manager.select(providerID: "opencode-go", model: "deepseek-v4-flash", reason: .userSelected)
```

## Testing

From this package directory:

```sh
swift test
```
