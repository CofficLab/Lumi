# ProviderMessageRendering

消息渲染扩展能力的契约包：定义「消息级渲染器」与「工具调用行渲染器」的注册与路由机制。

## Package

- Product: `ProviderMessageRendering`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

插件可以为特定消息（时间线卡片、工具调用行等）提供自己的 SwiftUI 渲染视图。本包定义渲染器的注册、优先级排序与选择规则，渲染视图本身由插件实现。

### 核心协议

| 协议 | 说明 |
|------|------|
| `MessageRenderingProviding` | 消息级渲染器注册表：`register(_:)`、`unregister(id:)`、`renderer(for:)`、`allRenderers` |
| `ToolCallRenderingProviding` | 工具调用行渲染器注册表：同样的注册 / 注销 / 查询语义 |
| `ToolCallRowRenderer` | 单个 ToolCall 的自定义行渲染器（`static var id`、`static var priority`、`canRender(toolCall:)`、`render(toolCall:message:)`） |

### 主要类型

| 类型 | 说明 |
|------|------|
| `MessageRendererItem` | 消息渲染器条目：`id`、`order`、`canRender`、`render`（返回 `AnyView`，携带 `ResponseVerbosity`） |
| `MessageRenderingEvent` | 事件枚举，目前只有 `renderersChanged` |
| `ToolCallRenderingEvent` | 事件枚举，目前只有 `renderersChanged` |
| `MessageRenderingObserverHandle` / `ToolCallRenderingObserverHandle` | 观察者句柄协议 |
| `ToolCallRowMessageContext` | 工具调用行渲染所需的上下文：会话 ID、助手消息 ID、详细度 |
| `MessageTurnPresentationContext` | 消息轮次的呈现上下文（轮次 key、是否为轮尾正文、是否运行中、整轮复制文本、完成时间） |
| `MessageHoverState` | hover 进入防抖状态容器（150ms 进入延迟，离开立即隐藏） |
| `ZCodeMessageAppearance` | ZCode（V4）消息外观调色板（浅色 / 深色） |
| `DefaultMessageRenderingProviding` / `DefaultToolCallRenderingProviding` | 内存实现 |

### 行为要点

- `renderer(for:)` 优先使用消息上的 `preferredRendererID`（且该渲染器 `canRender` 为真），否则取第一个 `canRender` 为真的渲染器。
- 消息渲染器按 `order` **降序**排序；工具调用行渲染器按 `priority` 降序排序。
- `MessageTurnPresentationContext` 通过 SwiftUI `Environment` 传递（`@Environment(\.messageTurnPresentation)`），因此第三方渲染器无需修改 `render` 签名；V1–V3 不注入该值（默认 `nil`），行为不变。
- `MessageHoverState` 只负责「是否 hover」这一个事实，显隐策略由各渲染器自行决定；`messageTurnIsHovered` 表示助手段 hover，用户气泡是独立的 hover 域。

### 目录结构

```
Sources/ProviderMessageRendering/
├── MessageRenderingProviding.swift        # 消息级渲染器协议与默认实现
├── ToolCallRenderingProviding.swift       # 工具调用行渲染协议与默认实现
├── MessageTurnPresentationContext.swift   # 轮次呈现上下文与 Environment
├── MessageHoverState.swift                # hover 防抖状态
└── ZCodeMessageAppearance.swift           # V4 外观调色板
```

## 依赖与集成

- `KitAgentTool` → `ToolCall` 模型与工具交互类型。
- `LumiProviders` → `ProviderConversation`：`ResponseVerbosity` 等会话级类型。
- `ProviderMessage` → `Message` 模型。

```swift
dependencies: [
    .package(path: "../ProviderMessageRendering"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["ProviderMessageRendering"]),
]
```

### 使用示例

```swift
import SwiftUI
import ProviderMessageRendering

// 插件注册一个消息级渲染器
let rendering = kernel.resolveProvider((any MessageRenderingProviding).self)
rendering?.register(
    MessageRendererItem(id: "my-plugin.summary", order: 10) { message in
        AnyView(Text(message.content))
    }
)

// 在渲染层按消息挑选渲染器
if let renderer = rendering?.renderer(for: message) {
    let view = renderer.render(message, .standard)
    // 交给 SwiftUI 渲染
}
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiProviderMessageRendering.git
cd LumiProviderMessageRendering && swift test
```
