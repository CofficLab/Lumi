# ProviderExternalFile

外部文件打开能力协议定义包。

## Package

- Product: `ProviderExternalFile`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了宿主接收 Finder、Dock 或系统"打开文件"事件的能力协议。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ExternalFileOpening` | 外部文件打开能力协议 |

### 默认实现

| 类型 | 说明 |
|------|------|
| `DefaultExternalFileOpening` | 内存实现，按注册顺序分发给插件处理器 |

### 核心能力

```swift
@MainActor
public protocol ExternalFileOpening: AnyObject {
    /// 为插件登记文件处理器；返回 true 即停止后续分发
    func registerHandler(pluginID: String, handler: @escaping (URL) -> Bool)
    
    /// 撤回某插件登记的所有处理器
    func unregisterHandlers(pluginID: String)
    
    /// 将外部文件事件分发给已登记处理器
    func open(_ url: URL) -> Bool
}
```

## 依赖

无外部依赖。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderExternalFile"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderExternalFile"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
