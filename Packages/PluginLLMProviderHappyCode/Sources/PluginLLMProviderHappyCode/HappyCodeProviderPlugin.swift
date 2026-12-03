import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import KitUserModels
import LumiLoggingKit
/// HappyCode 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把本供应商的 HappyCodeProvider 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到该供应商。
@MainActor
public final class HappyCodeProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.happycode", category: "HappyCode")
    nonisolated public static let emoji = "🎉"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.happycode"
    public let order = 1000
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.happycode",
        name: "HappyCode 供应商",
        description: "",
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
        let providers: [UserModelEditableProvider] = [HappyCodeProvider(apiService: apiService)]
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
