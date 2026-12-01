import Foundation
import KitLLM
import Testing
@testable import PluginLLMProviderAliyun

@MainActor
struct AliyunUserModelsStoreTests {

    @Test("用户模型可增删改并跨实例持久化")
    func crudRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aliyun-user-models-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = AliyunUserModelsStore(directory: directory)
        #expect(store.models().isEmpty)

        try store.add(LLMModelInfo(
            id: "my-model",
            displayName: "My Model",
            contextWindowSize: 128_000,
            supportsVision: true,
            supportsTools: false
        ))
        #expect(store.ids == ["my-model"])
        #expect(store.models().first?.displayName == "My Model")

        // 同 id 再次添加视为更新，不产生重复项。
        try store.add(LLMModelInfo(id: "my-model", displayName: "Renamed"))
        #expect(store.models().count == 1)
        #expect(store.models().first?.displayName == "Renamed")

        // 重新加载实例，确认落盘生效。
        let reloaded = AliyunUserModelsStore(directory: directory)
        #expect(reloaded.models().count == 1)
        #expect(reloaded.models().first?.displayName == "Renamed")

        try reloaded.remove(id: "my-model")
        #expect(reloaded.models().isEmpty)
        #expect(AliyunUserModelsStore(directory: directory).models().isEmpty)

        try reloaded.add(LLMModelInfo(id: "temp", displayName: "Temp"))
        try reloaded.reset()
        #expect(reloaded.models().isEmpty)
        #expect(AliyunUserModelsStore(directory: directory).models().isEmpty)
    }

    @Test("用户模型覆盖同 id 内置模型并追加新模型")
    func providerMergesUserModels() throws {
        let provider = AliyunProvider()
        let builtInCount = provider.providerInfo.models.count
        let store = AliyunUserModelsStore()
        let editable = AliyunProvider(apiService: VendorAPIService(), userModelsStore: store)

        try store.add(LLMModelInfo(id: "glm-4.7", displayName: "Overridden GLM"))
        try store.add(LLMModelInfo(id: "my-private-model"))

        #expect(editable.availableModels.count == builtInCount + 1)
        #expect(editable.availableModels.first { $0.id == "glm-4.7" }?.displayName == "Overridden GLM")
        #expect(editable.availableModels.contains { $0.id == "my-private-model" })
        #expect(editable.userDefinedModelIDs == ["glm-4.7", "my-private-model"])
    }

    @Test("TokenPlan 用户模型覆盖同 id 内置模型并追加新模型")
    func tokenPlanMergesUserModels() throws {
        let store = AliyunUserModelsStore()
        let provider = AliyunTokenPlanProvider(apiService: VendorAPIService(), userModelsStore: store)
        let builtInCount = provider.providerInfo.models.count

        try store.add(LLMModelInfo(id: "glm-5.2", displayName: "Overridden GLM"))
        try store.add(LLMModelInfo(id: "my-private-model"))

        #expect(provider.availableModels.count == builtInCount + 1)
        #expect(provider.availableModels.first { $0.id == "glm-5.2" }?.displayName == "Overridden GLM")
        #expect(provider.availableModels.contains { $0.id == "my-private-model" })
        #expect(provider.userDefinedModelIDs == ["glm-5.2", "my-private-model"])
    }

    /// 两个套餐共用同一插件数据目录，只能靠文件名隔离；共用一份文件时
    /// 任一边保存自定义模型都会静默覆盖另一边。
    @Test("TokenPlan 与 CodingPlan 的用户模型文件互不覆盖")
    func tokenPlanAndCodingPlanStoreFilesAreIsolated() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("aliyun-user-models-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let codingStore = AliyunUserModelsStore(directory: directory)
        let tokenStore = AliyunUserModelsStore(
            directory: directory,
            fileName: AliyunUserModelsStore.tokenPlanFileName
        )

        try codingStore.add(LLMModelInfo(id: "coding-model"))
        try tokenStore.add(LLMModelInfo(id: "token-model"))

        #expect(codingStore.ids == ["coding-model"])
        #expect(tokenStore.ids == ["token-model"])
        #expect(AliyunUserModelsStore(directory: directory).ids == ["coding-model"])
        #expect(
            AliyunUserModelsStore(
                directory: directory,
                fileName: AliyunUserModelsStore.tokenPlanFileName
            ).ids == ["token-model"]
        )
    }

    @Test("空模型 id 被拒绝")
    func rejectsEmptyModelID() {
        let store = AliyunUserModelsStore()
        var rejected = false
        do {
            try store.add(LLMModelInfo(id: "   ", displayName: "Invalid"))
        } catch {
            rejected = true
        }
        #expect(rejected)
    }
}
