import Foundation
import KernelCore
import KitLLM
import ProviderLLMManager
import Testing
@testable import PluginLLMProviderOpenRouter

@MainActor
struct OpenRouterProviderPluginTests {

    @Test("插件身份与元数据稳定")
    func pluginIdentityAndMetadata() {
        let plugin = OpenRouterProviderPlugin()

        #expect(plugin.id == "com.coffic.lumi.plugin.llm-provider.openrouter")
        #expect(plugin.order == 100)

        #expect(plugin.metadata.id == "com.coffic.lumi.plugin.llm-provider.openrouter")
        #expect(plugin.metadata.name == "OpenRouter 供应商")
        #expect(plugin.metadata.description == "注册 OpenRouterProvider 到 LLM 管理器。")
        #expect(plugin.metadata.category.rawValue == "llm")
        #expect(plugin.metadata.stage.rawValue == "stable")
        #expect(plugin.metadata.policy.rawValue == "alwaysOn")
    }

    @Test("onBoot 注册唯一 OpenRouter 供应商并暴露完整 provider 信息")
    func pluginRegistersOpenRouterProvider() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = OpenRouterProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 1)

        let info = try #require(manager.provider(id: "openrouter")?.providerInfo)
        #expect(info.id == "openrouter")
        #expect(info.displayName == "OpenRouter")
        #expect(info.description == "Multi-Provider LLM Router")
        #expect(info.defaultModel == "qwen/qwen3.5-397b-a17b")
        #expect(info.apiFormat.rawValue == "openAI")
        #expect(info.apiKeyStorageKey == "DevAssistant_ApiKey_OpenRouter")
        #expect(info.providerType.rawValue == "relay")
        #expect(info.websiteURL == URL(string: "https://openrouter.ai/"))
    }

    @Test("回归 #957：OpenRouter 属于中转站而非模型厂商直供")
    func openRouterIsClassifiedAsRelay() {
        let info = OpenRouterProvider().providerInfo

        // 模型选择器的 Cloud 视图按 providerType 分组：聚合服务必须进中转站区域。
        #expect(info.providerType == .relay)
        #expect(info.description.contains("Router"))
    }

    @Test("回归 #956：MiniMax M2.x 使用 204,800 上下文窗口")
    func minimaxM2ContextWindowMatchesFamilySpec() throws {
        let models = OpenRouterProvider().providerInfo.models
        let m25 = try #require(models.first(where: { $0.id == "minimax/minimax-m2.5" }))
        let m27 = try #require(models.first(where: { $0.id == "minimax/minimax-m2.7" }))

        // 仓库内 MiniMax 家族元数据规定 M2.x 均为 204,800；
        // AgentLoop 直接用该字段计算压缩阈值，放大窗口会让超限历史不被压缩。
        #expect(m25.contextWindowSize == 204_800)
        #expect(m25.contextWindowSize == m27.contextWindowSize)
    }

    @Test("OpenRouter 模型清单完整有序且默认模型在内")
    func openRouterModelCatalog() throws {
        let provider = OpenRouterProvider()
        let info = provider.providerInfo

        #expect(info.modelIDs == [
            "qwen/qwen3.5-397b-a17b",
            "anthropic/claude-haiku-4.5",
            "anthropic/claude-opus-4.5",
            "anthropic/claude-sonnet-4.5",
            "deepseek/deepseek-chat-v3.1",
            "google/gemma-3-27b-it",
            "google/gemini-2.5-pro-preview",
            "meta-llama/llama-3.3-70b-instruct",
            "minimax/minimax-m2.5",
            "minimax/minimax-m2.7",
            "nvidia/nemotron-3-super-120b-a12b",
            "openai/gpt-4o",
            "openai/gpt-5",
            "openai/gpt-5-mini",
            "openai/gpt-oss-20b",
            "qwen/qwen3.6-plus",
            "stepfun/step-3.7-flash",
            "z-ai/glm-4.5-air",
        ])
        #expect(info.models.count == 18)
        #expect(info.contains(model: info.defaultModel))

        let gpt4o = try #require(info.models.first(where: { $0.id == "openai/gpt-4o" }))
        #expect(gpt4o.contextWindowSize == 128_000)
        #expect(gpt4o.supportsVision == true)
    }

    @Test("OpenRouter 供应商指向 openrouter.ai 端点")
    func openRouterEndpointConfiguration() {
        let provider = OpenRouterProvider()

        #expect(provider.providerID == "openrouter")
        #expect(provider.openAIConfiguration?.baseURL == "https://openrouter.ai/api/v1/chat/completions")
    }

    @Test("onBoot 在缺少 LLM 管理器时不抛错")
    func onBootWithoutManagerDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let plugin = OpenRouterProviderPlugin()

        #expect(throws: Never.self) { try plugin.onBoot(kernel: kernel) }
    }

    @Test("onShutdown 不抛错")
    func onShutdownDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = OpenRouterProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(throws: Never.self) { try plugin.onShutdown(kernel: kernel) }
    }

    @Test("支持用户自定义模型：同 id 覆盖且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenRouterUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = OpenRouterProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "openai/gpt-5", contextWindowSize: 1_000_000))
        try provider.addUserModel(LLMModelInfo(id: "custom/router-model", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.last?.id == "custom/router-model")
        #expect(models.first { $0.id == "openai/gpt-5" }?.contextWindowSize == 1_000_000)
        #expect(models.filter { $0.id == "openai/gpt-5" }.count == 1)
        #expect(Set(models.map(\.id)).count == models.count)

        let reloaded = OpenRouterProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["custom/router-model", "openai/gpt-5"])
    }
}
