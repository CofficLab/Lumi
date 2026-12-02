# PluginSystemBenchmark

本机性能基准测试：测量 CPU、内存与磁盘性能，结果以图表呈现。

基准测试**完全显式触发**：插件不会自动开始跑分，必须由用户点击开始；
采样在本机进行，不产生任何网络请求。

## Package

- Product: `PluginSystemBenchmark`
- Platform: macOS 14+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `SystemBenchmarkPlugin` | 插件主体（`SuperPlugin`）。在 ActivityBar 注册入口，点击后把 `SystemBenchmarkView` 设为内容视图 |
| `SystemBenchmarkRunner` | `actor`，负责真正跑分：CPU / 内存 / 磁盘三组测量，串行执行并逐段上报进度 |
| `SystemBenchmarkViewModel` | 视图模型：持有 `isRunning` / `progress` / `report` / `errorMessage` / `cancellationMessage`，负责启停与取消 |
| `SystemBenchmarkView` | 仪表盘视图：按类别分组展示测量结果 |

### 数据模型

| 类型 | 说明 |
|------|------|
| `BenchmarkKind` | 基准类别：`cpu` / `memory` / `disk` |
| `BenchmarkMeasurement` | 单项测量：类别、标签、数值、单位、耗时（ms）、补充说明 |
| `BenchmarkReport` | 一次跑分的完整报告：生成时间 + 全部测量项 |
| `BenchmarkProgress` | 跑分阶段：`preparing` / `cpu` / `memory` / `disk` / `finished`，`fraction` 给出 0 / 0.2 / 0.5 / 0.8 / 1 的进度 |
| `BenchmarkError` | 错误：`invalidConfiguration`（配置非法）、`io`（磁盘 I/O 失败） |

### 能力要点

- **CPU**：固定整数负载跑单核与多核（最多 8 个并发 worker）两轮，输出 `ops/s`；
  校验和保持存活，避免被优化器消除基准循环。
- **内存**：分配两块缓冲区做 `write` / `copy` / `read` 三项测试，输出 `MiB/s`；
  `read` 按 64 字节跨步采样，吞吐按实际采样字节数计算。
- **磁盘**：在临时目录写/读一个临时文件，使用 `F_NOCACHE` 绕过系统缓存，
  写后 `fsync`，输出 `MiB/s`；文件在测量结束后自动删除。
- **可取消**：三个阶段之间以及长循环内部都会检查取消状态，
  用户点「取消」后立即停止而无需等待整轮负载跑完。
- **配置可调**：`SystemBenchmarkRunner.Configuration` 可自定义 `cpuIterations`、
  `memoryBufferBytes`、`memoryPasses`、`diskBytes`、`diskChunkBytes`；
  非法配置在跑分开始前即抛出 `BenchmarkError.invalidConfiguration`。
- **插件生命周期**：`onShutdown` 会调用 `viewModel?.cancel()` 中止正在进行的跑分；
  插件元数据策略为 `policy: .disabledByDefault`，默认不启用。

## 目录结构

```
Sources/PluginSystemBenchmark/
├── SystemBenchmarkPlugin.swift   # 插件主体：注册 ActivityBar 入口与内容视图
├── Models/
│   └── BenchmarkModels.swift     # BenchmarkKind / Measurement / Report / Progress / Error
├── Services/
│   └── SystemBenchmarkRunner.swift # actor：CPU / 内存 / 磁盘采样实现
├── ViewModels/
│   └── SystemBenchmarkViewModel.swift # 跑分启停、进度与取消
├── Views/
│   └── SystemBenchmarkView.swift # 仪表盘视图
└── Support/
    └── BenchmarkLocalization.swift # 本地化
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiLocalizationKit` | 多语言文案 |
| `LumiUI` | 通用 UI 组件 |
| `LumiSettings` | 设置项承载 |
| `LumiProviders` | `ProviderActivityBar` / `ProviderContentView` / `ProviderRailView` / `ProviderRootView` / `ProviderToolbar` —— 界面挂载点 |

```swift
dependencies: [
    .package(path: "../PluginSystemBenchmark"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginSystemBenchmark"]),
]
```

### 使用示例

```swift
import PluginSystemBenchmark

// 插件在宿主中注册
let plugin = SystemBenchmarkPlugin()
kernel.registerPlugin(plugin)

// 也可以脱离界面直接跑分
let runner = SystemBenchmarkRunner()
let report = try await runner.run { progress in
    print("进度:", progress)
}
for measurement in report.measurements {
    print("\(measurement.kind.rawValue)/\(measurement.label): "
          + "\(measurement.value) \(measurement.unit)")
}
```

## Testing

From this package directory:

```sh
swift test
```
