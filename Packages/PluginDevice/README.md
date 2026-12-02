# PluginDevice

Lumi 的「设备信息」插件：采集并展示 CPU / 内存 / GPU / 电池 / 存储 / 温度 / 进程等本机指标，
提供菜单栏 popover、设备信息详情页、历史趋势曲线与文档条目。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginDevice`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

> 仓库内 `Packages/PluginDevice` 目录已不再包含源码（本地包已废弃），实现迁移到共享远程包
> [`LumiPluginDevice`](https://github.com/lumi-softworks/LumiPluginDevice.git)，
> 由 `FactoryLumi` 以远程依赖方式装配。本文档按远程包的真实源码整理。

## 提供什么

核心入口是 `DevicePlugin`（`SuperPlugin` 实现），负责在 `onBoot` 中解析宿主 Provider
并注册各项贡献。

| 类型 | 职责 |
|------|------|
| `DevicePlugin` | 插件入口：装配指标观察者、ActivityBar 入口、主内容视图、菜单栏状态项 |
| `DevicePluginConfiguration` | 宿主品牌配置（插件 id、日志 subsystem），支持同族应用复用 |
| `DeviceStatusCollector` | 按 `DeviceStatusScope` 采集一份设备状态快照 |
| `DeviceStatusPayload` | 状态载荷模型（CPU / 内存 / GPU / 电池 / 磁盘 / 温度 / 进程） |
| `DevicePluginViewModels` | 各指标 ViewModel 的集中持有者 |
| `DeviceChatContributing` | 协议：宿主注入自己的对话侧贡献（工具 + 卡片渲染器） |

### 指标采集服务（`Sources/PluginDevice/Services/`）

- `CPUService` / `MemoryService` / `GPUService` / `BatteryService` / `StorageService`
  / `ThermalService` / `ProcessService`：系统级指标采集。
- `CPUHistoryService` / `MemoryHistoryService` / `GPUHistoryService` /
  `BatteryHistoryService` / `ThermalHistoryService`：历史序列持久化，
  依赖 `StorageProviding` 提供的插件数据目录。
- `DeviceStatusCollector`：把各服务聚合成一份状态快照。
- `ThermalSensorReader`：通过 `PluginDeviceThermalBridge`（纯 ObjC，封装 IOKit 私有 HID API）
  读取温度传感器。

### 视图与渲染支持

- `Views/DeviceInfoView.swift`：设备信息主内容页。
- `Views/Dashboard/`：仪表盘卡片（`HeroMetricCard`、`TrendChartView`、`SparklineView`、
  `HealthDiagnosisCard`、`DashboardProcessCard` 等）。
- `Views/MenuBar/`：菜单栏内容与 CPU / 内存 / GPU popover。
- `Support/CPUMenuBarChartRenderer.swift` 等：菜单栏柱状图 / 折线图渲染器。

### 宿主能力（全部可选）

| Provider | 提供时的效果 | 缺失时的效果 |
|----------|--------------|--------------|
| `MenuBarProviding` | 注册指标状态项与 CPU / 内存 popover | 无菜单栏 UI |
| `ActivityBarProviding` + `ContentViewProviding` | 注册完整设备信息页 | 无完整详情页 |
| `DocsViewProviding` | 添加说明书与关于条目 | 无文档条目 |
| `StorageProviding` | 持久化 CPU / 内存 / 温度历史 | 历史不落盘 |
| `DeviceChatContributing`（宿主注入） | 注册聊天工具与卡片渲染器 | 无聊天贡献 |

### 目录结构

```text
Sources/PluginDevice/
├── DevicePlugin.swift              # 插件入口：SuperPlugin 装配
├── DevicePluginConfiguration.swift # 宿主品牌配置
├── DeviceChatContributing.swift    # 对话贡献协议（宿主注入）
├── Models/                         # CPU / 内存 / GPU / 电池 / 存储 / 温度 / 状态载荷模型
├── Observers/                      # 指标变化观察者、菜单栏外观观察者
├── Services/                       # 系统采集与历史记录服务
├── Support/                        # 图表渲染器、状态色、本地化辅助
├── ViewModels/                     # 各指标的 *ManagerViewModel
└── Views/                          # SwiftUI 视图（含 Dashboard/ 与 MenuBar/）
```

## 依赖与集成

```swift
dependencies: [
    .package(url: "https://github.com/lumi-softworks/LumiPluginDevice.git", from: "1.3.0"),
],
targets: [
    .target(name: "YourTarget", dependencies: [
        .product(name: "PluginDevice", package: "LumiPluginDevice"),
    ]),
]
```

依赖说明：

- `LumiKernel` → `KernelCore`：插件生命周期（`SuperPlugin`）。
- `LumiProviders` → `ProviderActivityBar` / `ProviderContentView` / `ProviderDocsView` /
  `ProviderMenuBar` / `ProviderRailView` / `ProviderRootView` / `ProviderToolbar` / `ProviderStorage`：
  各项宿主贡献点。
- `LumiUI` → `LumiUI`：SwiftUI 组件。
- `LumiLocalization` → `LumiLocalizationKit`：本地化。
- `LumiSettings` → `ProviderSettingView`：设置入口。
- `LumiLogging` → `LumiLoggingKit`：日志。

### 使用示例

```swift
import PluginDevice

// 1. 装配插件（宿主 Factory 中）
DevicePlugin()

// 2. 同族应用可注入自己的品牌配置
DevicePlugin(
    configuration: DevicePluginConfiguration(
        pluginID: "com.coffic.wakey.plugin.device-info",
        loggerSubsystem: "com.coffic.wakey.plugin.device-info"
    )
)

// 3. 有聊天面的宿主挂上自己的对话贡献
DevicePlugin(chat: DeviceStatusChatContribution())
```

## Testing

本仓库不含该包源码，测试在远程仓库中执行：

```sh
git clone https://github.com/lumi-softworks/LumiPluginDevice.git
cd LumiPluginDevice && swift test
```
