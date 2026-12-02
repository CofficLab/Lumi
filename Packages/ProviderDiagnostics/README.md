# ProviderDiagnostics

应用诊断能力的契约包：向用户可见的支持界面暴露「导出诊断包」的最小能力边界。

## Package

- Product: `ProviderDiagnostics`
- Platform: macOS 13.1+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包只定义协议，不包含任何收集逻辑。诊断信息的采集、留存与脱敏由实现方负责；消费方只需要「请求一份归档」并决定把文件保存到哪里。

### 核心协议

| 协议 | 说明 |
|------|------|
| `DiagnosticsProviding` | 诊断能力协议：`logsDirectoryURL` 返回日志目录，`makeDiagnosticsArchive()` 异步产出一份诊断归档 |

### 主要类型

| 类型 | 说明 |
|------|------|
| `DiagnosticsArchive` | 诊断归档结果：`url`（文件位置）与 `filename`（建议的文件名） |

### 行为要点

- `makeDiagnosticsArchive()` 是 `async throws`：实现可能需要打包、压缩或脱敏，失败时抛错，由调用方决定如何提示用户。
- 协议标注 `AnyObject, Sendable`，实现可跨 actor 共享。

### 目录结构

```
Sources/ProviderDiagnostics/
└── DiagnosticsProviding.swift  # 协议与诊断归档模型
```

## 依赖与集成

无外部依赖。

```swift
dependencies: [
    .package(path: "../ProviderDiagnostics"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderDiagnostics"]),
]
```

### 使用示例

```swift
import ProviderDiagnostics

// 用户点击「导出诊断包」时
guard let diagnostics = kernel.resolveProvider((any DiagnosticsProviding).self) else {
    return
}

do {
    let archive = try await diagnostics.makeDiagnosticsArchive()
    print("诊断包已生成：\(archive.filename) → \(archive.url.path)")
} catch {
    print("导出诊断包失败：\(error.localizedDescription)")
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviders.git
cd LumiProviders && swift test
```
