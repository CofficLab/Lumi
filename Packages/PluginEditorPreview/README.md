# PluginEditorPreview

编辑器预览插件：在底部面板（PanelBottom）提供 Preview 标签页，
把当前选中的 Markdown 与图片文件渲染成预览。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginEditorPreview`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `EditorPreviewPlugin` | 插件入口（`SuperPlugin`）：装配 ViewModel、项目观察者与 Preview 标签页 |
| `EditorPreviewViewModel` | 视图状态机：加载当前文件并发布 `EditorPreviewState` |
| `EditorPreviewState` | 状态枚举：`empty` / `loading` / `markdown` / `image` / `unsupported` / `failed` |
| `EditorPreviewFileKind` | 文件类型判定结果：`markdown` / `image` / `unsupported` |
| `EditorPreviewImageLoader` | 后台加载并解码图片（避免在 `body` 里做文件 IO） |
| `EditorPreviewProjectCapability`（internal） | 插件需要的最小项目能力边界：只暴露 `currentFileURL` |
| `EditorPreviewProjectObserver`（internal） | 把 `ProjectProviding` 事件翻译成 ViewModel 更新 |

### 行为要点

- **能力收窄**：ViewModel / 视图只依赖 `EditorPreviewProjectCapability`，
  不直接持有 `any ProjectProviding`；适配器在 `onBoot` 中构造并注入。
- **状态驱动**：视图只渲染 `EditorPreviewState` 与 `previewImage`，
  文件读取与图片解码都在后台完成，切换文件时作废旧图片避免串图。
- **Markdown 以磁盘为准**：保存成功不产生项目事件，因此选中 Markdown 后
  持续比对文件的修改时间与大小，变化即静默重读。
- **加载代次守卫**：每次切换文件递增 `loadGeneration`，迟到的旧加载结果被丢弃。
- **标签页按需注册**：只有选中可预览文件（Markdown / 图片）时才注册 Preview 入口，
  否则撤回；插件禁用后不再因项目事件重新注册。

### 目录结构

```text
Sources/PluginEditorPreview/
├── EditorPreviewPlugin.swift    # 插件入口：装配与撤回
├── EditorPreviewLocalization.swift
├── Capabilities/
│   └── EditorPreviewProjectCapability.swift  # 收窄的项目能力协议 + Adapter
├── Observers/
│   └── EditorPreviewProjectObserver.swift    # Provider 事件 → ViewModel 更新
├── Services/
│   └── EditorPreviewImageLoader.swift        # 后台图片加载
├── ViewModels/
│   └── EditorPreviewViewModel.swift          # 预览状态机
└── Views/
    └── EditorPreviewView.swift               # 预览视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginEditorPreview"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginEditorPreview"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderProject`（当前选中文件）、`ProviderRootView`（底部容器高度档位）。
- `ProviderPanelBottom`（本地路径依赖）：底部面板容器，Preview 标签页的挂载点。
- `LumiKitMarkdown` → `KitMarkdown`：Markdown 渲染（`MarkdownBlockRenderer`）。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit`：界面与本地化。

### 使用示例

```swift
import PluginEditorPreview

// 宿主装配（依赖 com.coffic.lumi.plugin.projects 先启动）
kernel.registerPlugin(EditorPreviewPlugin())

// 观察预览状态
let viewModel = EditorPreviewViewModel(
    projectCapability: EditorPreviewProjectCapabilityAdapter(project: project)
)
viewModel.updateCurrentFile(URL(fileURLWithPath: "/tmp/README.md"))
// viewModel.state == .markdown(url, "...")
```

## Testing

From this package directory:

```sh
swift test
```
