# PluginVideoConverter

视频格式转换插件：拖入视频文件，选择输出格式后调用 FFmpeg 完成转码，并展示进度与日志。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginVideoConverter`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `VideoConverterPlugin` | 插件入口（`SuperPlugin`）：注册 ActivityBar 入口、主内容视图与文档 |
| `VideoConverterViewModel` | 视图模型：文件选择、格式选择、进度与日志、取消 |
| `VideoConverterService` | `actor`：封装 FFmpeg CLI，负责探测时长、转码与进度回调 |
| `VideoConverting` | 后端最小契约（`convert` / `cancel`），供 ViewModel 注入替身测试 |
| `VideoFormat` | 输出格式枚举：`mp4` / `mov` / `mkv` / `avi` / `webm` / `gif`，含 FFmpeg 编码器映射 |
| `VideoFileItem` | 已选择的视频文件（路径 + 大小） |
| `VideoConverterMainView` / `DropZoneView` / `ConversionSettingsView` / `ConversionLogView` | 主界面：拖放区、输出格式设置、转换日志 |

### 行为要点

- **FFmpeg 路径探测**：依次尝试 `/opt/homebrew/bin/ffmpeg`、`/usr/local/bin/ffmpeg`、
  `/usr/bin/ffmpeg`，最后回退 `which ffmpeg`；都找不到时抛 `VideoConverterError.ffmpegNotFound`。
- **stderr 与进程退出并发排空**：先 wait 后读会在管道写满时与 FFmpeg 互相等待而永久死锁，
  因此用 `AsyncStream` 边跑边解析 `time=` 行换算进度。
- **进度基于容器时长**：`probeDuration` 用 `ffmpeg -i` 只读元数据拿到 Duration，
  避免 `-f null -` 完整解码整个视频；探测进程同样可被取消终止。
- **不阻塞 actor**：`waitUntilExit` 会让 `cancel()` 永远排不进来，
  因此改用 `terminationHandler` + `withCheckedThrowingContinuation` 异步等待。
- **取消即终止进程**：`cancel()` 调用 `process.terminate()`，并置取消标志，
  转换在下一个检查点抛出 `CancellationError`。
- **回合身份守卫**：ViewModel 用 `conversionGeneration` 拒绝旧任务的迟到回调，
  避免"切换选择后旧进度覆盖新任务"。
- **管道 fd 确定性回收**：显式关闭 `readabilityHandler` 与读写端，不依赖 autorelease pool。
- **格式与编码器映射**：`mp4`/`mov`/`mkv` → `libx264`，`avi` → `mpeg4`，
  `webm` → `libvpx-vp9`，`gif` → `gif`（额外传 `-f gif`）。

### 目录结构

```text
Sources/PluginVideoConverter/
├── VideoConverterPlugin.swift   # 插件入口：ActivityBar / ContentView / DocsView
├── VideoConverterViewModel.swift# 转换状态、进度、日志与取消
├── PluginLocalization.swift
├── VideoConverterLocalization.swift
├── Models/
│   ├── VideoFormat.swift        # 输出格式与 FFmpeg 参数
│   └── VideoFileItem.swift      # 选中的视频文件
├── Services/
│   ├── VideoConverterService.swift # FFmpeg actor 实现
│   └── VideoConverting.swift    # 后端契约
└── Views/
    ├── VideoConverterMainView.swift
    ├── DropZoneView.swift        # 拖放区
    ├── ConversionSettingsView.swift
    ├── ConversionLogView.swift
    ├── VideoConverterAboutView.swift
    └── VideoConverterManualView.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginVideoConverter"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginVideoConverter"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar`：注册「视频转换」入口。
- `LumiProviders` → `ProviderContentView`：作为主内容视图承载转换界面。
- `LumiProviders` → `ProviderRootView` / `ProviderRailView` / `ProviderChatSection` / `ProviderToolbar`：
  切换主内容时收起侧栏与聊天区，恢复时还原。
- `LumiProviders` → `ProviderDocsView`：贡献「关于」与「说明书」。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

运行时还需系统中可用的 `ffmpeg`（Homebrew 等方式安装）。

### 使用示例

```swift
import PluginVideoConverter

// 宿主装配
kernel.registerPlugin(VideoConverterPlugin())
```

## Testing

From this package directory:

```sh
swift test
```
