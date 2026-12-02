# PluginMessageListStandard

Lumi 消息列表 **V2（标准）** 实现包。工具栏「消息列表风格」处于 `标准` 时，聊天区由本包接管；
`V1` / `V3` 分别由 `PluginMessageListBrief` / `PluginMessageListDetailed` 接管。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginMessageListStandard`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

> 仓库内 `Packages/PluginMessageListStandard` 目录已不再包含源码（本地包已废弃），
> 实现迁移到共享远程包 [`LumiChat`](https://github.com/lumi-softworks/LumiChat.git)
> 的 `Modules/PluginMessageListStandard`，由 `FactoryLumi` 以远程依赖方式装配。
> 本文档按该模块的真实源码整理。

## 提供什么

| 类型 | 职责 |
|------|------|
| `PluginMessageListStandardPlugin` | 插件入口（`SuperPlugin`）：解析 Provider、注册 ChatSection 项 |
| `ListV2ViewModel` | 列表 ViewModel：历史行构建、流式尾行、工具活动分组、开发者模式状态 |
| `MessageListRowBuilder` | 行构造：把消息 / 流式内容 / 工具活动组装成可渲染行 |
| `MessageListScrollCoordinator` | 滚动协调：锚点钉定、底部粘附、加载更早消息 |
| `MessageListBottomGeometry` | 底部几何：底部控制器与吸底判定 |
| `MessageListRuntime` | 有状态运行时对象（底部锚点、滚动协调器、首屏门控） |
| `MessageLoadingView` | 首屏遮罩（无障碍标识符 `lumi.message-list.loading-mask`） |
| `MessageRowView` | 单行消息视图 |
| `ScrollViewBottomTracker` | 滚动位置追踪 |
| `MessageListStandardUITestingSupport` | UI 测试夹具（仅 DEBUG） |

### 能力

- 分页消息列表：首屏取最近一页、向上翻页、尾部刷新、窗口回收。
- 「加载更早消息」入口：加载中显示 spinner，prepend 后按锚点 id 钉回视口顶部
  （无障碍标识符 `lumi.message-list.v2.load-earlier`）。
- 独立的流式尾行：LLM 回复期间逐字增长，使用稳定 id。
- 活动消息行：sending / thinking / executingTool / waitingForUser 各阶段文案。
- turn 工具调用汇总，以及多工具调用折叠为一行摘要、点击后在 popover 中逐条展开。
- 开发者模式：消息行右上角叠加当前 `renderer.id` 徽章与同色细边框。
- 首屏遮罩与首屏定位编排（含超时兜底）。

### 与兄弟包的差异

| 包 | verbosity | 布局单元 | 特有能力 |
| --- | --- | --- | --- |
| `PluginMessageListBrief` | `brief` | Agent Turn 分组 | 折叠过程区段、底部状态卡 |
| **本包** | `standard` | 逐条消息行 | 工具执行合并为 tool-step-group，多调用折叠为摘要 |
| `PluginMessageListDetailed` | `detailed` | 逐条消息行 | 显示 `reasoningContent` |

三个包各自独立、各自注册 `exclusiveGroup: "message-list"` 的常驻 `ChatSectionItem`，
由 `isActive` 闭包按当前会话 verbosity 决定谁真正渲染，同一时刻只有一个胜出；三包之间没有任何源码依赖。

### 目录结构

```text
Modules/PluginMessageListStandard/
├── Package.swift
├── Sources/PluginMessageListStandard/
│   ├── PluginMessageListStandardPlugin.swift  # 装配入口
│   ├── MessageListStandardUITestingSupport.swift
│   ├── Services/                              # 分页、滚动协调、行合并、底部几何
│   ├── ViewModels/                            # ListV2ViewModel
│   └── Views/                                 # ListV2View、MessageRowView、MessageLoadingView…
└── Tests/
```

## 依赖与集成

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiChat.git", from: "1.0.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginMessageListStandard", package: "LumiChat"),
    ]),
]
```

依赖说明：

- `LumiKernel` → `KernelCore`：插件生命周期。
- `LumiUI` → `LumiUI`：界面组件。
- `KitMarkdown` / `KitMessageList`（LumiChat 内）：Markdown 渲染与消息列表基础设施。
- `LumiProviders` → `ProviderChatSection` / `ProviderConversation` / `ProviderProject` /
  `ProviderPromptSuggestion` / `ProviderToolbar` / `ProviderDeveloperMode`：聊天区与项目上下文。
- `ProviderAgentLoop` / `ProviderConversationState` / `ProviderLifecycleHooks` /
  `ProviderMessage` / `ProviderMessageRendering` / `ProviderMessageStreaming`：回合与消息能力。
- `LumiProviderToolManager` → `ProviderToolManager`：工具调用与授权状态。
- `LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

### 使用示例

```swift
import PluginMessageListStandard

// 宿主装配（FactoryLumi 已默认注册）
kernel.registerPlugin(PluginMessageListStandardPlugin())
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiChat.git
cd LumiChat && swift test
```
