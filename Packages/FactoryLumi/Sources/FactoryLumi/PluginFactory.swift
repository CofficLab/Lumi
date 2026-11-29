import Foundation
import KernelCore
import ProviderChatSection
import PluginACP
import PluginAgentRules
import PluginAgentTempStorage
import PluginAgentPlanStorage
import PluginAgentTurnNotification
import PluginDeveloperMode
import PluginFileLog
import PluginShowImage
import ImageToPDFPlugin
import DownloadPlugin
import AppManagerPlugin
import ClipboardManagerPlugin
import BrowserPlugin
import ComputerUsePlugin
import PluginMCP
import PluginXcodeMCP
import PluginGithubMCP
import PluginGitHubIssue
import BrewManagerPlugin
import DisplayControlPlugin
import PortManagerPlugin
import DockerManagerPlugin
import RegistryManagerPlugin
import RClickPlugin
import InputPlugin
import PluginBookletMaker
import ScreenRecorderPlugin
import StoryWriterPlugin
import QuickFileSearchPlugin
import ProjectOverviewPlugin
import QuickLauncherPlugin
import TextActionsPlugin
import TerminalPlugin
import DatabaseManagerPlugin
import PluginMail
import GitPlugin
import PluginGitRepositoryWatch
import PluginGitWorkspace
import PluginGitToolbar
import PluginGitChatToolbar
import GoalTaskPlugin
import PluginStorage
import PluginToast
import PluginCommand
import PluginActivityBar
import PluginRootView
import PluginAppIconDesigner
import PluginAppStoreConnect
import PluginAppStorePromoDesigner
import PluginPrototypeDesigner
import PluginAskUser
import PluginFinder
import PluginSubagent
import PluginHTMLCanvas
import PluginDiskSpeedTest
import PluginCaffeinate
import PluginCacheManager
import PluginChatFileAttachment
import PluginChatPanel
import PluginChatScreenshot
import PluginConversationBehavior
import PluginConversationExport
import PluginConversationVerbosity
import PluginConversationCacheHitRate
import PluginConversationElapsedTime
import PluginConversationFork
import PluginConversationInput
import PluginConversationList
import PluginConversationManager
import PluginConversationMode
import PluginConversationStats
import PluginConversationSpeed
import PluginConversationTokenUsage
import PluginConversationNew
import PluginConversationPendingMessage
import PluginConversationResume
import PluginConversationTitle
import PluginConversationState
import PluginDevice
import PluginDeviceChat
#if os(macOS)
import PluginDeviceThermalSensors
#endif
import PluginDiskManager
import PluginDiskInfo
import PluginNetworkManager
import PluginServerManager
import PluginDocxRead
import PluginHostsManager
import PluginIdleTime
import PluginHydrationReminder
import PluginKeyboardCleaner
import PluginActivityHeatmap
import PluginRailTokenTrend
import PluginLLMProviderAiRouter
import PluginLLMManager
import PluginLLMProviderAliyun
import PluginLLMProviderAnthropic
import PluginLLMProviderDeepSeek
import PluginLLMProviderFeifeimiao
import PluginLLMProviderFlyMux
import PluginLLMProviderHappyCode
import PluginLLMProviderHyperAPI
import PluginLLMProviderKimiCode
import PluginLLMProviderLPgpt
import PluginLLMProviderMegaLLM
import PluginLLMProviderMiniMax
import PluginLLMProviderOpenAI
import PluginLLMProviderOpenCode
import PluginLLMProviderCommandCode
import PluginLLMProviderOpenRouter
import PluginLLMProviderSettings
import PluginToolLLMProvider
import PluginLLMProviderStepFun
import PluginLLMProviderSublyx
import PluginLLMProviderTencent
import PluginLLMProviderUITest
import PluginLLMProviderXiaomi
import PluginLLMProviderXybbz
import PluginLLMProviderZhipu
import PluginLLMProviderMLX
import PluginLogoCoffic
import PluginLogoManager
import PluginLogoSmartLight
import PluginMemory
import PluginMessageListEmpty
import PluginMessageListBrief
import PluginMessageListStandard
import PluginMessageListDetailed
import PluginMessageListZCode
import PluginMessageListChatGPT
import PluginMessageListStandardNoHeader
import PluginMessageManager
import PluginMessageRenderer
import PluginMessageSender
import PluginAgentLoop
import PluginAgentLoopRetry
import PluginLLMContext
import PluginMindMapDesigner
import PluginModelSelector
import PluginOcr
import PluginOpenInAntigravity
import PluginOpenInCursor
import PluginOpenInFinder
import PluginOpenInGitHubDesktop
import PluginOpenInGitOK
import PluginOpenInRemote
import PluginOpenInVSCode
import PluginOpenInXcode
import PluginPluginManager
import PluginAbout
import PluginProjects
import PluginProjectFileTree
import PluginProjectFiles
import PluginCodeEditorHost
import PluginCodeEditorLanguages
import PluginCodeEditor
import PluginEditorPreview
import PluginProjectRAG
import PluginResumeDesigner
import PluginSettingGeneral
import PluginSettingView
import PluginSystemBenchmark
import PluginSkill
import PluginThemePack
import PluginThemeManager
import PluginToolManager
import PluginToolActivity
import PluginToolbar
import PluginToolbarSettings
import PluginVideoConverter
import PluginWebFetch
import PluginWebSearch
import PluginWebServer
import PluginWhiteNoise
import PluginXcodeBuild
import NettoPlugin

/// Booklet Maker 工作台代理：把聊天区显隐收敛到 Lumi 侧。
///
/// 共享包 `PluginBookletMaker` 不依赖 `ProviderChatSection`（GameFactory 无聊天区），
/// 改由宿主注入 `onWorkspaceActivate` / `onWorkspaceDeactivate` 闭包。
///
/// Provider 在 `ProviderFactory.registerProviders` 阶段即完成注册，早于插件启动，
/// 因此这里在 `makePlugins()` 之前从全局装配入口取得容器即可；容器为 nil 时
/// 闭包退化为空操作，不影响插件其余行为。
@MainActor
private final class BookletMakerChatVisibilityProxy {
    private weak var kernel: KernelCoreContainer?

    func attach(kernel: KernelCoreContainer) {
        self.kernel = kernel
    }

    func activate() {
        kernel?.resolveProvider((any ChatSectionProviding).self)?.setVisible(false)
    }

    func deactivate() {
        kernel?.resolveProvider((any ChatSectionProviding).self)?.setVisible(true)
    }
}

/// 默认 `PluginFactory` 实现：产出默认插件。
@MainActor
public struct DefaultPluginFactory: PluginFactory {
    private let chatVisibility = BookletMakerChatVisibilityProxy()

    public init() {}

    /// Provider 就位后回填聊天区代理，使其能在工作台切换时解析
    /// `ChatSectionProviding`。`makePlugins()` 早于 Provider 注册，故在此补齐。
    public func didRegisterProviders(in kernel: KernelCoreContainer) {
        chatVisibility.attach(kernel: kernel)
    }

    /// 产出默认插件列表。
    public func makePlugins() -> [any SuperPlugin] {
        // Lumi 不发行 App Store 版本，安装精确温度能力后设备插件展示传感器读数。
        #if os(macOS)
        ThermalSensors.install()
        #endif
        var plugins: [any SuperPlugin] = []
        // 核心基础插件（order 10-20）：必须最先启动
        if let storage = StorageSuperPlugin.makeIfAvailable() {
            plugins.append(storage)
        }
        plugins += [
            CommandPlugin(),
            // 共享工具栏插件在 onReady 同步 macOS 与 iOS 的插件贡献启用状态。
            PluginToolbar(),
            ToastSuperPlugin(),
            // 防休眠插件（共享远程包 lumi-softworks/LumiPluginCaffeinate）。
            // 注入 Lumi 品牌配置：插件 id 与历史一致，用户已保存的启用状态
            // 与插件数据目录因此继续有效。
            PluginCaffeinate(
                configuration: CaffeinateConfiguration(
                    pluginID: "com.coffic.lumi.plugin.caffeinate",
                    loggerSubsystem: "com.coffic.lumi.plugin.caffeinate",
                    accessibilityIdentifierPrefix: "lumi.caffeinate"
                )
            ),
            // 键盘清洁插件（共享包 LumiPluginKeyboardCleaner）。默认关闭：
            // 会话期间会全局屏蔽键盘，必须由用户在插件管理中显式启用。
            PluginKeyboardCleaner(
                configuration: KeyboardCleanerConfiguration(
                    pluginID: "com.coffic.lumi.plugin.keyboard-cleaner",
                    loggerSubsystem: "com.coffic.lumi.plugin.keyboard-cleaner",
                    accessibilityIdentifierPrefix: "lumi.keyboard-cleaner"
                )
            ),
            SettingGeneralPlugin(),
            // 底部面板宿主（order 12）：在 EditorPreview / Terminal 之前注册
            // PanelBottomProviding，承载 content footer 的 tab 容器。
            PanelBottomPlugin(),
            CodeEditorHostPlugin(),
            EditorPreviewPlugin(),
            CodeEditorLanguagesPlugin(),
            ProjectsPlugin(),
            // 原 LumiApp 显式注入的项目 RAG：保留旧索引数据库和 search_code 工具。
            ProjectRAGPlugin(),
            // 项目文件树（由旧版 Plugins/ProjectFileTreePlugin 迁移而来）。
            ProjectFileTreePlugin(),
            ProjectFilesPlugin(),
            DevicePlugin(chat: DeviceStatusChatContribution()),
            SystemBenchmarkPlugin(),
            HostsManagerPlugin(),
            DiskManagerPlugin(),
            // 磁盘信息（只读展示卷 / 硬件 / 实时 I/O，本地包 PluginDiskInfo）。
            DiskInfoPlugin(),
            CacheManagerPlugin(),
            NetworkManagerPlugin(),
            ServerManagerPlugin(),
            DocxReadPlugin(),
            WebFetchPlugin(),
            WebSearchPlugin(),
            WebServerPlugin(),
            AgentRulesPlugin(),
            AgentTempStoragePlugin(),
            AgentPlanStoragePlugin(),
            OcrPlugin(),
            AppStoreConnectPlugin(),
            AppIconDesignerPlugin(),
            AppStorePromoDesignerPlugin(),
            MindMapDesignerPlugin(),
            ResumeDesignerPlugin(),
            PrototypeDesignerPlugin(),
            // ActivityBar 自定义实现：替换 ProviderFactory 预注册的 DefaultActivityBarProviding，
            // 必须在所有 onBoot 中调用 addItems 的业务插件（如 ResumeDesignerPlugin order=81）之前。
            PluginActivityBar(),
            CodeEditorPlugin(),
            LogoCofficPlugin(),
            LogoSmartLightPlugin(),
            SettingsToolbarPlugin(),
            ThemeManagerPlugin(),
            ThemePackPlugin(),
            VideoConverterPlugin(),
            WhiteNoisePlugin(),
            IdleTimePlugin(),
            // 喝水提醒：默认不启用，用户需在「插件管理」中显式开启，
            // 避免新用户被动接受定时提醒。策略在宿主装配层指定，
            // 不改动外部插件包（LumiPluginHydrationReminder）的默认值。
            PluginHydrationReminder(policy: .disabledByDefault),
            ActivityHeatmapPlugin(),
            RailTokenTrendPlugin(),
            ChatPanelPlugin(),
            ChatFileAttachmentPlugin(),
            ChatScreenshotPlugin(),
            ConversationModePlugin(),
            ConversationVerbosityPlugin(),
            ConversationLanguagePlugin(),
            ConversationReasoningPlugin(),
            // 会话统计：上下文用量
            ConversationCacheHitRatePlugin(),
            ConversationSpeedPlugin(),
            ConversationAgentTurnCountPlugin(),
            ConversationTokenUsagePlugin(),
            ConversationElapsedTimePlugin(),
            ConversationTitlePlugin(),
            ConversationStatePlugin(),
            ConversationPendingMessagePlugin(),
            ConversationResumePlugin(),
            ConversationForkPlugin(),
            ConversationExportPlugin(),
            AskUserPlugin(),
            FinderPlugin(),
            SubagentPlugin(),
            HTMLCanvasPlugin(),
            DiskSpeedTestPlugin(),
            OpenInFinderPlugin(),
            OpenInXcodePlugin(),
            OpenInCursorPlugin(),
            OpenInVSCodePlugin(),
            OpenInAntigravityPlugin(),
            OpenInGitHubDesktopPlugin(),
            OpenInGitOKPlugin(),
            OpenInRemotePlugin(),
            AgentTurnNotificationPlugin(),
            // ACP Agent 端：GUI 下仅注册、不自启 stdio 服务（autoStartsServer=false），
            // 由 headless 入口（lumi-acp）解析该实例后显式启动。
            PluginACP(),
            DeveloperModePlugin(),
            FileLogPlugin(),
            ShowImagePlugin(),
            ImageToPDFPlugin(),
            DownloadPlugin(),
            AppManagerPlugin(),
            ClipboardManagerPlugin(),
            BrowserPlugin(),
            ComputerUsePlugin(),
            MCPPlugin(),
            PluginXcodeMCP(),
            PluginGithubMCP(),
            GitHubIssuePlugin(),
            BrewManagerPlugin(),
            DisplayControlPlugin(),
            PortManagerPlugin(),
            DockerManagerPlugin(),
            RegistryManagerPlugin(),
            RClickPlugin(),
            InputPlugin(),
            BookletMakerPlugin(
                onWorkspaceActivate: { chatVisibility.activate() },
                onWorkspaceDeactivate: { chatVisibility.deactivate() }
            ),
            ScreenRecorderPlugin(),
            StoryWriterPlugin(),
            QuickFileSearchPlugin(),
            ProjectOverviewPlugin(),
            QuickLauncherPlugin(),
            TextActionsPlugin(),
            TerminalPlugin(),
            DatabaseManagerPlugin(),
            MailPlugin(),
            GitSourceControlPlugin(),
            GitRepositoryWatchPlugin(),
            GitWorkspacePlugin(),
            GitToolbarPlugin(),
            GitChatToolbarPlugin(),
            GoalTaskPlugin(),
            NettoPlugin(),
            SkillPlugin(),
            XcodeBuildPlugin(),
            MemoryPlugin(),
            ModelSelectorPlugin(),
            PluginMessageListEmptyPlugin(),
            PluginMessageListBriefPlugin(),
            PluginMessageListStandardPlugin(),
            PluginMessageListDetailedPlugin(),
            PluginMessageListZCodePlugin(),
            PluginMessageListChatGPTPlugin(),
            PluginMessageListStandardNoHeaderPlugin(),
            MessageRendererPlugin(),
            ConversationInputPlugin(),
            ConversationListPlugin(),
            ConversationNewPlugin(),
            ConversationManagerPlugin(),
            MessageManagerPlugin(),
            LLMContextPlugin(),
            PluginAgentLoop(),
            AgentLoopRetryPlugin(),
            MessageSenderPlugin(),
            PluginPluginManager(),
            // 「关于」入口（共享远程包 LumiPluginAbout，注入 Lumi 品牌配置）。
            // 与 PluginSettingGeneral 的「网站」分组内容重叠——「关于」页承载
            // 更完整的信息（旗下应用 + 官网 + 法律链接），故该分组从通用页移除。
            AboutPlugin(
                id: "com.coffic.lumi.plugin.about",
                configuration: AboutConfiguration(
                    officialWebsiteURLString: "https://coffic.cn/lumi",
                    privacyPolicyURLString: "https://coffic.cn/privacy",
                    termsOfServiceURLString: "https://coffic.cn/terms"
                )
            ),
            // 设置视图管理器：替换 ProviderFactory 预注册的默认 SettingViewProviding 实现，
            // 必须先于各设置入口贡献插件（如 SettingGeneralPlugin order=200）。
            PluginSettingView(id: "com.coffic.lumi.plugin.setting-view"),
            // 设置视图实现改为宿主级注册：停止内核时不被撤回，同一个内核才能重启。
            SettingViewHostPlugin(),
            // Logo 管理器：替换 ProviderFactory 预注册的默认 LogoProviding 实现，
            // 必须先于各 Logo 贡献插件（如 LogoCofficPlugin order=100）。
            PluginLogoManager(),
            // LLM 供应商管理器：替换 ProviderFactory 预注册的默认实现，
            // 必须早于 PluginAgentLoop(order=8) 与各供应商插件(order=100)。
            PluginLLMManager(),
            // 工具管理器：替换默认 ToolManagerProviding 并注册内置工具，
            // 必须早于 PluginAgentLoop(order=8)。
            PluginToolManager(),
            ToolActivityPlugin(),
            AiRouterProviderPlugin(),
            AliyunProviderPlugin(),
            AnthropicProviderPlugin(),
            DeepSeekProviderPlugin(),
            FeifeimiaoProviderPlugin(),
            FlyMuxProviderPlugin(),
            HappyCodeProviderPlugin(),
            HyperAPIProviderPlugin(),
            KimiCodeProviderPlugin(),
            LPgptProviderPlugin(),
            MegaLLMProviderPlugin(),
            MiniMaxProviderPlugin(),
            OpenAIProviderPlugin(),
            OpenCodeProviderPlugin(),
            CommandCodeProviderPlugin(),
            OpenRouterProviderPlugin(),
            StepFunProviderPlugin(),
            SublyxProviderPlugin(),
            TencentProviderPlugin(),
            XiaomiProviderPlugin(),
            XybbzProviderPlugin(),
            ZhipuProviderPlugin(),
            MLXProviderPlugin(),
            LLMProviderSettingsPlugin(),
            // 「用对话添加 LLM 供应商」：工具 + 提案卡片。
            // order=120，必须晚于上面的供应商设置插件（order=100），
            // 否则自定义供应商 Store 还没注册进内核。
            PluginLLMProviderToolPlugin(),
        ]
        // UI 测试专用供应商（仅 DEBUG + --lumi-ui-testing 时才真正注册）。
        // 追加在数组末尾，保持 order=900 排在其他供应商之后，使其强制选中最后生效。
        //
        // - Important: PluginUITestProvider 的类体整体在 #if DEBUG 内，Release 构建中
        //   该类型不存在。Swift 不允许把 #if 直接内嵌在数组字面量中间，故先构造数组
        //   再条件追加；若裸写 PluginUITestProvider()，Release 报
        //   `cannot find 'PluginUITestProvider' in scope`。
        #if DEBUG
        plugins.append(PluginUITestProvider())
        #endif
        return plugins
    }
}

/// V2 plugin catalog filtered to an explicit host allow-list.
///
/// Dedicated applications can retain the old `FactoryLumi.configuration`
/// behavior while moving their composition root to `KernelCore`. Filtering is
/// performed before kernel startup, so excluded plugins never boot or publish
/// UI contributions.
@MainActor
public struct SelectedPluginFactory: PluginFactory {
    private let base: any PluginFactory
    public let allowedPluginIDs: Set<String>

    public init(allowedPluginIDs: Set<String>) {
        self.allowedPluginIDs = allowedPluginIDs
        self.base = DefaultPluginFactory()
    }

    public init(
        allowedPluginIDs: Set<String>,
        base: any PluginFactory
    ) {
        self.allowedPluginIDs = allowedPluginIDs
        self.base = base
    }

    public func makePlugins() -> [any SuperPlugin] {
        base.makePlugins().filter { allowedPluginIDs.contains($0.id) }
    }
}
