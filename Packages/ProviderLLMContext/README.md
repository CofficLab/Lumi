# ProviderLLMContext

LLM 上下文准备能力的契约包：定义 token 预算、上下文压缩请求 / 结果模型与幕后调用用量账本。

## Package

- Product: `ProviderLLMContext`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

「这次请求带哪些历史、要不要压缩、压缩到什么水位」是一个独立且可替换的能力。本包把它定义成协议：调用方只管发请求、拿结果，具体策略（完整历史 / 摘要 + 最近消息 / 降级裁剪）由实现方决定，完整聊天记录仍由 `ProviderMessage` 保存。

### 核心协议

| 协议 | 说明 |
|------|------|
| `LLMContextProviding` | 上下文准备能力：`messagesForLLM(in:)`、`prepareContext(for:)`、`reportInputUsage(_:for:estimatedInputTokens:)`、`reportContextLimitExceeded(for:)` |
| `LLMAuxiliaryUsageProviding` | 幕后 LLM 调用（压缩摘要、对话标题）的用量账本：`record(_:)`、`entries(for:)` |

### 主要类型

| 类型 | 说明 |
|------|------|
| `LLMContextBudget` | 一次请求的输入预算：上下文窗口、预留输出、工具 schema、安全边际、回退窗口与压缩目标水位 |
| `LLMContextPreparationRequest` | 准备请求：会话 ID、模型路由（`LLMModelID`）、预算、准备模式 |
| `LLMContextPreparationResult` | 准备结果：最终消息、估算 token 数、输入上限、估算来源、是否压缩 / 降级 |
| `LLMContextPreparationMode` | 准备模式：`prewarm`、`beforeSend`、`emergency` |
| `LLMContextEstimateSource` | 估算来源：`exact`、`estimated`、`fallback` |
| `LLMContextTokenEstimator` | 保守的 token 估算器（按 UTF-8 字节数估算，兼顾中文与代码） |
| `PassthroughLLMContextProvider` | 透传实现：不做压缩，直接返回消息历史（测试 / 降级用） |
| `LLMAuxiliaryPurpose` | 幕后调用用途：`compaction`、`title` |
| `LLMAuxiliaryUsageEntry` | 一次幕后调用的用量记录（含是否估算、净消耗 token） |
| `LLMAuxiliaryOverhead` | 按用途聚合的幕后开销（调用次数、消耗 token、是否存在估算 / 不可用用量） |

### 行为要点

- `LLMContextBudget.inputTokenLimit` = 有效窗口 − 预留输出 − 工具 schema − 安全边际（下限 1024）；`compactionTargetTokens` 按 `compactionTargetRatio`（默认 0.6）留出余量，避免每回合都再次触发压缩。
- `LLMContextBudget.conservative(contextWindowTokens:toolSchemaTokens:compactionTargetRatio:)` 提供按窗口推算的保守预算。
- `LLMContextTokenEstimator.estimate(message:)` 会把 user 消息的文件附件计入估算，保证超大附件能被降级裁剪。
- `LLMAuxiliaryUsageEntry.spentTokens` 在输入输出用量都缺失时为 `nil`（不可用），不伪造零值。

### 目录结构

```
Sources/ProviderLLMContext/
├── LLMContextProviding.swift    # 预算、请求 / 结果模型、协议与透传实现
└── LLMAuxiliaryUsage.swift      # 幕后调用用量模型与账本协议
```

## 依赖与集成

- `KitLLM` → 提供 `LLMMessage` / `LLMResponse` / `LLMModelID`。
- `ProviderMessage` → 提供 `Message` 模型与用户附件元数据。

```swift
dependencies: [
    .package(path: "../ProviderLLMContext"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderLLMContext"]),
]
```

### 使用示例

```swift
import ProviderLLMContext

// 通过内核解析 Provider
guard let context = kernel.resolveProvider((any LLMContextProviding).self) else {
    return
}

// 组装预算并准备上下文
let budget = LLMContextBudget(contextWindowTokens: 128_000)
let request = LLMContextPreparationRequest(
    conversationID: conversationID,
    modelID: modelID,
    budget: budget,
    mode: .beforeSend
)

let result = await context.prepareContext(for: request)
print("消息数 \(result.messages.count)，估算 \(result.estimatedInputTokens) tokens")
if result.didCompact {
    print("已压缩到 \(result.inputTokenLimit) 以内")
}

// 请求返回后回填真实用量，供账本统计
await context.reportInputUsage(
    result.estimatedInputTokens,
    for: request,
    estimatedInputTokens: result.estimatedInputTokens
)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderLLMContext.git
cd LumiProviderLLMContext && swift test
```
