import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import KitUserModels
import Testing
@testable import PluginLLMProviderXiaomi

@MainActor
struct XiaomiProviderPluginTests {

    @Test("onBoot 把 Xiaomi 供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = XiaomiProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 2)
        #expect(manager.provider(id: "xiaomi")?.providerInfo.id == "xiaomi")
        #expect(manager.provider(id: "xiaomi-api")?.providerInfo.id == "xiaomi-api")
    }

    @Test("两个供应商都支持用户自定义模型，同 id 覆盖内置且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("XiaomiUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = XiaomiProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "mimo-v2.6-pro", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "xiaomi-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.filter { $0.id == "mimo-v2.6-pro" }.count == 1)
        #expect(models.first { $0.id == "mimo-v2.6-pro" }?.contextWindowSize == 2_000_000)
        #expect(models.last?.id == "xiaomi-custom")
        #expect(Set(models.map(\.id)).count == models.count)
        // 内置清单本身不被用户模型污染
        #expect(provider.providerInfo.models.first { $0.id == "mimo-v2.6-pro" }?.contextWindowSize == 1_000_000)

        let reloaded = XiaomiProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["mimo-v2.6-pro", "xiaomi-custom"])
        #expect(reloaded.availableModels.first { $0.id == "mimo-v2.6-pro" }?.contextWindowSize == 2_000_000)
    }

    @Test("Xiaomi API 供应商的用户模型落在独立文件，不串味 TokenPlan")
    func apiProviderUsesSeparateUserModelFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("XiaomiUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let tokenPlan = XiaomiProvider()
        tokenPlan.configureUserModels(directory: directory)
        try tokenPlan.addUserModel(LLMModelInfo(id: "xiaomi-custom", contextWindowSize: 64_000))

        let api = XiaomiAPIProvider()
        api.configureUserModels(directory: directory)
        try api.addUserModel(LLMModelInfo(id: "xiaomi-api-custom", contextWindowSize: 32_000))

        #expect(tokenPlan.userDefinedModelIDs == ["xiaomi-custom"])
        #expect(api.userDefinedModelIDs == ["xiaomi-api-custom"])

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(files == [UserModelStore.defaultFileName, XiaomiAPIProvider.userModelsFileName].sorted())
    }
}
