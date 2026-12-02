# PluginImageToPDF

图片转 PDF 插件：把多张图片拖入转换器，批量生成单页 PDF，并导出到指定目录。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginImageToPDF`（Target 名 `ImageToPDFPlugin`）
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ImageToPDFPlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`）：ActivityBar 入口、主内容、文档条目 |
| `ImageToPDFViewModel` | 状态容器：输入图片列表、输出 PDF 列表、转换与导出编排 |
| `ImageToPDFService` | 转换后端：用 CoreGraphics 把单张图片写成单页 PDF，返回进度流 |
| `ImageToPDFConverting`（internal） | 后端契约协议，为 ViewModel 提供可注入的测试接缝 |
| `ImageItem` | 一张待转换图片（URL、文件大小、加入时间、建议输出名） |
| `PDFOutputItem` | 一个 PDF 输出项（状态、进度、输出文件名） |
| `ImageThumbnailLoader` / `PDFThumbnailLoader` | 列表行的缩略图后台加载 |
| `ImageToPDFRuntimeBridge` | 把 `StorageProviding` 的插件目录传给 ViewModel |

### 行为要点

- **格式判定**：用 `UTType` 判断输入是否 conform to `.image`，非图片文件被忽略。
- **后台转换**：`ImageToPDFService.convert(source:to:)` 返回
  `AsyncThrowingStream<Double, Error>` 进度流，转换在 `Task.detached` 中执行，UI 不阻塞。
- **回合身份守卫**：`conversionGeneration` 在每次转换与 Clear 时递增，
  旧回合迟到的进度 / 完成回调一律被拒绝，不会把已清空的列表重新填回。
- **进度语义**：只有 `processing` 状态显示行内进度条；进入 `failed` / `done` 后
  残留的中间进度不再渲染。
- **输出命名**：默认与输入同名（`.pdf`）；同名冲突由 ViewModel 分配唯一名字。
- **目录降级**：`ImageToPDFRuntimeBridge.directoryURL` 为 nil 时回退到唯一临时目录，
  插件在降级环境下仍可用。

### 目录结构

```text
Sources/PluginImageToPDF/
├── ImageToPDFPlugin.swift     # 插件入口：SuperPlugin 装配
├── Models/
│   ├── ImageItem.swift        # 输入图片模型
│   └── PDFOutputItem.swift    # 输出 PDF 模型与状态
├── Services/
│   ├── ImageToPDFService.swift   # CoreGraphics 转换实现
│   ├── ImageToPDFConverting.swift# 后端契约协议
│   ├── ImageToPDFRuntimeBridge.swift
│   ├── ImageThumbnailLoader.swift
│   ├── PDFThumbnailLoader.swift
│   └── ImageToPDFLocalization.swift
├── ViewModels/
│   └── ImageToPDFViewModel.swift
└── Views/                     # 主视图、拖放区、输入行、输出行、关于与说明书
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginImageToPDF"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginImageToPDF", package: "PluginImageToPDF"),
    ]),
]
```

依赖说明：

- `LumiProviders` → `ProviderActivityBar` / `ProviderToolbar` / `ProviderChatSection` /
  `ProviderContentView` / `ProviderDocsView` / `ProviderRailView` / `ProviderRootView` /
  `ProviderStorage`：入口、主内容、文档与插件数据目录。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginImageToPDF

// 宿主装配
kernel.registerPlugin(ImageToPDFPlugin())

// 转换后端可直接使用（生产实现）
let service = ImageToPDFService()
let output = URL(fileURLWithPath: "/tmp/example.pdf")
for try await progress in service.convert(source: item, to: output) {
    print(progress)   // 0.0 ... 1.0
}
```

## Testing

From this package directory:

```sh
swift test
```
