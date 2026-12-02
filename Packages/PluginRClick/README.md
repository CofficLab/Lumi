# PluginRClick

自定义 Finder 右键菜单动作的插件。

主应用负责提供配置界面与菜单预览，Finder 扩展负责真正把动作注入 Finder 的右键菜单；
两者通过 App Group 容器里的同一份 JSON 配置通信。

The Finder Sync extension source lives in `FinderExtension/` as part of this plugin. It remains a separate Xcode app-extension target because macOS Finder Sync requires an `.appex`; Xcode embeds the resulting `LumiFinder.appex` inside `Lumi.app/Contents/PlugIns/`.

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginRClick`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `RClickPlugin` | 插件主体（`SuperPlugin` + `PluginDataMigrating`）。注册 ActivityBar 入口、Rail 预览标签页、About / Manual 文档条目 |
| `RClickConfigManager` | 配置管理器（`ObservableObject`）：加载 / 保存 / 变更右键菜单配置，负责与 App Group 的共享配置文件交互 |
| `RClickConfigObserver` | 轮询 App Group 共享配置的修改时间，发现外部（Finder 扩展侧）写入后重新装载配置 |
| `RClickSettingsViewModel` | 设置页与预览页共享的唯一数据来源：菜单项开关、模板增删、重置、跳转系统扩展设置 |
| `RClickConfig` | 完整配置：`items`（菜单项）+ `fileTemplates`（新建文件模板） |
| `RClickMenuItem` | 单个右键菜单项：类型、自定义标题、启用状态 |
| `RClickActionType` | 动作类型枚举（见下表） |
| `NewFileTemplate` | 新建文件模板：名称、扩展名、初始内容、启用状态 |
| `RClickPluginLocalStore` | 插件本地存储（`settings.plist`），用于遗留数据迁移与备份 |
| `RClickSettingsView` / `RClickRailView` / `RClickPreviewView` / `AddTemplateView` / `RClickNewFilePreviewView` | 设置界面、右侧预览与模板编辑界面 |

### 动作类型

`RClickActionType` 覆盖以下动作：

| 动作 | 说明 |
|------|------|
| `newFile` | 新建文件（作为子菜单 / 分类项） |
| `copyPath` | 复制路径 |
| `openInTerminal` | 在终端打开 |
| `openInVSCode` | 用 VS Code 打开 |
| `openInLumi` | 在 Lumi 中打开该文件夹，并把 Lumi 的当前项目切换为该文件夹 |
| `deleteFile` | 删除文件（移入废纸篓） |
| `hideFile` / `unhideFile` | 隐藏 / 取消隐藏文件 |
| `showHiddenFiles` / `hideHiddenFiles` | 显示 / 不显示隐藏文件（持久化值为 `listHiddenFiles`，兼容既有配置） |

### 能力要点

- **配置共享**：主应用与 `LumiFinder` 扩展通过 App Group 容器内的
  `RClickConfig.json` 共享配置（Debug / Release 使用独立容器）；
  本地 `RClickPluginLocalStore` 仅作遗留数据迁移与备份。
- **损坏隔离**：App Group 配置解析失败时不会直接丢弃，而是隔离为
  `RClickConfig.corrupt.json`，再回退到本地备份或默认配置。
- **写盘失败回滚**：配置变更后若写盘失败，内存状态回滚到变更前，
  界面不会把未持久化的变更当作「已保存」（`lastSaveSucceeded`）。
- **输入校验**：模板名称与扩展名在写入前做规范化与校验
  （名称不超过 128 字符、不含 `/` 与 `:`、不含控制字符；扩展名不超过 32 字符且仅允许字母数字与 `-` `_`）。
- **默认值补齐**：载入配置时缺失的默认菜单项会被补回，非法模板被丢弃。
- **外部变更感知**：`RClickConfigObserver` 每秒检查共享配置的修改时间，
  变化时重新装载；装载后记录 mtime 以吸收自写回，避免「重载 → 保存」死循环。

## 目录结构

```
Sources/PluginRClick/
├── RClickPlugin.swift               # 插件主体：ActivityBar / Rail / Docs 注册
├── Models/
│   └── RClickModels.swift           # RClickActionType / RClickMenuItem / NewFileTemplate / RClickConfig
├── Observers/
│   └── RClickConfigObserver.swift   # 共享配置外部变更轮询
├── Services/
│   ├── RClickConfigManager.swift    # 配置加载 / 保存 / 变更
│   ├── RClickPluginLocalStore.swift # 本地 plist 存储（遗留迁移与备份）
│   └── PluginLocalization.swift
├── ViewModels/
│   └── RClickSettingsViewModel.swift
└── Views/
    ├── RClickSettingsView.swift      # 设置界面
    ├── RClickRailView.swift          # 右侧预览标签页
    ├── RClickPreviewView.swift       # 菜单预览
    ├── PreviewMenuRow.swift
    ├── RClickNewFilePreviewView.swift
    ├── AddTemplateView.swift         # 新增模板
    ├── RClickAboutView.swift
    └── RClickManualView.swift

FinderExtension/                      # 独立的 Xcode app-extension target
├── FinderSync.swift                 # FIFinderSync 子类：读取共享配置、构建右键菜单
├── FinderSync+Actions.swift         # 各动作的实际执行
├── FinderRuntimeEnvironment.swift   # App Group 等运行时环境
├── RClickModels.swift               # 扩展侧的轻量配置模型
└── SystemUtil.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiProviders` | `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` / `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` / `ProviderStorage` |

```swift
dependencies: [
    .package(path: "../PluginRClick"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginRClick"]),
]
```

### 使用示例

```swift
import PluginRClick

// 插件在宿主中注册
let plugin = RClickPlugin()
kernel.registerPlugin(plugin)

// 直接使用配置模型
var config = RClickConfig.default
config.items.append(RClickMenuItem(type: .openInTerminal, customTitle: "在 iTerm 打开"))
config.fileTemplates.append(NewFileTemplate(name: "Rust", extensionName: "rs"))
print(config.normalizedForStorage)
```

## Testing

From this package directory:

```sh
swift test
```
