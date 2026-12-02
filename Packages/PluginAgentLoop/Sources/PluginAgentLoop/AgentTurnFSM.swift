import Foundation
import KitLLM
import ProviderAgentLoop
import ProviderMessage
import ProviderLLMManager

// MARK: - TurnPhase

/// 回合状态机当前所处阶段。
///
/// 每个阶段携带恢复执行所需的最小上下文，保证 suspend / resume 跨 run 边界时
/// 不必回溯消息历史即可续跑。
public enum TurnPhase: Equatable {
    /// 空闲，无活跃回合。
    case idle

    /// 正在向 LLM 发起流式请求。
    case requestingLLM(turnID: UUID)

    /// 已收到工具调用，正在提交或处理授权。
    case executingTools(turnID: UUID, assistantMessageID: UUID, pendingToolCalls: [MessageToolCall])

    /// 工具已经交给 ToolExecutionManager，等待独立 Job 的终态事件。
    case waitingForToolJobs(
        turnID: UUID,
        assistantMessageID: UUID,
        pendingToolCalls: [MessageToolCall],
        jobIDs: Set<String>
    )

    /// 回合挂起，等待用户响应（工具审批 / ask_user 等）。
    case awaitingUser(turnID: UUID, assistantMessageID: UUID, pendingToolCalls: [MessageToolCall], suspension: AgentLoopSuspension)

    /// 回合完成。
    case completed

    /// 回合失败。
    case failed(reason: String)

    /// 回合被取消。
    case cancelled
}

extension TurnPhase {
    /// 是否为终态。
    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        default: return false
        }
    }

    /// 是否正在活跃（非 idle 且非终态）。
    public var isRunning: Bool {
        switch self {
        case .idle, .completed, .failed, .cancelled: return false
        default: return true
        }
    }

    /// 当前回合 ID。
    public var turnID: UUID? {
        switch self {
        case .idle, .completed, .cancelled: return nil
        case .requestingLLM(let id): return id
        case .executingTools(let id, _, _): return id
        case .waitingForToolJobs(let id, _, _, _): return id
        case .awaitingUser(let id, _, _, _): return id
        case .failed: return nil
        }
    }
}

// MARK: - SpeculativeToolCall

/// 流式期间参数已经完整、被提前提交执行的工具调用。
public struct SpeculativeToolCall: Equatable {
    public var id: String
    public var name: String
    public var arguments: String
    /// ToolExecutionManager 分配的 Job ID；提交后才有值。
    public var jobID: String?

    public init(id: String, name: String, arguments: String, jobID: String? = nil) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.jobID = jobID
    }
}

// MARK: - TurnRuntime

/// 单个会话的回合运行时上下文。
///
/// 收敛原先散落在 8 个字典/集合中的所有 per-conversation 状态，
/// 成为状态机的单一事实来源。
public struct TurnRuntime {
    /// 同一回合内 LLM 工具协议错误的自动恢复次数上限。
    public static let maxLLMRecoveryAttempts = 2

    /// 当前阶段。
    public var phase: TurnPhase = .idle

    /// 当前或最近一次回合的身份。
    ///
    /// 终态 phase 为了保持既有 API 没有携带 turnID，因此不能只依赖
    /// `phase.turnID` 判断迟到事件是否属于当前回合。这个字段专门用于
    /// 终态幂等校验和取消后的 stale completion 防护。
    public var lastTurnID: UUID?

    /// 当前执行任务句柄（用于取消）。
    public var task: Task<Void, Never>?

    /// 终态通知的投递任务（生命周期钩子 + 观察者事件）。
    ///
    /// 终态通知是异步投递的；`cancelTurnAndWait` 要等它结束，返回时观察者
    /// 才一定已经收到 `.cancelled`（例如发送器据此清掉自己的回合跟踪账本）。
    public var terminalNotificationTask: Task<Void, Never>?

    /// 当前挂起批次中所有挂起点（toolCallID → Suspension）。
    public var pendingSuspensions: [String: AgentLoopSuspension] = [:]

    /// 未回答挂起点的先后顺序。
    ///
    /// `pendingSuspensions` 是字典，遍历顺序不稳定；恢复其中一个挂起后需要
    /// 按确定顺序接着停在下一项，否则同一批次里其余调用会被跳过。
    public var suspensionOrder: [String] = []

    /// 承载当前挂起批次的 assistant 消息。
    public var suspensionAssistantMessageID: UUID?

    /// 是否已请求取消。
    public var cancelRequested: Bool = false

    /// 终态通知是否已经被消费。防止 finishTurn 被取消、超时和迟到事件重复调用。
    public var completionDelivered: Bool = false

    /// 当前回合已经消耗的 LLM 工具协议恢复次数。
    public var llmRecoveryAttempts: Int = 0

    /// 最近一次终止本回合的结构化失败详情。
    public var lastFailure: AgentLoopFailure?

    /// 下一次 LLM 请求使用的一次性恢复提示，不写入会话历史。
    public var llmRecoveryHint: String?

    /// 当前 Turn 固定使用的模型路由；对话或全局选模变化只影响下一 Turn。
    public var modelRoute: LLMModelRoute?

    /// 流式期间提前提交执行、等待与最终响应配对的工具调用。
    public var speculativeToolCalls: [SpeculativeToolCall] = []

    /// 投机执行已经完成的工具结果（toolCallID → 结果），
    /// 在 `llmResponded` 时按 id/name/arguments 与最终调用配对复用。
    public var speculativeResults: [String: MessageToolResult] = [:]

    // MARK: - 便捷查询

    public var isRunning: Bool { phase.isRunning }
    public var isAwaitingUser: Bool {
        if case .awaitingUser = phase { return true }
        return false
    }
    public var activeSuspension: AgentLoopSuspension? {
        if case .awaitingUser(_, _, _, let s) = phase { return s }
        return nil
    }

    /// 移除一个已经回答的挂起点，并同步清理顺序表。
    public mutating func clearSuspension(toolCallID: String) {
        pendingSuspensions.removeValue(forKey: toolCallID)
        suspensionOrder.removeAll { $0 == toolCallID }
        if pendingSuspensions.isEmpty {
            suspensionAssistantMessageID = nil
        }
    }
    /// 当前或最近一次回合的身份。
    ///
    /// 终态 phase（completed / failed / cancelled）不携带 turnID，因此这里必须
    /// 回退到 `lastTurnID`；否则回合失败后 `currentTurnID(for:)` 会变成 `nil`，
    /// 依赖「失败回合仍可重试」判定的调用方（如 error 消息上的重试按钮）将永远
    /// 拿不到回合 ID 而失效。
    public var turnID: UUID? { phase.turnID ?? lastTurnID }

    /// 清空所有投机执行痕迹。只读工具幂等且开销低，失败或取消时直接丢弃。
    public mutating func clearSpeculation() {
        speculativeToolCalls = []
        speculativeResults = [:]
    }

    /// 重置为 idle。
    public mutating func reset() {
        phase = .idle
        lastTurnID = nil
        pendingSuspensions = [:]
        suspensionOrder = []
        suspensionAssistantMessageID = nil
        cancelRequested = false
        completionDelivered = false
        llmRecoveryAttempts = 0
        lastFailure = nil
        llmRecoveryHint = nil
        modelRoute = nil
        clearSpeculation()
    }
}

// MARK: - TurnEvent

/// 输入到状态机的事件。
public enum TurnEvent {
    case startTurn(turnID: UUID)
    case cancel
    case streamingToolCallReady(call: MessageToolCall)
    case llmResponded(response: LLMResponse, assistantMessageID: UUID)
    case llmFailed(reason: String)
    case llmRetryableFailure(reason: String)
    case toolCallCompleted(toolCallID: String, result: MessageToolResult)
    case toolJobCreated(jobID: String)
    case toolJobCompleted(toolCallID: String, result: MessageToolResult)
    case toolNeedsUserInput(toolCallID: String, suspension: AgentLoopSuspension)
}

// MARK: - TurnReducer

/// 状态机 reducer：`(runtime, event) → (runtime, outcome?)`
///
/// - 纯函数，不执行任何 I/O
/// - 返回 `outcome` 表示回合结束（completed/failed/cancelled/suspended）
/// - 返回 `nil` 表示需要继续执行（driver 根据新 phase 决定下一步）
public enum TurnReducer {
    public static func reduce(
        _ runtime: TurnRuntime,
        event: TurnEvent
    ) -> (TurnRuntime, AgentLoopOutcome?) {
        var rt = runtime

        // 测试、恢复和旧调用方可能直接构造带 active phase 的 runtime；
        // 首次收到事件时补齐身份，保证后续终态校验仍然有效。
        if rt.lastTurnID == nil {
            rt.lastTurnID = rt.phase.turnID
        }

        switch event {
        case .startTurn(let turnID):
            guard rt.phase == .idle || rt.phase.isTerminal else {
                return (rt, .failed("turn already running"))
            }
            rt.reset()
            rt.lastTurnID = turnID
            rt.phase = .requestingLLM(turnID: turnID)
            return (rt, nil)

        case .cancel:
            rt.cancelRequested = true
            if rt.phase.isTerminal { return (rt, nil) }
            rt.pendingSuspensions = [:]
            rt.suspensionOrder = []
            rt.suspensionAssistantMessageID = nil
            rt.clearSpeculation()
            rt.phase = .cancelled
            return (rt, .cancelled)

        case .streamingToolCallReady(let call):
            guard case .requestingLLM = rt.phase else { return (rt, nil) }
            guard !rt.speculativeToolCalls.contains(where: { $0.id == call.id }) else {
                return (rt, nil)
            }
            rt.speculativeToolCalls.append(
                SpeculativeToolCall(id: call.id, name: call.name, arguments: call.arguments)
            )
            return (rt, nil)

        case .llmResponded(let response, let assistantMessageID):
            guard case .requestingLLM(let turnID) = rt.phase else {
                return (rt, nil)
            }
            rt.llmRecoveryAttempts = 0
            rt.llmRecoveryHint = nil
            if let toolCalls = response.toolCalls, !toolCalls.isEmpty {
                let pending = toolCalls.map { tc in
                    MessageToolCall(id: tc.id, name: tc.name, arguments: tc.arguments)
                }
                rt.phase = .executingTools(
                    turnID: turnID,
                    assistantMessageID: assistantMessageID,
                    pendingToolCalls: pending
                )
                return (rt, nil)
            } else {
                rt.clearSpeculation()
                rt.phase = .completed
                return (rt, .completed)
            }

        case .llmFailed(let reason):
            rt.clearSpeculation()
            rt.phase = .failed(reason: reason)
            return (rt, .failed(reason))

        case .llmRetryableFailure(let reason):
            guard case .requestingLLM = rt.phase else {
                return (rt, nil)
            }
            rt.clearSpeculation()
            guard rt.llmRecoveryAttempts < TurnRuntime.maxLLMRecoveryAttempts else {
                rt.phase = .failed(reason: reason)
                return (rt, .failed(reason))
            }
            rt.llmRecoveryAttempts += 1
            rt.llmRecoveryHint = "上一次工具调用没有完整到达，系统未执行任何文件操作。请重新发送完整、合法的工具调用 JSON；如果内容较大，请拆分为较小的编辑操作。不要重复解释，直接继续任务。"
            return (rt, nil)

        case .toolJobCreated(let jobID):
            guard !jobID.isEmpty else { return (rt, nil) }
            switch rt.phase {
            case .executingTools(let turnID, let assistantID, let pending):
                guard pending.contains(where: { $0.id == jobID }) else { return (rt, nil) }
                rt.phase = .waitingForToolJobs(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: pending,
                    jobIDs: [jobID]
                )
            case .waitingForToolJobs(let turnID, let assistantID, let pending, var jobIDs):
                guard pending.contains(where: { $0.id == jobID }) else { return (rt, nil) }
                jobIDs.insert(jobID)
                rt.phase = .waitingForToolJobs(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: pending,
                    jobIDs: jobIDs
                )
            default:
                break
            }
            return (rt, nil)

        case .toolCallCompleted(let toolCallID, _), .toolJobCompleted(let toolCallID, _):
            return reduceToolCompletion(rt, toolCallID: toolCallID)

        case .toolNeedsUserInput(let toolCallID, let suspension):
            let turnID: UUID
            let assistantID: UUID
            var pending: [MessageToolCall]
            var jobIDs: Set<String> = []
            switch rt.phase {
            case .executingTools(let currentTurnID, let currentAssistantID, let currentPending):
                turnID = currentTurnID
                assistantID = currentAssistantID
                pending = currentPending
            case .waitingForToolJobs(let currentTurnID, let currentAssistantID, let currentPending, let currentJobIDs):
                turnID = currentTurnID
                assistantID = currentAssistantID
                pending = currentPending
                jobIDs = currentJobIDs
            default:
                return (rt, nil)
            }
            guard pending.contains(where: { $0.id == toolCallID }) else { return (rt, nil) }
            rt.pendingSuspensions[toolCallID] = suspension
            if !rt.suspensionOrder.contains(toolCallID) {
                rt.suspensionOrder.append(toolCallID)
            }
            rt.suspensionAssistantMessageID = assistantID
            pending.removeAll { $0.id == toolCallID }
            jobIDs.remove(toolCallID)
            rt.phase = .awaitingUser(
                turnID: turnID,
                assistantMessageID: assistantID,
                pendingToolCalls: pending,
                suspension: suspension
            )
            return (rt, .suspended("awaiting user response"))
        }
    }

    private static func reduceToolCompletion(
        _ runtime: TurnRuntime,
        toolCallID: String
    ) -> (TurnRuntime, AgentLoopOutcome?) {
        var rt = runtime
        switch rt.phase {
        case .executingTools(let turnID, let assistantID, var pending):
            guard pending.contains(where: { $0.id == toolCallID }) else { return (rt, nil) }
            pending.removeAll { $0.id == toolCallID }
            if rt.cancelRequested {
                rt.phase = .cancelled
                return (rt, .cancelled)
            }
            if pending.isEmpty {
                rt.phase = .requestingLLM(turnID: turnID)
            } else {
                rt.phase = .executingTools(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: pending
                )
            }
        case .waitingForToolJobs(let turnID, let assistantID, var pending, var jobIDs):
            guard pending.contains(where: { $0.id == toolCallID }) else { return (rt, nil) }
            pending.removeAll { $0.id == toolCallID }
            jobIDs.remove(toolCallID)
            if rt.cancelRequested {
                rt.phase = .cancelled
                return (rt, .cancelled)
            }
            if pending.isEmpty {
                rt.phase = .requestingLLM(turnID: turnID)
            } else {
                rt.phase = .waitingForToolJobs(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: pending,
                    jobIDs: jobIDs
                )
            }
        case .awaitingUser(let turnID, let assistantID, var pending, let suspension):
            // 其他低风险 Job 可能在某个高风险工具进入审批等待后完成。
            // 消费它们，但保留当前审批挂起点，避免结果丢失或重复执行。
            guard pending.contains(where: { $0.id == toolCallID }) else { return (rt, nil) }
            pending.removeAll { $0.id == toolCallID }
            rt.phase = .awaitingUser(
                turnID: turnID,
                assistantMessageID: assistantID,
                pendingToolCalls: pending,
                suspension: suspension
            )
        default:
            break
        }
        return (rt, nil)
    }
}
