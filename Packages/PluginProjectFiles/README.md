# PluginProjectFiles

项目打开文件标签条插件：在主内容区顶部（content header）展示当前项目已打开的文件，
支持激活、关闭、关闭其它。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginProjectFiles`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ProjectFilesPlugin` | 插件入口（`SuperPlugin`）：装配 ViewModel、项目观察者与标签条视图 |
| `ProjectFilesTabViewModel` | 标签条状态：加载 / 激活 / 关闭 / 关闭其它 |
| `ProjectFilesTabState` | 打开文件列表与当前文件的轻量投影（去重 + 标准化路径） |
| `ProjectFilesTabStripView` | 标签条视图（横向滚动的一行文件标签） |
| `ProjectFilesProjectCapability`（internal） | 插件需要的最小项目能力边界（`openFileURLs` / `currentFileURL` / 激活 / 关闭 / 更新） |
| `ProjectFilesProjectObserver`（internal） | 把 `ProjectProviding` 事件翻译成 ViewModel 刷新 |

### 行为要点

- **能力收窄**：ViewModel 只依赖 `ProjectFilesProjectCapability`，
  不直接持有 `any ProjectProviding`；适配器在 `onBoot` 中构造并注入。
- **依赖声明**：插件声明 `dependencies = ["com.coffic.lumi.plugin.projects"]`，
  保证项目 Provider 先于它可用。
- **仅刷新有变化的部分**：`reload()` 比较新旧 `ProjectFilesTabState`，
  状态相同则不发布，避免无谓的视图刷新。
- **路径去重**：`ProjectFilesTabState` 用 `standardizedFileURL` 去重，
  当前文件若不在打开列表中也会被补进列表。
- **兼容性兜底**：若 Provider 尚未实现预览文件语义，`closeFile` 可能不会清除
  `currentFileURL`；ViewModel 在这种情况下显式把当前文件置空。
- **头部可见性**：有打开文件且当前工作区声明保留 content header 时才显示标签条；
  其它工作区（如 Terminal）激活后不会被项目事件重新把标签条显示出来。

### 目录结构

```text
Sources/PluginProjectFiles/
├── ProjectFilesPlugin.swift          # 插件入口：SuperPlugin 装配
├── ProjectFilesTabState.swift        # 打开文件的轻量投影
├── ProjectFilesTabStripView.swift    # 标签条视图
├── ProjectFilesTabViewModel.swift    # 标签条状态管理
├── Capabilities/
│   └── ProjectFilesProjectCapability.swift  # 收窄的项目能力协议 + Adapter
└── Observers/
    └── ProjectFilesProjectObserver.swift    # Provider 事件 → ViewModel 刷新
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginProjectFiles"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginProjectFiles"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar`（当前工作区判定）、`ProviderProject`（打开文件与当前文件）、
  `ProviderRootView`（content header 挂载点）。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` → `LumiUI`：标签条与主题组件。

### 使用示例

```swift
import PluginProjectFiles

// 宿主装配（需先启动 com.coffic.lumi.plugin.projects）
kernel.registerPlugin(ProjectFilesPlugin())

// 直接构造投影
let state = ProjectFilesTabState(
    openFileURLs: [URL(fileURLWithPath: "/tmp/a.swift")],
    currentFileURL: URL(fileURLWithPath: "/tmp/a.swift")
)
state.fileURLs.count   // 1
state.activeFileURL    // /tmp/a.swift
```

## Testing

From this package directory:

```sh
swift test
```
