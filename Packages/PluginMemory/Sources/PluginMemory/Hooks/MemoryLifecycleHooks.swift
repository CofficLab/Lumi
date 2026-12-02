import Foundation
import KitLLM
import ProviderLifecycleHooks

/// 记忆插件的生命周期桥接（#1321）。
///
/// - `turnFinished`：把完成回合交给后台抽取调度器。
/// - `turnStarted`：异步预取相关记忆，不阻塞回合。
/// - `willSendToLLM`：注入有界常驻索引与已就绪的预取结果。
///   与 Goal / RAG 注入约定一致，内容插在最新 user 消息之前，
///   稳定历史前缀逐字节不变，供应商前缀缓存可命中到注入点之前。
@MainActor
final class MemoryLifecycleHooks {
    private let scheduler: MemoryExtractionScheduler
    private let resident: MemoryResidentContext

    init(scheduler: MemoryExtractionScheduler, resident: MemoryResidentContext) {
        self.scheduler = scheduler
        self.resident = resident
    }

    @discardableResult
    func turnFinished(_ context: TurnLifecycleContext) -> Task<Void, Never>? {
        scheduler.handleTurnFinished(context)
    }

    func turnStarted(_ context: TurnLifecycleContext) {
        let conversationID = context.conversationID
        Task { @MainActor [weak resident] in
            await resident?.prefetch(for: conversationID)
        }
    }

    func willSendToLLM(_ context: WillSendToLLMContext) async -> WillSendToLLMContext {
        let recall = resident.consumePrefetch(for: context.conversationID)

        var budget = context.injectedContentTokenBudget
        if let recall, let current = budget {
            budget = max(0, current - (recall.count / 4 + 1))
        }
        let index = await resident.indexText(for: context.conversationID, budgetTokens: budget)

        var contents: [String] = []
        if let index { contents.append(index) }
        if let recall { contents.append(recall) }
        guard !contents.isEmpty else { return context }

        var result = context
        let messages = contents.map { LLMMessage(role: .system, content: $0) }
        let anchor = result.messages.lastIndex(where: { $0.role == .user }) ?? result.messages.endIndex
        result.messages.insert(contentsOf: messages, at: anchor)
        return result
    }
}
