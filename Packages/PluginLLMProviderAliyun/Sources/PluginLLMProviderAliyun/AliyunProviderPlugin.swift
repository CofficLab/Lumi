import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import LumiLoggingKit
/// Aliyun 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把本供应商的 AliyunProvider, AliyunTokenPlanProvider 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到该供应商。
@MainActor
public final class AliyunProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.aliyun", category: "Aliyun")
    nonisolated public static let emoji = "☁️"
    /// 插件数据目录 key：用户自定义模型列表落在这里。
    nonisolated static let staticPluginID = "com.coffic.lumi.plugin.llm-provider.aliyun"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.aliyun"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.aliyun",
        name: "Aliyun 供应商",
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

        let codingPlan = AliyunProvider(apiService: apiService)
        codingPlan.configureUserModels(directory: userModelsDirectory)
        let tokenPlan = AliyunTokenPlanProvider(apiService: apiService)
        tokenPlan.configureUserModels(directory: userModelsDirectory)
        let providers: [any SuperLLMProvider] = [codingPlan, tokenPlan]
        for provider in providers {
            if Self.verbose {
                let typeName = String(describing: type(of: provider))
                Self.logger.debug("\(Self.t)Registering provider: \(typeName, privacy: .public)")
            }
            try? manager.register(provider)
        }
    }
}
