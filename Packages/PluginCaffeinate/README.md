# PluginCaffeinate

防休眠插件：通过 IOKit 电源断言阻止系统（及屏幕）休眠，支持定时、手动与菜单栏快捷操作。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随共享远程包 `LumiPluginCaffeinate`
> （`lumi-softworks/LumiPluginCaffeinate`）分发，宿主通过
> `.product(name: "PluginCaffeinate", package: "LumiPluginCaffeinate")` 引用。
> 插件 ID 保持 `com.coffic.lumi.plugin.caffeinate` 不变，用户已保存的启用状态与
> 插件数据目录因此继续有效。

## Package

- Product: `PluginCaffeinate`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

防休眠插件（默认 `order = 7`，`policy = .enabledByDefault`）。它是**共享远程包**：
宿主（Lumi / Wakey / …）在装配时注入自己的品牌配置，插件本身不写死任何宿主品牌信息。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `PluginCaffeinate` | 插件入口：绑定宿主能力、注册菜单栏弹窗 / 设置页 / 说明书 / 关于 / Agent 工具 |
| `CaffeinateConfiguration` | 品牌配置：插件 ID、日志子系统、无障碍标识前缀 |
| `CaffeinateManager` | 防休眠核心：电源断言的创建 / 释放、计时器、时长管理、默认模式持久化、Logo 高亮同步 |
| `CaffeinateEnvironment` | 系统能力抽象：创建 / 释放断言、关屏、计时、自定义时长读写（生产用真实实现，测试可注入） |
| `CaffeinateLocalStore` | 本地存储：默认启动模式、自定义时长，落盘在插件 `settings/settings.plist` |
| `CaffeinateSettingsView` / `CaffeinateManualView` / `CaffeinateAboutView` | 设置页、说明书与关于页 |
| `CaffeinatePopupView` / `CaffeinateQuickActions` | 菜单栏弹窗与快捷操作区 |
| `DurationPicker` / `DurationOption` | 时长选择器与时长选项（不定时 / N 分钟 / N 小时） |
| `CaffeinateActivateTool` / `…DeactivateTool` / `…StatusTool` / `…TurnOffDisplayTool` | 四个 Agent 工具 |

### 目录结构

```text
Sources/PluginCaffeinate/
├── PluginCaffeinate.swift        # 插件入口
├── CaffeinateConfiguration.swift # 品牌配置
├── CaffeinateManager.swift       # 防休眠核心
├── CaffeinateEnvironment.swift   # 系统能力抽象
├── CaffeinateLocalStore.swift    # 本地存储
├── CaffeinateSettingsView.swift  # 设置页
├── PopupView.swift               # 菜单栏弹窗
├── QuickActions.swift            # 快捷操作区
├── DurationPicker.swift          # 时长选择器
├── Tools/
│   ├── CaffeinateActivateTool.swift
│   ├── CaffeinateDeactivateTool.swift
│   ├── CaffeinateStatusTool.swift
│   └── CaffeinateTurnOffDisplayTool.swift
└── Views/
    ├── CaffeinateAboutView.swift
    └── CaffeinateManualView.swift
```

### 能力要点

- **两种运行模式**：`systemOnly`（阻止系统休眠，允许关屏）与
  `systemAndDisplay`（系统与屏幕都不休眠）。
- **「立刻关屏」不是第三种模式**：`activateAndTurnOffDisplay()` 的稳态是
  「防休眠 + 允许关屏」，只是额外附带一次关屏副作用。
  因此它在弹窗里被单列成「即时动作组」，不占用「当前生效模式」的对勾位——
  否则用户点了它之后看到第二项打勾，会误以为自己改错了模式。
- **抽象副作用**：「立刻关闭显示器」在测试进程里会真的熄灭开发机的屏幕，
  电源断言创建失败等分支也无法稳定复现，因此 IOKit 断言、`pmset` 关屏、
  计时器与偏好读写都收敛到 `CaffeinateEnvironment` 协议之后。
- **释放失败要说实话**：`releaseAssertion` 返回 IOKit 返回码，
  非 0 表示断言仍在系统中生效，调用方不得宣称「已恢复正常休眠策略」。
- **失败回滚**：显示断言创建失败时回滚已创建的系统断言。
- **按插件 ID 寻址存储**：`CaffeinateLocalStore` 按 pluginID 缓存目录，
  避免单例被多个插件实例共享时后一次 `configure` 把前一次的目录顶掉。
- **工具与 UI 共用同一个管理器**：Agent 触发的防休眠会同步反映到菜单栏弹窗与 Logo 高亮。
- **卸载即释放**：插件 `onShutdown` 时若仍处于防休眠状态，会释放电源断言与定时器。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderMenuBar`（菜单栏弹窗）、`ProviderDocsView`（说明书 / 关于）、`ProviderLogo`（高亮）、`ProviderStorage`（数据目录） |
| `LumiSettings` | `ProviderSettingView`：设置页入口 |
| `LumiProviderToolManager` | 注册 / 注销四个 Agent 工具 |
| `LumiKitAgentTool` | `KitAgentTool`：工具协议 |
| `LumiKernel` / `LumiUI` / `LumiLogging` | 内核、UI 与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiPluginCaffeinate.git", from: "1.2.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginCaffeinate", package: "LumiPluginCaffeinate"),
    ]),
]
```

宿主装配时注入自己的品牌配置：

```swift
import PluginCaffeinate

try kernel.registerPlugin(
    PluginCaffeinate(
        configuration: CaffeinateConfiguration(
            pluginID: "com.coffic.lumi.plugin.caffeinate",
            loggerSubsystem: "com.coffic.lumi.plugin.caffeinate"
        ),
        order: 7,
        policy: .enabledByDefault
    )
)
```

### 使用示例

```swift
import PluginCaffeinate

// 菜单栏弹窗：展示当前模式与快捷操作
// CaffeinateManager.shared.activate(mode: .systemAndDisplay, duration: 3600)
// CaffeinateManager.shared.deactivate()

// Agent 工具参数示例：
// caffeinate_activate(mode: "systemAndDisplay", duration: 3600)
// caffeinate_status()
// caffeinate_deactivate()
// caffeinate_turn_off_display()
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiPluginCaffeinate.git
cd LumiPluginCaffeinate && swift test
```

覆盖：电源断言的创建 / 释放与失败回滚、时长选项与自定义时长持久化、
默认启动模式的应用、工具参数校验。
