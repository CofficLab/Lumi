# PluginChatScreenshot

聊天截图插件：在聊天 Action Bar 提供「截图」按钮，抓屏 → 遮罩拖选 → 裁剪 → 作为图片附件随下一条消息发送。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

> **说明**：本插件的源码已随聊天功能层迁出本仓库，现随共享包
> `LumiChat`（`lumi-softworks/LumiChat`）分发，模块路径为
> `Modules/PluginChatScreenshot`。宿主通过
> `.product(name: "PluginChatScreenshot", package: "LumiChat")` 引用。

## Package

- Product: `PluginChatScreenshot`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

截图插件（插件 ID `com.coffic.lumi.plugin.chat-screenshot`，`order = 81`，
`policy = .required`，沿用旧版插件 ID）。流程为：检查屏幕录制权限 → 全屏抓取 →
遮罩拖选 → 裁剪缩放为 JPEG → 编码为 `UserImageAttachment` 加入发送器挂起池，
由输入框插件显示预览并随下一条消息发送。

### 核心类型

| 类型 | 职责 |
| --- | --- |
| `ChatScreenshotPlugin` | 插件入口：注册 Action Bar 按钮 + 命令面板命令组 |
| `ScreenCaptureService` | 全屏抓取：macOS 15.2+ 用 `SCScreenshotManager`，14 ~ 15.1 降级到 `CGWindowListCreateImage` |
| `ScreenCapturePermissionPrompter` | 屏幕录制 TCC 权限检测与用户引导（NSAlert + 打开系统设置） |
| `ChatScreenshotState` | 截图状态机 + 选区裁剪纯函数 |
| `ChatScreenshotOverlayWindow` / `ChatScreenshotOverlayController` / `ChatScreenshotOverlayView` | 遮罩窗口、控制器与多屏渲染视图 |
| `ScreenshotFileWriter` | 编码工具：CGImage → 长边缩放 → JPEG → `UserImageAttachment` |
| `ScreenshotFlowRunner` | 流程编排：权限 → 抓取 → 拖选 → 编码 → 入池 |
| `ScreenshotFlowCapability` / `…Adapter` | 收窄「读选中会话 / 写图片附件」两个操作 |
| `ChatScreenshotButtonView` | Action Bar 按钮视图 |

### 目录结构

```text
Sources/PluginChatScreenshot/
├── PluginChatScreenshot.swift              # 插件入口
├── Capture/
│   ├── ScreenCaptureService.swift          # 全屏抓取
│   ├── ScreenCapturePermissionPrompter.swift # 权限检测与引导
│   └── ScreenshotFileWriter.swift          # CGImage → JPEG 附件
├── Models/
│   └── ChatScreenshotState.swift           # 截图状态机 + 裁剪
├── Overlay/
│   ├── ChatScreenshotOverlayWindow.swift
│   ├── ChatScreenshotOverlayController.swift
│   └── ChatScreenshotOverlayView.swift
├── Support/
│   ├── ScreenshotFlowRunner.swift          # 流程编排
│   └── ScreenshotFlowCapability.swift      # 能力边界 + Adapter
└── Views/
    └── ChatScreenshotButtonView.swift      # Action Bar 按钮
```

### 能力要点

- **坐标空间**：两个抓取 API 都按**显示空间**（主屏左上原点、y 向下）解释传入矩形，
  直接传 AppKit 的多屏 union 会在纵向偏移时抓错区域，因此抓取前先转换；
  返回的 `frame` 保持 AppKit 坐标，供遮罩选区与裁剪继续使用。
- **权限**：`CGPreflightScreenCaptureAccess()` 在「未决定」时同样返回 false 且不弹窗，
  因此必须补一次 `CGRequestScreenCaptureAccess()` 才能真正拉起系统授权；
  「已拒绝」时不再弹窗，改由 `presentAlert` 引导用户去系统设置。
- **会话绑定**：挂起池是发送器级全局数组，抓取 / 拖选 / 编码都是异步窗口，
  期间用户可能切换会话。因此流程启动时捕获会话身份，写回前比对，
  否则 A 发起的截图会落入 B 的待发送池并随 B 的消息发出。
- **惰性解析 Provider**：`ScreenshotFlowCapabilityAdapter` 在**调用时**解析
  `ConversationManaging` / `MessageSendingProviding`，而不是 init 时捕获——
  编码是异步窗口，期间发送器可能被替换，写回必须落到当前发送器。
- **编码在后台**：`ScreenshotFileWriter` 整个类型 `nonisolated`，
  缩放 / JPEG 编码 / Base64 均为纯计算，不触碰主线程状态。
- **图像压缩**：长边最大 1920px、JPEG quality 0.85
  （典型 4K/Retina 截图 ~3-5MB → JPEG 后 ~300-500KB）。
- **命令面板**：`ProviderCommand` 注册 `⌘⇧S` 的「Capture Screenshot」命令，
  与按钮共用同一条流程。

## 依赖与集成

| 依赖 | 用途 |
| --- | --- |
| `LumiProviders` | `ProviderChatSection`（注册按钮）、`ProviderCommand`（命令组）、`ProviderConversation` |
| `LumiProviderMessage` | `ProviderMessage`：`UserImageAttachment` |
| `LumiProviderMessageSender` | `ProviderMessageSender`：图片附件挂起池 |
| `LumiKernel` / `LumiUI` / `LumiLocalization` / `LumiLogging` | 内核、UI、本地化与日志 |

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.7.3"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginChatScreenshot", package: "LumiChat"),
    ]),
]
```

宿主在 `FactoryLumi/PluginFactory.swift` 中装配 `ChatScreenshotPlugin()`。

### 使用示例

```swift
import PluginChatScreenshot

// 宿主装配插件：注册 Action Bar 截图按钮与 ⌘⇧S 命令
try kernel.registerPlugin(ChatScreenshotPlugin())

// 流程（插件内部）：
// ScreenCapturePermissionPrompter.ensurePermission()
// ScreenCaptureService.captureAllScreens()
// ChatScreenshotState.shared.startSelection(image:frame:onComplete:)
// ScreenshotFileWriter.makeAttachment(cropped) -> sender.addImageAttachment(...)
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```

覆盖：坐标空间转换、权限分支、裁剪纯函数、会话绑定与写回校验、编码参数。
