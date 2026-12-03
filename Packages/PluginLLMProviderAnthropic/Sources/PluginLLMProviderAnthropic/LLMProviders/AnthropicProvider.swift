import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// Anthropic 供应商（迁移自旧 LLMProviderAnthropicPlugin）。
@MainActor
public final class AnthropicProvider: UserModelEditableProvider {

    public init(apiService: VendorAPIService = VendorAPIService()) {
        super.init(
            info: LLMProviderInfo(
                id: "anthropic",
                displayName: "Anthropic",
                description: "Claude AI by Anthropic",
                defaultModel: "claude-sonnet-4-6",
                models: [
                    LLMModelInfo(id: "claude-opus-4-6", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "claude-sonnet-4-6", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "claude-opus-4-5-20251101", contextWindowSize: 200_000, supportsVision: true),
                    LLMModelInfo(id: "claude-sonnet-4-5-20250929", contextWindowSize: 200_000, supportsVision: true),
                    LLMModelInfo(id: "claude-haiku-4-5-20251001", contextWindowSize: 200_000, supportsVision: true),
                ],
                websiteURL: URL(string: "https://www.anthropic.com/")!,
                apiFormat: .anthropic,
                apiKeyStorageKey: "DevAssistant_ApiKey_Anthropic",
                recommendedUtilityModel: "claude-haiku-4-5-20251001"
            ),
            apiService: apiService
        )
    }


    public override var anthropicConfiguration: AnthropicCompatibleProviderConfiguration? {
        AnthropicCompatibleProviderConfiguration(
            baseURL: "https://api.anthropic.com/v1/messages",
            enablesPromptCaching: true
        )
    }
}
