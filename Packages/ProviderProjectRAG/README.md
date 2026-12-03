# ProviderProjectRAG

Project RAG 检索能力的协议定义包。

## Package

- Product: `ProviderProjectRAG`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 5.9

## 提供什么

本包定义了 **Project RAG（Retrieval-Augmented Generation）** 的中立检索能力边界，让内核和其他插件只需依赖协议，而不需要关心具体的索引实现、数据库或 embedding provider。

### 核心协议

| 协议 | 说明 |
|------|------|
| `ProjectRAGProviding` | RAG 检索的核心能力协议，定义索引、搜索、状态查询等接口 |
| `ProjectRAGObserverHandle` | 观察者句柄协议，用于取消订阅 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `ProjectRAGEvent` | RAG 事件枚举：`initialized`、`projectChanged`、`indexingStarted`、`indexingFinished` |
| `ProjectRAGSearchResult` | 搜索结果，包含内容、来源、分数、匹配类型和行范围 |
| `ProjectRAGResponse` | 搜索响应，封装查询和结果列表 |
| `ProjectRAGIndexStatus` | 索引状态，包含项目路径、最后索引时间、文件数、chunk 数、是否过期 |
| `ProjectRAGMatchKind` | 匹配类型枚举：`semantic`（语义）、`indexedLexical`（已索引词法）、`filesystemLexical`（文件系统词法）、`filesystemPath`（文件路径） |
| `ProjectRAGLineRange` | 代码行范围（startLine ~ endLine） |
| `NoopProjectRAGObserverHandle` | 空实现的观察者句柄 |

### 核心能力

`ProjectRAGProviding` 协议提供以下能力：

```swift
@MainActor
public protocol ProjectRAGProviding: AnyObject, Sendable {
    /// 是否已初始化
    var isInitialized: Bool { get }
    
    /// 当前项目路径
    var currentProjectPath: String? { get }
    
    /// 判断指定项目是否正在索引
    func isIndexing(projectPath: String) -> Bool
    
    /// 添加 RAG 事件观察者
    func addProjectRAGObserver(_ callback: @escaping (ProjectRAGEvent) -> Void) -> any ProjectRAGObserverHandle
    
    /// 执行语义搜索
    func search(query: String, projectPath: String?, topK: Int) async throws -> ProjectRAGResponse
    
    /// 确保项目已索引
    func ensureIndexed(projectPath: String, force: Bool, background: Bool) async throws
    
    /// 获取索引状态
    func indexStatus(projectPath: String) async throws -> ProjectRAGIndexStatus?
}
```

### 便捷扩展

协议提供了默认参数的扩展方法：

```swift
// search 可省略 projectPath 和 topK
func search(query: String, projectPath: String? = nil, topK: Int = 8) async throws -> ProjectRAGResponse

// ensureIndexed 可省略 force 和 background
func ensureIndexed(projectPath: String) async throws
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderProjectRAG"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderProjectRAG"]),
]
```

### 使用示例

```swift
import ProviderProjectRAG

// 通过内核解析 Provider
guard let rag = kernel.resolveProvider((any ProjectRAGProviding).self) else {
    return
}

// 确保项目已索引
try await rag.ensureIndexed(projectPath: "/path/to/project")

// 执行搜索
let response = try await rag.search(query: "如何配置网络请求", topK: 5)
for result in response.results {
    print("[\(result.matchKind)] \(result.source): \(result.content)")
}

// 订阅索引状态变化
let handle = rag.addProjectRAGObserver { event in
    switch event {
    case .indexingStarted(let path):
        print("开始索引: \(path)")
    case .indexingFinished(let path):
        print("索引完成: \(path)")
    default:
        break
    }
}
defer { handle.cancel() }
```

## 设计原则

- **协议优先**：本包只定义协议和数据类型，不包含具体实现
- **解耦索引与消费**：具体的索引实现（数据库、embedding provider）由实现方负责
- **观察者模式**：支持订阅 RAG 事件，便于 UI 展示索引进度
- **多种匹配类型**：支持语义搜索、词法搜索和文件路径匹配

## Testing

From this package directory:

```sh
swift test
```
