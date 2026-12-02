# PluginDeviceChat

把「设备状态」卡片投递进聊天区的对话侧插件：提供 `device_status` Agent 工具，
采集设备快照后插入一条带 `renderKind = "device-status"` 的时间线消息，并注册对应的卡片渲染器。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDeviceChat`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

本包实现 `PluginDevice`（共享远程包）定义的 `DeviceChatContributing` 协议。
共享包负责指标采集与菜单栏展示；把卡片投递进聊天区依赖 Lumi 自己的消息契约，
因此由本包实现并在装配时注入（`DevicePlugin(chat: DeviceStatusChatContribution())`）。

| 类型 | 职责 |
|------|------|
| `DeviceStatusChatContribution` | `DeviceChatContributing` 实现：登记工具、卡片渲染器与消息桥；`register` / `unregister` 幂等 |
| `DeviceStatusTool` | Agent 工具 `device_status`：采集快照 + 插入卡片 + 返回文本摘要 |
| `DeviceStatusMessageBridge` | 运行时桥：把 `MessageManaging` 注入工具，避免工具长期持有 kernel |
| `DeviceStatusTimeline` | 构造设备状态时间线消息（JSON 载荷编码 / 解码 / 文本摘要回退） |
| `DeviceStatusCardRenderer`（internal） | 卡片渲染器：把时间线消息画成设备状态卡片 |

### 工作流程

1. LLM 调用 `device_status` 工具（`scope` 可选，默认 `overview`）。
2. `DeviceStatusCollector` 采集一份设备状态快照。
3. 工具把快照编码进一条 `role = .system`、`renderKind = "device-status"` 的时间线消息，
   由 `MessageManaging.insertMessage` 插入当前会话。
4. `DeviceStatusCardRenderer` 把这条消息渲染成卡片。
5. 工具同时把关键数值以**纯文本**返回给 LLM，供模型在回复里引用。

卡片消息是**纯界面产物**，不会回流到 LLM 上下文——`MessageTimelineEvent`
会把它识别为时间线事件并从历史中过滤掉。

### scope 取值

| scope | 卡片内容 |
|-------|----------|
| `overview`（默认） | CPU / 内存 / GPU / 电池 / 磁盘 一屏总览 |
| `cpu` | 总占用 + 每核分布 + 负载均值 |
| `memory` | 已用 / 总量 / 内存压力等级 |
| `storage` | 系统盘与外接卷容量 |
| `thermal` | 各传感器读数与峰值 |
| `processes` | 进程排行（CPU 与内存榜合并去重） |

### 目录结构

```text
Sources/PluginDeviceChat/
├── DeviceStatusChatContribution.swift # 对话贡献实现（工具 + 渲染器 + 消息桥）
├── DeviceStatusMessageBridge.swift    # MessageManaging 运行时桥
├── DeviceStatusTimeline.swift         # 时间线消息构造与载荷编解码
├── Renderers/
│   └── DeviceStatusCardRenderer.swift # 卡片渲染器
├── Tools/
│   └── DeviceStatusTool.swift         # device_status 工具
└── Views/
    └── DeviceStatusCard/              # 卡片视图（CPU / 内存 / 存储 / 温度 / 进程 / 总览分区）
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginDeviceChat"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginDeviceChat"]),
]
```

依赖说明：

- `LumiPluginDevice` → `PluginDevice`：`DeviceStatusCollector`、`DeviceStatusPayload`、
  `DeviceStatusScope`、`DeviceChatContributing` 协议。
- `LumiKernel` → `KernelCore`：`SuperPlugin` 生命周期与 `KernelCoreContainer`。
- `LumiKitAgentTool` → `KitAgentTool`：`SuperAgentTool` 工具协议。
- `LumiProviderToolManager` → `ProviderToolManager`：工具注册与撤回。
- `LumiProviderMessage` → `ProviderMessage`：消息模型、`MessageManaging`、`MessageTimelineEvent`。
- `LumiProviderMessageRendering` → `ProviderMessageRendering`：卡片渲染器注册。
- `LumiUI` → `LumiUI`：卡片视图组件。

### 使用示例

```swift
import PluginDevice
import PluginDeviceChat

// 宿主装配：把本包的对话贡献注入共享的设备插件
DevicePlugin(chat: DeviceStatusChatContribution())

// 或直接向内核登记工具与渲染器
let contribution = DeviceStatusChatContribution()
contribution.register(
    kernel: kernel,
    pluginID: "com.coffic.lumi.plugin.device-info",
    collector: DeviceStatusCollector()
)
// 插件禁用 / 卸载时对称撤回
contribution.unregister(kernel: kernel)
```

## Testing

From this package directory:

```sh
swift test
```
