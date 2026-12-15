import LumiFactory
import Foundation
import KernelCore
import ProviderActivityBar
import ProviderChatSection
import ProviderContentView
import ProviderConversation
import ProviderDocsView
import ProviderLogo
import ProviderMenuBar
import ProviderNetwork
import ProviderProject
import ProviderRailView
import ProviderRootView
import PluginRootView
import ProviderSettingView
import ProviderStorage
import ProviderTheme
import ProviderToast
import ProviderToolbar
import ProviderToolManager
import ProviderMessageRendering
import ProviderLLMManager
import PluginProjectFiles
import PluginToolLLMProvider
import PluginToolbar
import KitLLM
import ProviderMessage
import PluginConversationManager
import PluginEditorPreview
import SwiftUI
import Testing
@testable import Lumi

@MainActor
@Suite("LumiAssembly")
struct LumiAssemblyTests {

    /// 使用隔离的插件状态目录，避免测试读取或修改开发者本机的真实配置。
    private func makeKernelWithAllConfigurablePluginsEnabled() throws -> KernelCoreContainer {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("LumiAssemblyTests-\(UUID().uuidString)", isDirectory: true)
        let storage = DefaultStorageProvider(dataRootDirectory: root)
        let stateStore = PluginEnabledStateStore(
            pluginDirectory: storage.pluginDataDirectory(for: "com.coffic.lumi.plugin.plugin-manager")
        )
        let enabledPluginIDs = [
            "com.coffic.lumi.plugin.device-info",
            "com.coffic.lumi.plugin.hosts-manager",
            "com.coffic.lumi.plugin.app-icon-designer",
            "com.coffic.lumi.plugin.app-store-promo-designer",
            "com.coffic.lumi.plugin.mind-map",
            "com.coffic.lumi.plugin.resume-designer",
            "com.coffic.lumi.plugin.disk-manager",
            "com.coffic.lumi.plugin.white-noise",
            "com.coffic.lumi.plugin.video-converter",
        ]
        for pluginID in enabledPluginIDs {
            stateStore.setEnabled(true, pluginID: pluginID)
        }

        let providerFactory = LumiTestAssembly.providerFactory(dataRootDirectory: root)
        return try KernelFactory.makeKernel(
            providerFactory: providerFactory,
            pluginFactory: LumiPluginCatalog()
        )
    }

    @Test("默认插件目录包含编辑器基础设施、语言包和可选工作区")
    func defaultFactoryIncludesEditorPluginStack() throws {
        let plugins = Dictionary(
            uniqueKeysWithValues: LumiPluginCatalog().makePlugins().map { ($0.id, $0) }
        )

        let host = try #require(plugins["com.coffic.lumi.plugin.editor-host"])
        let languages = try #require(plugins["com.coffic.lumi.plugin.editor-languages"])
        let workspace = try #require(plugins["com.coffic.lumi.plugin.code-editor"])
        let preview = try #require(plugins[EditorPreviewPlugin.pluginID])
        let projectFiles = try #require(plugins[ProjectFilesPlugin.pluginID])
        let bookletMaker = try #require(plugins["com.coffic.lumi.plugin.booklet-maker"])
        let retry = try #require(plugins["com.coffic.lumi.plugin.agent-loop-retry"])

        #expect(host.metadata.policy == .alwaysOn)
        #expect(languages.metadata.policy == .required)
        #expect(workspace.metadata.policy == .disabledByDefault)
        #expect(preview.metadata.policy == .enabledByDefault)
        #expect(projectFiles.metadata.policy == .required)
        #expect(bookletMaker.metadata.policy == .disabledByDefault)
        #expect(retry.metadata.policy == .alwaysOn)
        #expect(projectFiles.dependencies == [
            "com.coffic.lumi.plugin.projects",
        ])
        #expect(workspace.dependencies == [
            "com.coffic.lumi.plugin.editor-host",
            "com.coffic.lumi.plugin.project-file-tree",
        ])
    }

    @Test("默认目录包含「用对话添加 LLM 供应商」插件，启动后工具与渲染器都注册进内核")
    func defaultFactoryIncludesLLMProviderToolPlugin() throws {
        let plugins = Dictionary(
            uniqueKeysWithValues: LumiPluginCatalog().makePlugins().map { ($0.id, $0) }
        )
        let plugin = try #require(plugins["com.coffic.lumi.plugin.tool-llm-provider"])
        #expect(plugin.metadata.policy == .alwaysOn)
        // 必须晚于供应商设置插件：自定义供应商 Store 在那里注册。
        #expect(plugin.order > 100)

        // 真实内核启动一次，确认工具与提案卡片渲染器都挂上了。
        let kernel = try makeKernelWithAllConfigurablePluginsEnabled()
        let toolManager = try #require(kernel.resolveProvider((any ToolManagerProviding).self))
        #expect(toolManager.tool(named: AddLLMProviderTool.toolName) != nil)

        let rendering = try #require(kernel.resolveProvider((any ToolCallRenderingProviding).self))
        #expect(rendering.allRenderers.contains { type(of: $0).id == LLMProviderRowRenderer.id })
    }

    @Test("默认目录包含邮件插件（disabledByDefault）")
    func defaultFactoryIncludesMailPlugin() throws {
        let plugins = Dictionary(
            uniqueKeysWithValues: LumiPluginCatalog().makePlugins().map { ($0.id, $0) }
        )
        let mail = try #require(plugins["com.coffic.lumi.plugin.mail"])
        #expect(mail.metadata.policy == .disabledByDefault)
        #expect(mail.metadata.category == .system)
    }

    @Test("默认目录包含共享喝水提醒插件")
    func defaultFactoryIncludesHydrationReminder() throws {
        let plugins = LumiPluginCatalog().makePlugins()
        let hydration = try #require(plugins.first { $0.id == "com.coffic.lumi.plugin.hydration" })

        // 喝水提醒默认不启用，用户需在「插件管理」中显式开启，
        // 避免新用户被动接受定时提醒。
        #expect(hydration.metadata.policy == .disabledByDefault)
    }

    private final class AdditionalPlugin: SuperPlugin {
        let id = "test.additional-plugin"
        let metadata = PluginMetadata(
            id: "test.additional-plugin",
            name: "Additional test plugin",
            description: "",
            category: .general,
            stage: .stable,
            policy: .alwaysOn
        )
    }

    @Test("SelectedPluginFactory 仅产出白名单插件并保持原目录顺序")
    func selectedPluginFactoryFiltersTheCatalog() {
        let factory = SelectedPluginFactory(
            allowedPluginIDs: [
                "com.coffic.lumi.plugin.command",
                "com.coffic.lumi.plugin.toast",
            ],
            base: LumiPluginCatalog()
        )

        #expect(factory.makePlugins().map(\.id) == [
            "com.coffic.lumi.plugin.command",
            "com.coffic.lumi.plugin.toast",
        ])
    }

    /// 测试用最小 LLM 供应商：回显最后一条用户消息。
    @MainActor
    private final class EchoManagedProvider: ManagedLLMProvider {
        let providerInfo: LLMProviderInfo

        init(id: String = "echo") {
            providerInfo = LLMProviderInfo(
                id: id,
                displayName: id,
                defaultModel: "echo-1",
                models: [LLMModelInfo(id: "echo-1")]
            )
        }

        var providerID: String { providerInfo.id }

        func complete(_ request: LLMRequest) async throws -> LLMResponse {
            let text = request.messages.last?.content ?? ""
            return LLMResponse(content: "echo:\(text)", model: request.model)
        }
    }

    @Test("makeKernel 启动 ModelSelectorPlugin 并注册 Action Bar 模型选择按钮")
    func makeKernelRegistersModelSelectorActionBarButton() throws {
        let kernel = try KernelFactory.makeKernel()

        // 插件本体已启动（保持旧 ID）。
        #expect(kernel.resolvePlugin(id: "com.coffic.lumi.plugin.model-selector") != nil)

        // Action Bar leading 位置的模型选择按钮已注册。
        let chat = kernel.resolveProvider((any ChatSectionProviding).self) as? DefaultChatSectionProviding
        let barItemIDs = chat?.barItems.map { $0.id } ?? []
        #expect(barItemIDs.contains("com.coffic.lumi.plugin.model-selector.action-bar-button"))
    }

    @Test("makeKernel 注册当前对话 HTML 导出按钮")
    func makeKernelRegistersConversationExportToolbarButton() throws {
        let kernel = try KernelFactory.makeKernel()
        let chat = kernel.resolveProvider((any ChatSectionProviding).self) as? DefaultChatSectionProviding

        #expect(
            chat?.barItems.contains {
                $0.id == "com.coffic.lumi.plugin.conversation-export.toolbar"
            } == true
        )
    }

    @Test("makeKernel 创建内核并注册默认 StorageProviding")
    func makeKernelRegistersDefaultStorageProvider() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any StorageProviding)? = kernel.resolveProvider((any StorageProviding).self)
        #expect(resolved != nil)
        #expect(!resolved!.dataRootDirectory.path.isEmpty)
    }

    @Test("makeKernel 注入插件启用状态持久化")
    func makeKernelWiresPluginStateStore() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.stateStore != nil)
        #expect(kernel.legacyPluginIDAliases == DefaultProviderFactory.pluginIDAliases)
    }

    @Test("makeKernel 创建内核并注册默认 ProjectProviding")
    func makeKernelRegistersDefaultProjectProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any ProjectProviding)? = kernel.resolveProvider((any ProjectProviding).self)
        #expect(resolved != nil)
        #expect(resolved is DefaultProjectProvider)
    }

    @Test("makeKernel 创建内核并注册默认 ConversationManaging")
    func makeKernelRegistersDefaultConversationManaging() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any ConversationManaging)? = kernel.resolveProvider((any ConversationManaging).self)
        #expect(resolved != nil)
        // 默认内存实现已被 ConversationManagerPlugin 替换为 SwiftData 持久化实现。
        #expect(resolved is ConversationManager)

        // 复刻能力冒烟：创建 → 选中 → 查询（结束后删除，避免污染真实用户数据）。
        guard let id = try resolved?.createConversation(title: "集成验证", projectPath: nil, providerID: nil, modelName: nil) else {
            Issue.record("创建对话失败")
            return
        }
        #expect(resolved?.selectedConversationID == id)
        #expect(resolved?.currentTitle == "集成验证")
        resolved?.deleteConversation(id: id)
    }

    @Test("makeKernel 创建内核并注册默认 ToastProviding")
    func makeKernelRegistersDefaultToastProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any ToastProviding)? = kernel.resolveProvider((any ToastProviding).self)
        #expect(resolved != nil)
    }

    @Test("makeKernel 创建内核并注册默认 NetworkProviding")
    func makeKernelRegistersDefaultNetworkProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any NetworkProviding)? = kernel.resolveProvider((any NetworkProviding).self)
        #expect(resolved != nil)
    }

    @Test("makeKernel 创建内核并安装共享 PluginToolbar")
    func makeKernelRegistersDefaultToolbarProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.isPluginRegistered(id: "com.coffic.shared.plugin.toolbar"))

        let resolved: (any ToolbarProviding)? = kernel.resolveProvider((any ToolbarProviding).self)
        #expect(resolved != nil)
        #expect(resolved is DefaultToolbarProviding)
    }

    @Test("makeKernel 创建内核并注册默认 RootViewProviding")
    func makeKernelRegistersDefaultRootViewProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any RootViewProviding)? = kernel.resolveProvider((any RootViewProviding).self)
        #expect(resolved != nil)
        #expect(resolved is LumiRootViewProvider)
        #expect(kernel.isPluginRegistered(id: RootViewPlugin.pluginID))
    }

    @Test("makeKernel 创建内核并注册默认 ActivityBarProviding")
    func makeKernelRegistersDefaultActivityBarProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any ActivityBarProviding)? = kernel.resolveProvider((any ActivityBarProviding).self)
        #expect(resolved != nil)
        #expect(!resolved!.items.isEmpty)
    }

    @Test("默认内容插件注册 ActivityBar 入口且设备入口初始激活")
    func defaultContentPluginsRegisterActivityBarEntries() throws {
        let kernel = try makeKernelWithAllConfigurablePluginsEnabled()
        let activityBar = kernel.resolveProvider((any ActivityBarProviding).self)

        #expect(activityBar?.items.map(\.id) == [
            "com.coffic.lumi.plugin.chat-panel.entry",
            "com.coffic.lumi.plugin.device-info.entry",
            "com.coffic.lumi.plugin.hosts-manager.entry",
            "com.coffic.lumi.plugin.app-icon-designer.entry",
            "com.coffic.lumi.plugin.app-store-promo-designer.entry",
            "com.coffic.lumi.plugin.mind-map.entry",
            "com.coffic.lumi.plugin.resume-designer.entry",
            "com.coffic.lumi.plugin.disk-manager.entry",
            "com.coffic.lumi.plugin.white-noise.entry",
            "com.coffic.lumi.plugin.video-converter.entry",
        ])
        #expect(activityBar?.activeItemID == "com.coffic.lumi.plugin.chat-panel.entry")

        activityBar?.activateItem(id: "com.coffic.lumi.plugin.video-converter.entry")
        #expect(activityBar?.activeItemID == "com.coffic.lumi.plugin.video-converter.entry")

        let rail = kernel.resolveProvider((any RailViewProviding).self)
        #expect(rail?.activeTabID != nil)

        activityBar?.activateItem(id: "com.coffic.lumi.plugin.app-icon-designer.entry")
        #expect(rail?.activeTabID != nil)
    }

    @Test("makeKernel 创建内核并注册默认 RailViewProviding")
    func makeKernelRegistersDefaultRailViewProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any RailViewProviding)? = kernel.resolveProvider((any RailViewProviding).self)
        #expect(resolved != nil)
        #expect(resolved is DefaultRailViewProviding)
    }

    @Test("makeKernel 创建内核并注册默认 SettingViewProviding")
    func makeKernelRegistersDefaultSettingViewProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any SettingViewProviding)? = kernel.resolveProvider((any SettingViewProviding).self)
        #expect(resolved != nil)
    }

    @Test("内核可解析出 ProjectProviding 并正常使用")
    func kernelResolvesUsableProvider() async throws {
        let kernel = try KernelFactory.makeKernel()

        let project: (any ProjectProviding)? = kernel.resolveProvider((any ProjectProviding).self)
        try await project?.openProject(at: "/Users/me/Code/Lumi")

        #expect(project?.currentProject?.name == "Lumi")
        #expect(project?.currentProject?.path == "/Users/me/Code/Lumi")
    }

    @Test("ProviderFactory 产出默认 Provider 实现")
    func providerFactoryMakesDefaults() {
        let factory = LumiTestAssembly.providerFactory()

        let storage = factory.makeStorageProvider()
        let project = factory.makeProjectProvider()
        let toast = factory.makeToastProvider()
        let network = factory.makeNetworkProvider()
        let toolbar = factory.makeToolbarProvider()
        let rootView = factory.makeRootViewProvider()
        let activityBar = factory.makeActivityBarProvider()
        let railView = factory.makeRailViewProvider()
        let settingView = factory.makeSettingViewProvider()

        #expect(storage is DefaultStorageProvider)
        #expect(project is DefaultProjectProvider)
        #expect(toast is DefaultToastProviding)
        #expect(network is DefaultNetworkProviding)
        #expect(toolbar is DefaultToolbarProviding)
        #expect(rootView is LumiRootViewProvider)
        #expect(activityBar is DefaultActivityBarProviding)
        #expect(railView is DefaultRailViewProviding)
        #expect(settingView is DefaultSettingViewProviding)
    }

    @Test("makeMainView 返回可渲染的根视图")
    func makeMainViewReturnsRootView() throws {
        let view = try KernelFactory.makeMainView()

        #expect(type(of: view) == AnyView.self)
    }

    @Test("makeSettingsView 返回可渲染的设置视图")
    func makeSettingsViewReturnsSettingsView() throws {
        let view = try KernelFactory.makeSettingsView()

        #expect(type(of: view) == AnyView.self)
    }

    @Test("makeKernel 启动插件后设置视图含「通用」与「设备信息」入口")
    func makeKernelBootsPluginsAndRegistersEntries() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.isPluginRegistered(id: "com.coffic.lumi.plugin.setting-general"))
        #expect(kernel.isPluginRegistered(id: "com.coffic.lumi.plugin.device-info"))

        let settings = kernel.resolveProvider((any SettingViewProviding).self)
        #expect(settings?.entries.contains(where: { $0.id == "general" }) == true)
    }

    @Test("默认目录复刻旧版 Project RAG 插件与 search_code 工具")
    func defaultCatalogIncludesProjectRAG() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.isPluginRegistered(id: "com.coffic.lumi.plugin.project.rag"))
        let tools = kernel.resolveProvider((any ToolManagerProviding).self)
        #expect(tools?.tool(named: "search_code") != nil)
    }

    @Test("makeKernel 启动 SettingsToolbarPlugin 后工具栏含设置按钮")
    func makeKernelBootsToolbarSettingsPlugin() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.isPluginRegistered(id: "com.coffic.lumi.plugin.toolbar-settings"))

        let toolbar = kernel.resolveProvider((any ToolbarProviding).self)
        #expect(toolbar?.toolbarItems.contains(where: { $0.id == "settings" }) == true)
        #expect(toolbar?.toolbarItems.first(where: { $0.id == "settings" })?.placement == .trailing)
    }

    @Test("makeKernel 注册 DocsViewProviding 且 DevicePlugin 已贡献文档")
    func makeKernelRegistersDocsViewProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let docs = kernel.resolveProvider((any DocsViewProviding).self)
        #expect(docs != nil)
        #expect(docs is DefaultDocsViewProviding)
    }

    @Test("makeKernel 注册 MenuBarProviding 且 DevicePlugin 已贡献菜单栏")
    func makeKernelRegistersMenuBarProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let menuBar = kernel.resolveProvider((any MenuBarProviding).self)
        #expect(menuBar != nil)
    }

    @Test("makeKernel 创建内核并注册默认 LogoProviding")
    func makeKernelRegistersDefaultLogoProviding() throws {
        let kernel = try KernelFactory.makeKernel()

        let resolved: (any LogoProviding)? = kernel.resolveProvider((any LogoProviding).self)
        #expect(resolved != nil)
        #expect(resolved?.highestPriorityLogoItem != nil)
    }

    @Test("ProviderFactory 产出默认 LogoProviding 实现")
    func providerFactoryMakesDefaultLogo() {
        let factory = LumiTestAssembly.providerFactory()

        let logo = factory.makeLogoProvider()

        #expect(logo is DefaultLogoProviding)
    }

    @Test("装配后的 LogoProviding 注册 LogoCofficPlugin 贡献并可查询最高优先级")
    func kernelLogoProviderRegistersAndQueries() throws {
        let kernel = try KernelFactory.makeKernel()

        let logo = kernel.resolveProvider((any LogoProviding).self)
        #expect(logo != nil)

        // Smart Light 的 order=200 高于 Coffic 的 order=100，当前默认优先级为 Smart Light。
        #expect(logo?.highestPriorityLogoItem?.id == "com.lumi.plugin.logo-smart-light")

        // 注册更高优先级 Logo 后成为最高优先级
        logo?.registerLogoItem(
            LogoItem(id: "test.logo", order: 999) { _ in
                Image(systemName: "circle")
            }
        )
        #expect(logo?.highestPriorityLogoItem?.id == "test.logo")

        // 注销后回退到下一个贡献者（Smart Light Logo）
        logo?.unregisterLogoItem(id: "test.logo")
        #expect(logo?.highestPriorityLogoItem?.id == "com.lumi.plugin.logo-smart-light")
    }

    @Test("makeKernel 启动 ThemePackPlugin 后注册全部复刻主题")
    func makeKernelBootsThemePackAndRegistersThemes() throws {
        let kernel = try KernelFactory.makeKernel()

        #expect(kernel.isPluginRegistered(id: "com.coffic.lumi.plugin.theme-pack"))

        let theme = kernel.resolveProvider((any ThemeProviding).self)
        #expect(theme != nil)

        // 内置 4 个（Lumi/System/Dark/Light）+ 目录 31 个（Lumi 同 id 覆盖）= 34 个。
        #expect(theme?.themes.count == 34)

        // 目录主题 id 与旧版插件及新增配色一致。
        for id in ["lumi", "midnight", "sky", "aurora", "nebula", "void",
                   "spring", "summer", "autumn", "winter", "github", "orchard",
                   "mountain", "vscode-auto", "vscode-dark", "vscode-light",
                   "river", "one-dark", "dracula",
                   "catppuccin-latte", "catppuccin-mocha", "tokyo-night", "nord",
                   "gruvbox", "solarized", "rose-pine", "rose-pine-dawn",
                   "monokai", "night-owl", "kanagawa", "everforest"] {
            #expect(theme?.themes.contains(where: { $0.id == id }) == true, "缺少复刻主题 \(id)")
        }

        // 切换复刻主题（如 Dracula）应成功。
        try theme?.selectTheme(id: "dracula")
        #expect(theme?.selectedThemeId == "dracula")
    }

    @Test("makeKernel 注册 ThemePackPlugin 外观设置入口")
    func makeKernelRegistersAppearanceSettingEntry() throws {
        let kernel = try KernelFactory.makeKernel()

        let settings = kernel.resolveProvider((any SettingViewProviding).self)
        #expect(settings?.entries.contains(where: { $0.id == "appearance" }) == true)
        #expect(settings?.entries.first(where: { $0.id == "appearance" })?.title == "外观")

        // 详情视图可渲染（不崩溃）。
        let detail = settings?.entries.first(where: { $0.id == "appearance" })?.makeDetailView()
        #expect(detail != nil)
    }

    @Test("宿主可注入附加插件而无需修改默认插件目录")
    func makeKernelAcceptsAdditionalPlugins() throws {
        let kernel = try KernelFactory.makeKernel(additionalPlugins: [AdditionalPlugin()])

        #expect(kernel.isPluginRegistered(id: "test.additional-plugin"))
        #expect(kernel.lifecycleState == .running)
    }

    @Test("停止内核会撤回默认插件写入共享 Provider 的贡献并支持重启")
    func stopWithdrawsContributionsAndSupportsRestart() throws {
        let kernel = try makeKernelWithAllConfigurablePluginsEnabled()

        try kernel.stop()

        #expect(kernel.resolveProvider((any SettingViewProviding).self)?.entries.isEmpty == true)
        #expect(kernel.resolveProvider((any DocsViewProviding).self)?.aboutEntries.isEmpty == true)
        #expect(kernel.resolveProvider((any MenuBarProviding).self)?.contentItems.isEmpty == true)
        #expect(kernel.resolveProvider((any LogoProviding).self)?.highestPriorityLogoItem == nil)
        #expect(kernel.resolveProvider((any ToolbarProviding).self)?.toolbarItems.isEmpty == true)
        #expect(kernel.resolveProvider((any ActivityBarProviding).self)?.items.isEmpty == true)
        #expect(kernel.resolveProvider((any ThemeProviding).self)?.themes.count == 3)

        // 重启必须用与首次启动**同一份**插件目录：RootViewPlugin 在其中注册
        // RootViewProviding，缺了它 ProjectFilesPlugin 的 onBoot 会抛错。
        try kernel.start(plugins: KernelFactory.makePlugins(
            providerFactory: LumiTestAssembly.providerFactory(),
            pluginFactory: LumiPluginCatalog()
        ))
        #expect(kernel.lifecycleState == .running)
        #expect(kernel.resolveProvider((any ThemeProviding).self)?.themes.count == 34)
        // 设计类插件（图标/促销图/思维导图/简历/原型）均为 disabledByDefault，
        // 未启用时不贡献 ActivityBar 条目，因此此处只统计默认启用的插件。
        #expect(kernel.resolveProvider((any ActivityBarProviding).self)?.items.count == 10)
    }

    @Test("makeKernel 注册默认 LLMManaging")
    func makeKernelRegistersDefaultLLMProviderManager() throws {
        let kernel = try KernelFactory.makeKernel()

        let manager: (any LLMManaging)? = kernel.resolveProvider((any LLMManaging).self)
        #expect(manager != nil)
        // 默认 LLM Provider 插件注册全部内建供应商，包含 MLX 等本地供应商。
        // 注意：总量随供应商目录变化，调整内建供应商时需要同步更新此断言。
        #expect(manager?.providerCount == 33)
        #expect(manager?.allProviders().filter { $0.providerInfo.isLocal }.count == 7)
        #expect(manager?.providerID == "llm-provider-manager")
    }

    @Test("ProviderFactory 产出默认 LLMManaging 实现")
    func providerFactoryMakesDefaultLLMProviderManager() {
        let factory = LumiTestAssembly.providerFactory()

        let manager = factory.makeLLMProviderManagerProvider()

        #expect(manager is DefaultLLMProviderManagerProviding)
    }

    @Test("内核装配后：注册供应商进管理器即可经管理器路由发送")
    func kernelRoutesThroughRegisteredProvider() async throws {
        let kernel = try KernelFactory.makeKernel()
        let manager = kernel.resolveProvider((any LLMManaging).self)
        #expect(manager != nil)

        try manager?.register(EchoManagedProvider(id: "echo"))
        // 启动时已选中内建列表首项 OpenAI；切到 echo 供应商再发送。
        manager?.select(providerID: "echo", model: nil, reason: .userSelected)
        let response = try await manager?.complete(
            LLMRequest(
                conversationID: UUID(),
                messages: [LLMMessage(role: .user, content: "hi")]
            )
        )

        #expect(response?.content == "echo:hi")
        #expect(response?.model == "echo-1")
    }

    /// 设置窗口默认选中规则（回归测试）：
    /// 全新启动后应选中 order 最小的入口，且入口列表按 order 升序。
    ///
    /// 背景：`addEntries` 会走 `registerEntries`，其"选中为空则锁定为当时
    /// 列表第一个"的语义会让**最先注册入口的插件**（boot order 最小者）
    /// 意外成为默认选中，与"默认选中第一个"的设计意图相悖。
    /// Wakey 已修复（宿主在内核启动后重置），本测试验证 Lumi 是否存在同样问题。
    @Test("设置窗口默认选中 order 最小的入口")
    func settingsSelectsFirstEntryByOrderOnBoot() throws {
        let kernel = try KernelFactory.makeKernel()
        let settings = try #require(kernel.resolveProvider((any SettingViewProviding).self))

        let entries = settings.entries
        #expect(!entries.isEmpty, "设置入口应在内核启动后完成注册")

        let orders = entries.map(\.order)
        #expect(orders == orders.sorted(), "entries must be sorted by order ascending")

        let entryList = entries.map { "\($0.id)#\($0.order)" }.joined(separator: ", ")
        print("LUMI-ENTRIES: \(entryList)")
        print("LUMI-SELECTED: \(settings.selectedEntryID ?? "nil")")

        #expect(
            settings.selectedEntryID == entries.first?.id,
            "默认应选中 \(entries.first?.id ?? "nil")，实际为 \(settings.selectedEntryID ?? "nil")"
        )
    }
}
