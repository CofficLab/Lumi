# ProviderChatSection

聊天分区宿主能力协议定义包。

## Package

- Product: `ProviderChatSection`
- Platform: macOS 14.0+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了聊天分区（ChatSection）宿主能力协议，对应旧版 KernelLumi 的 `ChatSection` 宿主行为。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ChatSectionProviding` | 聊天分区宿主能力协议 |
| `ChatSectionWidthStoring` | 宽度持久化接口 |
| `ChatSectionProvidingObserverHandle` | 观察者句柄协议 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ChatSectionWidth` | 右侧面板宽度约束（min/ideal/max） |
| `FileChatSectionWidthStore` | 基于 binary plist 的宽度存储实现 |
| `ChatSectionProvidingEvent` | 状态变更事件枚举 |

### 核心能力

```swift
@MainActor
public protocol ChatSectionProviding: AnyObject {
    var isVisible: Bool { get }
    var isContextActive: Bool { get }
    var activeContext: ChatContext? { get }
    var isHeaderVisible: Bool { get }
    
    func addItems(_ items: [ChatSectionItem])
    func removeItem(id: String)
    func addBarItems(_ items: [ChatSectionBarItem])
    func removeBarItem(id: String)
    
    func makeChatSectionView() -> AnyView
}
```

## 依赖

| 包 | 用途 |
|-----|------|
| `LumiProviders` | `ProviderConversation` 协议 |

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderChatSection"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderChatSection"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
