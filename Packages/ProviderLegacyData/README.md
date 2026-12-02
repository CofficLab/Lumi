# ProviderLegacyData

旧版数据迁移能力协议定义包。

## Package

- Product: `ProviderLegacyData`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了旧版数据检测和迁移的中立能力边界。

### 核心协议

| 协议 | 说明 |
|------|------|
| `LegacyDataProviding` | 旧版数据能力协议 |

### 默认实现

| 类型 | 说明 |
|------|------|
| `DefaultLegacyDataProviding` | 默认实现 |

### 核心能力

```swift
@MainActor
public protocol LegacyDataProviding: AnyObject {
    /// 旧版数据根目录
    var legacyDataRootDirectory: URL? { get }
    
    /// 是否存在旧版数据
    func hasLegacyData() -> Bool
    
    /// 释放旧版数据快照（迁移完成后调用）
    func releaseLegacySnapshot()
}
```

## 依赖

无外部依赖。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderLegacyData"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderLegacyData"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
