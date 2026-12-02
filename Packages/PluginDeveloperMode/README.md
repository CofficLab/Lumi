# PluginDeveloperMode

Lumi 插件：提供开发者模式的运行时开关，并在 Debug 构建下向全局工具栏注册切换按钮。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDeveloperMode`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

开发者模式插件（插件 ID `com.coffic.lumi.plugin.developer-mode`，`order = 1`，
`policy = .alwaysOn`）。它本身不实现诊断逻辑，只负责把内核的
`DeveloperModeProviding` 接到 UI 上：用户在工具栏点一下「DEV」即可开关开发者模式。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `DeveloperModePlugin` | 插件入口：解析 Provider、装配能力适配器 / ViewModel / 观察者、注册工具栏条目 |
| `DeveloperModeCapability` / `DeveloperModeCapabilityAdapter` | 收窄 `DeveloperModeProviding`：`isEnabled`、`toggle()`、观察者 |
| `DeveloperModeViewModel` | 开关状态的唯一数据来源（`@Published isEnabled`） |
| `DeveloperModeObserver` | Provider 事件 → ViewModel 的桥梁（`.enabledChanged`） |
| `DeveloperModeToggleView` | 工具栏开关视图（锤形图标 + `DEV` 文案 + 胶囊背景） |

### 目录结构

```text
Sources/PluginDeveloperMode/
├── DeveloperModePlugin.swift                # 插件入口
├── Capabilities/
│   └── DeveloperModeCapability.swift        # 能力边界 + Adapter
├── Observers/
│   └── DeveloperModeObserver.swift          # Provider 事件 → ViewModel
├── Support/
│   └── PluginLocalization.swift
├── ViewModels/
│   └── DeveloperModeViewModel.swift         # 开关状态
└── Views/
    └── DeveloperModeToggleView.swift        # 工具栏开关视图
```

### 能力要点

- **单一数据源**：`DeveloperModeViewModel` 是开关状态的唯一来源。
  View 只依赖 ViewModel，**不直接访问** `DeveloperModeProviding`。
- **单向数据流**：用户点击 → `ViewModel.toggle()` → `Capability.toggle()` →
  Provider 发出 `.enabledChanged` → `DeveloperModeObserver` → `ViewModel.update(isEnabled:)` →
  View 重绘。外部状态变化与用户操作走同一条路径。
- **仅 Debug 可见**：工具栏条目在 `#if DEBUG` 下才注册，Release 构建中
  `toolbarItems` 为空数组，不会出现开发者开关。
- **Adapter 弱引用**：`DeveloperModeCapabilityAdapter` 对 Provider 持弱引用，
  避免延长内核 Provider 的生命周期。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderDeveloperMode`（开关状态契约）、`ProviderToolbar`（工具栏条目） |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(path: "../PluginDeveloperMode"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDeveloperMode"]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `DeveloperModePlugin()`。

### 使用示例

```swift
import PluginDeveloperMode

// 宿主装配插件（Debug 构建下会在全局工具栏出现 DEV 开关）
try kernel.registerPlugin(DeveloperModePlugin())

// 其他插件通过 Provider 契约读取开发者模式状态
if let devMode = kernel.resolveProvider((any DeveloperModeProviding).self) {
    let enabled = devMode.isEnabled
    devMode.addObserver { event in
        if case .enabledChanged(let value) = event { print("developer mode:", value) }
    }
}
```

## Testing

From this package directory:

```sh
swift test
```

覆盖：插件注册 / 卸载流程、ViewModel 状态同步与切换意图、观察者事件写入。
