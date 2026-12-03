import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import KitUserModels
import LumiLoggingKit
/// DeepSeek 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把本供应商的 DeepSeekProvider(), DeepSeekAnthropicProvider 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到该供应商。
@MainActor
public final class DeepSeekProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.deepseek", category: "DeepSeek")
    nonisolated public static let emoji = "🔍"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.deepseek"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.deepseek",
        name: "DeepSeek 供应商",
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
        let providers: [UserModelEditableProvider] = [
            DeepSeekProvider(apiService: apiService),
            // 同一插件目录下两个供应商必须使用不同的文件名，否则会互相覆盖。
//            DeepSeekAnthropicProvider(apiService: apiService, userModelsFileName: "custom-models-anthropic.json"),
        ]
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
