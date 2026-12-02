# KitBootstrapEnvironment

Lumi 的启动环境预检 Kit 包：在装配内核**之前**主动探测磁盘空间并对启动失败做归因，
把「磁盘满」这类底层根因转成用户看得懂的启动失败提示。

- 零依赖（不引入 SwiftData / KernelCore），App 宿主与插件都能直接复用。
- 提供「探测 → 判定 → 归因」的完整链路，判定结果与失败报告都是纯值类型，便于测试断言。

## Package

- Product: `KitBootstrapEnvironment`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `BootstrapEnvironment` | 启动前预检：`requiredFreeBytes`、`evaluate(availableBytes:requiredBytes:)`、`availableBytes(at:)`、`evaluateSpace(at:requiredBytes:)` |
| `BootstrapSpaceVerdict` | 空间判定结果：`.sufficient` / `.insufficient(availableBytes:requiredBytes:)` / `.unknown` |
| `BootstrapByteFormat` | 确定性格式化：`string(_ bytes:)` 输出 `1.5 GB` / `512 MB` |
| `BootstrapFailureKind` | 失败归因类别：`.insufficientDiskSpace(availableBytes:requiredBytes:)` / `.pluginBootFailed` / `.unknown` |
| `BootstrapFailureContext` | 宿主抽取的失败上下文：`pluginID` / `phase` / `technicalDetail` |
| `BootstrapFailureReport` | 失败报告：`kind` + `pluginID` + `phase` + `technicalDetail` |
| `BootstrapFailureClassifier` | 归因入口：`classify(context:space:)` |

### 行为要点

- **为什么要主动探测**：SwiftData 会把底层 SQLite 失败（`database or disk is full`、
  `SQLITE_FULL`、只读卷）折叠成 `SwiftDataError code 1` + 空 userInfo，应用自己的
  错误链拿不到「磁盘满」这个根因，只能等到错误传上来才归因为「某个插件启动失败」。
  主动探测是唯一能在启动前把根因说清楚的办法。
- **默认阈值 2 GiB**（`defaultRequiredFreeBytes`）：消息库、RAG 索引与 HTTP 记录库
  都会持续增长，低于该阈值时 SQLite 写入随时可能因 ENOSPC 失败。
- **阈值可覆盖**：环境变量 `LUMI_MIN_FREE_DISK_BYTES` 可覆盖 `requiredFreeBytes`，
  便于在不真正写满磁盘的前提下复现启动失败页。
- **探测失败不阻断启动**：探测异常一律返回 `.unknown`，绝不据此阻断启动。
- **目录可能还不存在**：`availableBytes(at:)` 会向上找到最近一个**存在**的祖先目录再探测，
  兼容全新安装时数据目录尚未创建的情况。
- **归因与详情分离**：`kind` 决定标题与建议动作，`technicalDetail` 永远保留原始报错，
  避免掩盖真正的编程错误。
- `BootstrapByteFormat` 不用 `ByteCountFormatter`（其输出随 locale 变化且含窄不换行空格），
  固定用 GB / MB，保证同一数值在任何机器上得到同一字符串。

### 目录结构

```
Sources/KitBootstrapEnvironment/
├── BootstrapEnvironment.swift  # 空间探测与判定、字节格式化
└── BootstrapFailure.swift      # 失败归因模型与分类器
```

## 依赖与集成

本包零外部依赖，只使用 Foundation。

```swift
dependencies: [
    .package(path: "../KitBootstrapEnvironment"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitBootstrapEnvironment"]),
]
```

### 使用示例

```swift
import KitBootstrapEnvironment

// 1) 装配内核之前先探测磁盘
let space = BootstrapEnvironment.evaluateSpace(at: applicationSupportDirectory)
if case .insufficient(let available, let required) = space {
    print("可用 \(BootstrapByteFormat.string(available))，需要 \(BootstrapByteFormat.string(required))")
}

// 2) 启动失败时归因
let report = BootstrapFailureClassifier.classify(
    context: BootstrapFailureContext(
        pluginID: "PluginConversation",
        phase: "lifecycle",
        technicalDetail: "未能完成操作。(SwiftData.SwiftDataError 错误。)"
    ),
    space: space
)

switch report.kind {
case .insufficientDiskSpace:
    showDiskFullPage(report.technicalDetail)
case .pluginBootFailed:
    showPluginError(pluginID: report.pluginID, detail: report.technicalDetail)
case .unknown:
    showGenericError(report.technicalDetail)
}
```

## Testing

From this package directory:

```sh
swift test
```
