import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import Testing
@testable import PluginLLMProviderKimiCode

@MainActor
struct KimiCodeProviderPluginTests {

    @Test("onBoot 把 KimiCode 供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = KimiCodeProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 1)
        #expect(manager.provider(id: "kimi-code-openai")?.providerInfo.id == "kimi-code-openai")
    }

    @Test("支持用户自定义模型：同 id 覆盖且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("KimiCodeUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = KimiCodeProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "k3", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "k3-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.last?.id == "k3-custom")
        #expect(models.first { $0.id == "k3" }?.contextWindowSize == 2_000_000)
        #expect(models.filter { $0.id == "k3" }.count == 1)
        #expect(models.count == provider.providerInfo.models.count + 1)

        let reloaded = KimiCodeProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["k3", "k3-custom"])
        #expect(reloaded.availableModels.contains { $0.id == "k3-custom" })
    }
}
