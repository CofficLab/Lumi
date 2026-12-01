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
