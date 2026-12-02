# PluginOcr

OCR 文字识别插件：基于 macOS Vision 框架在设备端离线识别本地图片中的文字，
提供 `ocr_image` Agent 工具。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginOcr`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `OcrPlugin` | 插件入口（`SuperPlugin`）：注册 Agent 工具、贡献说明书与关于文档 |
| `OcrImageTool` | Agent 工具 `ocr_image`：识别本地图片文件中的文字 |
| `OcrEngine` | 识别引擎：基于 `VNRecognizeTextRequest` 的纯本地文字识别 |
| `OcrLocalization` | 本地化入口 |
| `OcrAboutView` / `OcrManualView` | 文档视图（关于 / 说明书） |

### 工具参数

| 参数 | 类型 | 说明 |
|------|------|------|
| `path` | string（必填） | 本地图片文件的绝对路径 |
| `language` | string（可选） | 识别语言提示，如 `en`、`zh`、`zh-TW`、`ja`、`ko`、`fr` |

未指定语言时默认「简体中文 + 英文」（`OcrEngine.defaultLanguages = ["zh-Hans", "en-US"]`）。
工具的 `permissionRiskLevel` 为 `low`——只读本地文件，不联网。

### 行为要点

- **完全离线**：所有识别在设备端完成，不调用任何第三方 API，也不产生网络请求。
- **离线可取消**：Vision 的同步推理放在 `Task.detached` 中执行；外层轮询取消状态，
  命中取消立即抛出 `CancellationError` 释放 Job，迟到的推理结果被丢弃。
- **闸门不误拒**：只有当 `UTType` 能解析出「已声明」类型且明确不是图片时才拒绝。
  未知扩展名会被 macOS 解析为动态类型（`isDynamic`），必须放行交给按内容解码的引擎判定。
- **路径不被裁剪**：`trim` 只用于判空；存在性检查与读取都使用调用方给出的原始路径，
  因为 macOS 文件名可以合法地以空格或换行结尾。
- **语言映射**：`en` / `zh` / `zh-TW` / `ja` / `ko` / `fr` / `de` 映射为 Vision 支持的
  `recognitionLanguages`；其它值按 BCP 47 标签直接使用。

### 目录结构

```text
Sources/PluginOcr/
├── OcrPlugin.swift       # 插件入口：SuperPlugin 装配
├── OcrLocalization.swift
├── Services/
│   └── OcrEngine.swift   # Vision 识别引擎与取消处理
├── Tools/
│   └── OcrImageTool.swift# ocr_image 工具
└── Views/
    ├── OcrAboutView.swift
    └── OcrManualView.swift
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginOcr"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginOcr"]),
]
```

依赖说明：

- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiProviders` → `ProviderDocsView`：说明书与关于文档。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLoggingKit`：界面与日志。

### 使用示例

```swift
import PluginOcr

// 宿主装配
kernel.registerPlugin(OcrPlugin())

// 直接调用识别引擎
let text = try await OcrEngine.recognizeText(
    at: "/tmp/screenshot.png",
    languages: ["zh-Hans", "en-US"]
)
print(text)
```

## Testing

From this package directory:

```sh
swift test
```
