# PluginShowImage

图片显示插件：提供 `show_image` Agent 工具，让 LLM 能在聊天界面中直接展示
本地图片或远程 URL 图片，并支持标题、说明与最大宽度。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginShowImage`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `ShowImagePlugin` | 插件入口（`SuperPlugin`）：在 `onBoot` 解析 `NetworkProviding` 并注册工具 |
| `ShowImageTool` | Agent 工具 `show_image`：校验图片来源并发布显示状态 |
| `ShowImageState` | `@MainActor` 可观察单例：当前要显示的图片项（`DisplayItem`） |
| `ShowImageSource` | 图片来源：`local(path)` 或 `remote(url)` |
| `ShowImageOverlay` | RootView 覆盖层：监听 `ShowImageState` 并渲染预览面板 |

### 工具参数

| 参数 | 类型 | 说明 |
|------|------|------|
| `source` | string（必填） | 本地绝对路径，或 HTTP/HTTPS URL |
| `title` | string（可选） | 图片上方标题 |
| `caption` | string（可选） | 图片下方说明文字 |
| `maxWidth` | integer（可选） | 显示宽度上限，默认 400，取值范围 100–800 |

支持的扩展名：png、jpg、jpeg、gif、tiff、tif、bmp、heic、heif、webp、ico、icns、svg。

### 行为要点

- **来源判定**：能解析出 `http` / `https` scheme 的按远程处理，必须有非空 host，
  否则报「远程 URL 没有 host」；`file://` scheme 只有空 authority 或 `localhost`
  才指向本机，其它 host 会被拒绝（避免把远端机器路径静默换成本机同名文件）。
- **本地图片强校验**：发布显示状态前确认路径存在、是普通文件、可读，
  且 `NSImage(data:)` 真能解析出 representation——只检查「路径存在 + 扩展名」
  会让目录和伪造文件也被宣告为显示成功。
- **失败必须抛错**：校验失败抛 `ToolExecutionError`，而不是返回 `"Error: ..."` 文本——
  工具结果的成功/失败由 `ToolCallResult.isError` 决定，字符串里写 Error 对上层是成功语义。
- **远程图片下载**：由 `ShowImageOverlay` 通过 `NetworkProviding` 拉取并解码。

### 目录结构

```text
Sources/PluginShowImage/
├── ShowImagePlugin.swift   # 插件入口：SuperPlugin 装配
├── ShowImageTool.swift     # show_image 工具、来源校验与 ShowImageState 单例
├── ShowImageOverlay.swift  # RootView 覆盖层与预览面板
├── PluginLocalization.swift
└── Resources/
    └── Localizable.xcstrings
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginShowImage"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginShowImage"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderNetwork`：远程图片下载。
- `LumiKitAgentTool` → `KitAgentTool`：Agent 工具协议。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` / `LumiLocalizationKit` / `LumiLoggingKit`：界面、本地化与日志。

### 使用示例

```swift
import PluginShowImage

// 宿主装配
kernel.registerPlugin(ShowImagePlugin())

// 在 RootView 上叠加预览层
ShowImageOverlay(network: network) {
    RootContentView()
}

// 工具侧也可直接发布显示请求
await MainActor.run {
    ShowImageState.shared.showImage(
        source: .local("/tmp/chart.png"),
        title: "图表",
        caption: "本周趋势",
        maxWidth: 400
    )
}
```

## Testing

From this package directory:

```sh
swift test
```
