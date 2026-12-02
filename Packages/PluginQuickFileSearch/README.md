# PluginQuickFileSearch

快速文件搜索插件：按 `Cmd+P` 唤起项目内文件搜索浮层，模糊匹配文件并直接在编辑器中打开。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginQuickFileSearch`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `QuickFileSearchPlugin` | 插件主体（`SuperPlugin`）。注册根视图浮层、设置项与 About / Manual 文档条目 |
| `FileSearchService` | 搜索服务（单例 `FileSearchService.shared`）：项目文件索引、搜索打分与结果管理 |
| `FileSearchHelpers` | 索引与匹配的纯函数集合：扫描项目文件、路径跳过规则、模糊匹配与打分排序 |
| `FileIndexStore` | 索引存储：`projectPath` + 文件列表 + `lastUpdated`，TTL 为 5 分钟 |
| `FileSearchHotkeyManager` | 全局 `Cmd+P` 热键监听（`NSEvent.addLocalMonitorForEvents`），控制浮层显隐 |
| `FileSearchOverlay` | 根视图上的搜索浮层容器，随热键状态叠加搜索面板 |
| `FileSearchPanelView` / `FileSearchResultRow` | 搜索面板与结果行 |
| `QuickFileSearchBridge` | 插件与内核之间的回调桥：注入 `selectFileHandler` 与 `activeWindowIdProvider` |
| `QuickFileSearchSettingsView` / `QuickFileSearchSettingsStatus` | 设置页与状态展示 |

### 能力要点

- **索引**：后台 detached 任务扫描项目文件，跳过隐藏文件与常见忽略目录
  （`build`、`.build`、`node_modules`、`.git`、`dist`、`vendor`、`Pods` 等）。
  忽略规则只作用于项目根**内部**的相对路径段，避免项目恰好位于 `build/` 等祖先目录下时整棵源码被排除。
  目录只索引根目录下一级，文件总数上限 10000。
- **TTL 与重建**：索引超过 5 分钟视为过期；面板每次打开都会主动检查 TTL 并按需重建。
- **打分排序**：精确前缀 100 > 文件名包含 80 > 路径包含 60 > 文件名模糊 40 > 路径模糊 20，
  同分按文件名字母序，最多返回 100 条。
- **取消与代次**：实际扫描在 detached worker 中执行并持有独立句柄，
  查询变化时取消旧 worker；结果只有在「查询词未变且仍属于当前项目代次」时才写回，
  避免过时结果与切换项目后的残留结果污染界面。
- **打开文件**：通过 `QuickFileSearchBridge.selectFileHandler` 交给内核的
  `ProviderEditor` 打开。打开成功才清空查询并收起面板；失败时保留查询与结果、
  设置 `openFailureMessage` 显式提示，用户可修正后重试。
- **热键**：`Cmd+P`（仅带 Command 修饰键）切换浮层，`Esc` 关闭浮层；
  浮层按窗口 ID 定向显示。

## 目录结构

```
Sources/PluginQuickFileSearch/
├── QuickFileSearchPlugin.swift        # 插件主体：浮层 / 设置 / 文档注册
├── Models/
│   └── FileIndex.swift                # FileIndexStore（索引与 TTL）
├── Observers/
│   └── FileSearchHotkeyManager.swift  # Cmd+P 全局热键监听
├── Services/
│   ├── FileSearchService.swift        # 索引、搜索、结果管理
│   ├── QuickFileSearchBridge.swift    # 与内核解耦的回调桥
│   └── PluginLocalization.swift
└── Views/
    ├── FileSearchOverlay.swift        # 浮层容器
    ├── FileSearchPanelView.swift      # 搜索面板
    ├── FileSearchResultRow.swift      # 结果行
    ├── FileSearchSubmitSelection.swift
    ├── QuickFileSearchSettingsView.swift
    ├── QuickFileSearchSettingsStatus.swift
    ├── QuickFileSearchAboutView.swift
    └── QuickFileSearchManualView.swift
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `KernelCore` | `SuperPlugin` 生命周期与 Provider 解析 |
| `LumiUI` | 通用 UI 组件 |
| `LumiLocalizationKit` / `LumiLoggingKit` | 文案与日志 |
| `LumiSettings` | `ProviderSettingView`：设置页承载 |
| `ProviderEditor`（本地路径依赖） | `EditorDocumentProviding` 打开文件、`FileResult` 结果模型 |
| `LumiProviders` | `ProviderProject`（当前项目）、`ProviderRootView`（浮层）、`ProviderDocsView`（文档） |

```swift
dependencies: [
    .package(path: "../PluginQuickFileSearch"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginQuickFileSearch"]),
]
```

### 使用示例

```swift
import PluginQuickFileSearch

// 插件在宿主中注册
let plugin = QuickFileSearchPlugin()
kernel.registerPlugin(plugin)

// 也可以直接使用搜索服务
let service = FileSearchService.shared
service.updateProject(path: "/path/to/project")
service.searchQuery = "ViewModel"
service.onSearchQueryChanged()

for result in service.searchResults.prefix(10) {
    print("\(result.relativePath)  score=\(result.score)")
}
```

## Testing

From this package directory:

```sh
swift test
```
