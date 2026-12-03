import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// 阿里云 CodingPlan 供应商（Anthropic 兼容协议，迁移自旧 LLMProviderAliyunPlugin）。
@MainActor
public final class AliyunProvider: UserModelEditableProvider {

    public init(apiService: VendorAPIService = VendorAPIService()) {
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
                LLMModelInfo(id: "qwen3.5-plus", contextWindowSize: 1_000_000, supportsVision: true),
                LLMModelInfo(id: "qwen3-max-2026-01-23", contextWindowSize: 262_144, supportsVision: false),
                LLMModelInfo(id: "qwen3-coder-next", contextWindowSize: 1_000_000, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "qwen3-coder-plus", contextWindowSize: 1_000_000, supportsVision: false, supportsTools: false),
                LLMModelInfo(id: "kimi-k2.5", contextWindowSize: 262_144, supportsVision: true),
                LLMModelInfo(id: "glm-5", contextWindowSize: 202_752, supportsVision: false),
                LLMModelInfo(id: "glm-4.7", contextWindowSize: 200_000, supportsVision: false),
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
}
