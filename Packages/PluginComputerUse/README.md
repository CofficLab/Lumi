# PluginComputerUse

让 Agent **看见并操作**被允许的 macOS 应用窗口：通过辅助功能（Accessibility）读取界面控件、通过截图获取窗口画面，并在用户授权后执行点击、输入、拖拽等原生操作。

> **重要规则：本插件包不能依赖其他插件包，也不能被其他插件包依赖。**
>
> 插件之间只通过 Provider 契约通信：共享能力放入 `Provider*` / `Kit*` 包，
> 由宿主（`Factory*`）统一装配；跨插件互相引用会破坏插件的独立装配与卸载。

## Package

- Product: `PluginComputerUse`
- Platform: macOS 14+, iOS 17+
- Swift tools: 6.0
- 附加 Product：`AXFixture`（可执行目标，仅用于测试用的辅助功能夹具 App）

## 提供什么

### 核心类型

| 类型 | 说明 |
|------|------|
| `ComputerUsePlugin` | 插件入口（`SuperPlugin` + `PluginDataMigrating`），插件 ID `com.coffic.lumi.plugin.computer-use`，`order = 278`，分类 `.integration`，策略 `.alwaysOn` |
| `ComputerObserveV2Tool` | 工具 `computer_observe`：截取允许的应用窗口并返回图像 + `observation_id` |
| `ComputerActV2Tool` | 工具 `computer_act`：基于观察结果执行最多 10 个原生 UI 动作 |
| `AccessibilityObserveTool` | 工具 `accessibility_observe`：读取应用控件树（AX 首选路径） |
| `AccessibilityActTool` | 工具 `accessibility_act`：通过辅助功能直接操作控件 |
| `ComputerUseSuspendingTool` | 协议：标记「可挂起等待用户授权」的工具（`public protocol`） |
| `ComputerUseWindow` / `ComputerUseObservation` | 窗口信息与观察结果（窗口 ID、bundle ID、标题、帧、图片尺寸） |
| `ComputerUseError` | 错误枚举：缺少屏幕录制/辅助功能权限、无匹配窗口、应用未授权、需授权、禁止应用、观察过期、非法参数等 |
| `ComputerUseAuthorizationRequest` / `ComputerUseAuthorizationDecision` | 授权请求模型与决策枚举（允许一次 / 本任务内允许 / 拒绝） |
| `ComputerUseSystemPermissionRequest` / `ComputerUseSystemPermission` | 系统权限（屏幕录制 / 辅助功能）请求模型 |
| `ComputerUseAuthorizationResolver` | 授权令牌解析：`computer_use.allow_for_task` / `computer_use.deny` |

### 提供的工具

| 工具名 | 类型 | 风险等级 | 参数 | 说明 |
|--------|------|----------|------|------|
| `computer_observe` | `ComputerObserveV2Tool` | `.low` | `application`、`window_title`（可选） | 截取窗口图像，返回 `observation_id` 与图片尺寸坐标系 |
| `computer_act` | `ComputerActV2Tool` | `.high`（动作改变状态时）/ `.low` | `observation_id`、`actions`（1–10）、`reason` | 执行原生输入；必须说明为何 AX 无法完成 |
| `accessibility_observe` | `AccessibilityObserveTool` | `.low` | 见实现 | 读取应用控件 |
| `accessibility_act` | `AccessibilityActTool` | `.high` | 见实现 | 通过 AX 操作控件 |

支持的动作类型（`ComputerUseActionParser`）：`screenshot`、`click` / `double_click`、`move`、`drag`（2–100 个路径点）、`scroll`、`type`、`keypress`、`wait`。

### 安装的贡献

| 贡献 | 目标 Provider | 说明 |
|------|--------------|------|
| 四个 Computer Use 工具 | `ToolManagerProviding` | `onBoot` 注册，`onShutdown` 摘除 |
| 设置页条目 `com.coffic.lumi.plugin.computer-use.settings` | `SettingViewProviding` | Computer Use 设置页 |
| 根视图遮罩 `com.coffic.lumi.plugin.computer-use.native-control` | `RootViewProviding` | 原生控制横幅（`NativeControlRootOverlay`） |
| 授权行渲染器 `computer-use-authorization-row` | `ToolCallRenderingProviding` | 工具挂起时在消息列表里显示授权卡片 |
| 系统权限行渲染器 `computer-use-system-permission-row` | `ToolCallRenderingProviding` | 缺权限时给出直达系统设置的按钮 |

### 行为要点

- **两级操作路径**：优先用 AX（`accessibility_observe` / `accessibility_act`）读取与操作控件；`computer_act` 是**兜底**，工具描述明确要求只在 AX 无法完成时使用，且必须给出 `reason`。
- **授权挂起**：目标应用未授权时抛 `authorizationRequired`，工具层把它转成**挂起回合**并在消息列表弹出授权卡片，而不是把整轮判为失败；用户在卡片里选择「允许」后工具重新执行（`userResponseAction` → `computerUseUserResponseAction`）。
- **会话授权不跨重启**：「Allow for This Task」授权带 4 小时 TTL 但仅限本次运行：插件启动时 `revokeAllSessionAccess()` 清空上一轮遗留的会话授权，退出时再清一次（回归 #405）；**原生控制授权**（接管过哪些 App 的键鼠）则跨重启延续。
- **权限门控**：截图需要屏幕录制权限，原生输入需要辅助功能权限，缺失时抛对应错误并由系统权限卡片引导到系统设置。
- **观察有效期**：动作必须基于新鲜的 `observation_id`，过期观察抛 `staleObservation`；坐标空间为图像左上角原点，工具描述要求「只用本次观察里的坐标」。
- **数据迁移**：`migrateData(context:)` 只导入旧 `UserDefaults` 中的**原生控制授权**；旧版显式应用白名单不再参与判定，被清除（`purgeLegacyExplicitAllowlist`）。
- **自动化等级**：`ComputerUseAutomationLevelProvider` 在 `onReady` 启动（`onBoot` 阶段 `ConversationManaging` 还解析不到），会话的自动化等级决定可访问的应用范围。

### 目录结构

```
Sources/ComputerUsePlugin/
├── ComputerUsePlugin.swift          # 插件入口 + computer_observe / computer_act 工具
├── AccessibilityTools.swift         # accessibility_observe / accessibility_act 工具
├── Models/
│   ├── ComputerUseModels.swift      # 窗口、观察、动作、错误
│   ├── ComputerUseActionParser.swift# 动作 JSON 解析与约束校验
│   ├── ComputerUseAuthorizationRequest.swift  # 授权请求与决策
│   ├── ComputerUseSystemPermissionRequest.swift
│   └── ComputerUseText.swift        # 文案本地化辅助
├── Services/
│   ├── ComputerUseService.swift     # observe / act 核心实现
│   ├── AccessibilityService.swift   # AX 读取与操作
│   ├── NativeInputDriver.swift      # 原生输入事件注入
│   ├── ComputerUseAuthorizationStore.swift  # 授权持久化（会话授权 + 原生授权）
│   ├── ComputerUseAuthorizationCoordinator.swift / ComputerUseAuthorizationBridge.swift
│   ├── ComputerUsePermissionService.swift    # 权限检测与跳转系统设置
│   ├── ComputerUseSystemPermissionCoordinator.swift / ComputerUseSystemPermissionBridge.swift
│   ├── ComputerUseAccessContext.swift         # 会话自动化等级 → 访问上下文
│   ├── ComputerUseToolSuspension.swift        # 授权挂起执行器
│   ├── ComputerUseWindowProvider.swift / ComputerUseWindowVisibility.swift
│   ├── ComputerUseTargetOverlayController.swift / ComputerUseTargetOverlayPanel.swift
│   ├── ComputerUseTargetGeometry.swift / ComputerUseImageEncoder.swift
│   ├── ComputerUseInputExecutor.swift / ComputerUseRuntime.swift
│   └── NativeControlCoordinator.swift / NativeControlSession.swift / NativeControlBannerController.swift
├── Renderers/
│   ├── ComputerUseAuthorizationRowRenderer.swift      # 授权卡片渲染
│   └── ComputerUseSystemPermissionRowRenderer.swift   # 系统权限卡片渲染
├── Views/
│   ├── ComputerUseSettingsView.swift
│   ├── ComputerUseAuthorizationCard.swift
│   ├── ComputerUseSystemPermissionCard.swift
│   ├── NativeControlRootOverlay.swift
│   └── NativeControlStatusView.swift
└── Observers/ApplicationActivationObserver.swift  # 应用激活时刷新设置状态
```

## 依赖与集成

| 依赖 | 用途 |
|------|------|
| `LumiKitAgentTool` → `KitAgentTool` | `SuperAgentTool` 工具协议、`ToolExecutionContext`、`ToolCallResult`、风险等级 |
| `LumiProviderToolManager` → `ProviderToolManager` | `ToolManagerProviding`，注册/摘除工具 |
| `LumiSettings` → `ProviderSettingView` | `SettingViewProviding`，注册设置页 |
| `LumiProviders` → `ProviderRootView` | `RootViewProviding`，注册原生控制横幅遮罩 |
| `LumiProviders` → `ProviderStorage` | `StorageProviding`，插件数据目录（授权持久化） |
| `LumiProviders` → `ProviderConversation` | `ConversationManaging`，会话与自动化等级 |
| `LumiProviderMessage` → `ProviderMessage` | 消息与工具调用渲染上下文 |
| `LumiProviderMessageRendering` → `ProviderMessageRendering` | `ToolCallRenderingProviding`，注册卡片渲染器 |
| `LumiProviderMessageSender` → `ProviderMessageSender` | 消息发送契约（授权桥接） |
| `LumiProviderAgentLoop` → `ProviderAgentLoop` | 回合挂起相关契约 |
| `LumiUI` | 设置页与卡片 UI 组件 |
| `LumiLocalization` / `LumiLogging` / `LumiKernel` / `LumiKitTestSupport` | 本地化、日志、内核契约、测试隔离 |

```swift
dependencies: [
    .package(path: "../PluginComputerUse"),
],
targets: [
    .target(name: "YourTarget", dependencies: ["PluginComputerUse"]),
]
```

### 使用示例

```swift
import PluginComputerUse

// 注册插件（由 Factory* 统一装配）
let plugin = ComputerUsePlugin()
kernel.registerPlugin(plugin)

// 工具由插件在 onBoot 中注册到 ToolManagerProviding：
//   computer_observe / computer_act / accessibility_observe / accessibility_act
// Agent 回合内模型传入 observation_id、actions、reason 后由插件完成授权判定与执行。

// 授权决策解析同样可独立使用：
if let decision = ComputerUseAuthorizationResolver.decision(for: "computer_use.allow_for_task") {
    print(decision.isApproved)   // true
}
```

## Testing

From this package directory:

```sh
swift test
```
