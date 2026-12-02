# PluginFileLog

磁盘日志插件：通过 `OSLogStore` 订阅 Lumi 及其子 subsystem 的日志条目，
异步落盘成滚动日志文件，并支持自动轮转、过期清理与诊断打包导出。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginFileLog`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `FileLogPlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`）：迁移旧目录、启动协调器、注册 `DiagnosticsProviding` |
| `FileLogCoordinator` | 协调器（`DiagnosticsProviding` 实现）：轮询 `OSLogStore`、去重、写入、轮转、清理、打包 |

### 数据流

```text
os.Logger → 系统统一日志（Console.app / log stream）
   ↓ OSLogStore 轮询（默认 15s 一次）
FileLogCoordinator
   ↓
<storage>/plugin-data/com.coffic.lumi.plugin.file-log/
   ├── 2026-05-02_10-36-00.log
   └── ...
```

### 行为要点

- **日志目录**：`onBoot` 从 `StorageProviding` 取 `pluginDataDirectory(for:)`；
  旧版目录 `FileLog` 会被 `migrateLegacyDirectory(from:to:)` 迁移过来。
- **订阅范围**：根 subsystem `com.coffic.lumi`，外加 `com.kit.llm` 等前缀白名单。
- **去重有界**：`seenRecordKeys` 集合容量上限 20 000，超出按插入顺序淘汰，
  避免长时间运行的 App 内存泄漏。
- **时间高水位**：`OSLogStore` 的读取是累计的，`position(date:)` 不裁剪范围；
  早于 `persistedHighWatermark` 的记录一律丢弃，保证同一条 OSLog 最多落盘一次。
- **轮转与清理**：单文件超过 5 MB 轮转；目录总量超过 50 MB 或日志超过 7 天则清理。
- **停止要等待**：`stopAndWait()` 等在途轮询结果落盘后再返回，避免进程退出时丢掉最后一窗日志。
- **卸载联动**：监听 `Notification.Name.lumiWillUninstall` 通知，卸载时先停止写日志。
- **诊断导出**：`makeDiagnosticsArchive()` 打包日志目录为 `DiagnosticsArchive` 供反馈使用。

### 目录结构

```text
Sources/PluginFileLog/
├── FileLogPlugin.swift      # 插件入口：目录迁移、启动/停止、Provider 注册
└── FileLogCoordinator.swift # OSLog 轮询、去重、写入、轮转、清理、诊断打包
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginFileLog"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginFileLog"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderDiagnostics`（诊断包导出）、`ProviderUninstall`（卸载通知）、
  `ProviderStorage`（插件数据目录）。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiLoggingKit`：日志。

### 使用示例

```swift
import PluginFileLog

// 宿主装配
kernel.registerPlugin(FileLogPlugin())

// 插件启动后即可拿到磁盘日志目录；诊断包由 DiagnosticsProviding 暴露
// kernel.resolveProvider((any DiagnosticsProviding).self)?.makeDiagnosticsArchive()
```

## Testing

From this package directory:

```sh
swift test
```
