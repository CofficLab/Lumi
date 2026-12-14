import Foundation
import KitLLM
import Testing
@testable import PluginLLMProviderMLX

/// `MLXProviderBase` 里不依赖运行时的部分。
///
/// 生成路径本身要真的加载模型，这里只锁两件不碰运行时就能判定的事：
/// 非流式收敛不能丢用量字段（否则本地模型的统计与截断判断与云端不一致），
/// 以及未注册模型必须在进入运行时之前就被拒绝（否则会拿空容器去推理）。
@Suite("MLX 供应商基类")
@MainActor
struct MLXProviderBaseTests {

    private func makeProvider() -> MLXProviderBase {
        MLXProviderBase(providerID: "mlx-qwen", displayName: "Qwen")
    }

    @Test("非流式收敛保留正文、模型与工具调用")
    func nonStreamingResponseKeepsContentAndToolCalls() {
        let toolCall = LLMToolCall(id: "call-1", name: "search", arguments: #"{"q":"lumi"}"#)
        let streamed = LLMResponse(
            content: "答案",
            model: "mlx-community/Qwen3-1.7B-4bit",
            toolCalls: [toolCall],
            reasoningContent: "先查资料"
        )

        let collapsed = MLXProviderBase.nonStreamingResponse(from: streamed)

        #expect(collapsed.content == "答案")
        #expect(collapsed.model == streamed.model)
        #expect(collapsed.toolCalls == [toolCall])
        #expect(collapsed.reasoningContent == "先查资料")
    }

    @Test("非流式收敛保留 token 用量与停止原因")
    func nonStreamingResponseKeepsUsageAndStopReason() {
        let streamed = LLMResponse(
            content: "答案",
            model: "mlx-community/Qwen3-1.7B-4bit",
            inputTokenCount: 128,
            outputTokenCount: 64,
            cachedInputTokenCount: 32,
            stopReason: "length"
        )

        let collapsed = MLXProviderBase.nonStreamingResponse(from: streamed)

        #expect(collapsed.inputTokenCount == 128)
        #expect(collapsed.outputTokenCount == 64)
        #expect(collapsed.cachedInputTokenCount == 32)
        #expect(collapsed.stopReason == "length")
    }

    @Test("未注册模型在进入运行时之前被拒绝")
    func unknownModelIsRejectedBeforeRuntime() async {
        let provider = makeProvider()
        let request = LLMRequest(
            messages: [LLMMessage(role: .user, content: "你好")],
            model: "mlx-community/Not-A-Registered-Model"
        )

        await #expect(throws: MLXProviderError.self) {
            _ = try await provider.streamComplete(request) { _ in }
        }
    }

    @Test("供应商元数据标记为本地且默认模型在模型池中")
    func providerInfoIsLocalWithContainedDefaultModel() {
        let provider = makeProvider()

        #expect(provider.providerInfo.isLocal)
        #expect(provider.providerID == "mlx-qwen")
        #expect(!provider.providerInfo.models.isEmpty)
        #expect(provider.providerInfo.contains(model: provider.providerInfo.defaultModel))
    }

    @Test("同一供应商的模型 id 不重复")
    func modelIDsAreUnique() {
        let provider = makeProvider()
        let ids = provider.providerInfo.models.map(\.id)

        #expect(Set(ids).count == ids.count)
    }
}
