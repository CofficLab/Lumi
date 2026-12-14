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
@testable import Lumi

/// 测试用的 Lumi 装配：与 `LumiAssembly.makeManifest()` 声明同一套 Provider /
/// 插件目录 / 主视图浮层，只是走独立装配入口（不经 `HostManifest`）。
@MainActor
enum LumiTestAssembly {
    static func providerFactory(dataRootDirectory: URL? = nil) -> DefaultProviderFactory {
        DefaultProviderFactory(
            configuration: HostAppProviderConfiguration(
                dataRootDirectory: dataRootDirectory,
                makeRootViewProvider: { LumiRootViewProvider() },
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
    }

    static func pluginCatalog() -> LumiPluginCatalog { LumiPluginCatalog() }

    static func viewFactory() -> DefaultViewFactory {
        DefaultViewFactory(wrapMainContent: { content, kernel in
            let network = kernel.resolveProvider((any NetworkProviding).self)
            let withImageOverlay = AnyView(ShowImageOverlay(network: network) { content })
            guard let center = kernel.resolveProvider((any ToastProviding).self) as? ToastCenter else {
                return withImageOverlay
            }
            return AnyView(ToastOverlay(content: withImageOverlay, center: center))
        })
    }
}

@MainActor
extension KernelFactory {
    static func makeKernel(
        additionalPlugins: [any SuperPlugin] = []
    ) throws -> KernelCoreContainer {
        try makeKernel(
            providerFactory: LumiTestAssembly.providerFactory(
                dataRootDirectory: uiTestingDataRootDirectory()
            ),
            pluginFactory: LumiTestAssembly.pluginCatalog(),
            additionalPlugins: additionalPlugins,
            chatPaneID: "com.coffic.lumi.workspace.chat"
        )
    }

    static func makeKernelAsync(
        additionalPlugins: [any SuperPlugin] = []
    ) async throws -> KernelCoreContainer {
        try await makeKernelAsync(
            providerFactory: LumiTestAssembly.providerFactory(
                dataRootDirectory: uiTestingDataRootDirectory()
            ),
            pluginFactory: LumiTestAssembly.pluginCatalog(),
            additionalPlugins: additionalPlugins,
            chatPaneID: "com.coffic.lumi.workspace.chat"
        )
    }

    static func makeMainView() throws -> AnyView {
        try makeMainView(kernel: makeKernel(), viewFactory: LumiTestAssembly.viewFactory())
    }

    static func makeSettingsView() throws -> AnyView {
        try makeSettingsView(kernel: makeKernel(), viewFactory: LumiTestAssembly.viewFactory())
    }
}
