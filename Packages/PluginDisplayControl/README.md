# PluginDisplayControl

外接显示器控制插件：通过 DDC/CI（VCP 命令 over I2C）调节外接显示器的亮度 / 音量 / 对比度，并支持内建屏幕亮度。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDisplayControl`（target `DisplayControlPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

包内对外公开的类型只有 `DisplayControlPlugin`（插件入口）；下列其余类型为模块内部实现，在此列出以说明职责划分。

### 插件入口

`DisplayControlPlugin` 是 `SuperPlugin`，实现 `PluginDataMigrating` 与 `SuperLog`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.display-control"` |
| `order` | `210` |
| `metadata` | 显示器控制插件元信息 |
| `onRegister(kernel:)` | 注册「关于」与「手册」文档条目 |
| `onBoot(kernel:)` | 从 `StorageProviding` 注入设置目录（必须早于本地存储首次访问），创建 ViewModel 并安装运行时贡献 |
| `onEnable` / `onDisable` / `onShutdown` / `onUnregister` | 安装 / 撤回运行时贡献，撤回文档条目 |

运行时禁用只调用 `onDisable`、不调用 `onShutdown`，因此观察器的 5 秒刷新定时器与订阅、
`DisplayService` 150ms 防抖窗口内尚未执行的硬件写入、以及直接写入活动栏的入口都必须在此显式清理。

### 模型

| 类型 | 说明 |
|------|------|
| `DisplayControlKind` | 可控项枚举（亮度 / 音量 / 对比度），带默认值、存储键、本地化键、标签与图标 |
| `ControlledDisplay` | 一台受控显示器：`CGDirectDisplayID`、存储 ID、名称、是否内建，以及各可控项的支持情况与当前值 |
| `ControlKey` | (显示器 ID, 可控项) 复合键，用于防抖写入的索引 |
| `DisplayWriteResult` | 单次写入结果（键、值、是否成功） |

### 服务层

| 类型 | 说明 |
|------|------|
| `DisplayService` | 主服务：`ObservableObject`，枚举显示器、读值、写值、刷新、恢复默认值；写入按 150ms 防抖，避免 DDC 过载 |
| `DisplayDDCBridge` | DDC/CI 桥：向显示器读写 VCP 特征值（亮度 `0x10`、音量 `0x62` 等） |
| `DDCValueScaling` | DDC 读数与写回的百分比换算：以显示器报告的原始 max 为满量程，不截断到 100 |
| `DDCVolumeWritePlan` | 音量写入策略：零音量只写 speaker volume (`0x62`) 为 0，绝不写 `0x8D`（该通道在部分显示器上会连带请求 screen blank） |
| `DisplayServicesBridge` | 内建屏幕亮度桥，经 `DisplayServices` 私有符号调用 |
| `PrivateDisplaySymbol` | 私有符号表：框架路径 + 符号名 → 函数指针，首次访问时解析并缓存 |
| `Arm64DDCMatcher` | Apple Silicon 上的 DDC 服务匹配（`matchedServices(for:)`） |
| `DisplayControlRuntime` | 运行时配置：设置目录由 `onBoot` 注入 |
| `DisplayControlPluginLocalStore` | 记忆各显示器亮度 / 音量 / 对比度，键名形如 `displayControl.value.<displayStorageID>.<kind>` |

### 观察器与视图模型

| 类型 | 说明 |
|------|------|
| `DisplayControlObserver` | 订阅 `displaysDidChange`（在 displays 写入**之后**发出）同步 ViewModel，并以 5 秒周期触发 `refresh()` |
| `DisplayControlViewModel` | `ObservableObject`，对外暴露 `displays`、刷新、恢复默认值、按显示器读写值 |

### 视图

| 视图 | 说明 |
|------|------|
| `DisplayControlView` | 主控制面板 |
| `DisplayMenuBarPopupView` | 菜单栏弹窗 |
| `DisplayControlAboutView` | 关于页（能力网格 + 环境要求） |
| `DisplayControlManualView` | 说明书（编号章节 / 步骤 / 线框示意图） |

### 能力要点

- **双通道控制**：外接显示器走 DDC/CI（VCP over I2C），内建屏幕亮度走 `DisplayServices`。
- **Apple Silicon 适配**：DDC 服务匹配使用 `Arm64DDCMatcher`。
- **防抖写入**：所有硬件写入 150ms 防抖，避免 DDC 过载；运行时禁用时 `cancelPendingWrites()` 取消窗口内未执行的写入。
- **不支持项自动禁用**：`ControlledDisplay.supports(_:)` 依据探测结果决定各可控项是否可用，视图据此禁用入口。
- **量程正确**：读数与写回都以显示器报告的原始 max 为满量程，避免读数被压成 100%、写回值按比例偏小。
- **参考实现**：基于 [hagimi-monitor](https://github.com/Acerola-1/hagimi-monitor) 的参考实现。

### 目录结构

```
Sources/PluginDisplayControl/
├── DisplayControlPlugin.swift        # 插件入口（组装层）
├── Models/DisplayControlModels.swift # 可控项、显示器模型、复合键、写入结果
├── Observers/DisplayControlObserver.swift # 变更订阅与 5 秒周期刷新
├── Services/
│   ├── DisplayService.swift          # 主服务（枚举 / 读值 / 防抖写入）
│   ├── DDCBridge.swift               # DDC/CI 桥、量程换算、音量写入策略、Arm64 匹配
│   ├── DisplayControlPluginLocalStore.swift # 各显示器记忆值持久化
│   ├── DisplayControlRuntime.swift   # 运行时目录配置
│   ├── PrivateDisplaySymbol.swift    # 私有符号解析与缓存
│   └── PluginLocalization.swift      # 本地化
├── ViewModels/DisplayControlViewModel.swift
└── Views/
    ├── DisplayControlView.swift
    ├── DisplayMenuBarPopupView.swift
    ├── DisplayControlAboutView.swift
    └── DisplayControlManualView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderContentView` / `ProviderDocsView` / `ProviderChatSection` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` | 活动栏、内容视图、文档页与插件数据目录 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` | UI 组件、本地化与日志 |
| `LumiKitTestSupport` → `KitTestIsolation` | 测试隔离 |

```swift
dependencies: [
    .package(path: "../PluginDisplayControl"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDisplayControl"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginDisplayControl

// 注册插件：活动栏出现「显示器控制」入口，点击后进入控制面板
let plugin = DisplayControlPlugin()
kernel.registerPlugin(plugin)
```

包内对外的公开类型只有 `DisplayControlPlugin`；显示器枚举、DDC 桥与防抖写入都在模块内部，
由插件在 `onBoot` 中完成装配，用户通过活动栏面板与菜单栏弹窗操作。

## Testing

From this package directory:

```sh
swift test
```

测试覆盖显示器枚举、量程换算、防抖写入与运行时禁用清理等行为。
