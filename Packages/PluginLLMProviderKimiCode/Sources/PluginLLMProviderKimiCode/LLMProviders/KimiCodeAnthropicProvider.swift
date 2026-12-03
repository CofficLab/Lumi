/*
import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// Kimi Code Anthropic 协议变体（迁移自旧 `KimiCodeAnthropicProvider`）。
///
/// 已停用：与 OpenAI 变体共享同一批模型与 API Key，当前仅保留 OpenAI 变体。
/// 如需恢复，取消注释并在 KimiCodeProviderPlugin 中重新注册。
/// 两个变体共用同一插件数据目录，因此自定义模型文件名必须错开。
@MainActor
public final class KimiCodeAnthropicProvider: UserModelEditableProvider {

    public init(
        apiService: VendorAPIService = VendorAPIService(),
        userModelsFileName: String = "custom-models-anthropic.json"
    ) {
        super.init(
            info: LLMProviderInfo(
                id: "kimi-code-anthropic",
                displayName: "Kimi Code (Anthropic)",
                description: "Kimi Code API via Anthropic-compatible endpoint.",
                defaultModel: "k3",
                models: [
                    LLMModelInfo(id: "k3", displayName: "Kimi K3", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "k3-256k", displayName: "Kimi K3 256K", contextWindowSize: 256_000, supportsVision: true),
                    LLMModelInfo(id: "kimi-for-coding", displayName: "Kimi K2.7 Code", contextWindowSize: 262_144, supportsVision: true),
                    LLMModelInfo(id: "kimi-for-coding-highspeed", displayName: "Kimi K2.7 Code High Speed", contextWindowSize: 262_144, supportsVision: true),
                ],
                websiteURL: URL(string: "https://www.moonshot.cn/")!,
                apiFormat: .anthropic,
                apiKeyStorageKey: "DevAssistant_ApiKey_KimiCode"
            ),
            apiService: apiService,
            userModelsFileName: userModelsFileName
        )
    }

    public override var anthropicConfiguration: AnthropicCompatibleProviderConfiguration? {
        AnthropicCompatibleProviderConfiguration(
            baseURL: "https://api.kimi.com/coding/v1/messages"
        )
    }

}
*/
