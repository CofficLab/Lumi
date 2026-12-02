# ProviderConversation

对话管理能力协议定义包。

## Package

- Product: `ProviderConversation`
- Platform: macOS 14.0+, iOS 17+
- Swift tools: 6.0
- Localization: en

## 提供什么

本包定义了对话管理的中立能力边界，是 Lumi 最核心的 Provider 之一。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ConversationManaging` | 对话管理能力协议 |
| `SelectedConversationObserverHandle` | 选中对话变化观察者句柄 |
| `ConversationObserverHandle` | 对话事件观察者句柄 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ConversationSummary` | 对话摘要（来自 LumiProviders） |
| `ConversationEvent` | 对话领域事件枚举 |
| `ConversationPageLoadError` | 分页读取错误 |
| `ProjectBinding` | 项目绑定枚举 |

### 核心能力

```swift
@MainActor
public protocol ConversationManaging: AnyObject {
    // 列表
    var conversations: [ConversationSummary] { get }
    var sortedConversations: [ConversationSummary] { get }
    var selectedConversationID: UUID? { get }
    
    // 分页查询
    func fetchConversationPage(limit: Int, ...) async -> [ConversationSummary]
    func loadConversationPage(limit: Int, ...) async throws -> [ConversationSummary]
    
    // CRUD
    func createConversation(...) throws -> UUID
    func deleteConversation(id: UUID)
    func updateConversationTitle(_ title: String, for id: UUID) -> Bool
    
    // 选择
    func selectConversation(id: UUID)
    func deselectConversation()
    
    // 模型绑定
    func providerID(for id: UUID?) -> String?
    func modelName(for id: UUID?) -> String?
    func selectProvider(id: String, model: String?, for id: UUID?)
    
    // 偏好设置
    func verbosity(for id: UUID?) -> ResponseVerbosity
    func reasoningEffort(for id: UUID?) -> ReasoningEffort
    func automationLevel(for id: UUID?) -> AutomationLevel
    func language(for id: UUID?) -> ConversationLanguage
    
    // 观察
    func addSelectedConversationObserver(...) -> any SelectedConversationObserverHandle
    func addConversationObserver(...) -> any ConversationObserverHandle
}
```

## 依赖

| 包 | 用途 |
|-----|------|
| `LumiProviders` | `ConversationSummary` 等基础类型 |
| `LumiKitLLM` | `ResponseVerbosity`、`ReasoningEffort` 等 LLM 类型 |

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderConversation"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderConversation"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
