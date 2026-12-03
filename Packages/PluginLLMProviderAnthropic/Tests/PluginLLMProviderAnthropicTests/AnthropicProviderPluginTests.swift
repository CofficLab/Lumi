import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import Testing
@testable import PluginLLMProviderAnthropic

@MainActor
struct AnthropicProviderPluginTests {

    @Test("插件身份与元数据稳定")
    func pluginIdentityAndMetadata() {
        let plugin = AnthropicProviderPlugin()

        #expect(plugin.id == "com.coffic.lumi.plugin.llm-provider.anthropic")
        #expect(plugin.order == 100)

        #expect(plugin.metadata.id == "com.coffic.lumi.plugin.llm-provider.anthropic")
        #expect(plugin.metadata.name == "Anthropic 供应商")
        #expect(plugin.metadata.category.rawValue == "llm")
        #expect(plugin.metadata.stage.rawValue == "stable")
        #expect(plugin.metadata.policy.rawValue == "alwaysOn")
    }

    @Test("onBoot 注册唯一 Anthropic 供应商并暴露完整 provider 信息")
    func pluginRegistersAnthropicProvider() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = AnthropicProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 1)

        let info = try #require(manager.provider(id: "anthropic")?.providerInfo)
        #expect(info.id == "anthropic")
        #expect(info.displayName == "Anthropic")
        #expect(info.description == "Claude AI by Anthropic")
        #expect(info.defaultModel == "claude-sonnet-4-6")
        #expect(info.apiFormat.rawValue == "anthropic")
        #expect(info.apiKeyStorageKey == "DevAssistant_ApiKey_Anthropic")
        #expect(info.providerType.rawValue == "cloudService")
        #expect(info.websiteURL == URL(string: "https://www.anthropic.com/"))
    }

    @Test("Anthropic 模型清单完整有序且默认模型在内")
    func anthropicModelCatalog() throws {
        let provider = AnthropicProvider()
        let info = provider.providerInfo

        #expect(info.modelIDs == [
            "claude-opus-4-6",
            "claude-sonnet-4-6",
            "claude-opus-4-5-20251101",
            "claude-sonnet-4-5-20250929",
            "claude-haiku-4-5-20251001",
        ])
        #expect(info.models.count == 5)
        #expect(info.contains(model: info.defaultModel))

        // 4.6 系列为 1M 上下文，4.5 系列为 200k；全系支持视觉
        for model in info.models {
            let expected = model.id.hasSuffix("-4-6") ? 1_000_000 : 200_000
            #expect(model.contextWindowSize == expected)
            #expect(model.supportsVision == true)
        }
    }

    @Test("Anthropic 供应商指向官方 Messages 端点")
    func anthropicEndpointConfiguration() {
        let provider = AnthropicProvider()

        #expect(provider.providerID == "anthropic")
        #expect(provider.anthropicConfiguration?.baseURL == "https://api.anthropic.com/v1/messages")
    }

    @Test("官方供应商开启 prompt caching（回归 #1319）")
    func officialProviderEnablesPromptCaching() {
        let provider = AnthropicProvider()

        #expect(provider.anthropicConfiguration?.enablesPromptCaching == true)
    }

    @Test("onBoot 在缺少 LLM 管理器时不抛错")
    func onBootWithoutManagerDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let plugin = AnthropicProviderPlugin()

        #expect(throws: Never.self) { try plugin.onBoot(kernel: kernel) }
    }

    @Test("onShutdown 不抛错")
    func onShutdownDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = AnthropicProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(throws: Never.self) { try plugin.onShutdown(kernel: kernel) }
    }

    @Test("支持用户自定义模型：同 id 覆盖且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnthropicUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = AnthropicProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "claude-sonnet-4-6", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "claude-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.last?.id == "claude-custom")
        #expect(models.first { $0.id == "claude-sonnet-4-6" }?.contextWindowSize == 2_000_000)
        #expect(models.filter { $0.id == "claude-sonnet-4-6" }.count == 1)

        let reloaded = AnthropicProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["claude-custom", "claude-sonnet-4-6"])
    }
}
