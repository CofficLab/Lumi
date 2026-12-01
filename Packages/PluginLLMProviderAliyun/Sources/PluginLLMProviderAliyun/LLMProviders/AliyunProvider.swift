import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager
import ProviderStorage

/// 阿里云 CodingPlan 供应商（Anthropic 兼容协议，迁移自旧 LLMProviderAliyunPlugin）。
@MainActor
public final class AliyunProvider: VendorLLMProvider, UserModelListProviding {

    private let userModelsStore: AliyunUserModelsStore

    public init(apiService: VendorAPIService = VendorAPIService()) {
        self.userModelsStore = AliyunUserModelsStore()
        super.init(
            info: AliyunProvider.makeInfo(),
            apiService: apiService
        )
    }

    /// 供装配插件注入已绑定存储目录的 store。
    init(apiService: VendorAPIService, userModelsStore: AliyunUserModelsStore) {
        self.userModelsStore = userModelsStore
        super.init(
            info: AliyunProvider.makeInfo(),
            apiService: apiService
        )
    }

    private static func makeInfo() -> LLMProviderInfo {
        LLMProviderInfo(
            id: "aliyun",
            displayName: "阿里云 CodingPlan",
            description: "阿里云 DashScope Coding Plan",
            defaultModel: "qwen3.7-plus",
            models: [
                LLMModelInfo(id: "qwen3.7-plus", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.6-plus", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.5-plus", contextWindowSize: 131_072, supportsVision: true),
                LLMModelInfo(id: "qwen3-max-2026-01-23", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "qwen3-coder-next", contextWindowSize: 1_000_000, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "qwen3-coder-plus", contextWindowSize: 1_000_000, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "kimi-k2.5", contextWindowSize: 262_144, supportsVision: true),
                LLMModelInfo(id: "glm-5", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "glm-4.7", contextWindowSize: 128_000, supportsVision: false),
                LLMModelInfo(id: "MiniMax-M2.5", contextWindowSize: 204_800, supportsVision: false),
            ],
            websiteURL: URL(string: "https://www.aliyun.com/product/bailian")!,
            apiFormat: .anthropic,
            // 沿用历史槽位以保留已配置的 Key。Token Plan 使用自己的
            // `DevAssistant_ApiKey_AliyunTokenPlan`，两者不再共用。
            apiKeyStorageKey: "DevAssistant_ApiKey_Aliyun"
        )
    }

    public override var anthropicConfiguration: AnthropicCompatibleProviderConfiguration? {
        AnthropicCompatibleProviderConfiguration(
            baseURL: "https://coding.dashscope.aliyuncs.com/apps/anthropic/v1/messages",
            enablesPromptCaching: true
        )
    }

    // MARK: - Dynamic model pool

    /// 用户自定义模型优先级最高：同 id 覆盖内置模型，其余追加在后。
    public override var availableModels: [LLMModelInfo] {
        let custom = userModelsStore.models()
        guard !custom.isEmpty else { return providerInfo.models }
        let customIDs = Set(custom.map(\.id))
        return providerInfo.models.filter { !customIDs.contains($0.id) } + custom
    }

    // MARK: - UserModelListProviding

    public var userDefinedModelIDs: Set<String> { userModelsStore.ids }

    public var userDefinedModels: [LLMModelInfo] { userModelsStore.models() }

    public func addUserModel(_ model: LLMModelInfo) throws {
        try userModelsStore.add(model)
    }

    public func removeUserModel(id: String) throws {
        try userModelsStore.remove(id: id)
    }

    public func resetUserModels() throws {
        try userModelsStore.reset()
    }

    /// 由装配插件在 `onBoot` 中注入内核存储能力。
    func configureUserModels(storage: (any StorageProviding)?) {
        userModelsStore.configure(storage: storage)
    }
}
