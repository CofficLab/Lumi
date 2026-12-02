# PluginLogoManager

Logo 中央注册器：实现 `LogoProviding`，集中收集各插件贡献的 Logo 项，负责去重、按 `order` 排序并维护菜单栏高亮状态。

## Package

- Product: `PluginLogoManager`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

> 源码位置：本模块的实现在共享包 `LumiPluginLogos`（`https://github.com/lumi-softworks/LumiPluginLogos.git`）的
> `Sources/PluginLogoManager` 下，宿主通过 `.product(name: "PluginLogoManager", package: "LumiPluginLogos")` 引入；
> 本仓库 `Packages/PluginLogoManager` 目录只保留说明文档。

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `LogoManager` | `LogoProviding` 的自研实现（同时是 `ObservableObject`），持有 Logo 项字典与顺序，按 `order` 降序对外暴露 `allLogoItems` |
| `PluginLogoManager` | 装配插件（`SuperPlugin`），`order = 4`，启动时以本实现替换内核预注册的 `DefaultLogoProviding` |
| `LogoManagerConfiguration` | 宿主品牌配置：`pluginID`、`loggerSubsystem`、`policy`、`contributesAboutEntry`、`appDisplayName` |
| `LogoManagerAboutView` | 「关于」页视图，说明中央注册、排序与高亮三项能力 |

### `LogoManager` 能力

| 成员 | 说明 |
|------|------|
| `allLogoItems: [LogoItem]` | 已注册的 Logo 项，按 `order` 降序；消费方取最高优先级项渲染 |
| `isLogoHighlighted: Bool` | 菜单栏 Logo 的高亮状态 |
| `registerLogoItem(_:)` | 注册（追加语义，同 id 覆盖）；新 id 会进入顺序表，随后重新排序并广播 `itemsChanged` |
| `unregisterLogoItem(id:)` | 注销指定 Logo 项并广播 `itemsChanged` |
| `clearAllContributions()` | 清空全部贡献（供全量重建） |
| `setLogoHighlighted(_:)` | 设置高亮状态，值变化时广播 `highlightChanged` |
| `addLogoObserver(_:)` | 订阅 `LogoProvidingEvent`（`.itemsChanged` / `.highlightChanged`），返回可 `cancel()` 的句柄 |

广播时会同时发送 `objectWillChange` 与类型化 observer 回调——菜单栏宿主只订阅
`ObservableObject.objectWillChange`，两者缺一会导致高亮变化要等无关重绘才生效。

### 装配流程

1. `onBoot(kernel:)` 创建 `LogoManager`，先把已有 `LogoProviding`（内核默认实现）已有的
   `allLogoItems` 逐个复制过来，并同步 `isLogoHighlighted`，避免数据丢失。
2. `kernel.unregisterProvider((any LogoProviding).self)` 注销内核默认实现。
3. `kernel.registerHostProvider((any LogoProviding).self, manager)` 注册本实现。
4. `onShutdown(kernel:)` 释放管理器；宿主 Provider 的撤回由内核按插件归属完成。

插件 id、启用策略与是否贡献「关于」页由 `LogoManagerConfiguration` 注入，默认值保持 Lumi 的
历史行为（`com.coffic.lumi.plugin.logo-manager`、`.alwaysOn`）。各宿主必须沿用各自的历史 id，
因为用户保存的插件启用状态按 id 存储。

`order = 4` 保证它早于 `PluginLLMManager`（5）、`PluginToolManager`（6）、`PluginAgentLoop`（8）
以及各 Logo 贡献插件（如 `LogoCofficPlugin` order=100）启动，使后续插件
`resolveProvider((any LogoProviding).self)` 拿到的是本实现。

### Logo 来源与存储

- Logo 不是位图资源：贡献方通过 `LogoItem(id:order:makeView:)` 提交 SwiftUI 视图工厂，
  由管理器按 `LogoScene`（`general` / `about` / `appIcon` / `statusBar` / `statusBarHighlighted`）
  生成对应视图。
- **全部保存在内存**：注册表不落盘，宿主重启后由各贡献插件在 `onBoot` 重新注册。
- 尺寸与格式由视图自身决定（矢量绘制，无固定像素与图片格式）。

### 目录结构

```
Sources/PluginLogoManager/            # 位于共享包 LumiPluginLogos
├── LogoManager.swift                 # LogoProviding 实现：注册/注销/排序/高亮/观察者
├── LogoManagerConfiguration.swift    # 宿主品牌配置
├── PluginLogoManager.swift           # 插件入口：替换默认 LogoProviding
├── Support/PluginLocalization.swift  # 插件作用域本地化
└── Views/LogoManagerAboutView.swift  # 「关于」页视图
```

## 依赖与集成

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiPluginLogos.git", from: "1.0.1"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginLogoManager", package: "LumiPluginLogos"),
    ]),
]
```

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | `SuperPlugin` 生命周期契约、`PluginMetadata`、`PluginEnablePolicy` |
| `LumiProviders` → `ProviderLogo` | `LogoProviding` / `LogoItem` / `LogoScene` / `LogoObserverHandle` 契约 |
| `LumiProviders` → `ProviderDocsView` | 「关于」页条目贡献 |
| `LumiLogging` → `LumiLoggingKit` | 结构化日志 |
| `LumiLocalization` → `LumiLocalizationKit` | 插件作用域本地化 |
| `LumiUI` | 关于页使用的 `LandingHero` / `LandingSection` 等组件 |

### 使用示例

宿主装配：

```swift
import PluginLogoManager

// 默认配置（保持 Lumi 历史行为）
let plugin = PluginLogoManager()

// 其他宿主注入自己的品牌配置
let branded = PluginLogoManager(
    configuration: LogoManagerConfiguration(
        pluginID: "com.coffic.gitok.plugin.logo-manager",
        loggerSubsystem: "com.coffic.gitok.plugin.logo-manager",
        policy: .disabled,
        contributesAboutEntry: true,
        appDisplayName: "GitOK"
    )
)
```

贡献方插件注册自己的 Logo 项：

```swift
import ProviderLogo

logo.registerLogoItem(
    LogoItem(id: "com.example.my-logo", order: 300) { scene in
        MyLogoView(scene: scene)
    }
)
```

消费方按优先级取用并订阅高亮变化：

```swift
let item = logo.highestPriorityLogoItem      // order 最大者
let handle = logo.addLogoObserver { event in
    if case .highlightChanged(let highlighted) = event { print(highlighted) }
}
// 结束时
handle.cancel()
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiPluginLogos.git
cd LumiPluginLogos && swift test --filter PluginLogoManagerTests
```
