# PluginLLMProviderCommandCode

CommandCode LLM 供应商插件，提供 GoatPlan Provider（OpenAI 兼容协议）。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginLLMProviderCommandCode`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`CommandCodeProviderPlugin` 是 `SuperPlugin`。

| 成员 | 说明 |
|------|------|
| `pluginID` / `id` | `"com.coffic.lumi.plugin.llm-provider.commandcode"` |
| `order` | `100` |
| `metadata` | `category: .llm`、`stage: .stable`、`policy: .alwaysOn` |
| `onBoot(kernel:)` | 解析 `LLMManaging` 管理器与 `LLMNetworkProviding`，构造 `VendorAPIService` 与 `CommandCodeLocalStore`，注册 `GoatPlanProvider`，随后后台刷新一次远程模型列表 |

后台刷新为 fire-and-forget：不阻塞启动、失败静默（磁盘缓存与静态基线兜底）、成功时广播 `modelsRefreshed` 事件让 UI 读取最新模型池。

### 供应商

`GoatPlanProvider` 是 `KitLLM` 的 `VendorLLMProvider` 子类。

| 成员 | 说明 |
|------|------|
| `providerInfo` | `id: "goatplan"`、显示名 `CommandCode GoatPlan`、默认模型 `deepseek/deepseek-v4-flash`、API Key 存储键 `DevAssistant_ApiKey_CommandCodeGoatPlan` |
| `providerType` / `apiFormat` | `.cloudService` / `.openAI` |
| `openAIConfiguration` | base URL `https://api.commandcode.ai/provider/v1/chat/completions` |
| `usesRemoteModelList` | `true` |
| `lastModelSyncDate` | 最近一次远程模型同步时间 |
| `availableModels` | 动态模型池：远程快照 → 磁盘缓存 → 静态基线，逐级兜底 |
| `refreshModels()` | 拉取远程模型端点并更新内部快照与缓存；失败时抛错但**保留旧模型池** |
| `init(apiService:)` | 便捷初始化，使用纯内存缓存（不落盘），供测试与 storage 缺失时降级 |
| `init(apiService:modelListCache:)` | 使用外部注入的模型列表缓存 |

### 远程模型基础设施

| 类型 | 说明 |
|------|------|
| `RemoteModelSource` | 远程模型源配置（`endpoint` + 可选 `apiKeyStorageKey`）；`/provider/v1/models` 端点公开可读，故不配 Keychain key，避免后台刷新在无头环境读 Keychain 挂起 |
| `RemoteModelListLoader` | 模型列表加载器：`load(from:apiKey:)` 请求并解析 `{"data": [...]}` 响应；`parse(data:)` 独立可测 |
| `RemoteModelMerger` | 静态合并工具 `merge(base:remote:)`：远程优先（覆盖 displayName / contextWindowSize）、静态基线补齐（保证永不为空）、按基线声明顺序排序，远程新增模型追加在后 |
| `CommandCodeLocalStore` | 远程模型列表快照持久化：内存 + 磁盘双层，落在 `pluginDataDirectory(for: pluginID)/models.json`；TTL 24 小时，`isStale` 只以 `syncedAt` 为准，失败 / 过期不删除旧值，空列表忽略写入，未 `configure` 时降级为纯内存 |

### 能力要点

- **三级模型列表兜底**：远程模型池 → 磁盘缓存（跨启动保留）→ 硬编码静态基线（完全无网可用）。
  上游新增模型无需改动代码，刷新一次即可获得新模型池。
- **注册即可用**：静态基线保证插件 `onBoot` 后立即可被选中，无需等待网络。
- **失败不破坏现有状态**：拉取或解析失败抛错但保留旧模型池；`store` 收到空列表时忽略写入，避免空快照覆盖有效缓存。
- **鉴权按需**：模型列表端点无需鉴权；聊天请求走 `apiKeyStorageKey` 指向的 Keychain 条目。

### 目录结构

```
Sources/PluginLLMProviderCommandCode/
├── CommandCodeProviderPlugin.swift  # 插件入口（注册供应商 + 后台刷新）
├── CommandCodeLocalStore.swift      # 远程模型列表快照持久化
└── LLMProviders/
    ├── GoatPlanProvider.swift       # CommandCode GoatPlan 供应商
    ├── RemoteModelSource.swift      # 远程模型源配置
    ├── RemoteModelListLoader.swift  # 远程模型列表加载与解析
    └── RemoteModelMerger.swift      # 静态与远程模型池合并
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiProviderLLMManager` → `ProviderLLMManager` | `LLMManaging` 供应商管理器（注册供应商）与 `VendorLLMProvider` 基类 |
| `LumiKitLLM` → `KitLLM` | `LLMProviderInfo` / `LLMModelInfo` / `VendorAPIService` / `OpenAICompatibleProviderConfiguration` |
| `LumiProviders` → `ProviderStorage` | 插件数据目录（模型列表缓存落盘） |
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiLogging` → `LumiLoggingKit` | 日志 |

```swift
dependencies: [
    .package(path: "../PluginLLMProviderCommandCode"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginLLMProviderCommandCode"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginLLMProviderCommandCode

// 注册插件：GoatPlan 供应商随即进入 LLM 管理器
let plugin = CommandCodeProviderPlugin()
kernel.registerPlugin(plugin)

// 也可以直接构造供应商读取可用模型池（远程 → 磁盘缓存 → 静态基线）
let provider = GoatPlanProvider()
for model in provider.availableModels {
    print("\(model.id) — \(model.displayName) (\(model.contextWindowSize ?? 0))")
}
```

## Testing

From this package directory:

```sh
swift test
```

测试覆盖本地存储读写与过期判定、插件注册、远程模型上下文窗口与视觉能力的合并结果等行为。
