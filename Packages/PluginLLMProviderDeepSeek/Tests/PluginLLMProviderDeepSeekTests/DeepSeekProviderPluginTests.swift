import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import Testing
@testable import PluginLLMProviderDeepSeek

@MainActor
struct DeepSeekProviderPluginTests {

    @Test("onBoot 把 DeepSeek 供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = DeepSeekProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        // `DeepSeekAnthropicProvider` 目前被注释掉（生产代码），只注册 1 个供应商。
        #expect(manager.providerCount == 1)
        #expect(manager.provider(id: "deepseek")?.providerInfo.id == "deepseek")
    }

    @Test("V4.1 Flash 声明视觉能力")
    func flashModelSupportsVision() throws {
        let provider = DeepSeekProvider()
        let model = provider.providerInfo.models.first { $0.id == "deepseek-flash" }

        #expect(model?.supportsVision == true)
    }

    @Test("支持用户自定义模型：同 id 覆盖且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeepSeekUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = DeepSeekProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "deepseek-flash", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "deepseek-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.last?.id == "deepseek-custom")
        #expect(models.first { $0.id == "deepseek-flash" }?.contextWindowSize == 2_000_000)
        #expect(models.filter { $0.id == "deepseek-flash" }.count == 1)
        #expect(Set(models.map(\.id)).count == models.count)

        let reloaded = DeepSeekProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["deepseek-custom", "deepseek-flash"])
    }
}
