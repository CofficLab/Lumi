# PluginInput

输入源管理插件：按应用自动切换 macOS 键盘输入法，并提供规则配置界面。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginInput`（target `InputPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 插件入口

`InputPlugin` 是 `SuperPlugin`，实现 `PluginDataMigrating` 与 `SuperLog`。

| 成员 | 说明 |
|------|------|
| `id` | `"com.coffic.lumi.plugin.input-manager"` |
| `order` | `70` |
| `metadata` | `category: .system` |
| `legacyDataDirectoryNames` | `["InputPlugin"]`，用于旧数据目录迁移 |
| `onRegister(kernel:)` | 注册「关于」与「手册」文档条目 |
| `onBoot(kernel:)` | 从 `StorageProviding` 注入数据根目录与插件目录，创建 ViewModel，安装运行时贡献 |
| `onEnable(kernel:)` | 重新安装监听器与活动栏入口（曾 Boot 过再启用的路径） |
| `onDisable(kernel:)` | 立即取消应用激活监听并撤回入口 |
| `onShutdown(kernel:)` | 撤回贡献、释放 ViewModel、清空运行时目录 |

### 核心类型

| 类型 | 说明 |
|------|------|
| `InputService` | `@MainActor` 主服务（单例）：持有配置、当前输入源与可用输入源，处理应用激活事件并按规则切换输入源 |
| `InputService.config` | `InputConfig`，`didSet` 时自动持久化 |
| `InputService.currentInputSource` / `availableInputSources` / `lastActiveAppBundleID` | 当前状态 |
| `InputService.switchInputSource(to:)` | 切换到指定输入源 |
| `InputService.addRule(for:sourceID:)` / `removeRule(id:)` | 增删应用 → 输入源规则 |
| `InputService.refreshSources()` | 重新枚举系统输入源 |
| `InputRule` | 一条规则：`appBundleID` + `appName` + `inputSourceID`（`id` 即 bundle ID） |
| `InputConfig` | 配置：`rules`、`defaultInputSourceID`、`isEnabled` |
| `InputSource` | 输入源模型（`id` / `name` / `category` / `isSelectable`），提供 `getAll()`、`current()`、`select()` |
| `InputSettingsViewModel` | 设置页状态：规则列表、可用输入源、开关、运行中的应用、当前选择；订阅应用启动 / 退出通知刷新列表 |
| `InputPluginLocalStore` | 插件本地存储（JSON 编码的配置），支持旧键迁移 |
| `InputPluginRuntimeBridge` | 运行时目录桥接（数据根目录 / 插件目录注入） |

### 观察者

| 类型 | 说明 |
|------|------|
| `InputEventObserver` | 订阅 `NSWorkspace.didActivateApplicationNotification`，把应用激活转发给 `InputService.handleAppActivation`；并观察输入源变化 |
| `InputSettingsObserver` | 订阅服务状态变化，同步到设置页 ViewModel |

### 视图

| 视图 | 说明 |
|------|------|
| `InputSettingsView` | 设置主视图 |
| `AddRuleFormView` | 添加规则表单（选择运行中的应用 + 目标输入源） |
| `InputRuleRowView` | 单条规则行（可改目标输入源、删除） |
| `InputRulesEmptyStateView` | 规则列表空状态 |
| `InputAboutView` | 关于页 |
| `InputManualView` | 说明书（编号章节 / 步骤 / 线框示意图） |

### 能力要点

- **按应用自动切换**：应用激活时按 `InputRule` 把 macOS 输入源切到对应输入法。
- **生命周期与业务开关分离**：`InputService` 只检查业务开关 `config.isEnabled`，不知道插件生命周期；
  因此插件被运行时禁用时必须由 `onDisable` 立即取消监听，否则仍会按旧规则切换系统输入源。
- **输入源列表实时刷新**：`InputSource.getAll()` 在服务初始化时读一次，`refreshSources()` 在设置页出现时重新枚举，
  使运行期间新增的键盘也能出现在候选列表中。
- **目录隔离**：插件数据目录由 `StorageProviding` 注入，测试进程未注入即失败，杜绝静默写入本机真实数据目录。

### 目录结构

```
Sources/PluginInput/
├── InputPlugin.swift            # 插件入口与运行时目录桥接
├── Models/
│   ├── InputRule.swift          # 规则与配置模型
│   └── InputSource.swift        # 输入源模型与 TIS 查询
├── Observers/
│   ├── InputEventObserver.swift # 应用激活 / 输入源变化监听
│   └── InputSettingsObserver.swift
├── Services/
│   ├── InputService.swift       # 主服务
│   ├── InputPluginLocalStore.swift # 本地持久化
│   └── PluginLocalization.swift
├── ViewModels/InputSettingsViewModel.swift
└── Views/
    ├── InputSettingsView.swift
    ├── AddRuleFormView.swift
    ├── InputRuleRowView.swift
    ├── InputRulesEmptyStateView.swift
    ├── InputAboutView.swift
    └── InputManualView.swift
```

## 依赖与集成

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | 插件生命周期与 Provider 解析 |
| `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` | 活动栏、内容视图、文档页与插件数据目录 |
| `LumiUI` / `LumiLocalization` / `LumiLogging` | UI 组件、本地化与日志 |
| `LumiKitTestSupport` → `KitTestIsolation` | 运行时目录隔离（测试进程保护） |

```swift
dependencies: [
    .package(path: "../PluginInput"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginInput"]),
]
```

### 使用示例

```swift
import KernelCore
import PluginInput

// 注册插件
let plugin = InputPlugin()
kernel.registerPlugin(plugin)

// 直接使用服务层：为某个应用添加输入源规则
let service = InputService.shared
if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.Terminal" }),
   let source = InputSource.getAll().first(where: { $0.isSelectable }) {
    service.addRule(for: app, sourceID: source.id)
}
```

`InputService` 的可用输入源列表由 `InputSource.getAll()` 提供；`InputService.availableInputSources` 等
内部状态不向外暴露，外部以 `InputSource` 的公开静态方法查询。

## Testing

From this package directory:

```sh
swift test
```

测试覆盖规则增删、输入源切换、目录隔离与生命周期启停等行为。
