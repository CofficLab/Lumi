# PluginDatabasePreview

轻量包装插件：在用户点击 `.sqlite` / `.sqlite3` / `.db` 文件时，把编辑器主区域替换为
`KitDatabaseViewer` 提供的只读数据库 GUI（表/视图侧边栏、排序/过滤/分页网格、结构与 DDL、只读 SQL 控制台）。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：本插件只依赖 `ProviderEditor` 的 `EditorFileSurfaceRegistry`
> 契约与 `KitDatabaseViewer` 视图组件，由宿主（`LumiCodeAssembly` / `LumiPluginCatalog`）统一装配。

## Package

- Product / Target: `PluginDatabasePreview`
- 远端仓库规划名：`LumiPluginDatabasePreview`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 元数据与生命周期

- Plugin ID：`com.coffic.lumi.plugin.database-preview`
- `order = 84`（在 `CodeEditorHostPlugin` 82、`EditorPreviewPlugin` 83 之后 Boot）
- `dependencies = []`（不依赖内核 Provider；只写共享注册表 `EditorFileSurfaceRegistry`）
- `category = .editor`，`stage = .preview`，`policy = .enabledByDefault`（默认启用，用户可在插件管理中开关）

| 生命周期 | 行为 |
|----------|------|
| `onRegister` | **不重写**（默认空实现）：`onRegister` 对已禁用插件也会执行，严禁在此挂接界面 |
| `onBoot` / `onEnable` | 幂等注册 `.sqlite` / `.sqlite3` / `.db` 到 `EditorFileSurfaceRegistry` |
| `onDisable` / `onShutdown` | 撤回注册 token 并清理该 `pluginID` 的残留项，编辑器立即回落默认文本/预览界面 |

## 与宿主中其他数据库插件的关系

- 本插件**只**触碰 `EditorFileSurfaceRegistry.shared`（编辑器区域内按扩展名渲染专用视图）。
- 它**不**注册 `ExternalFileOpening`、`ContentViewProviding` 或任何外部打开/主视图入口，
  因此不会劫持 Lode / Lumi 的 `DatabaseManagerPlugin`（完整数据库客户端）外部打开流程。
- 在 LumiCode 中默认开启即点即看；在 Lumi 中若用户偏好原有行为，可在 Settings → Plugin Manager 关闭 `Database Preview`。

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginDatabasePreview"),
]
```

宿主 `Package.swift` / Xcode 工程同时链接本地 `Packages/KitDatabaseViewer`（本包的本地依赖），
并在插件目录中加入 `DatabasePreviewPlugin()`。

同步说明：`KitDatabaseViewer` 与 `PluginDatabasePreview` 的规范源码（canonical）位于 Lumi 仓库
`Packages/` 下；`LumiCode` 仓库中的 `Packages/` 副本为同步副本（本地 `../` 路径依赖）。
远端发布后可将依赖切换为 `https://github.com/lumi-softworks/LumiKitDatabaseViewer.git` 与
`https://github.com/lumi-softworks/LumiPluginDatabasePreview.git`（产品/target 名不变）。

## Testing

```sh
swift test
```
