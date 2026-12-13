import AppKit
import AppUpdatePlugin
import Foundation
import KernelCore
import LumiFactory
import PluginRootView
import PluginShowImage
import PluginToast
import ProviderExternalFile
import ProviderLegacyData
import ProviderNetwork
import ProviderPromptSuggestion
import ProviderPromptSuggestionExecutor
import ProviderToast
import ProviderWebServer
import SwiftUI

/// Lumi 的入口：清单 + 共享壳。
///
/// 内核装配、窗口场景、状态栏、外部路径、设置深链、启动失败页全部由
/// `LumiFactory` 按 `LumiAssembly.makeManifest()` 解释；本类型必须保留
/// `@NSApplicationDelegateAdaptor`——SwiftUI 不会安装嵌套 App 结构体上的代理，
/// 那正是状态栏 / 设置窗回归的根因。
@main
struct LumiApp: App {
    @NSApplicationDelegateAdaptor(HostAppDelegate.self) private var appDelegate
    @StateObject private var bootstrapper: KernelBootstrapper

    init() {
        // 必须在窗口恢复之前禁用状态恢复，否则设置窗会在启动时自己冒出来。
        HostAppDelegate.prepareForLaunch()
        let bootstrapper = KernelBootstrapper(manifest: LumiAssembly.makeManifest())
        _bootstrapper = StateObject(wrappedValue: bootstrapper)
        appDelegate.bootstrapper = bootstrapper
    }

    var body: some Scene {
        HostMacScenes(bootstrapper: bootstrapper)
    }
}

/// Lumi 的宿主清单：链式声明「我是谁、装哪些区块、挂哪些插件」。
///
/// 区块接线、主题桥接、聊天分栏、Provider 栈装配全部由 `LumiFactory` 解释；
/// App 侧只剩产品内容（插件目录、品牌视图、Finder 深链）。
@MainActor
enum LumiAssembly {
    private static let pluginManagerID = "com.coffic.lumi.plugin.plugin-manager"
    private static let toolManagerID = "com.coffic.lumi.plugin.tool-manager"

    static func makeManifest() -> HostManifest {
        // 同一个实例负责「产出插件」与「Provider 就位后回填」：聊天区可见性代理
        // 挂在实例上，两处必须看到同一个代理，否则 Booklet Maker 的显隐失效。
        let pluginCatalog = LumiPluginCatalog()
        let providerFactory = DefaultProviderFactory(
            configuration: HostAppProviderConfiguration(
                dataRootDirectory: KernelFactory.uiTestingDataRootDirectory(),
                makeRootViewProvider: { LumiRootViewProvider() },
                // 共享包不认识的宿主自持契约包（仍在本仓库内，未发布）。
                registerAdditionalProviders: { kernel in
                    try kernel.registerProvider(
                        (any ExternalFileOpening).self,
                        DefaultExternalFileOpening()
                    )
                    try kernel.registerProvider(
                        (any LegacyDataProviding).self,
                        DefaultLegacyDataProviding()
                    )
                    try kernel.registerProvider(
                        (any WebServerProviding).self,
                        DefaultWebServerProviding()
                    )
                    try kernel.registerProvider(
                        (any PromptSuggestionExecuting).self,
                        DefaultPromptSuggestionExecutor(kernel: kernel)
                    )
                }
            )
        )

        return Factory.app("Lumi")
            .identity { identity in
                identity.mainWindowDefaultSize = CGSize(width: 1100, height: 760)
                identity.settingsWindowDefaultSize = CGSize(width: 800, height: 500)
            }
            .storage { storage in
                storage.dataRootDirectoryOverride = { KernelFactory.uiTestingDataRootDirectory() }
                storage.legacyDirectoryMigrations = [
                    pluginManagerID: ["PluginManager"],
                    toolManagerID: ["ToolManager"],
                ]
            }
            // 新插件 id 读不到数据时回退旧目录/旧 id，升级不丢用户的启用状态。
            .legacyPluginIDAliases(DefaultProviderFactory.pluginIDAliases)
            // Lumi 的根视图是工作台三栏（Rail + 内容 + 聊天分栏），
            // 共享的 `FactoryRootViewProviding`（工具栏 + 入口栏 + 内容）承载不了。
            .rootViewProvider { LumiRootViewProvider() }
            .addActivityBar()
            .addToolbar()
            .addRail()
            .addContent()
            .addRootOverlays()
            .addSettings()
            .addDocs()
            .addChatPane(id: "com.coffic.lumi.workspace.chat")
            .plugins { pluginCatalog.makePlugins() }
            .onRegisterProviders { kernel in
                // 与基线同名的区域 Provider 走「已存在则跳过」，避免
                // providerAlreadyRegistered；App 域 Provider 照常注册。
                try providerFactory.registerProviders(into: kernel)
                pluginCatalog.didRegisterProviders(in: kernel)
            }
            .onWire { kernel in
                // 更新服务要在设置视图物化前就位，通用页才渲染得出通道选择器。
                AppUpdateBootstrap.start(kernel: kernel)
            }
            .mainView { kernel in
                HostMainView.shell(kernel: kernel, wrap: wrapMainContent)
            }
            .loadingBrandOverlay { AnyView(LumiLoadingBrandMark()) }
            // Lumi 的状态栏是 macOS 菜单栏项，不是窗口底部的状态栏区块。
            .statusBar(
                HostStatusBarConfiguration(
                    statusViewHeight: 20,
                    popoverWidth: 280,
                    popoverMaximumHeight: 800,
                    // 已发布的 UI 测试锚点，不随前缀约定改名。
                    accessibilityIdentifier: "lumi.menu-bar",
                    makeIconView: { kernel in AnyView(LumiStatusBarView(kernel: kernel)) },
                    menuItems: statusMenuItems()
                )
            )
            .features { features in
                // 设置齿轮由 SettingsToolbarPlugin 贡献，不能再挂一个。
                features.showsSettingsToolbarButton = false
                features.openExternalPath = { kernel, url in
                    LumiExternalPaths.open(url, kernel: kernel)
                }
                features.checkForUpdates = { UpdateService.shared.checkForUpdates() }
                // UI 测试依赖大量后代标识（会话、消息、工具卡片…），
                // 容器级 id 会被 SwiftUI 传播给后代并遮蔽它们。
                features.appliesWindowContentIdentifiers = false
                features.usesReadyMarkerOverlays = true
            }
            .build()
    }

    /// 插件浮层：`show_image` 只写状态、Toast 只写 center，两者都必须在主视图树上
    /// 才有画面，因此由宿主挂到共享壳的主视图上。
    private static func wrapMainContent(
        _ content: AnyView,
        _ kernel: KernelCoreContainer
    ) -> AnyView {
        let network = kernel.resolveProvider((any NetworkProviding).self)
        let withImageOverlay = AnyView(ShowImageOverlay(network: network) { content })
        guard let center = kernel.resolveProvider((any ToastProviding).self) as? ToastCenter else {
            return withImageOverlay
        }
        return AnyView(ToastOverlay(content: withImageOverlay, center: center))
    }

    private static func statusMenuItems() -> [HostStatusMenuItem] {
        [
            HostStatusMenuItem(
                title: NSLocalizedString("Open Lumi", comment: ""),
                windowID: "lumi.main",
                accessibilityIdentifier: "lumi.statusbar.main",
                action: { NSApp.activate(ignoringOtherApps: true) }
            ),
            HostStatusMenuItem(
                title: NSLocalizedString("Check for Updates", comment: ""),
                accessibilityIdentifier: "lumi.statusbar.updates",
                action: { UpdateService.shared.checkForUpdates() }
            ),
            HostStatusMenuItem(
                title: NSLocalizedString("Quit Lumi", comment: ""),
                accessibilityIdentifier: "lumi.statusbar.quit",
                isDestructive: true,
                action: { NSApp.terminate(nil) }
            ),
        ]
    }
}
