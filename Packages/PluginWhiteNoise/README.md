# PluginWhiteNoise

白噪音插件：用 `AVAudioEngine` + `AVAudioSourceNode` 实时逐帧生成白噪音 / 粉噪音 / 棕噪音，
三轨可独立开关、调节音量并混合输出，支持睡眠定时。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginWhiteNoise`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `WhiteNoisePlugin` | 插件入口（`SuperPlugin`）：注册 ActivityBar 入口、主内容视图与文档 |
| `WhiteNoiseView` | 主界面：三轨开关与音量、主音量、播放控制、睡眠倒计时 |
| `WhiteNoiseViewModel` | 视图模型：播放状态、各轨开关与音量、睡眠定时器 |
| `NoiseGenerator` | 实时音频生成器：渲染回调逐帧合成三种噪声并混合输出 |
| `NoiseTrack` | 噪声轨道枚举：`white` / `pink` / `brown`，含标题、副标题、图标与强调色 |

### 行为要点

- **逐帧算法生成**：不使用音频文件，白噪声为均匀分布随机数，
  粉噪声用 Paul Kellet 多阶低通滤波器（每倍频能量恒定），
  棕噪声用积分式算法（能量集中在低频）。
- **实时线程安全**：主线程与音频渲染线程共享的控制量放在 `LockedBox`（`os_unfair_lock`）里，
  渲染循环开始时只花一次短临界区拷贝快照，整段帧循环在锁外计算——
  否则主线程调音量要等一整次实时渲染。
- **滤波器状态不加锁**：粉/棕噪声的滤波器系数由音频线程独占、跨帧持续。
- **混音软限幅**：多轨叠加后做 ±1 软限幅，避免爆音。
- **硬件打断可恢复**：监听 `AVAudioEngineConfigurationChange`，
  设备路由或采样率变化导致引擎被系统停止时，若用户仍期望播放则自动重启；
  无法恢复时回调 `onPlaybackLost`，由 ViewModel 把 UI 同步为停止态。
- **播放意图与引擎状态分离**：引擎被打断不写改"用户期望播放"标志，恢复逻辑据此判断。
- **睡眠定时**：可选关闭 / 15 / 30 / 60 分钟，计时结束后自动停止并清空倒计时。
- **macOS 说明**：macOS 上 `AVAudioSession` 的 category/mode API 在 Swift 中不可用，
  故不做 session 配置，`AVAudioEngine` 默认即可播放并与其它 App 混音。

### 目录结构

```text
Sources/PluginWhiteNoise/
├── WhiteNoisePlugin.swift   # 插件入口：ActivityBar / ContentView / DocsView
├── PluginLocalization.swift
├── Services/
│   ├── NoiseGenerator.swift  # 实时音频引擎与渲染回调
│   └── NoiseTrack.swift      # 噪声轨道定义
├── ViewModels/
│   └── WhiteNoiseViewModel.swift # 播放状态与定时器
└── Views/
    ├── WhiteNoiseView.swift      # 主界面
    ├── WhiteNoiseAboutView.swift
    └── WhiteNoiseManualView.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginWhiteNoise"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginWhiteNoise"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar`：注册「白噪音」入口。
- `LumiProviders` → `ProviderContentView`：作为主内容视图承载播放器。
- `LumiProviders` → `ProviderRootView` / `ProviderRailView` / `ProviderChatSection` / `ProviderToolbar`：
  切换主内容时收起侧栏与聊天区，恢复时还原。
- `LumiProviders` → `ProviderDocsView`：贡献「关于」与「说明书」。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginWhiteNoise

// 宿主装配
kernel.registerPlugin(WhiteNoisePlugin())
```

## Testing

From this package directory:

```sh
swift test
```
