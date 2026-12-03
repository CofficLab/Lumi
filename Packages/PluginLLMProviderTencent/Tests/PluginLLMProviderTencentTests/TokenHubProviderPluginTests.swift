import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import KitUserModels
import Testing
@testable import PluginLLMProviderTencent

@MainActor
struct TokenHubProviderPluginTests {

    @Test("插件身份与元数据稳定")
    func pluginIdentityAndMetadata() {
        let plugin = TencentProviderPlugin()

        #expect(plugin.id == "com.coffic.lumi.plugin.llm-provider.tencent")
        #expect(plugin.order == 100)

        #expect(plugin.metadata.id == "com.coffic.lumi.plugin.llm-provider.tencent")
        #expect(plugin.metadata.name == "腾讯云供应商")
        #expect(plugin.metadata.description == "注册 TokenHubProvider 到 LLM 管理器。")
        #expect(plugin.metadata.category.rawValue == "llm")
        #expect(plugin.metadata.stage.rawValue == "stable")
        #expect(plugin.metadata.policy.rawValue == "alwaysOn")
    }

    @Test("onBoot 把腾讯云 TokenHub 供应商注册进管理器并暴露完整信息")
    func pluginRegistersTokenHubProvider() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = TencentProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 1)

        let info = try #require(manager.provider(id: "tencent")?.providerInfo)
        #expect(info.id == "tencent")
        #expect(info.displayName == "腾讯云 TokenHub")
        #expect(info.description == "Tencent Cloud TokenHub")
        #expect(info.defaultModel == "hy4-preview")
        #expect(info.apiFormat.rawValue == "openAI")
        #expect(info.apiKeyStorageKey == "DevAssistant_ApiKey_Tencent")
        #expect(info.providerType.rawValue == "cloudService")
        #expect(info.websiteURL == URL(string: "https://cloud.tencent.com/product/tokenhub"))
    }

    @Test("TokenHub 模型清单完整有序且默认模型在内")
    func tokenHubModelCatalog() throws {
        let provider = TokenHubProvider()
        let info = provider.providerInfo

        #expect(info.modelIDs == [
            "hy4-preview", "hy3", "kimi-k3",
            "kimi-k2.7-code", "kimi-k2.7-code-highspeed", "kimi-k2.5",
            "deepseek-v4-pro-202606", "deepseek-v4-pro-0813", "deepseek-v3.2",
            "glm-5.3", "glm-5.2", "glm-5.1", "glm-5", "glm-5-turbo",
            "minimax-m3", "minimax-m2.7", "qwen3.5-plus",
            "deepseek-v4-flash", "deepseek-v4-flash-0731", "hy-mt2-pro",
            "deepseek/deepseek-v4-flash-vision-exp", "hy-vision-2.0-instruct", "glm-5.3-flash",
        ])
        #expect(info.models.count == 23)

        // #414：聊天供应商只应列出支持 Chat Completions 的模型——图像、视频、
        // 3D、语音模型走专用协议，混进清单会被当作流式聊天模型。
        let nonChatIDs = [
            "hy-image-v3", "vidu-image-q2",
            "minimax-video-h3", "pixverse-video-c1", "kling-video-v3",
            "hy-3d-3.1", "hy-3d-3.0", "hy-3d-express",
            "hy-asr-3.0-preview", "minimax-speech-2.8-hd", "minimax-music-v2.6",
        ]
        for id in nonChatIDs {
            #expect(!info.contains(model: id), "非聊天模型 \(id) 不应出现在聊天供应商清单")
        }
        #expect(info.contains(model: info.defaultModel))

        // 默认模型 hy4-preview 为 1M 上下文
        let first = try #require(info.models.first)
        #expect(first.id == "hy4-preview")
        #expect(first.contextWindowSize == 1_000_000)
    }

    @Test("TokenHubProvider 使用腾讯云 Chat Completions 端点")
    func providerUsesTokenHubEndpoint() {
        let provider = TokenHubProvider()

        #expect(provider.providerID == "tencent")
        #expect(provider.openAIConfiguration?.baseURL == "https://tokenhub.tencentmaas.com/v1/chat/completions")
    }

    @Test("onBoot 在缺少 LLM 管理器时不抛错")
    func onBootWithoutManagerDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let plugin = TencentProviderPlugin()

        #expect(throws: Never.self) { try plugin.onBoot(kernel: kernel) }
    }

    @Test("onShutdown 不抛错")
    func onShutdownDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = TencentProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(throws: Never.self) { try plugin.onShutdown(kernel: kernel) }
    }

    @Test("支持用户自定义模型：同 id 覆盖内置且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TencentUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = TokenHubProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "hy4-preview", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "tencent-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.filter { $0.id == "hy4-preview" }.count == 1)
        #expect(models.first { $0.id == "hy4-preview" }?.contextWindowSize == 2_000_000)
        #expect(models.last?.id == "tencent-custom")
        #expect(Set(models.map(\.id)).count == models.count)
        // 内置清单本身不被用户模型污染
        #expect(provider.providerInfo.models.first { $0.id == "hy4-preview" }?.contextWindowSize == 1_000_000)

        let reloaded = TokenHubProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["hy4-preview", "tencent-custom"])
        #expect(reloaded.availableModels.first { $0.id == "hy4-preview" }?.contextWindowSize == 2_000_000)
    }
}
