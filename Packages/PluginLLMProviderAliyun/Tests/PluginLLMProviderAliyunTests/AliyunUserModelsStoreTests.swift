import Foundation
import KitLLM
import KitUserModels
import Testing
@testable import PluginLLMProviderAliyun

@MainActor
struct AliyunUserModelsStoreTests {

    private func makeTempDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aliyun-user-models-\(UUID().uuidString)", isDirectory: true)
        return directory
    }

    @Test("用户模型可增删改并跨实例持久化")
    func crudRoundTrip() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = AliyunProvider()
        provider.configureUserModels(directory: directory)
        #expect(provider.userDefinedModels.isEmpty)

        try provider.addUserModel(LLMModelInfo(
            id: "my-model",
            displayName: "My Model",
            contextWindowSize: 128_000,
            supportsVision: true,
            supportsTools: false
        ))
        #expect(provider.userDefinedModelIDs == ["my-model"])
        #expect(provider.userDefinedModels.first?.displayName == "My Model")

        // 同 id 再次添加视为更新，不产生重复项。
        try provider.addUserModel(LLMModelInfo(id: "my-model", displayName: "Renamed"))
        #expect(provider.userDefinedModels.count == 1)
        #expect(provider.userDefinedModels.first?.displayName == "Renamed")

        // 重新加载实例，确认落盘生效。
        let reloaded = AliyunProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModels.count == 1)
        #expect(reloaded.userDefinedModels.first?.displayName == "Renamed")

        try reloaded.removeUserModel(id: "my-model")
        #expect(reloaded.userDefinedModels.isEmpty)

        try reloaded.addUserModel(LLMModelInfo(id: "temp", displayName: "Temp"))
        try reloaded.resetUserModels()
        #expect(reloaded.userDefinedModels.isEmpty)
    }

    @Test("用户模型覆盖同 id 内置模型并追加新模型")
    func providerMergesUserModels() throws {
        let provider = AliyunProvider()
        let builtInCount = provider.providerInfo.models.count

        try provider.addUserModel(LLMModelInfo(id: "glm-4.7", displayName: "Overridden GLM"))
        try provider.addUserModel(LLMModelInfo(id: "my-private-model"))

        #expect(provider.availableModels.count == builtInCount + 1)
        #expect(provider.availableModels.first { $0.id == "glm-4.7" }?.displayName == "Overridden GLM")
        #expect(provider.availableModels.contains { $0.id == "my-private-model" })
        #expect(provider.userDefinedModelIDs == ["glm-4.7", "my-private-model"])
    }

    @Test("TokenPlan 用户模型覆盖同 id 内置模型并追加新模型")
    func tokenPlanMergesUserModels() throws {
        let provider = AliyunTokenPlanProvider()
        let builtInCount = provider.providerInfo.models.count

        try provider.addUserModel(LLMModelInfo(id: "glm-5.2", displayName: "Overridden GLM"))
        try provider.addUserModel(LLMModelInfo(id: "my-private-model"))

        #expect(provider.availableModels.count == builtInCount + 1)
        #expect(provider.availableModels.first { $0.id == "glm-5.2" }?.displayName == "Overridden GLM")
        #expect(provider.availableModels.contains { $0.id == "my-private-model" })
        #expect(provider.userDefinedModelIDs == ["glm-5.2", "my-private-model"])
    }

    /// 两个套餐共用同一插件数据目录，只能靠文件名隔离；共用一份文件时
    /// 任一边保存自定义模型都会静默覆盖另一边。
    @Test("TokenPlan 与 CodingPlan 的用户模型文件互不覆盖")
    func tokenPlanAndCodingPlanStoreFilesAreIsolated() throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let codingPlan = AliyunProvider()
        codingPlan.configureUserModels(directory: directory)
        let tokenPlan = AliyunTokenPlanProvider()
        tokenPlan.configureUserModels(directory: directory)

        try codingPlan.addUserModel(LLMModelInfo(id: "coding-model"))
        try tokenPlan.addUserModel(LLMModelInfo(id: "token-model"))

        #expect(codingPlan.userDefinedModelIDs == ["coding-model"])
        #expect(tokenPlan.userDefinedModelIDs == ["token-model"])

        let reloadedCoding = AliyunProvider()
        reloadedCoding.configureUserModels(directory: directory)
        let reloadedToken = AliyunTokenPlanProvider()
        reloadedToken.configureUserModels(directory: directory)
        #expect(reloadedCoding.userDefinedModelIDs == ["coding-model"])
        #expect(reloadedToken.userDefinedModelIDs == ["token-model"])
    }

    @Test("空模型 id 被拒绝")
    func rejectsEmptyModelID() {
        let provider = AliyunProvider()
        var rejected = false
        do {
            try provider.addUserModel(LLMModelInfo(id: "   ", displayName: "Invalid"))
        } catch {
            rejected = true
        }
        #expect(rejected)
    }
}
