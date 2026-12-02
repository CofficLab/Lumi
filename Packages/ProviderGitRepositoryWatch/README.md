# ProviderGitRepositoryWatch

Git 仓库监听能力协议定义包。

## Package

- Product: `ProviderGitRepositoryWatch`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包定义了 Git 仓库文件监听的中立能力边界，用于检测仓库状态变化（HEAD、索引、暂存、引用、工作区）。

### 核心协议

| 协议 | 说明 |
|------|------|
| `GitRepositoryWatching` | Git 仓库监听能力协议 |
| `GitRepositoryWatchingObserverHandle` | 观察者句柄协议 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `GitRepositoryWatchingEvent` | 监听事件枚举 |
| `DefaultGitRepositoryWatching` | 内存实现（测试/预览用） |

### 事件类型

```swift
@MainActor
public enum GitRepositoryWatchingEvent: Equatable, Sendable {
    case started(repositoryURL: URL)
    case stopped
    case headChanged(previousHead: String?, head: String?)
    case indexChanged
    case stashChanged
    case refsChanged
    case workingTreeChanged
}
```

### 核心能力

```swift
@MainActor
public protocol GitRepositoryWatching: AnyObject {
    var watchingRepositoryURL: URL? { get }
    
    func addObserver(
        _ callback: @escaping (GitRepositoryWatchingEvent) -> Void
    ) -> any GitRepositoryWatchingObserverHandle
    
    func startWatching(repositoryURL: URL)
    func stopWatching()
}
```

## 依赖

无外部依赖。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderGitRepositoryWatch"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderGitRepositoryWatch"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
