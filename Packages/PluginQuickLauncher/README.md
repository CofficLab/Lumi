# PluginQuickLauncher

全局快速启动器插件：按全局热键唤起浮层，一处搜索应用、文件、Lumi 命令，或直接向 Lumi 提问。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginQuickLauncher`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `QuickLauncherPlugin` | 插件主体（`SuperPlugin`）。装配桥接回调、注册设置项、启动全局热键并扫描已安装应用 |
| `GlobalHotkeyManager` | 基于 Carbon `RegisterEventHotKey` 的系统级全局热键管理器，单例 `GlobalHotkeyManager.shared` |
| `HotkeyCombo` | 热键组合模型（Carbon 键码 + 修饰键掩码），提供 `displayString` 可读描述 |
| `LauncherWindowController` | 启动器浮层窗口控制器（`NSPanel`），单例 `LauncherWindowController.shared` |
| `LauncherView` | 启动器面板视图：输入框 + 分组结果列表 |
| `LauncherSearchModel` | 聚合搜索模型：应用 + 文件（Spotlight）+ Lumi 命令 + AI 问答 |
| `LauncherCommandIndex` | 命令搜索索引：缓存命令 DTO 与归一化键，来源版本变化时才重建 |
| `AppSearchService` | 应用扫描与检索服务，扫描 `/Applications`、`/Applications/Utilities`、`/System/Applications`、`~/Applications` 等目录 |
| `FileSearchService` | 基于 Spotlight（`NSMetadataQuery`）的全局文件搜索服务 |
| `LauncherBridge` | 插件与内核之间的回调桥：`askAIHandler` / `commandGroupsProvider` / `activateMainWindowHandler` |
| `LauncherResult` / `LauncherResultKind` / `LauncherAppItem` / `LauncherFileItem` / `LauncherCommandItem` / `LauncherCommandGroup` | 统一的结果模型与各来源条目模型 |
| `QuickLauncherSettingsViewModel` / `LauncherSettingsView` | 设置页：热键录制、内容源开关 |

### 能力要点

- **全局热键**：默认 `⌥Space`，可在设置页录制自定义组合并持久化到 `UserDefaults`。
  修改时先注册新组合、成功后才替换旧注册并提交状态——注册失败（例如被其它应用占用）时原热键保持不变。
- **聚合搜索**：应用（前缀 > 包含 > 模糊，按名称长度稳定排序）、
  Spotlight 文件（异步返回，带 1.5 秒超时降级）、Lumi 命令（按命令组注册顺序命中）三类结果合并展示。
- **AI 问答**：输入以 `?` 开头时进入提问模式，回车后激活主窗口并把问题发送到会话。
- **内容源开关**：应用 / 文件 / 命令三类来源可分别关闭，状态持久化在 `UserDefaults`
  （`QuickLauncher.Source.apps` / `.files` / `.commands`）。
- **命令来源变化即时失效**：订阅 `ProviderCommand` 的注册表观察者，
  命令组变化时让命令搜索索引缓存失效，避免命中过期缓存。
- **结果身份唯一**：应用条目按路径而非 Bundle ID 区分，避免同一应用的多份副本在列表中身份碰撞；
  重建结果时按结果 ID 恢复选中项，而不是按下标。
- **来源隔离**：文件结果只在仍属于当前查询时才合并，避免回车打开上一条查询遗留的文件。

## 目录结构

```
Sources/PluginQuickLauncher/
├── QuickLauncherPlugin.swift             # 插件主体：装配、设置项、热键启动
├── Observers/
│   └── SpotlightGatheringObserver.swift  # 等待 Spotlight 首批结果（带超时降级）
├── Services/
│   ├── GlobalHotkeyManager.swift         # Carbon 全局热键注册与持久化
│   ├── AppSearchService.swift            # 应用扫描与模糊检索
│   ├── FileSearchService.swift           # Spotlight 文件搜索
│   ├── LauncherCommandIndex.swift        # 命令搜索索引
│   ├── LauncherSearchModel.swift         # 聚合搜索模型与桥接定义
│   └── PluginLocalization.swift
├── ViewModels/
│   └── QuickLauncherSettingsViewModel.swift
└── Views/
    ├── LauncherView.swift                # 启动器面板
    ├── LauncherWindowController.swift    # 浮层窗口
    ├── LauncherSettingsView.swift        # 设置页
    ├── QuickLauncherAboutView.swift
    └── QuickLauncherManualView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiSettings` | `ProviderSettingView`：设置页承载 |
| `LumiProviders` | `ProviderCommand`（命令注册表）、`ProviderDocsView`（文档） |
| `LumiProviderMessageSender` | `ProviderMessageSender`：把 `?` 提问发送到会话 |

```swift
dependencies: [
    .package(path: "../PluginQuickLauncher"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginQuickLauncher"]),
]
```

### 使用示例

```swift
import PluginQuickLauncher

// 插件在宿主中注册（onBoot 时启动全局热键并扫描应用）
let plugin = QuickLauncherPlugin()
kernel.registerPlugin(plugin)

// 唤起 / 隐藏启动器浮层
LauncherWindowController.shared.toggle()

// 单独使用应用检索
let apps = AppSearchService.shared.search(matching: "xcode")
for app in apps.prefix(5) {
    print("\(app.name) — \(app.path)")
}
```

## Testing

From this package directory:

```sh
swift test
```
