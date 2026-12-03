import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import KitUserModels
import LumiLoggingKit
/// OpenCode 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把 GoProvider 和 ZenProvider 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到对应供应商。
@MainActor
public final class OpenCodeProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.opencode", category: "OpenCodeProvider")
    nonisolated public static let emoji = "🔌"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.opencode"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.opencode",
        name: "OpenCode 供应商",
        description: "注册 GoProvider 和 ZenProvider 到 LLM 管理器。",
        category: .llm,
        stage: .stable,
        policy: .alwaysOn
    )

    public init() {}

    public func onBoot(kernel: KernelCoreContainer) throws {
        guard let manager = kernel.resolveProvider((any LLMManaging).self) else {
            Self.logger.error("\(Self.t)Failed to resolve LLMProviderManagerProviding from kernel\(self.r("manager is nil"))")
            return
        }
        let networkProvider = kernel.resolveProvider((any LLMNetworkProviding).self)
        let apiService = VendorAPIService(networkProvider: networkProvider)
        let userModelsDirectory = kernel.resolveProvider((any StorageProviding).self)?
            .pluginDataDirectory(for: id)
        // Zen 仍是骨架实现，暂不注册（保持既有注册面）；启用时需传
        // `userModelsFileName: "custom-models-zen.json"`，与 Go 隔离用户模型。
        let providers: [UserModelEditableProvider] = [GoProvider(apiService: apiService)]
        for provider in providers {
            provider.configureUserModels(directory: userModelsDirectory)
            if Self.verbose {
                let typeName = String(describing: type(of: provider))
                Self.logger.debug("\(Self.t)Registering provider: \(typeName, privacy: .public)")
            }
            try? manager.register(provider)
        }
    }
}
