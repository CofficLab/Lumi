import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import KitUserModels
import LumiLoggingKit
/// KimiCode 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把本供应商的 KimiCodeProvider() 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到该供应商。
/// 两个协议变体共享同一批模型与 API Key，仅保留功能最完整的 OpenAI 协议变体，
/// Anthropic 变体现注释停用。
@MainActor
public final class KimiCodeProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.kimicode", category: "KimiCode")
    nonisolated public static let emoji = "🌙"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.kimicode"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.kimicode",
        name: "KimiCode 供应商",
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
        // 两个协议变体共享同一批模型与 API Key，仅保留功能最完整的 OpenAI 协议变体。
        // Anthropic 变体现注释停用（如需切换协议，取消注释即可）。
        // 两个变体共用同一插件数据目录，自定义模型文件名必须错开：
        // OpenAI 变体用默认 custom-models.json，Anthropic 变体用 custom-models-anthropic.json。
        let providers: [UserModelEditableProvider] = [KimiCodeProvider(apiService: apiService)]
        // let providers: [UserModelEditableProvider] = [
        //     KimiCodeAnthropicProvider(
        //         apiService: apiService,
        //         userModelsFileName: "custom-models-anthropic.json"
        //     )
        // ]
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
