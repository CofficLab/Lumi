# TestPlan — FactoryLumi

## 包概述

FactoryLumi Lumi 的**装配根**（Composition Root）：将 KernelCore 内核、全部 Provider 默认实现、 100+ 插件与视图组装集中在一个包中完成接线，是 Lumi 主应用启动的唯一入口。 ## 职责 FactoryLumi 不包含业务逻辑，只负责**把正确的事情在正确的时机做对**： | 职责 | 实现 | 说明 | | --- | --- | --- | | 内核创建 | `KernelFactory` | 创建 `KernelCoreContainer`，装配 Provider，启动插件 | | Provider 工厂 | `DefaultProviderFactory` | 产出 30+ 个 Provider 默认实现并按依赖顺序注册 | | Plugin 工厂 | `DefaultPluginFactory` | 产出 100+ 个插件，统一校验、排序、原子启动 | | View 工厂 | `DefaultViewFactory` | 用内核 Provider 组装主视图与设置视图 | | 菜单集成 | `AppCommands` | 把 `CommandProviding` 贡献映射到 macOS 系统菜单 | | 主题桥接 | `PaletteChromeTheme` | 把新版 `LumiThemePalette` 适配回 LumiUI 旧版 chrome 主题 | ## 三大工厂协议 ```swift /// 产出全部插件。宿主可实现该协议覆盖插件列表。 protocol PluginFactory {

平台: macOS 14+, iOS 17+
测试文件: 16 个，用例总数: 102

核心组件（源码目录）:
- `Contracts/`
- `Support/`

## 公开 API

包内主要类型（按声明顺序抽取，供定位被测对象）:

- `AppCommands`
- `KernelFactory`
- `PluginDataMigrationCoordinator`
- `BookletMakerChatVisibilityProxy`
- `DefaultProviderFactory`
- `DefaultViewFactory`
- `PluginFactory`
- `ProviderFactory`
- `ViewFactory`

## 关键行为契约（实现约定，非协议要求）

按测试模块归纳，改动对应模块时须保持既有断言成立:

- **ConversationManagerReplacement**（2 条）：由 `replacesDefaultConversationManaging`、`resolvedProviderIsUsable` 等用例锁定；改动该模块时优先跑对应测试文件。
- **综合**（37 条）：由 `defaultFactoryIncludesEditorPluginStack`、`defaultFactoryIncludesMailPlugin`、`selectedPluginFactoryFiltersTheCatalog` 等用例锁定；改动该模块时优先跑对应测试文件。
- **IdleTimeProvider**（1 条）：由 `makeIdleTimeProviderReturnsFullService` 等用例锁定；改动该模块时优先跑对应测试文件。
- **KernelFactoryInfrastructure**（4 条）：由 `startsAsyncPlugins`、`migratesPluginDataBeforeBoot`、`migrationFailureDoesNotBlockStartup` 等用例锁定；改动该模块时优先跑对应测试文件。
- **MessageListSlotArbitration**（9 条）：由 `persistedConversationDoesNotRenderEmptyState`、`emptyStateDoesNotClaimSlotWhileEvaluationPending`、`onlyOneMessageListItemIsActiveAcrossV1ToV6` 等用例锁定。
- **ChatGPTMessageListEndToEnd**（4 条）：V5 ChatGPT 消息列表的槽位接管、落库消息链路与呈现风格。
- **FactoryLumiMenuBarPopupOrder**（1 条）：防休眠弹窗在菜单栏弹出菜单中的排序。
- **MessageRendererDirectoryConformance**（3 条）：渲染器目录位置、扫描发现与文件名约定审计。
- **SubagentEndToEnd**（17 条）：run_subagent 同步委托的结论回流、截断上限、失败语义，三路并发派发、子表禁递归、执行入口拒递归、取消级联，委托指导文案与结论上限参数安全，以及后台模式（#1313 Task 5）：立即返回任务 ID、空闲唤醒、忙时排空、停止级联取消、父回合取消不杀后台子代理，通知均恰好一条；同伴通信（#1328 Task 6）：父派发 A 与 B，A 在 B 运行中 followup 发消息，B 下一回合的上下文含该消息，父仍只收结论且 followup 只跑一次。
- **FactoryLumi**（2 条）：由 `defaultFactoryIncludesHydrationReminder`、`defaultFactoryIncludesLLMProviderToolPlugin` 锁定。
- **PluginFinder / PluginFinderEndToEnd / PluginFinderToggle**（5 条）：卡片的装配、端到端渲染与启停撤回。
- **PluginHTMLCanvas / PluginHTMLCanvasEndToEnd**（5 条）：HTML 画布工具与渲染器的装配、端到端渲染与停用。
- **FreshInstallFirstMessage**（4 条）：全新安装首屏的空态/首条消息槽位与 chats tab 注册。
- **SettingsLayoutConformance**（3 条）：设置页统一 GroupBox 卡片、基准间距与入口审计覆盖。

## 测试用例清单

| ID | 类别 | 描述 | 前置条件 | 操作步骤 | 预期结果 | 优先级 | 状态 | 测试方法 |
|----|------|------|----------|----------|----------|------|------|----------|
| 1 | ConversationManagerReplacement | 插件注册且 ConversationManaging 被替换为 SwiftData 实现 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `replacesDefaultConversationManaging` |
| 2 | ConversationManagerReplacement | 替换后消费方可解析并使用持久化实现 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `resolvedProviderIsUsable` |
| 3 | 综合 | 默认插件目录包含编辑器基础设施、语言包和可选工作区 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultFactoryIncludesEditorPluginStack` |
| 4 | 综合 | 默认目录包含邮件插件（disabledByDefault） | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultFactoryIncludesMailPlugin` |
| 5 | 综合 | SelectedPluginFactory 仅产出白名单插件并保持原目录顺序 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `selectedPluginFactoryFiltersTheCatalog` |
| 6 | 综合 | makeKernel 启动 ModelSelectorPlugin 并注册 Action Bar 模型选择按钮 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelRegistersModelSelectorActionBarButton` |
| 7 | 综合 | makeKernel 注册当前对话 HTML 导出按钮 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelRegistersConversationExportToolbarButton` |
| 8 | 综合 | makeKernel 创建内核并注册默认 StorageProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultStorageProvider` |
| 9 | 综合 | makeKernel 注入插件启用状态持久化 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelWiresPluginStateStore` |
| 10 | 综合 | makeKernel 创建内核并注册默认 ProjectProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultProjectProviding` |
| 11 | 综合 | makeKernel 创建内核并注册默认 ConversationManaging | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultConversationManaging` |
| 12 | 综合 | makeKernel 创建内核并注册默认 ToastProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultToastProviding` |
| 13 | 综合 | makeKernel 创建内核并注册默认 NetworkProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultNetworkProviding` |
| 14 | 综合 | makeKernel 创建内核并安装共享 PluginToolbar | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultToolbarProviding` |
| 15 | 综合 | makeKernel 创建内核并注册默认 RootViewProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultRootViewProviding` |
| 16 | 综合 | makeKernel 创建内核并注册默认 ActivityBarProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultActivityBarProviding` |
| 17 | 综合 | 默认内容插件注册 ActivityBar 入口且设备入口初始激活 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultContentPluginsRegisterActivityBarEntries` |
| 18 | 综合 | makeKernel 创建内核并注册默认 RailViewProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultRailViewProviding` |
| 19 | 综合 | makeKernel 创建内核并注册默认 SettingViewProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultSettingViewProviding` |
| 20 | 综合 | 内核可解析出 ProjectProviding 并正常使用 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `kernelResolvesUsableProvider` |
| 21 | 综合 | ProviderFactory 产出默认 Provider 实现 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `providerFactoryMakesDefaults` |
| 22 | 综合 | makeMainView 返回可渲染的根视图 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeMainViewReturnsRootView` |
| 23 | 综合 | makeSettingsView 返回可渲染的设置视图 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeSettingsViewReturnsSettingsView` |
| 24 | 综合 | makeKernel 启动插件后设置视图含「通用」与「设备信息」入口 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelBootsPluginsAndRegistersEntries` |
| 25 | 综合 | 默认目录复刻旧版 Project RAG 插件与 search_code 工具 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultCatalogIncludesProjectRAG` |
| 26 | 综合 | makeKernel 启动 SettingsToolbarPlugin 后工具栏含设置按钮 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelBootsToolbarSettingsPlugin` |
| 27 | 综合 | makeKernel 注册 DocsViewProviding 且 DevicePlugin 已贡献文档 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelRegistersDocsViewProviding` |
| 28 | 综合 | makeKernel 注册 MenuBarProviding 且 DevicePlugin 已贡献菜单栏 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelRegistersMenuBarProviding` |
| 29 | 综合 | makeKernel 创建内核并注册默认 LogoProviding | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultLogoProviding` |
| 30 | 综合 | ProviderFactory 产出默认 LogoProviding 实现 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `providerFactoryMakesDefaultLogo` |
| 31 | 综合 | 装配后的 LogoProviding 注册 LogoCofficPlugin 贡献并可查询最高优先级 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `kernelLogoProviderRegistersAndQueries` |
| 32 | 综合 | makeKernel 启动 ThemePackPlugin 后注册全部复刻主题 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelBootsThemePackAndRegistersThemes` |
| 33 | 综合 | makeKernel 注册 ThemePackPlugin 外观设置入口 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelRegistersAppearanceSettingEntry` |
| 34 | 综合 | 宿主可注入附加插件而无需修改默认插件目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeKernelAcceptsAdditionalPlugins` |
| 35 | 综合 | 停止内核会撤回默认插件写入共享 Provider 的贡献并支持重启 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `stopWithdrawsContributionsAndSupportsRestart` |
| 36 | 综合 | makeKernel 注册默认 LLMManaging | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `makeKernelRegistersDefaultLLMProviderManager` |
| 37 | 综合 | ProviderFactory 产出默认 LLMManaging 实现 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `providerFactoryMakesDefaultLLMProviderManager` |
| 38 | 综合 | 内核装配后：注册供应商进管理器即可经管理器路由发送 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `kernelRoutesThroughRegisteredProvider` |
| 39 | 综合 | 设置窗口默认选中 order 最小的入口 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `settingsSelectsFirstEntryByOrderOnBoot` |
| 40 | IdleTimeProvider | makeIdleTimeProvider 返回完整 IdleTimeService 并持久化到插件目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `makeIdleTimeProviderReturnsFullService` |
| 41 | KernelFactoryInfrastructure | 异步 Factory 入口启动异步插件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `startsAsyncPlugins` |
| 42 | KernelFactoryInfrastructure | KernelFactory 在插件启动前迁移全部旧版本目录 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `migratesPluginDataBeforeBoot` |
| 43 | KernelFactoryInfrastructure | Factory 注册可替换 WebServer 与真实 PluginControl | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `registersInfrastructureProviders` |
| 44 | MessageListSlotArbitration | 已落库消息的会话不应渲染空态 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `persistedConversationDoesNotRenderEmptyState` |
| 45 | MessageListSlotArbitration | 判定进行中空态不得抢占槽位 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `emptyStateDoesNotClaimSlotWhileEvaluationPending` |
| 46 | FactoryLumi | 默认目录包含共享喝水提醒插件 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultFactoryIncludesHydrationReminder` |
| 47 | FactoryLumi | 默认目录包含「用对话添加 LLM 供应商」插件，启动后工具与渲染器都注册进内核 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `defaultFactoryIncludesLLMProviderToolPlugin` |
| 48 | PluginFinder | 默认插件目录包含 Finder 插件 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultFactoryIncludesFinderPlugin` |
| 49 | PluginFinderEndToEnd | 工具经由工具管理器执行后产生可渲染的卡片消息 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolExecutionProducesRenderableCardMessage` |
| 50 | PluginFinderEndToEnd | 卡片消息不进入发给 LLM 的上下文 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cardMessageIsExcludedFromLLMContext` |
| 51 | PluginFinderToggle | 运行时禁用插件后撤回工具与渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `disablingPluginWithdrawsToolAndRenderer` |
| 52 | PluginFinderToggle | 运行时重新启用插件后恢复工具与渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `enablingPluginRestoresToolAndRenderer` |
| 53 | PluginHTMLCanvas | 默认插件目录包含 HTML 画布插件 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `defaultFactoryIncludesHTMLCanvasPlugin` |
| 54 | PluginHTMLCanvas | 启用插件后注册 show_html 工具与卡片渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `enabledPluginRegistersToolAndRenderer` |
| 55 | PluginHTMLCanvas | 插件停用后不注册工具与渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `disabledPluginRegistersNothing` |
| 56 | PluginHTMLCanvasEndToEnd | 工具经由工具管理器执行后产生可渲染的画布消息 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `toolExecutionProducesRenderableCanvasMessage` |
| 57 | PluginHTMLCanvasEndToEnd | 画布消息不进入发给 LLM 的上下文 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `canvasMessageIsExcludedFromLLMContext` |
| 58 | FreshInstallFirstMessage | 全新安装首屏空态占槽且消息列表让位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `freshInstallShowsEmptyStateNotMessageList` |
| 59 | FreshInstallFirstMessage | 首条消息写入后空态交还 message-list 槽位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `firstMessageHandsSlotBackToMessageList` |
| 60 | FreshInstallFirstMessage | 首条消息创建会话后注册 chats tab 并同步 Rail 可见性 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `firstMessageRegistersChatsTabAndShowsRail` |
| 61 | FreshInstallFirstMessage | 清空消息只交还槽位而不注销 chats tab | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `clearingMessagesDoesNotUnregisterChatsTab` |
| 62 | SettingsLayoutConformance | 每个设置入口的详情页都使用基准间距 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `auditedPagesMatchBaseline` |
| 63 | SettingsLayoutConformance | 设置入口详情页统一使用原生 GroupBox 卡片体系 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `settingsPagesUseNativeGroupBoxCards` |
| 64 | SettingsLayoutConformance | 仓库里每个注册到设置窗口的入口都被审计表覆盖 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `everyRegisteredEntryIsAudited` |
| 65 | KernelFactoryInfrastructure | 插件数据迁移失败不阻断内核启动 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `migrationFailureDoesNotBlockStartup` |
| 66 | MessageListSlotArbitration | V1–V6 往返时 active 的 message-list item 至多一个 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `onlyOneMessageListItemIsActiveAcrossV1ToV6` |
| 67 | MessageListSlotArbitration | 选择 ZCode V4 时槽位属于 V4 插件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zcodeVerbosityActivatesZCodePlugin` |
| 68 | MessageListSlotArbitration | V4 shutdown 后移除 ChatSection item | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `zcodeShutdownRemovesChatSectionItem` |
| 69 | MessageListSlotArbitration | 选择 ChatGPT V5 时槽位属于 V5 插件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTVerbosityActivatesChatGPTPlugin` |
| 70 | MessageListSlotArbitration | V5 shutdown 后移除 ChatSection item | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTShutdownRemovesChatSectionItem` |
| 71 | MessageListSlotArbitration | 选择无消息头 V6 时槽位属于 V6 插件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `standardNoHeaderVerbosityActivatesV6Plugin` |
| 72 | MessageListSlotArbitration | V6 shutdown 后移除 ChatSection item | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `standardNoHeaderShutdownRemovesChatSectionItem` |
| 73 | ChatGPTMessageListEndToEnd | V5 槽位在 chatGPT 详细度下接管消息列表 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTSlotTakesOverWhenVerbosityIsChatGPT` |
| 74 | ChatGPTMessageListEndToEnd | V5 的消息链路把落库消息交给渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTFeedsPersistedMessagesToRenderer` |
| 75 | ChatGPTMessageListEndToEnd | V5 渲染器对用户消息与助手消息分别给出 ChatGPT 呈现 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTRendersUserAndAssistantWithChatGPTStyle` |
| 76 | ChatGPTMessageListEndToEnd | V5 详细度之外不接管槽位 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `chatGPTDoesNotTakeOverOtherVerbosities` |
| 77 | FactoryLumiMenuBarPopupOrder | 防休眠弹窗排在弹出菜单最前 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `caffeinatePopupComesFirst` |
| 78 | MessageRendererDirectoryConformance | 渲染器实现必须放在 Renderers/ 目录 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `renderersLiveInRenderersDirectory` |
| 79 | MessageRendererDirectoryConformance | 扫描能发现已知的渲染器文件 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `scannerFindsKnownRenderers` |
| 80 | MessageRendererDirectoryConformance | 渲染器文件名与主类型名一致 | — | 执行该用例 | 断言成立 | P2 | ✅ 已覆盖 | `rendererFileNameMatchesTypeName` |
| 81 | SubagentEndToEnd | 同步委托只返回子代理结论与用量摘要，子会话对列表隐藏 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `syncDelegationReturnsConclusionOnly` |
| 82 | SubagentEndToEnd | 超长结论被截断，工具结果不会撑爆父上下文 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `longConclusionIsCapped` |
| 83 | SubagentEndToEnd | 子回合失败时工具抛出执行错误而不是成功字符串 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `childFailureBecomesToolError` |
| 84 | SubagentEndToEnd | 同一回合三路委托并发执行，各自只返回结论 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `threeDelegationsInOneTurnRunConcurrently` |
| 85 | SubagentEndToEnd | 子回合工具表不得包含 run_subagent 与副作用工具 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `childToolRegistryHasNoRecursionAndOnlyReadOnlyTools` |
| 86 | SubagentEndToEnd | 取消父 Job 必须级联停止子回合 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `cancellingParentJobStopsChildTurn` |
| 87 | SubagentEndToEnd | 子会话内不得再次调用 run_subagent | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `delegationFromChildConversationIsRejected` |
| 88 | SubagentEndToEnd | 工具描述包含委托时机、结论导向与不重复委托指导 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `descriptionTeachesWhenToDelegate` |
| 89 | SubagentEndToEnd | 自定义结论上限生效，超出部分截断 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `customConclusionCapIsRespected` |
| 90 | SubagentEndToEnd | 越界结论上限不得突破硬上限，也不得低于下限 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `outOfRangeConclusionCapIsClamped` |
| 91 | SubagentEndToEnd | 非法结论上限参数回退默认值而不是崩溃 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `invalidConclusionCapFallsBackToDefault` |
| 92 | SubagentEndToEnd | 后台委托立即返回任务 ID，子回合继续在后台跑 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `backgroundDelegationReturnsImmediatelyWithTaskID` |
| 93 | SubagentEndToEnd | 空闲父会话被完成通知唤醒，通知恰好一条且携带结论 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `idleParentIsWokenWithExactlyOneConclusionNotification` |
| 94 | SubagentEndToEnd | 父回合正忙时通知入队，回合结束后排空并唤醒 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `busyParentDrainsNotificationAfterTurnFinishes` |
| 95 | SubagentEndToEnd | 停止后台子代理任务会级联取消子回合，且只通知一次 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `stoppingBackgroundSubagentCancelsChildAndNotifiesOnce` |
| 96 | SubagentEndToEnd | 取消父回合不得杀死后台子代理，完成后照常通知 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `cancellingParentTurnDoesNotKillBackgroundChild` |
| 97 | SubagentEndToEnd | 同步委托插入一张时间线卡片，载荷指向真实子会话与父 Job | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `syncDelegationInsertsTimelineCard` |
| 98 | SubagentEndToEnd | 后台委托立即插入卡片，完成后不得重复插入 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `backgroundDelegationInsertsTimelineCard` |
| 99 | SubagentEndToEnd | 卡片渲染器已注册并把委托消息路由到子代理渲染器 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `cardRendererIsRegisteredAndRoutes` |
| 100 | SubagentEndToEnd | 三路并行委托各插一张卡片，载荷互不串扰 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `threeParallelDelegationsInsertThreeCards` |
| 101 | SubagentEndToEnd | 失败委托同样留下卡片，对应 Job 达终态 | — | 执行该用例 | 断言成立 | P1 | ✅ 已覆盖 | `failedDelegationStillInsertsCard` |
| 102 | SubagentEndToEnd | 父派发 A 与 B，A 在 B 运行中发消息，B 下一回合读到且父只收结论 | — | 执行该用例 | 断言成立 | P0 | ✅ 已覆盖 | `peerMessageReachesNextChildTurn` |

> 说明：全部 **102 条场景**已在本包 `swift test` 中实跑通过。
> 用例名与描述取自 `Tests/` 下的真实 `@Test` 声明，改动测试时须同步本表。

## 覆盖率统计

- P0: 已覆盖 17 / 17
- P1: 已覆盖 59 / 59
- P2: 已覆盖 26 / 26
- **合计: 102 / 102**（仅表示清单场景，非源码覆盖率）

## 优先级说明

- **P0**: 描述/名称含崩溃、泄漏、截断、丢失、竞态、超时、必须、不得、重试等失效类信号的用例（17 条）
- **P1**: 其余功能性用例（59 条）
- **P2**: 稳定常量、占位、文案、空集合等边界用例（26 条）

## 跨平台说明

- Package 声明: macOS 14+, iOS 17+
- 101 条用例位于 `Tests/`，需在目标平台执行 `swift test`

## 测试执行

```bash
cd Packages/FactoryLumi
swift test
```

## 维护规则

1. **新增公开 API** → 先在 TestPlan 登记测试用例，再写实现
2. **Bug 修复** → 追加回归用例，标注触发条件
3. **删除用例** → 在 commit message 说明理由
4. **状态同步** → 实现后更新 TestPlan，标记 ✅ 并填写测试方法名
5. **改名同步** → 重命名 `@Test` 函数后必须同步本表，否则 `Scripts/verify-testplan.py` 会报「登记方法在源码不存在」
