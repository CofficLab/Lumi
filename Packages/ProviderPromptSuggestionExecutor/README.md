# ProviderPromptSuggestionExecutor

提示建议执行器实现包。

## Package

- Product: `ProviderPromptSuggestionExecutor`
- Platform: macOS 14.0+, iOS 17+
- Swift tools: 6.0
- Localization: en

## 提供什么

本包实现了 `PromptSuggestionExecuting` 协议，负责协调提示建议（Prompt Suggestion）的执行逻辑。

### 核心类型

| 类型 | 说明 |
|------|------|
| `DefaultPromptSuggestionExecutor` | 提示建议执行器默认实现 |

### 执行逻辑

执行器根据建议的 `action` 类型执行不同操作：

| Action | 行为 |
|--------|------|
| `.pickProjectFolder` | 调用宿主提供的项目选择回调 |
| `.openSettingsTab(entryID)` | 发送设置页导航通知 |
| `.activatePluginEntry` | 激活活动栏项 + 侧栏标签页 |
| `.activateRailTab` | 激活侧栏标签页 |
| `nil` / 其他 | 仅发送消息 |

若建议需要启用插件（`requiresEnable = true`），执行器会先尝试启用插件并显示 Toast 通知。

## 依赖

| 包 | 用途 |
|-----|------|
| `LumiKernel` | 内核容器 |
| `LumiLocalization` | 本地化 |
| `LumiProviders` | `ProviderActivityBar`、`ProviderPluginControl`、`ProviderPluginManaging`、`ProviderPromptSuggestion`、`ProviderRailView`、`ProviderToast` |
| `LumiProviderMessageSender` | 消息发送能力 |
| `LumiSettings` | 设置页导航 |

## 依赖与集成

```swift
dependencies: [
    .package(path: "../ProviderPromptSuggestionExecutor"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderPromptSuggestionExecutor"]),
]
```

## Testing

From this package directory:

```sh
swift test
```
