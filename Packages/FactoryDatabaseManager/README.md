# FactoryDatabaseManager

Lumi 应用的 **Database Manager 独立宿主装配包**：把数据库管理相关的能力注册进内核，产出一个只包含「代码编辑器宿主 + 数据库管理器」两个常驻插件的独立 App。

它不提供业务能力，职责是**接线**：组装内核、创建主视图与设置视图、并提供打开外部数据库文件的入口。

## Package

- Product: `FactoryDatabaseManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `FactoryDatabaseManager` | `@MainActor` 枚举，宿主装配入口，暴露 `makeKernel()` / `makeMainView(kernel:)` / `makeSettingsView(kernel:)` / `openExternalFile(_:kernel:)` |
| `DedicatedPluginFactory`（private） | 私有 `PluginFactory` 实现，只产出本宿主的两个插件 |
| `DedicatedAlwaysOnPlugin`（private） | 私有 `SuperPlugin` 包装器，把被包装插件的启用策略强制改为 `.alwaysOn`，并完整转发全部生命周期钩子 |

### 装配了什么

`DedicatedPluginFactory.makePlugins()` 返回固定的两个插件：

| 插件 | 插件 ID | 说明 |
|------|---------|------|
| `CodeEditorHostPlugin()` | `com.coffic.lumi.plugin.editor-host` | 代码编辑器宿主，提供编辑表面与外部文件打开能力 |
| `DatabaseManagerPlugin()` | `com.coffic.lumi.plugin.database-manager` | 数据库管理器，提供数据库连接、Schema 查看、只读查询等能力 |

### 装配与接线方式

```swift
try KernelFactory.makeKernel(
    providerFactory: DefaultProviderFactory(),
    pluginFactory: DedicatedPluginFactory()
)
```

- `DefaultProviderFactory()`：内核默认的 Provider 集合（存储、对话、工具、文档等契约实现）。
- `DedicatedPluginFactory()`：本宿主专属的插件集合，替换掉完整 Lumi 的插件栈。

### AlwaysOn 包装的语义

`DedicatedAlwaysOnPlugin` 只做一件事——把 `PluginMetadata.policy` 覆写为 `.alwaysOn`，即两个插件在独立 App 里不可被用户关闭。其余元数据（`id` / `name` / `description` / `version` / `category` / `stage` / `permissions`）原样透传。

生命周期方法（`onBoot` / `onReady` / `onShutdown` / `onEnable` / `onDisable` / `onRegister` / `onUnregister`）全部转发给被包装插件。特别注意 `onRegister` / `onUnregister` 也必须转发：`DatabaseManagerPlugin` 在这两个钩子里注入与撤回 About 页与说明书文档，漏转会让独立 App 永远缺少「关于」页与「说明书」页（回归 #321）。

### 打开外部文件

`openExternalFile(_:kernel:)` 通过内核解析 `ExternalFileOpening` 协议并调用其 `open(url)`，把「双击一个 `.sqlite` 文件就用数据库管理器打开」的入口收敛到一处。

### 目录结构

```
Sources/FactoryDatabaseManager/
└── FactoryDatabaseManager.swift   # 宿主入口：makeKernel / makeMainView / makeSettingsView / openExternalFile
                                 #   私有 DedicatedPluginFactory 与 DedicatedAlwaysOnPlugin
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `FactoryLumi`（本地 `../FactoryLumi`） | `KernelFactory.makeKernel` / `makeMainView` / `makeSettingsView` 等宿主内核工厂 |
| `LumiKernel`（`KernelCore`） | 内核容器 `KernelCoreContainer`、Provider 解析、`PluginFactory` / `SuperPlugin` / `PluginMetadata` 等内核契约 |
| `PluginCodeEditorHost`（本地 `../PluginCodeEditorHost`） | 被装配的代码编辑器宿主插件 |
| `PluginDatabaseManager`（本地 `../PluginDatabaseManager`） | 被装配的数据库管理器插件 |
| `ProviderExternalFile`（本地 `../ProviderExternalFile`） | `ExternalFileOpening` 协议，用于打开外部数据库文件 |

```swift
dependencies: [
    .package(path: "../FactoryDatabaseManager"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["FactoryDatabaseManager"]),
]
```

### 使用示例

```swift
import FactoryDatabaseManager
import KernelCore

// 1. 组装独立内核（只含编辑器宿主 + 数据库管理器）
let kernel = try FactoryDatabaseManager.makeKernel()

// 2. 创建主视图与设置视图
let mainView = try FactoryDatabaseManager.makeMainView(kernel: kernel)
let settingsView = try FactoryDatabaseManager.makeSettingsView(kernel: kernel)

// 3. 打开外部数据库文件
let opened = FactoryDatabaseManager.openExternalFile(
    URL(fileURLWithPath: "/path/to/app.sqlite"),
    kernel: kernel
)
```

## Testing

From this package directory:

```sh
swift test
```
