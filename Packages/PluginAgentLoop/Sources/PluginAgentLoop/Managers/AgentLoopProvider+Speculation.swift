import Foundation
import KitAgentTool
import KitLLM
import ProviderAgentLoop
import ProviderMessage
import ProviderToolManager

// MARK: - Speculative Read-Only Execution

/// 流式响应尚未结束时，把参数已经完整、且只读并行安全的工具调用提前交给
/// ToolExecutionManager 执行。
///
/// 投机执行只改善延迟，不改变协议：最终响应到达后按 `id + name + arguments`
/// 与真正的工具调用配对，命中的结果直接复用，未命中的任务取消。因此任何
/// 一步失败都只是浪费一次只读执行，不会产生副作用或重复执行。
extension AgentLoopManager {
    /// 投机执行的门槛：开关、合法 JSON 参数、仍属活跃请求、工具声明只读并行
    /// 安全、授权判定为自动放行。写工具、交互工具与需审批调用一律不提前执行。
    func considerSpeculativeToolCall(
        _ call: LLMToolCall,
        conversationID: UUID,
        turnID: UUID
    ) {
        guard speculativeToolExecutionEnabled,
              Self.isValidJSONObject(call.arguments),
              isActiveLLMRequest(conversationID: conversationID, turnID: turnID),
              let tool = toolManager.tool(named: call.name),
              tool.executionCapability == .parallelReadOnly else { return }
        let agentToolCall = AgentLoopToolCall(
            id: call.id,
            name: call.name,
            arguments: call.arguments
        )
        guard case .autoApproved = toolManager.authorizationDecision(
            for: agentToolCall,
            conversationID: conversationID
        ) else { return }

        let (ready, _) = TurnReducer.reduce(
            runtimes[conversationID] ?? TurnRuntime(),
            event: .streamingToolCallReady(
                call: MessageToolCall(id: call.id, name: call.name, arguments: call.arguments)
            )
        )
        guard ready.speculativeToolCalls.contains(where: { $0.id == call.id && $0.jobID == nil }) else {
            return
        }
        runtimes[conversationID] = ready

        let jobs = toolManager.submit(
            [KitAgentTool.ToolCall(id: call.id, name: call.name, arguments: call.arguments)],
            policy: .autoExecute,
            conversationID: conversationID,
            turnID: turnID
        )
        guard var runtime = runtimes[conversationID],
              let index = runtime.speculativeToolCalls.firstIndex(where: { $0.id == call.id }),
              let job = jobs.first else {
            // 提交被拒绝（例如 ToolManager 正在退出）时撤回记录。
            runtimes[conversationID]?.speculativeToolCalls.removeAll {
                $0.id == call.id && $0.jobID == nil
            }
            return
        }
        runtime.speculativeToolCalls[index].jobID = job.id
        runtimes[conversationID] = runtime
        if Self.verbose {
            Self.logger.info(
                "\(Self.t)⚡️ 投机执行只读工具 conversation=\(conversationID.uuidString.prefix(8)), tool=\(call.name, privacy: .public), job=\(job.id.prefix(8))"
            )
        }
    }

    /// 投机 Job 的终态在请求仍进行时到达：暂存结果，等最终响应配对。
    ///
    /// 此时还没有最终工具调用列表，正常路径无法落库；直接丢弃又会让后续
    /// `submit` 命中已终态 Job 去重、永远等不到下一条终态事件。
    @discardableResult
    func parkSpeculativeResultIfNeeded(
        snapshot: ToolJob,
        result: KitAgentTool.ToolCallResult
    ) -> Bool {
        guard let jobTurnID = snapshot.turnID,
              var runtime = runtimes[snapshot.conversationID],
              runtime.turnID == jobTurnID,
              case .requestingLLM = runtime.phase,
              runtime.speculativeToolCalls.contains(where: { $0.id == snapshot.toolCall.id }),
              runtime.speculativeResults[snapshot.toolCall.id] == nil
        else { return false }
        runtime.speculativeResults[snapshot.toolCall.id] = convertResult(result)
        runtimes[snapshot.conversationID] = runtime
        return true
    }

    struct SpeculativeConsumption {
        /// 已完成且与最终调用配对成功的投机结果（toolCallID → 结果）。
        var reusableResults: [String: MessageToolResult] = [:]
        /// 仍在执行的投机调用；终态到达后走常规 pending 路径。
        var inFlightToolCallIDs: Set<String> = []
    }

    /// 把投机记录与最终响应配对，并立即清空投机状态。
    ///
    /// 先清理再取消未命中的 Job：终态事件随后到达时不再匹配投机记录，
    /// 也不会被误当成 pending 调用完成而提前推进回合。
    func consumeSpeculation(
        conversationID: UUID,
        finalToolCalls: [MessageToolCall]
    ) -> SpeculativeConsumption {
        guard var runtime = runtimes[conversationID],
              !runtime.speculativeToolCalls.isEmpty else {
            return SpeculativeConsumption()
        }
        let speculative = runtime.speculativeToolCalls
        let results = runtime.speculativeResults
        runtime.clearSpeculation()
        runtimes[conversationID] = runtime

        var consumption = SpeculativeConsumption()
        var matchedIDs: Set<String> = []
        for call in finalToolCalls {
            guard let match = speculative.first(where: { Self.matchesSpeculative($0, call) }) else {
                continue
            }
            matchedIDs.insert(match.id)
            if let result = results[match.id] {
                consumption.reusableResults[match.id] = result
            } else {
                consumption.inFlightToolCallIDs.insert(match.id)
            }
        }
        for job in speculative where !matchedIDs.contains(job.id) {
            if let jobID = job.jobID {
                toolManager.cancelJob(jobID)
            }
        }
        return consumption
    }

    /// 丢弃全部投机状态并取消对应 Job（LLM 失败 / 重试前调用）。
    func discardSpeculation(conversationID: UUID) {
        guard var runtime = runtimes[conversationID],
              !runtime.speculativeToolCalls.isEmpty else { return }
        let jobIDs = runtime.speculativeToolCalls.compactMap(\.jobID)
        runtime.clearSpeculation()
        runtimes[conversationID] = runtime
        for jobID in jobIDs {
            toolManager.cancelJob(jobID)
        }
    }

    /// 把可复用的投机结果写回消息并推进状态机。
    ///
    /// - Returns: 需要交给 ToolManager 正常分发的调用（既不复用也不在途）。
    @discardableResult
    func applyReusableSpeculativeResults(
        _ consumption: SpeculativeConsumption,
        finalToolCalls: [MessageToolCall],
        conversationID: UUID,
        turnID: UUID,
        assistantMessageID: UUID
    ) -> [MessageToolCall] {
        var remaining: [MessageToolCall] = []
        for call in finalToolCalls {
            if let result = consumption.reusableResults[call.id] {
                messages.updateToolCallResult(
                    result,
                    toolCallID: call.id,
                    assistantMessageID: assistantMessageID,
                    in: conversationID
                )
                insertToolResultMessage(
                    result,
                    toolCallID: call.id,
                    conversationID: conversationID,
                    turnID: turnID
                )
                let current = runtimes[conversationID] ?? TurnRuntime()
                let (updated, outcome) = TurnReducer.reduce(
                    current,
                    event: .toolJobCompleted(toolCallID: call.id, result: result)
                )
                runtimes[conversationID] = updated
                if let outcome {
                    finishTurn(conversationID: conversationID, turnID: turnID, outcome: outcome)
                    return remaining
                }
            } else if !consumption.inFlightToolCallIDs.contains(call.id) {
                remaining.append(call)
            }
        }
        return remaining
    }

    // MARK: - Matching

    static func matchesSpeculative(
        _ speculative: SpeculativeToolCall,
        _ call: MessageToolCall
    ) -> Bool {
        speculative.id == call.id
            && speculative.name == call.name
            && normalizedToolArguments(speculative.arguments)
                == normalizedToolArguments(call.arguments)
    }

    static func normalizedToolArguments(_ arguments: String) -> String {
        arguments.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isValidJSONObject(_ arguments: String) -> Bool {
        guard let data = arguments.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) else {
            return false
        }
        return object is [String: Any]
    }
}
