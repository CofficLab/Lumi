# PluginScreenRecorder

屏幕录制插件：通过对话把指定应用窗口或整个显示器录制成视频文件，
提供 `start_recording` / `stop_recording` / `list_recordable_apps` 三个 Agent 工具，并带有悬浮录制指示器与权限设置页。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginScreenRecorder`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ScreenRecorderPlugin` | 插件入口（`SuperPlugin`）：装配数据目录、注册工具与设置页 |
| `StartRecordingV2Tool` | 工具 `start_recording`：解析参数并启动一次录制会话 |
| `StopRecordingV2Tool` | 工具 `stop_recording`：停止录制并返回文件摘要 |
| `ListRecordableAppsV2Tool` | 工具 `list_recordable_apps`：列出可作为录制目标的可见窗口 |
| `RecordingSessionManager` | 会话管理器（单例）：启动 / 停止 / 取消录制，广播录制活动 |
| `RecordingSession` / `RecordingConfig` / `RecordingTarget` | 会话运行时快照与录制配置（目标、帧率、分辨率、音轨、输出目录） |
| `RecordingActivity` | 录制活动事件：`idle` / `recording` / `stopping` / `finished` / `error` |
| `RecordingResult` | 录制结果：输出路径、时长、文件大小、宽高 |
| `RecordingError` | 友好错误：权限缺失、目标窗口不存在、磁盘已满、编码失败等 |
| `RecordingFileWriter` | 临时文件与最终文件管理：落盘、重命名、清理过期临时文件 |
| `RecordableWindowProvider` | 通过 `CGWindowListCopyWindowInfo` 枚举可见窗口并解析目标 |
| `RecordingPermissionService` | 屏幕录制 / 麦克风权限检测、请求与跳转系统设置 |
| `ScreenCaptureRecorder` | 基于 ScreenCaptureKit + AVAssetWriter 的采集与编码实现 |
| `RecordingIndicatorController` | 悬浮指示器：显示目标、计时与停止按钮 |
| `ScreenRecorderRuntime` | 运行时目录注入，并做崩溃恢复清理 |

### 工具参数

`start_recording`：

| 参数 | 类型 | 说明 |
|------|------|------|
| `application` | string | 目标应用名或 bundle id（`target=app_window` 时必填） |
| `window_title` | string | 目标窗口标题（可选） |
| `target` | string | `app_window`（默认）或 `display` |
| `duration_seconds` | integer | 最长录制时长，1–3600 |
| `include_app_audio` | boolean | 是否采集应用音频，默认 false |
| `include_microphone` | boolean | 是否采集麦克风，默认 false |
| `frame_rate` | integer | 帧率，1–60，默认 30 |
| `resolution_height` | integer | 输出高度（≥2，偶数），缺省跟随源尺寸 |
| `output_directory` | string | 输出目录，默认 `~/Downloads` |
| `filename` | string | 输出文件名 |

`stop_recording` 无参数；`list_recordable_apps` 支持可选 `filter`（按应用名或 bundle id 过滤）。

### 行为要点

- **风险等级区分**：`start_recording` 为 `high`（涉及隐私录屏），`stop_recording` 为 `low`，
  `list_recordable_apps` 为 `safe`。
- **拒绝录自己**：录制目标是 Lumi 自身窗口时抛出 `RecordingError.targetIsLumi`。
- **参数先校验再钳制**：`RecordingConfig` 会把过小的值钳到 1，钳制后就看不出用户请求了多少，
  因此先用 `RecordingResolution.validate(height:)` 校验原始值再构造配置。
- **分辨率下限**：H.264 要求宽高为偶数，高度 1 会被对齐成 0 而无法编码，
  因此显式拒绝并提示最小值为 2。
- **麦克风能力显式拒绝**：`SCStream` 麦克风采集自 macOS 15 起提供，
  macOS 14 上必须明确报错而不是静默降级成"成功但无声"。
- **应用音频需显式投递**：ScreenCaptureKit 不会自动投递应用音频样本，
  采集侧需要显式配置音频输出，否则会沿成功路径静默缺少声音。
- **悬浮指示器**：录制中显示目标与计时并提供停止按钮；
  `RecordingSessionObserver` 依据会话活动驱动显示 / 更新 / 隐藏。
- **禁用时必须停止录制**：会话管理器是独立于插件生命周期的单例，
  `onShutdown` 显式调用 `shutdown()` 停止并落盘，否则停用插件后采集仍在继续而停止工具已被移除。
- **崩溃恢复**：启动时清理插件目录中超过 24 小时的临时录制文件。
- **权限缺失自动引导**：屏幕录制或麦克风权限缺失时，打开对应的系统设置面板并给出可读提示。

### 目录结构

```text
Sources/ScreenRecorderPlugin/
├── ScreenRecorderPlugin.swift      # 插件入口与三个 Agent 工具
├── ScreenRecorderRuntime.swift     # 运行时目录与临时文件清理
├── ScreenRecorderLocalization.swift
├── Models/
│   └── RecordingModels.swift       # 会话、配置、目标、活动、结果、错误
├── Services/
│   ├── RecordingSessionManager.swift # 会话生命周期
│   ├── ScreenCaptureRecorder.swift   # ScreenCaptureKit 采集与编码
│   ├── RecordingFileWriter.swift     # 文件落盘与清理
│   ├── RecordableWindowProvider.swift# 可见窗口枚举与目标解析
│   └── RecordingPermissionService.swift # 权限检测与引导
├── Observers/
│   ├── ApplicationActivationObserver.swift # 权限状态刷新
│   └── RecordingSessionObserver.swift      # 录制活动订阅
├── Tools/
│   └── RecordingToolSupport.swift   # 默认输出目录等工具辅助
└── Views/
    ├── RecordingIndicatorController.swift # 悬浮指示器
    ├── ScreenRecorderSettingsView.swift   # 权限设置页
    ├── ScreenRecorderAboutView.swift
    └── ScreenRecorderManualView.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginScreenRecorder"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginScreenRecorder"]),
]
```

依赖说明：

- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议与 `ToolExecutionError`。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiProviders` → `ProviderStorage`：注入插件专属数据目录（存放临时录制文件）。
- `LumiProviders` → `ProviderDocsView`：贡献「关于」与「说明书」。
- `LumiSettings` → `ProviderSettingView`：贡献权限设置页入口。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLoggingKit`：界面与日志。

运行时还需要 macOS 的「屏幕录制」权限（采集应用音频时还需麦克风权限）。

### 使用示例

```swift
import PluginScreenRecorder

// 宿主装配
kernel.registerPlugin(ScreenRecorderPlugin())

// 也可以直接使用会话管理器（工具之外的用法）
try await RecordingSessionManager.shared.start(
    config: RecordingConfig(
        target: .appWindow(application: "Safari", windowTitle: nil),
        frameRate: 30,
        outputDirectory: URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
    )
)
```

## Testing

From this package directory:

```sh
swift test
```
