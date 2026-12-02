# PluginTextActions

划词插件：在 macOS 任意应用中选中文字后，就地弹出浮动菜单，提供复制、搜索与翻译三个动作。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginTextActions`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0

## 提供什么

| 类型 | 职责 |
|------|------|
| `TextActionsPlugin` | 插件入口（`SuperPlugin`）：装配选区监听、权限状态、设置页与文档 |
| `TextSelectionMonitoring` | 公开协议：选区监听的最小契约（`isMonitoring` / `startMonitoring` / `stopMonitoring`） |
| `TextSelectionManager` | 监听实现：注册全局鼠标/键盘事件，读取焦点应用选区并弹出菜单 |
| `TextAction` | 动作枚举：`copy` / `search` / `translate`，含标题、图标与执行入口 |
| `TextActionMenuController` | 浮层控制器：定位、展示、隐藏菜单，并在浮层内执行翻译 |
| `TextActionMenuPanel` | 无标题 `NSPanel` 浮层窗口，承载 SwiftUI 菜单内容 |
| `TextActionsPermissionService` | 辅助功能（TCC）授权检测与引导（请求授权 / 跳转系统设置） |
| `TextActionsPermissionState` | 权限状态对象：监听应用激活刷新授权状态 |
| `TextActionsSettingsView` | 设置页：划词开关 + 辅助功能权限状态与操作入口 |
| `TextActionsPluginLocalStore` | 插件专属目录下的 Binary Plist 开关存储 |
| `TextActionMenuLayout` / `TextActionDismissPolicy` / `TextSelectionGesturePolicy` 等 | 纯策略：布局计算、消失判定、手势判定，可被单测直接覆盖 |

### 行为要点

- **只在真正"选中"时弹菜单**：拖拽划选（位移 > 4pt）、双击选词、三击选段、Shift 扩选
  才算选择动作；点击网页按钮、右键菜单等不清空选区但非选择的操作不会触发菜单。
- **读选区有重试与超时**：AX 跨进程调用设置 0.2s messaging 超时并在后台线程执行，
  首次读取延迟 60ms、最多重试 3 次（间隔 100ms），目标应用无响应不会卡死主线程。
- **密码框不弹菜单**：显式排除 `AXSecureTextField`，避免密码泄露。
- **空白选区不弹菜单**：选区去空白后为空则忽略。
- **翻译走 LLM**：由宿主注入的 `LLMManaging` 完成，指令固定译入简体中文；
  翻译是异步的，在浮层内展示进度与结果卡片，不走同步动作路径。
- **多屏定位**：优先用选区 bounds 选择目标屏幕，bounds 缺失时才回退到鼠标位置；
  Quartz 坐标与 Cocoa 坐标之间做换算。
- **冷启动即生效**：启动逻辑放在 `onReady`（内核启动流程不会调用 `onEnable`），
  `onEnable` 仅作运行时重新启用的兜底；权限事后被授予时也会补启动监听。
- **设置与插件生命周期共用同一个监听**：关闭开关会真正停止监听，插件卸载时也会清理。
- **旧版配置迁移**：`UserDefaults` 中的 `TextActions.enabled` 在插件存储尚无该键时导入一次。

### 目录结构

```text
Sources/PluginTextActions/
├── TextActionsPlugin.swift          # 插件入口：生命周期与 Provider 装配
├── TextActionsCore.swift            # 纯策略：手势/布局/消失/动作目录 + AX 读取
├── TextActionsV2Support.swift       # 选区管理器、菜单控制器、设置页视图
├── TextActionMenuPanel.swift        # NSPanel 浮层与 SwiftUI 菜单视图
├── TextActionsManualView.swift      # 说明书视图
├── TextActionsPluginLocalStore.swift # 插件专属配置存储
├── TextActionsRuntime.swift         # 插件数据目录注入
├── PluginLocalization.swift
├── Services/
│   ├── TextActionsPermissionService.swift # 辅助功能权限检测与引导
│   └── TextActionsPermissionState.swift   # 权限状态与激活监听
└── Views/
    └── TextActionsAboutView.swift   # 关于视图
```

## 依赖与集成

```swift
dependencies: [
    .package(path: "../PluginTextActions"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginTextActions"]),
]
```

依赖说明：

- `LumiProviders` → `ProviderDocsView`：贡献「关于」与「说明书」文档。
- `LumiProviders` → `ProviderStorage`：注入插件专属数据目录，用于存放划词开关。
- `LumiProviderLLMManager` → `ProviderLLMManager`：注入 `LLMManaging`，供浮层翻译使用。
- `LumiSettings` → `ProviderSettingView`：贡献设置页入口。
- `LumiKitLLM` → `KitLLM`：构造翻译请求。
- `LumiKernel` → `KernelCore`：插件生命周期与 Provider 解析。
- `LumiUI`：设置页与菜单视图组件；`LumiLocalizationKit` / `LumiLoggingKit`：本地化与日志。

### 使用示例

```swift
import PluginTextActions

// 宿主装配：插件自行监听选区、弹出浮层
kernel.registerPlugin(TextActionsPlugin())
```

划词开关与辅助功能权限在应用内的设置页（`Text Actions`）中调整；
插件启用后即生效，冷启动也会自动监听选区。

## Testing

From this package directory:

```sh
swift test
```
