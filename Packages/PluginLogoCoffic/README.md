# PluginLogoCoffic

Coffic 咖啡主题 Logo 贡献插件：向中央 Logo 注册器提交一枚「会冒热气的咖啡杯」，彩色动画版用于常规展示，单色版用于菜单栏。

## Package

- Product: `PluginLogoCoffic`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

> 源码位置：本模块的实现在共享包 `LumiPluginLogos`（`https://github.com/lumi-softworks/LumiPluginLogos.git`）的
> `Sources/PluginLogoCoffic` 下，宿主通过 `.product(name: "PluginLogoCoffic", package: "LumiPluginLogos")` 引入；
> 本仓库 `Packages/PluginLogoCoffic` 目录只保留说明文档。


## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `LogoCofficPlugin` | 插件入口（`SuperPlugin`），默认 order 100；`onBoot` 时向 `LogoProviding` 注册自己的 `LogoItem`，`onShutdown` 时注销 |
| `LogoCofficConfiguration` | 宿主品牌配置：`pluginID`、`order`、`loggerSubsystem`、`policy`、`contributesAboutEntry`、`appDisplayName` |
| `CofficLogoView` | 场景分发视图：按 `LogoScene` 选择彩色动画版或菜单栏单色版 |
| `CofficAnimatedLogoView` | 彩色动画版：咖啡杯 + 背景光晕 + 三条上升热气（`general` / `about` / `appIcon`） |
| `CofficMonochromeLogoView` | 单色模板版：使用 `.primary` 描画杯身、杯沿与把手（`statusBar` / `statusBarHighlighted`） |
| `LogoCofficAboutView` | 「关于」页视图，介绍品牌标记、高亮支持与注册流程 |

### 行为要点

- **注册方式**：精简内核没有声明式 `logoItems` 贡献点，插件在 `onBoot(kernel:)` 中主动
  `resolveProvider((any LogoProviding).self)`，用追加语义注册 `LogoItem(id:order:makeView:)`；
  内核未注册 Logo 能力时只记日志并跳过。
- **消费方按 `order` 取用**：管理器合并所有贡献并排序，`order` 越大优先级越高。
- **可配置**：插件 id、顺序、启用策略、是否贡献「关于」页都由 `LogoCofficConfiguration` 注入；
  默认值保持 Lumi 的历史行为（id `com.lumi.plugin.logo-coffic`、order 100、策略 `.required`）。
  插件 id 关系用户保存的启用状态，不应随意更改。
- **本地化**：`Support/PluginLocalization.swift` 提供绑定本模块资源包的本地化服务，
  插件名与描述走运行时本地化。

### Logo 来源与存储

- **来源：内置矢量绘制**。Logo 由 SwiftUI 图形（圆角矩形杯身、圆形把手、椭圆形液面、
  胶囊热气）直接绘制，不是位图资源，也不从远程下载或由用户导入。
- **格式与尺寸**：无图片文件、无固定像素尺寸；视图按传入的 `size` 等比缩放
  （`GeometryReader` 取短边），因此可用于任意尺寸的展示位。
- **存储**：Logo 项只存在于内存中的中央注册器（`LogoManager`），宿主重启后由插件在 `onBoot`
  重新注册，不落盘。

### 目录结构

```
Sources/PluginLogoCoffic/            # 位于共享包 LumiPluginLogos
├── LogoCofficPlugin.swift           # 插件入口：注册/注销 LogoItem
├── LogoCofficConfiguration.swift    # 宿主品牌配置
├── Support/PluginLocalization.swift # 插件作用域本地化
└── Views/
    ├── CofficLogoView.swift         # 场景分发
    ├── CofficAnimatedLogoView.swift # 彩色动画版
    ├── LogoCofficAboutView.swift    # 「关于」页
    └── MenuBar/CofficMonochromeLogoView.swift  # 菜单栏单色版
```

## 依赖与集成

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiPluginLogos.git", from: "1.0.1"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginLogoCoffic", package: "LumiPluginLogos"),
    ]),
]
```

依赖说明：

| 依赖 | 用途 |
|------|------|
| `LumiKernel` → `KernelCore` | `SuperPlugin` 生命周期契约、`PluginMetadata`、`PluginEnablePolicy` |
| `LumiProviders` → `ProviderLogo` | `LogoProviding`、`LogoItem`、`LogoScene` 契约 |
| `LumiProviders` → `ProviderDocsView` | 「关于」页条目贡献 |
| `LumiLogging` → `LumiLoggingKit` | 结构化日志 |
| `LumiLocalization` → `LumiLocalizationKit` | 插件作用域本地化 |
| `LumiUI` | 关于页使用的 `LandingHero` / `LandingSection` 等组件 |

### 使用示例

宿主装配（默认值即 Lumi 的历史行为）：

```swift
import PluginLogoCoffic

let plugin = LogoCofficPlugin()
```

其他宿主注入自己的品牌配置：

```swift
import PluginLogoCoffic

let plugin = LogoCofficPlugin(
    configuration: LogoCofficConfiguration(
        policy: .disabled,
        contributesAboutEntry: true,
        appDisplayName: "GitOK"
    )
)
```

装配顺序要求：`PluginLogoManager` 必须先于本插件启动（order 4 < 100），否则贡献无处注册。

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiPluginLogos.git
cd LumiPluginLogos && swift test --filter PluginLogoCofficTests
```
