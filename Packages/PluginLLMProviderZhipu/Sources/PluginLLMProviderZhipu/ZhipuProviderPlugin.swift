import Foundation
import os
import KernelCore
import ProviderLLMManager
import ProviderStorage
import KitLLM
import KitUserModels
import LumiLoggingKit
/// Zhipu 供应商装配插件（KernelCore 生态）。
///
/// 在 `onBoot` 中把本供应商的 ZhipuProvider(), ZhipuCodingPlanProvider 注册进
/// `LLMProviderManagerProviding`，聊天链路即可经管理器路由到该供应商。
@MainActor
public final class ZhipuProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.zhipu", category: "Zhipu")
    nonisolated public static let emoji = "🧪"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.zhipu"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.zhipu",
        name: "智谱供应商",
        description: "注册 ZhipuProvider 和 ZhipuCodingPlanProvider 到 LLM 管理器。",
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
        // 两个供应商共用一个插件数据目录，各自默认文件名不同，用户模型互不覆盖。
        let providers: [UserModelEditableProvider] = [
            ZhipuProvider(apiService: apiService),
            ZhipuCodingPlanProvider(apiService: apiService),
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
