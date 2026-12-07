import KitAgentTool
import Foundation
import KitLLM
import os
import ProviderAgentLoop
import ProviderConversation
import ProviderLifecycleHooks
import ProviderLLMContext
import ProviderLLMManager
import ProviderMessage
import ProviderMessageStreaming
import ProviderToolManager
import LumiLoggingKit

/// 惰性解析当前生效的上下文 Provider。
///
/// 真实实现（带压缩的 `LLMContextProvider`）可能在 AgentLoop 之后才替换内核
/// 注册表里的降级实现；若在启动时快照 Provider，AgentLoop 会永久持有降级实现，
/// 让每一轮都绕过上下文压缩（#883）。
public typealias LLMContextProviderResolver = @MainActor () -> (any LLMContextProviding)?

/// Agent 回合执行器门面。
///
/// 内部使用有限状态机（`TurnRuntime` + `TurnReducer`）管理回合生命周期，
/// 替代原先散落在 8 个字典/集合中的状态 + while 循环控制流。
@MainActor
public final class AgentLoopManager: AgentLoopProviding, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "plugin.agent-loop")
    public nonisolated static let emoji = "🔄"
    public static let verbose = false
    public static let printMessages = false

    // MARK: - Dependencies

    let messages: any MessageManaging
    let llmManager: any LLMManaging
    let toolManager: any ToolManagerProviding
    let streaming: any MessageStreamingProviding
    let conversations: any ConversationManaging
    /// 启动阶段解析到的上下文 Provider（降级兜底）。
    let fallbackContextProvider: any LLMContextProviding
    /// 惰性解析器：每次请求时返回内核当前注册的上下文 Provider。
    private let contextProviderResolver: LLMContextProviderResolver?
    var lifecycleHooks: (any LifecycleHooksProviding)?

    /// 是否允许在模型响应尚未结束时就投机执行只读工具。
    ///
    /// 默认开启；关闭后行为与旧实现逐字节一致。
    public var speculativeToolExecutionEnabled: Bool

    static let speculationDefaultsKey = "agentLoop.speculativeToolExecutionEnabled"

    /// 当前生效的上下文 Provider。
    ///
    /// 优先使用惰性解析结果，这样即使真实实现晚于 AgentLoop 启动才注册，
    /// 请求也会走到带压缩的实现上；解析失败时才回退到启动阶段的快照。
    var contextProvider: any LLMContextProviding {
        contextProviderResolver?() ?? fallbackContextProvider
    }

    // MARK: - FSM State (single source of truth)

    /// 每会话的回合运行时上下文。替代原先 8 个散落的字典/集合。
    var runtimes: [UUID: TurnRuntime] = [:]
    var resumingConversations: Set<UUID> = []
    struct CompletionWaiter {
        let turnID: UUID
        let continuation: CheckedContinuation<AgentLoopOutcome, Never>
    }

    var completionWaiters: [UUID: [CompletionWaiter]] = [:]
    private var agentLoopObservers: [UUID: (AgentLoopEvent) -> Void] = [:]

    /// 自动回复被抑制的会话（外部控制器托管回合，如 ACP）。
    private var autoReplySuppressed: Set<UUID> = []

    // MARK: - Init

    init(
        messages: any MessageManaging,
        llmManager: any LLMManaging,
        toolManager: any ToolManagerProviding,
        streaming: any MessageStreamingProviding,
        conversations: any ConversationManaging,
        contextProvider: any LLMContextProviding,
        contextProviderResolver: LLMContextProviderResolver? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.messages = messages
        self.llmManager = llmManager
        self.toolManager = toolManager
        self.streaming = streaming
        self.conversations = conversations
        self.fallbackContextProvider = contextProvider
        self.contextProviderResolver = contextProviderResolver
        self.speculativeToolExecutionEnabled =
            defaults.object(forKey: Self.speculationDefaultsKey) as? Bool ?? true
    }

    public func addAgentLoopObserver(
        _ callback: @escaping (AgentLoopEvent) -> Void
    ) -> any AgentLoopObserverHandle {
        let id = UUID()
        agentLoopObservers[id] = callback
        return PluginAgentLoopObserverHandle { [weak self] in
            self?.agentLoopObservers.removeValue(forKey: id)
        }
    }

    func notify(_ event: AgentLoopEvent) {
        for callback in agentLoopObservers.values {
            callback(event)
        }
    }

    // MARK: - AgentLoopProviding

    public func state(for conversationID: UUID) -> AgentLoopState {
        let runtime = runtimes[conversationID]
        let phase = runtime?.phase ?? .idle
        let state: AgentLoopState
        switch phase {
        case .idle: state = .idle
        case .requestingLLM, .executingTools, .waitingForToolJobs: state = .running
        case .awaitingUser:
            // resumeTurn 会先登记恢复意图，再异步读取消息/解析用户响应。
            // 在这段窗口内 FSM phase 仍是 awaitingUser，但挂起已不再是当前状态。
            state = resumingConversations.contains(conversationID) ? .running : .suspended
        case .completed: state = .completed
        case .failed: state = .failed
        case .cancelled: state = .cancelled
        }
        if Self.verbose && state != .idle {
            Self.logger.debug("\(Self.t)查询状态 - conversationID: \(conversationID), phase: \(String(describing: phase)), state: \(state.rawValue)")
        }
        return state
    }

    public func suspension(for conversationID: UUID) -> AgentLoopSuspension? {
        runtimes[conversationID]?.activeSuspension
    }

    public func lastFailure(for conversationID: UUID) -> AgentLoopFailure? {
        runtimes[conversationID]?.lastFailure
    }

    public func retryTurn(
        in conversationID: UUID,
        after failedTurnID: UUID
    ) async throws -> AgentLoopOutcome {
        guard let runtime = runtimes[conversationID],
              runtime.lastTurnID == failedTurnID,
              case .failed = runtime.phase else {
            throw AgentLoopError.invalidRetryRequest
        }
        return try await runTurn(in: conversationID)
    }

    public func currentTurnID(for conversationID: UUID) -> UUID? {
        runtimes[conversationID]?.turnID
    }

    public func isAutoReplySuppressed(for conversationID: UUID) -> Bool {
        autoReplySuppressed.contains(conversationID)
    }

    public func setAutoReplySuppressed(_ suppressed: Bool, for conversationID: UUID) {
        if suppressed {
            autoReplySuppressed.insert(conversationID)
        } else {
            autoReplySuppressed.remove(conversationID)
        }
    }

    public func setLifecycleHooks(_ hooks: (any LifecycleHooksProviding)?) {
        lifecycleHooks = hooks
    }

    func notifyTurnFinished(
        conversationID: UUID,
        turnID: UUID,
        outcome: AgentLoopOutcome
    ) async {
        let reason: TurnEndReason
        switch outcome {
        case .completed: reason = .completed
        case .failed: reason = .failed
        case .cancelled: reason = .cancelled
        case .suspended: reason = .suspended
        }
        await lifecycleHooks?.notifyTurnFinished(
            TurnLifecycleContext(
                conversationID: conversationID,
                turnID: turnID,
                endReason: reason
            )
        )
    }

    // MARK: - Internal Helpers

    func languagePreference(for conversationID: UUID) -> LanguagePreference {
        let language = conversations.language(for: conversationID)
        switch language {
        case .chinese: return .chinese
        case .english: return .english
        }
    }

    func resolvedProviderID(for conversationID: UUID) -> String? {
        runtimes[conversationID]?.modelRoute?.providerID
            ?? resolveModelRoute(for: conversationID)?.providerID
    }

    func resolveModelRoute(for conversationID: UUID) -> LLMModelRoute? {
        let conversationModelID = conversations.modelID(for: conversationID)
            .flatMap(LLMModelID.init(rawValue:))
        if let conversationModelID,
           let route = llmManager.modelRoute(for: conversationModelID) {
            return route
        }
        return llmManager.selectedModelID.flatMap(llmManager.modelRoute(for:))
    }

    /// Provider 可能不响应 Swift Task 的取消；所有会产生消息或推进状态的
    /// LLM 结果都必须再次确认仍属于当前未取消的 requestingLLM 回合。
    func isActiveLLMRequest(conversationID: UUID, turnID: UUID) -> Bool {
        guard let runtime = runtimes[conversationID] else { return false }
        return runtime.lastTurnID == turnID
            && runtime.phase == .requestingLLM(turnID: turnID)
            && !runtime.cancelRequested
            && !Task.isCancelled
    }
}

// MARK: - Streaming Bridge

/// 把 MainActor 隔离的流式 store 桥接为 `@Sendable` 可捕获值。
final class StreamingBridge: @unchecked Sendable {
    private let streaming: any MessageStreamingProviding
    private weak var owner: AgentLoopManager?

    init(streaming: any MessageStreamingProviding, owner: AgentLoopManager? = nil) {
        self.streaming = streaming
        self.owner = owner
    }

    @MainActor
    func appendContent(_ content: String, conversationID: UUID) {
        streaming.appendContent(content, conversationID: conversationID)
    }

    @MainActor
    func appendThinking(_ content: String, conversationID: UUID) {
        streaming.appendThinking(content, conversationID: conversationID)
    }

    @MainActor
    func setPhase(_ phase: String, conversationID: UUID) {
        streaming.setPhase(phase, conversationID: conversationID)
    }

    /// 参数已完整的流式工具调用：满足只读门槛时立即提交执行。
    @MainActor
    func considerSpeculativeToolCalls(
        _ calls: [LLMToolCall],
        conversationID: UUID,
        turnID: UUID
    ) {
        guard let owner else { return }
        for call in calls {
            owner.considerSpeculativeToolCall(
                call,
                conversationID: conversationID,
                turnID: turnID
            )
        }
    }
}
