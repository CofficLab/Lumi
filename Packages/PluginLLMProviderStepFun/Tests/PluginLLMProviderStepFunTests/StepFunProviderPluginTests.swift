import Foundation
import KernelCore
import KitLLM
import ProviderLLMManager
import Testing
@testable import PluginLLMProviderStepFun

@MainActor
struct StepFunProviderPluginTests {

    @Test("onBoot 把 Step Plan 与开放平台供应商注册进管理器")
    func pluginRegistersProviders() throws {
        let kernel = KernelCoreContainer()
        let manager = DefaultLLMProviderManagerProviding()
        try kernel.registerProvider((any LLMManaging).self, manager)

        let plugin = StepFunProviderPlugin()
        try plugin.onBoot(kernel: kernel)

        #expect(manager.providerCount == 2)
        #expect(manager.provider(id: "stepfun")?.providerInfo.id == "stepfun")
        #expect(manager.provider(id: "stepfun-platform")?.providerInfo.id == "stepfun-platform")
    }

    @Test("两个 Provider 使用各自端点并共享 API Key")
    func providerConfigurationsMatchStepFunChannels() {
        let stepPlan = StepFunProvider()
        let platform = StepFunPlatformProvider()

        #expect(stepPlan.providerInfo.defaultModel == "step-router-v1")
        #expect(stepPlan.providerInfo.modelIDs == ["step-router-v1"])
        #expect(stepPlan.openAIConfiguration?.baseURL == "https://api.stepfun.com/step_plan/v1/chat/completions")

        #expect(platform.providerInfo.defaultModel == "step-5-preview")
        #expect(platform.providerInfo.modelIDs == [
            "step-5-preview",
            "step-3.7-flash",
            "step-3.5-flash-2603",
            "step-3.5-flash",
            "stepaudio-3-chat-preview",
            "stepaudio-2.5-chat",
        ])
        #expect(platform.openAIConfiguration?.baseURL == "https://api.stepfun.com/v1/chat/completions")
        #expect(stepPlan.providerInfo.apiKeyStorageKey == platform.providerInfo.apiKeyStorageKey)
    }

    @Test("支持用户自定义模型：同 id 覆盖且跨实例持久化")
    func userModelsOverrideAndPersist() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StepFunUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let provider = StepFunPlatformProvider()
        provider.configureUserModels(directory: directory)
        try provider.addUserModel(LLMModelInfo(id: "step-5-preview", contextWindowSize: 2_000_000))
        try provider.addUserModel(LLMModelInfo(id: "step-custom", contextWindowSize: 64_000))

        let models = provider.availableModels
        #expect(models.last?.id == "step-custom")
        #expect(models.first { $0.id == "step-5-preview" }?.contextWindowSize == 2_000_000)
        #expect(models.filter { $0.id == "step-5-preview" }.count == 1)
        #expect(Set(models.map(\.id)).count == models.count)

        let reloaded = StepFunPlatformProvider()
        reloaded.configureUserModels(directory: directory)
        #expect(reloaded.userDefinedModelIDs == ["step-5-preview", "step-custom"])
    }

    @Test("两个 Provider 的用户模型落盘文件彼此隔离")
    func userModelsOfBothProvidersDoNotCollide() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("StepFunUserModels-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let stepPlan = StepFunProvider()
        stepPlan.configureUserModels(directory: directory)
        let platform = StepFunPlatformProvider(userModelsFileName: "custom-models-platform.json")
        platform.configureUserModels(directory: directory)

        try stepPlan.addUserModel(LLMModelInfo(id: "step-router-custom"))
        try platform.addUserModel(LLMModelInfo(id: "step-platform-custom"))

        #expect(stepPlan.userDefinedModelIDs == ["step-router-custom"])
        #expect(platform.userDefinedModelIDs == ["step-platform-custom"])
    }
}
