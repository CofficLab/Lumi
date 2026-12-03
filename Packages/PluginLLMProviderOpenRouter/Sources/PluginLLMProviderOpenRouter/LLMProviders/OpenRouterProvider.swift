import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// OpenRouter 供应商（迁移自旧 LLMProviderOpenRouterPlugin）。
@MainActor
public final class OpenRouterProvider: UserModelEditableProvider {

    public init(apiService: VendorAPIService = VendorAPIService()) {
        super.init(
            info: LLMProviderInfo(
                id: "openrouter",
                displayName: "OpenRouter",
                description: "Multi-Provider LLM Router",
                defaultModel: "qwen/qwen3.5-397b-a17b",
                models: [
                    LLMModelInfo(id: "qwen/qwen3.5-397b-a17b", contextWindowSize: 262_144, supportsVision: false),
                    LLMModelInfo(id: "anthropic/claude-haiku-4.5", contextWindowSize: 200_000, supportsVision: true),
                    LLMModelInfo(id: "anthropic/claude-opus-4.5", contextWindowSize: 200_000, supportsVision: true),
                    LLMModelInfo(id: "anthropic/claude-sonnet-4.5", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "deepseek/deepseek-chat-v3.1", contextWindowSize: 163_840, supportsVision: false),
                    LLMModelInfo(id: "google/gemma-3-27b-it", contextWindowSize: 131_072, supportsVision: true),
                    LLMModelInfo(id: "google/gemini-2.5-pro-preview", contextWindowSize: 1_048_576, supportsVision: true),
                    LLMModelInfo(id: "meta-llama/llama-3.3-70b-instruct", contextWindowSize: 131_072, supportsVision: false),
                    LLMModelInfo(id: "minimax/minimax-m2.5", contextWindowSize: 204_800, supportsVision: false),
                    LLMModelInfo(id: "minimax/minimax-m2.7", contextWindowSize: 204_800, supportsVision: false),
                    LLMModelInfo(id: "nvidia/nemotron-3-super-120b-a12b", contextWindowSize: 262_144, supportsVision: false),
                    LLMModelInfo(id: "openai/gpt-4o", contextWindowSize: 128_000, supportsVision: true),
                    LLMModelInfo(id: "openai/gpt-5", contextWindowSize: 400_000, supportsVision: true),
                    LLMModelInfo(id: "openai/gpt-5-mini", contextWindowSize: 400_000, supportsVision: true),
                    LLMModelInfo(id: "openai/gpt-oss-20b", contextWindowSize: 131_072, supportsVision: false),
                    LLMModelInfo(id: "qwen/qwen3.6-plus", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "stepfun/step-3.7-flash", contextWindowSize: 256_000, supportsVision: true),
                    LLMModelInfo(id: "z-ai/glm-4.5-air", contextWindowSize: 131_072, supportsVision: true),
                ],
                websiteURL: URL(string: "https://openrouter.ai/")!,
                providerType: .relay,
                apiFormat: .openAI,
                apiKeyStorageKey: "DevAssistant_ApiKey_OpenRouter"
            ),
            apiService: apiService
        )
    }

    public override var openAIConfiguration: OpenAICompatibleProviderConfiguration? {
        OpenAICompatibleProviderConfiguration(
            baseURL: "https://openrouter.ai/api/v1/chat/completions"
        )
    }

}
