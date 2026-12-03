import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import KitUserModels
import Testing
@testable import PluginLLMProviderXybbz

@MainActor
struct XybbzProviderPluginTests {

    @Test("插件身份与元数据稳定")
    func pluginIdentityAndMetadata() {
        let plugin = XybbzProviderPlugin()

        #expect(plugin.id == "com.coffic.lumi.plugin.llm-provider.xybbz")
        #expect(plugin.order == 1000)

        #expect(plugin.metadata.id == "com.coffic.lumi.plugin.llm-provider.xybbz")
        #expect(plugin.metadata.name == "Xybbz 供应商")
        #expect(plugin.metadata.description == "注册 XybbzProvider 到 LLM 管理器。")
        #expect(plugin.metadata.category.rawValue == "llm")
        #expect(plugin.metadata.stage.rawValue == "stable")
        #expect(plugin.metadata.policy.rawValue == "alwaysOn")
    }

    @Test("onBoot 注册唯一 Xybbz 供应商并暴露完整 provider 信息")
    func pluginRegistersXybbzProvider() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = XybbzProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 1)

        let info = try #require(manager.provider(id: "xybbz")?.providerInfo)
        #expect(info.id == "xybbz")
        #expect(info.displayName == "Xybbz")
        #expect(info.description == "AI API Gateway by xybbz")
        #expect(info.defaultModel == "gpt-5.5")
        #expect(info.apiFormat.rawValue == "openAI")
        #expect(info.apiKeyStorageKey == "DevAssistant_ApiKey_Xybbz")
        #expect(info.providerType.rawValue == "relay")
        #expect(info.websiteURL == URL(string: "https://xybbz.xyz"))
    }

    @Test("Xybbz 模型清单完整有序且默认模型在内")
    func xybbzModelCatalog() throws {
        let provider = XybbzProvider()
        let info = provider.providerInfo

        #expect(info.modelIDs == ["gpt-5.5", "gpt-5.4"])
        #expect(info.models.count == 2)
        #expect(info.contains(model: info.defaultModel))

        for model in info.models {
            #expect(model.contextWindowSize == 1_000_000)
            #expect(model.supportsVision == true)
        }
    }

    @Test("Xybbz 供应商指向 sub2api.xybbz.xyz 端点")
    func xybbzEndpointConfiguration() {
        let provider = XybbzProvider()

        #expect(provider.providerID == "xybbz")
        #expect(provider.openAIConfiguration?.baseURL == "https://sub2api.xybbz.xyz/v1/chat/completions")
    }

    @Test("onBoot 在缺少 LLM 管理器时不抛错")
    func onBootWithoutManagerDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let plugin = XybbzProviderPlugin()

        #expect(throws: Never.self) { try plugin.onBoot(kernel: kernel) }
    }

    @Test("onShutdown 不抛错")
    func onShutdownDoesNotThrow() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = XybbzProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(throws: Never.self) { try plugin.onShutdown(kernel: kernel) }
    }

    @Test("支持用户自定义模型：同 id 覆盖内置且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("XybbzUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = XybbzProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "gpt-5.5", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "xybbz-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.filter { $0.id == "gpt-5.5" }.count == 1)
        #expect(models.first { $0.id == "gpt-5.5" }?.contextWindowSize == 2_000_000)
        #expect(models.last?.id == "xybbz-custom")
        #expect(Set(models.map(\.id)).count == models.count)
        // 内置清单本身不被用户模型污染
        #expect(provider.providerInfo.models.first { $0.id == "gpt-5.5" }?.contextWindowSize == 1_000_000)

        let reloaded = XybbzProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["gpt-5.5", "xybbz-custom"])
        #expect(reloaded.availableModels.first { $0.id == "gpt-5.5" }?.contextWindowSize == 2_000_000)
    }
}
