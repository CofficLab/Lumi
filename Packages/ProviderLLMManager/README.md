# ProviderLLMManager

LLM 供应商注册与模型选择管理的契约包：定义供应商注册表、全局模型 ID 路由与选中态订阅。

## Package

- Product: `ProviderLLMManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

Lumi 支持多家 LLM 供应商，各自由插件实现。本包定义「注册表 + 选择态 + 路由查询」这层中立契约：供应商插件注册自己，发送链路按全局模型 ID 找到路由，UI 订阅选中态变化。

### 核心协议

| 协议 | 说明 |
|------|------|
| `LLMManaging` | 供应商管理能力（继承 `SuperLLMProvider`）：注册 / 注销、查询、选中、模型路由、远程模型刷新通知 |
| `UserDefinedCloudProviderStoreProviding` | 用户自定义云端供应商 Store 的共享入口（`store`） |

### 主要类型

| 类型 | 说明 |
|------|------|
| `LLMManagerEvent` | 事件枚举：`providersChanged`、`selectionChanged`、`modelsRefreshed` |
| `ProviderChangeReason` | 注册表变化原因：`added`、`replaced`、`removed` |
| `ModelSelectionReason` | 切换原因：`userSelected`、`conversationSwitch`、`providerChanged`、`appRestore`、`remoteModelsRefreshed` |
| `LLMManagerObserverHandle` | 观察者句柄协议 |
| `LLMModelRoute` | 已注册模型的确定路由：全局 `modelID`、供应商 ID、原始模型名与 provider / model 元信息 |
| `LLMProviderManagerError` | 错误集：`emptyProviderID`、`providerNotFound`、`modelNotFound`、`noProviderConfigured` |
| `DefaultLLMManager` | 默认实现：内存注册表 + 选中态持久化 + 请求转发 |
| `DefaultLLMProviderManagerProviding` | `DefaultLLMManager` 的类型别名 |
| `UserDefinedCloudProvider` | 用户自定义云端供应商实现（基于 `VendorLLMProvider`，API Key 存 Keychain） |
| `UserDefinedCloudProviderConfiguration` | 自定义供应商配置：baseURL、API 格式、默认模型、模型列表 |
| `UserDefinedCloudModel` | 自定义供应商的单条模型配置（上下文窗口、是否支持视觉 / 工具） |
| `LLMManagerUserDefaults` | 选中态持久化所用的偏好域，测试可注入隔离实例 |

### 行为要点

- `register(_:)` 重复注册同一 id 时覆盖实现并保持原顺序；id 为空时抛 `LLMProviderManagerError.emptyProviderID`。
- `unregister(id:)` 若注销的是当前选中项，会回退到第一个供应商。
- `select(providerID:model:reason:)` 在供应商不存在时静默忽略；`reason` 会随 `selectionChanged` 事件透传，便于区分「用户主动切换」与「系统回退」。
- 模型路由校验针对**动态模型池**（`availableModels`），远程供应商刷新后下线的模型会正确回退。
- `utilityModelRoute(for:)` 解析供应商声明的轻量任务模型（摘要、标题等幕后调用）；声明缺失或不在模型池中时返回 `nil`。

### 目录结构

```
Sources/ProviderLLMManager/
├── LLMManaging.swift                 # 协议、路由模型与默认扩展
├── LLMManagerObservation.swift       # 事件、原因枚举与观察句柄
├── DefaultLLMManager.swift           # 默认实现
├── DefaultLLMManagerObserverHandle.swift
├── UserDefinedCloudProvider.swift    # 用户自定义云端供应商
├── LLMManagerUserDefaults.swift      # 偏好域（可注入隔离实例）
└── Errors/LLMProviderManagerError.swift
```

## 依赖与集成

- `KitLLM` → `SuperLLMProvider`、`LLMProviderInfo`、`LLMModelInfo`、`LLMModelID` 等供应商基础类型。
- `ProviderMessage` → 供应商实现需要构造消息时的模型来源。
- `LumiLogging` → 默认实现的日志输出。

```swift
dependencies: [
    .package(path: "../ProviderLLMManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderLLMManager"]),
]
```

### 使用示例

```swift
import ProviderLLMManager

// 通过内核解析 Provider
guard let manager = kernel.resolveProvider((any LLMManaging).self) else {
    return
}

// 订阅选中态变化
let handle = manager.addObserver { event in
    if case .selectionChanged(let providerID, let model, let reason) = event {
        print("切换到 \(providerID ?? "-")/\(model ?? "-")（\(reason)）")
    }
}
defer { handle.cancel() }

// 供应商插件侧注册自己
try manager.register(myProvider)

// 发送链路侧按全局模型 ID 解析路由
if let modelID = manager.selectedModelID, let route = manager.modelRoute(for: modelID) {
    print("当前路由：\(route.providerID) / \(route.modelName)")
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderLLMManager.git
cd LumiProviderLLMManager && swift test
```
