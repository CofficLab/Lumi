import KitLLM
import KitUserModels
import Foundation
import ProviderLLMManager

/// Xiaomi API 供应商（独立端点，迁移自旧 `XiaomiAPIProvider`）。
@MainActor
public final class XiaomiAPIProvider: UserModelEditableProvider {

    /// 与 TokenPlan 供应商同处一个插件数据目录，用户模型必须落在独立文件里。
    public static let userModelsFileName = "custom-models-api.json"

    public init(
        apiService: VendorAPIService = VendorAPIService(),
        userModelsFileName: String = XiaomiAPIProvider.userModelsFileName
    ) {
        super.init(
            info: LLMProviderInfo(
                id: "xiaomi-api",
                displayName: "Xiaomi API",
                description: "Xiaomi API AI Models",
                defaultModel: "mimo-v2.6-pro",
                models: [
                    LLMModelInfo(id: "mimo-v2.6-pro", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "mimo-v2.6-flash", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "mimo-v2.5-pro", contextWindowSize: 1_000_000, supportsVision: true),
                    LLMModelInfo(id: "mimo-v2.5", contextWindowSize: 1_000_000, supportsVision: false),
                    LLMModelInfo(id: "mimo-v2.5-tts", contextWindowSize: 131_072, supportsVision: false, supportsTools: false),
                    LLMModelInfo(id: "mimo-v2.5-tts-voiceclone", contextWindowSize: 131_072, supportsVision: false, supportsTools: false),
                    LLMModelInfo(id: "mimo-v2.5-tts-voicedesign", contextWindowSize: 131_072, supportsVision: false, supportsTools: false),
                ],
                websiteURL: URL(string: "https://www.mi.com")!,
                apiFormat: .openAI,
                apiKeyStorageKey: "DevAssistant_ApiKey_XiaomiAPI"
            ),
            apiService: apiService,
            userModelsFileName: userModelsFileName
        )
    }

    public override var openAIConfiguration: OpenAICompatibleProviderConfiguration? {
        OpenAICompatibleProviderConfiguration(
            baseURL: "https://api.xiaomimimo.com/v1/chat/completions"
        )
    }

}
