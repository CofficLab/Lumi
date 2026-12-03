import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// 阿里云 TokenPlan 供应商（Anthropic 兼容协议，迁移自旧
/// `AliyunTokenPlanProvider`）。
@MainActor
public final class AliyunTokenPlanProvider: UserModelEditableProvider {

    /// 与 CodingPlan 共用同一插件目录，靠文件名隔离各自的用户模型。
    nonisolated static let userModelsFileName = "custom-models-tokenplan.json"

    public init(apiService: VendorAPIService = VendorAPIService()) {
        super.init(
            info: Self.makeInfo(),
            apiService: apiService,
            userModelsFileName: Self.userModelsFileName
        )
    }

    private static func makeInfo() -> LLMProviderInfo {
        LLMProviderInfo(
            id: "aliyun-tokenplan",
            displayName: "阿里云 TokenPlan",
            description: "阿里云 DashScope Token Plan (Anthropic-compatible)",
            defaultModel: "auto",
            models: [
                LLMModelInfo(id: "auto", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "qwen4-max", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.8-max", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.8-flash", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.7-plus", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3.7-max", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "qwen3.6-flash", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen-image-3.0-pro", contextWindowSize: 32_768, supportsVision: true, supportsTools: false),
                LLMModelInfo(id: "wan2.7-image", contextWindowSize: 32_768, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "wan2.7-image-pro", contextWindowSize: 32_768, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "decision-model-preview", contextWindowSize: 65_536, supportsVision: false),
                LLMModelInfo(id: "deepseek-v4.1-flash-1017", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "deepseek-v4.1-flash", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "deepseek-v4-pro-0813", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "deepseek-v4-pro", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "deepseek-v4-flash-0731", contextWindowSize: 1_000_000, supportsVision: false),
                LLMModelInfo(id: "glm-5.3", contextWindowSize: 1_048_576, supportsVision: false),
                LLMModelInfo(id: "glm-5.2", contextWindowSize: 1_048_576, supportsVision: false),
            ],
            websiteURL: URL(string: "https://www.aliyun.com/product/bailian")!,
            apiFormat: .anthropic,
            // Token Plan 与 Coding Plan 是两套独立的计费套餐，各自的 Key
            // 不能共用同一个 Keychain 槽位：`apiKeyStorageKey` 只按
            // service + account 寻址，与 provider id 无关，共用时在任一
            // 边保存 Key 都会覆盖另一边。
            apiKeyStorageKey: "DevAssistant_ApiKey_AliyunTokenPlan"
        )
    }

    public override var anthropicConfiguration: AnthropicCompatibleProviderConfiguration? {
        AnthropicCompatibleProviderConfiguration(
            baseURL: "https://token-plan.cn-beijing.maas.aliyuncs.com/apps/anthropic/v1/messages",
            enablesPromptCaching: true
        )
    }
}
