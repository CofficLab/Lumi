# ProviderActivityHeatmap

Git 活动热力图的能力协议定义包。

## Package

- Product: `ProviderActivityHeatmap`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了 Git 活动热力图的中立能力边界，让 UI 层无需关心具体的数据源实现。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ActivityHeatmapProviding` | Git 活动热力图能力协议 |
| `ActivityHeatmapObserverHandle` | 观察者句柄协议 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ActivityHeatmapDay` | 单日活动数据（日期 + 提交数） |
| `ActivityHeatmapSnapshot` | 仓库级活动快照 |
| `ActivityHeatmapEvent` | 事件枚举：`snapshotChanged`、`loadingChanged` |

### 核心能力

```swift
@MainActor
public protocol ActivityHeatmapProviding: AnyObject {
    var currentSnapshot: ActivityHeatmapSnapshot? { get }
    var isLoading: Bool { get }
    
    func refresh(for repositoryURL: URL?)
    
    func addObserver(
        _ callback: @escaping (ActivityHeatmapEvent) -> Void
    ) -> any ActivityHeatmapObserverHandle
}
```

## 依赖

无外部依赖。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderActivityHeatmap"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderActivityHeatmap"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
