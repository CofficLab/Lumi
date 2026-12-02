# KitDownload

Lumi 的文件下载 Kit 包：提供带断点续传、进度上报、速率限制、并发控制与取消能力的
下载管理器，供插件下载资源、模型、附件等场景复用。

- 核心是 `DownloadManager`（actor），对外只暴露「提交任务 / 查询状态 / 取消」三类操作。
- 字节级断点续传：以磁盘上已下载字节数为续传点，用 HTTP `Range` 请求 + 流式追加写入，
  常驻内存恒定，不依赖 URLSession resume data。
- 可插拔传输层：`HTTPClient` 协议 + `DefaultHTTPClient`（URLSession）默认实现，测试可注入假实现。

## Package

- Product: `KitDownload`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `DownloadManager` | 下载管理器（actor）：`download(_:progressHandler:)` / `cancel(taskId:)` / `cancelAll()` / `state(for:)` / `allTaskStates()` / `setMaxBytesPerSecond(_:)` |
| `DownloadManager.Configuration` | 配置：下载目录、最大并发数、超时预算、是否启用续传、限速 |
| `DownloadTask` | 任务描述：`id` / `url` / `destination` / `expectedSize` / `headers` / `incompleteURL` |
| `DownloadTaskState` | 任务状态：`pending` / `downloading(progress:)` / `completed` / `failed(DownloadError)` / `cancelled`，并提供 `isFinal` |
| `DownloadProgress` | 进度信息：字节数、文件数、`bytesPerSecond`，以及 `fractionCompleted` / `percentLabel` / `speedLabel` |
| `DownloadError` | 错误类型：`invalidURL` / `httpError` / `networkError` / `fileNotFound` / `sizeMismatch` / `emptyFile` / `cannotCreateDirectory` / `cannotWriteFile` / `cancelled` / `unknown` |
| `HTTPClient` | 传输层协议：`download(from:to:existingBytes:maxBytesPerSecond:headers:progressHandler:onCancelled:)` |
| `DefaultHTTPClient` | 默认实现：URLSession 流式下载 + `Range` 续传 |
| `RateLimiter` | 令牌桶限速器：`acquire(bytes:)` / `update(bytesPerSecond:)` / `bytesPerSecond` / `unlimited` |
| `FileValidator` | 文件校验：`validate(fileAt:expectedSize:)` / `isComplete(fileAt:expectedSize:)` |
| `ResumeHandler` | 续传辅助 actor：保存/读取续传数据、获取部分文件大小、追加写入、最终文件替换 |
| `KitDownloadLocalization` | 本地化取值入口（`LumiLocalizationKit`） |

### 行为要点

- **并发控制**：`maxConcurrentDownloads` 通过名额 + 等待队列生效，活跃下载数不会超过上限。
- **取消传播**：`download` 用 `withTaskCancellationHandler` 把调用方取消转发给内部 Task；
  `CancellationError` 与 `URLError.cancelled(-999)` 都会落为 `.cancelled`。
- **代次隔离**：每个任务 id 维护「代次」计数，取消后以同 id 重启时，旧任务的晚到进度与终态不会污染新任务。
- **终态保护**：已 `completed` / `failed` / `cancelled` 的状态不会被滞后的进度回调改回 `.downloading`。
- **续传**：`existingBytes` 取自目标文件当前大小，续传时速率只按本次新增字节计算。
- **零字节合法**：期望大小为 0 且实际为 0 视为合法下载，不会被判为 `emptyFile`。
- **限速可热更新**：默认注入共享 `RateLimiter`，`setMaxBytesPerSecond(_:)` 能作用于进行中的下载；
  自定义 `HTTPClient` 时该方法返回 `false`。

### 目录结构

```
Sources/KitDownload/
├── DownloadManager.swift      # 下载管理器 actor：并发名额、状态机、取消与代次隔离
├── DownloadTask.swift         # DownloadTask / DownloadTaskState
├── DownloadProgress.swift     # DownloadProgress
├── DownloadError.swift        # DownloadError
├── HTTPClient.swift           # HTTPClient 协议与 DefaultHTTPClient
├── RateLimiter.swift          # 令牌桶限速器
├── FileValidator.swift        # 文件大小校验
├── ResumeHandler.swift        # 续传数据与部分文件处理
└── KitDownloadLocalization.swift
```

## 依赖与集成

- `LumiLocalization` → `LumiLocalizationKit`：本地化文案。

```swift
dependencies: [
    .package(path: "../KitDownload"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitDownload"]),
]
```

### 使用示例

```swift
import KitDownload

let manager = DownloadManager(
    configuration: .init(
        downloadDirectory: cachesDirectory,
        maxConcurrentDownloads: 2,
        timeoutInterval: 600,
        enableResume: true,
        maxBytesPerSecond: 2 * 1024 * 1024
    )
)

let task = DownloadTask(
    url: URL(string: "https://example.com/model.bin")!,
    destination: cachesDirectory.appendingPathComponent("model.bin"),
    expectedSize: 1_048_576
)

do {
    let fileURL = try await manager.download(task) { progress in
        print(progress.percentLabel, progress.speedLabel)
    }
    print("已下载到 \(fileURL.path)")
} catch let error as DownloadError {
    print("下载失败：\(error.localizedDescription)")
}

// 取消进行中的下载
await manager.cancel(taskId: task.id)
```

## Testing

From this package directory:

```sh
swift test
```
