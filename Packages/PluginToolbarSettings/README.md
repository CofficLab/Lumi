# PluginToolbarSettings

工具栏设置按钮插件：在 Lumi 工具栏右侧追加一个齿轮图标按钮，点击后发出「打开设置」通知，由宿主 App 打开设置窗口。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginToolbarSettings`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `SettingsToolbarPlugin` | 插件入口（`SuperPlugin`）：在 `onBoot` 解析 `ToolbarProviding` 并注册设置按钮 |
| `Notification.Name.lumiOpenSettings` | 「打开设置」通知名：按钮点击后广播，与具体设置窗口 ID 解耦 |

### 行为要点

- **追加而非覆盖**：通过 `ToolbarProviding.addToolbarItems(_:)` 注册，
  不影响其它插件已贡献的工具栏项。
- **与旧版样式一致**：按钮复用 `LumiUI` 的 `AppIconButton(systemImage: "gearshape")`，
  保持 10pt 图标 + 圆角背景 + hover/按压反馈的既有外观。
- **标题必须本地化**：`ToolbarItem.title` 会被宿主直接用作 `.help(...)` 悬停提示，
  因此必须经过 `pluginLocalization` 解析，不能写死某一语言的字面量。
- **优雅降级**：工具栏 Provider 未注册时直接返回，不贡献按钮，也不抛错。
- **幂等撤回**：`onShutdown` 时按 id `settings` 移除工具栏项。

### 目录结构

```text
Sources/PluginToolbarSettings/
├── SettingsToolbarPlugin.swift  # 插件入口与工具栏项构造
├── OpenSettingsNotification.swift # .lumiOpenSettings 通知名
└── Support/
    └── PluginLocalization.swift # 本地化入口
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginToolbarSettings"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginToolbarSettings"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderToolbar`：注册与撤回工具栏项。
- `LumiUI`：按钮视图（`AppIconButton`）与主题样式。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。
- `LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

宿主 App 监听通知并打开设置窗口：

```swift
NotificationCenter.default.addObserver(
    forName: .lumiOpenSettings,
    object: nil,
    queue: .main
) { _ in
    openSettingsWindow()
}
```

### 使用示例

```swift
import PluginToolbarSettings

// 宿主装配
kernel.registerPlugin(SettingsToolbarPlugin())
```

## Testing

From this package directory:

```sh
swift test
```
