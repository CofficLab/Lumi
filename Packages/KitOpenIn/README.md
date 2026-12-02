# KitOpenIn

Lumi 的「用外部应用打开当前项目」Kit 包：提供可直接注册的 Agent Tool、
统一的失败反馈边界，以及 Open In 插件家族共用的 Manual / About 视图。

- 一个 `OpenInTool` 通过 `AppConfig` 参数化，Finder / Xcode / Cursor / VS Code /
  Antigravity / GitHub Desktop / GitOK 共用同一份实现。
- 失败反馈抽象为 `OpenInFailureReporting`，标题栏 ViewModel 不依赖具体 Toast 实现。

## Package

- Product: `KitOpenIn`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
| --- | --- |
| `OpenInTool` | Agent Tool 实现（`SuperAgentTool`）：`config`、`name`、`description(for:)`、`inputSchema(for:)`、`permissionRiskLevel(arguments:)`、`displayDescription(for:)`、`executeResult(context:arguments:)`、`execute(arguments:)` |
| `OpenInTool.AppConfig` | 应用配置：`toolName`、`displayName`、`systemImage`、`bundleIdentifier`、`fallbackPath`、`opensURLs` |
| `OpenInTool` 预置配置 | `.finder` / `.xcode` / `.cursor` / `.vscode` / `.antigravity` / `.gitHubDesktop` / `.gitOK` |
| `OpenInFailureReporting` | 失败反馈协议（`@MainActor`）：`reportOpenFailure(title:detail:)` |
| `OpenInFailureToastReporter` | 把失败转成错误风格 Toast；未注册 Toast 能力时安静忽略 |
| `NoopOpenInFailureReporter` | 空实现，供预览与不需要提示的场景使用 |
| `OpenInManualView` | Open In 插件家族共用的用户手册视图 |
| `OpenInAboutView` | Open In 插件家族共用的介绍页视图 |

### 行为要点

- **路径解析优先级**：显式 `path` 参数 → 会话绑定项目（`ToolExecutionContext.conversationProjectPath()`）
  → 当前打开的项目（`ProjectProviding.currentProject?.path`）。
- **应用解析**：优先用 bundle id 走 `NSWorkspace.urlForApplication(withBundleIdentifier:)`，
  解析失败时回退 `fallbackPath`。
- **两种打开方式**：`opensURLs == true` 时把目标 URL 交给应用（`open(_:withApplicationAt:configuration:)`）；
  为 `false` 时只激活应用（`openApplication(at:configuration:)`）。
- **风险等级固定为 `.low`**：只请求操作系统把目标交给外部应用。
- `ProjectProviding` 是 MainActor 隔离的，读取当前项目路径时通过 `MainActor.run` 跳回主线程。
- 失败反馈只依赖 `OpenInFailureReporting` 一个方法，测试可注入记录型实现验证「打开失败必须让用户看见」。

### 目录结构

```
Sources/KitOpenIn/
├── OpenInTool.swift            # Agent Tool 与预置应用配置
├── OpenInFailureReporting.swift # 失败反馈边界与两个实现
├── OpenInManualView.swift       # 共用手册视图
└── OpenInAboutView.swift        # 共用介绍页视图
```

## 依赖与集成

- `LumiKitAgentTool` → `KitAgentTool`：`SuperAgentTool` 协议、`ToolArgument`、
  `ToolExecutionContext`、`ToolCallResult`、`CommandRiskLevel`、`LanguagePreference`。
- `LumiProviders` → `ProviderProject`：当前项目路径提供者 `ProjectProviding`。
- `LumiProviders` → `ProviderToast`：错误 Toast 上报。
- `LumiUI`：`OpenInManualView` / `OpenInAboutView` 使用的 SwiftUI 组件与主题。

```swift
dependencies: [
    .package(path: "../KitOpenIn"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["KitOpenIn"]),
]
```

### 使用示例

```swift
import KitOpenIn
import KitAgentTool
import ProviderProject

// 1) 注册一个「用 Xcode 打开当前项目」的工具
let tool = OpenInTool(config: .xcode, project: projectProvider)
toolManager.register(tool)

// 2) 手动调用（路径缺省时用当前项目）
let output = try await tool.execute([
    "path": ToolArgument("/Users/me/Projects/demo")
])

// 3) 失败反馈：注入 Toast 能力
let reporter = OpenInFailureToastReporter(toast: toastProvider)
do {
    try await tool.execute([:])
} catch {
    reporter.reportOpenFailure(title: "打开失败", detail: error.localizedDescription)
}
```

## Testing

From this package directory:

```sh
swift test
```
