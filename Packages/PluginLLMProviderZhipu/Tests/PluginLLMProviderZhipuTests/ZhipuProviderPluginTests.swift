import Foundation
import KernelCore
import ProviderLLMManager
import KitLLM
import KitUserModels
import Testing
@testable import PluginLLMProviderZhipu

@MainActor
struct ZhipuProviderPluginTests {

    @Test("onBoot 把 Zhipu 供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMManager()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = ZhipuProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 2)
        #expect(manager.provider(id: "zhipu-api")?.providerInfo.id == "zhipu-api")
        #expect(manager.provider(id: "zhipu")?.providerInfo.id == "zhipu")
    }

    @Test("两个供应商都支持用户自定义模型，同 id 覆盖内置且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZhipuUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = ZhipuProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "glm-4.7", contextWindowSize: 512_000))
        try provider.addUserModel(LLMModelInfo(id: "zhipu-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.filter { $0.id == "glm-4.7" }.count == 1)
        #expect(models.first { $0.id == "glm-4.7" }?.contextWindowSize == 512_000)
        #expect(models.last?.id == "zhipu-custom")
        #expect(Set(models.map(\.id)).count == models.count)
        // 内置清单本身不被用户模型污染
        #expect(provider.providerInfo.models.first { $0.id == "glm-4.7" }?.contextWindowSize == 200_000)

        let reloaded = ZhipuProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["glm-4.7", "zhipu-custom"])
        #expect(reloaded.availableModels.first { $0.id == "glm-4.7" }?.contextWindowSize == 512_000)
    }

    @Test("Coding Plan 的用户模型落在独立文件，不串味智谱 API")
    func codingPlanUsesSeparateUserModelFile() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ZhipuUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let api = ZhipuProvider()
        api.configureUserModels(directory: directory)
        try api.addUserModel(LLMModelInfo(id: "zhipu-custom", contextWindowSize: 64_000))

        let codingPlan = ZhipuCodingPlanProvider()
        codingPlan.configureUserModels(directory: directory)
        try codingPlan.addUserModel(LLMModelInfo(id: "zhipu-plan-custom", contextWindowSize: 32_000))

        #expect(api.userDefinedModelIDs == ["zhipu-custom"])
        #expect(codingPlan.userDefinedModelIDs == ["zhipu-plan-custom"])

        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(files == [UserModelStore.defaultFileName, ZhipuCodingPlanProvider.userModelsFileName].sorted())
    }
}
