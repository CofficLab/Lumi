import Foundation
import KitAgentTool
import KitLLM
import ProviderAgentLoop
import ProviderMessage
import ProviderLifecycleHooks

extension AgentLoopManager {
    public func runTurn(in conversationID: UUID) async throws -> AgentLoopOutcome {
        var runtime = runtimes[conversationID] ?? TurnRuntime()
        guard !runtime.isRunning else { return .failed("turn already running") }
        let turnID = UUID()
        let (updated, immediateOutcome) = TurnReducer.reduce(runtime, event: .startTurn(turnID: turnID))
        runtime = updated
        runtime.modelRoute = resolveModelRoute(for: conversationID)
        runtimes[conversationID] = runtime
        if let immediateOutcome { return immediateOutcome }
        await lifecycleHooks?.notifyTurnStarted(TurnLifecycleContext(conversationID: conversationID, turnID: turnID))
        notify(.started(conversationID: conversationID, turnID: turnID))
        launchAdvance(conversationID: conversationID, turnID: turnID)
        return await waitForCompletion(conversationID: conversationID, turnID: turnID)
    }

    public func resumeTurn(in conversationID: UUID, request: AgentTurnResumeRequest) async throws -> AgentLoopOutcome {
        guard var runtime = runtimes[conversationID] else { throw AgentLoopError.invalidResumeRequest }
        guard resumingConversations.insert(conversationID).inserted else {
            throw AgentLoopError.invalidResumeRequest
        }
        var resumeAccepted = false
        defer {
            resumingConversations.remove(conversationID)
            // 无效请求可能在恢复窗口内暂时压住旧的 suspended 通知；若恢复
            // 没有真正推进 FSM，就在退出时重新发布仍有效的挂起状态。
            if !resumeAccepted,
               let currentRuntime = runtimes[conversationID],
               case .awaitingUser(let turnID, _, _, let suspension) = currentRuntime.phase,
               currentRuntime.lastTurnID == turnID {
                notify(.suspended(
                    conversationID: conversationID,
                    turnID: turnID,
                    suspension: suspension
                ))
            }
        }
        if let task = runtime.task { await task.value }
        guard case .awaitingUser(let turnID, _, let pendingToolCalls, let suspension) = runtime.phase,
              suspension.suspensionID == request.suspensionID,
              let toolCallID = suspension.toolCallID else {
            throw AgentLoopError.invalidResumeRequest
        }
        let snapshot = await messages.messagesSnapshot(in: conversationID)
        guard let assistantMessage = snapshot.reversed().first(where: {
                  $0.role == .assistant && $0.toolCalls?.contains(where: { $0.id == toolCallID }) == true
              }),
              let toolCall = assistantMessage.toolCalls?.first(where: { $0.id == toolCallID }) else {
            throw AgentLoopError.invalidResumeRequest
        }
        let result = convertResult(await toolManager.resolveUserResponse(
            request.answer,
            for: AgentLoopToolCall(id: toolCall.id, name: toolCall.name, arguments: toolCall.arguments),
            conversationID: conversationID,
            turnID: turnID
        ))
        // 恢复过程中用户可能已经按下停止：回合已被标记为 cancelled。
        // 这里必须核对**当前**运行时，不能拿函数入口处捕获的旧快照写回——
        // 否则旧快照会把 .cancelled 覆盖成 .executingTools，回合「复活」，
        // 用户按了停止却看着 Agent 继续干活。
        guard let liveRuntime = runtimes[conversationID],
              !liveRuntime.cancelRequested,
              liveRuntime.isAwaitingUser else {
            Self.logger.info(
                "\(Self.t)恢复回合前检测到回合已被取消，放弃本次恢复 conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))"
            )
            resumingConversations.remove(conversationID)
            return .cancelled
        }
        messages.updateToolCallResult(result, toolCallID: toolCallID, assistantMessageID: assistantMessage.id, in: conversationID)
        if let pending = (await messages.messagesSnapshot(in: conversationID)).last(where: { $0.role == .tool && $0.toolCallID == toolCallID }) {
            messages.updateMessage(id: pending.id, in: conversationID, content: result.content)
        } else {
            // ask_user 等交互工具的挂起结果只保存在 assistant.toolCalls 中；
            // 恢复时必须补一条 role=tool，才能满足 OpenAI 兼容接口的工具协议。
            insertToolResultMessage(
                result,
                toolCallID: toolCallID,
                conversationID: conversationID,
                turnID: turnID
            )
        }
        runtime.clearSuspension(toolCallID: toolCallID)
        // Reducer 的 toolCallCompleted 事件只接受 executingTools；恢复时把
        // 当前已挂起调用临时放回待执行集合，再由 reducer 原子移除它。
        runtime.phase = .executingTools(
            turnID: turnID,
            assistantMessageID: assistantMessage.id,
            pendingToolCalls: [toolCall] + pendingToolCalls
        )
        runtime.completionDelivered = false
        let (next, outcome) = TurnReducer.reduce(runtime, event: .toolCallCompleted(toolCallID: toolCallID, result: result))
        runtimes[conversationID] = next
        resumeAccepted = true
        if let outcome { finishTurn(conversationID: conversationID, turnID: turnID, outcome: outcome); return outcome }
        // 恢复被接受且回合继续执行：同一 turnID 重新进入运行态，必须像新回合
        // 一样触发 turnStarted 钩子落盘「运行中」记录。否则记录停留在
        // `.suspended`，此刻崩溃的话重启后 ResumeEligibility 拒绝恢复，
        // 「继续」提示不出现（#805）。
        await lifecycleHooks?.notifyTurnStarted(TurnLifecycleContext(conversationID: conversationID, turnID: turnID))
        if case .executingTools(let nextTurnID, let assistantMessageID, let remaining) = next.phase,
           !remaining.isEmpty {
            // 用户响应只完成当前挂起调用。剩余调用重新交给 ToolManager，
            // AgentLoop 不直接执行工具，也不重新计算授权策略。
            notify(.toolCallsReceived(
                conversationID: conversationID,
                turnID: nextTurnID,
                assistantMessageID: assistantMessageID,
                toolCalls: remaining
            ))
        } else if let (_, suspendedOutcome) = suspendAtNextPendingSuspensionIfNeeded(
            runtime: next,
            conversationID: conversationID,
            turnID: turnID
        ) {
            // 同一批次还有别的挂起点没回答：停在下一项，等用户继续回答。
            resumingConversations.remove(conversationID)
            return suspendedOutcome
        } else {
            // 恢复后没有剩余工具调用，回合直接进入下一次 LLM 请求。
            // 这条路径必须像新回合（`runTurn`）一样重新声明「运行中」：
            // 会话状态由 AgentLoop 事件驱动，缺少运行事件会让它停留在
            // `.suspended`，模型已经在思考而侧边栏仍显示暂停（issue #944）。
            // 恢复的是同一回合，复用 `.started` 而不新增事件类型；
            // 订阅方按 conversationID/turnID 处理，重复收到不会重启回合。
            notify(.started(conversationID: conversationID, turnID: turnID))
            launchAdvance(conversationID: conversationID, turnID: turnID)
        }
        // 只保护 resolveUserResponse 到状态转换这一小段临界区；恢复后的
        // 回合若再次 ask_user，新的消息仍应能够跳过新的挂起点。
        resumingConversations.remove(conversationID)
        return await waitForCompletion(conversationID: conversationID, turnID: turnID)
    }

    public func cancelTurn(in conversationID: UUID) {
        guard var runtime = runtimes[conversationID], let turnID = runtime.turnID else { return }
        guard runtime.isRunning else { return }
        // 挂起回合（等工具授权、等用户回答）同样是「还没干完」，必须能被取消。
        // 但授权卡片是渲染自已落库消息的，回合取消不会自动改写消息——先把
        // 占位写成终态，否则卡片会留在界面上等一个已经不存在的回合作答。
        settlePendingAuthorization(in: conversationID, runtime: runtime)
        // 取消后必须留下**协议完整**的历史：为没有结果的 tool_call 补一条
        // 独立的 tool 消息。
        settleUnansweredToolCalls(in: conversationID, turnID: turnID)
        let (updated, _) = TurnReducer.reduce(runtime, event: .cancel)
        runtime = updated
        // 挂起时 finishTurn(.suspended) 已经投递过一次「完成」，
        // completionDelivered 因此是 true。若不重置，后面的
        // finishTurn(.cancelled) 会被守门条件当成重复投递直接跳过，
        // 终态事件根本发不出去——会话状态会永远停在 .suspended，
        // 用户按下停止后按钮不回落，看起来像「点了没反应」。
        // 恢复路径在 resumeTurn 里也做了同样的重置。
        runtime.completionDelivered = false
        runtime.task?.cancel()
        runtime.task = nil
        // 先写入 cancelled 状态，再取消底层 Job。cancelJobs 可能在同一个
        // MainActor 调用栈内同步发布 cancelled 事件，提前写入可避免该事件
        // 被误当成普通完成而重新启动 LLM。
        runtimes[conversationID] = runtime
        toolManager.cancelJobs(forTurnID: turnID)
        finishTurn(conversationID: conversationID, turnID: turnID, outcome: .cancelled)
    }

    /// 为没有结果的工具调用补一条终态 tool 消息。
    ///
    /// 一次 assistant 响应可以请求多个工具：自动执行的 A 先完成，审批中的
    /// B 一直挂着。按下停止时，B 的结果只写进了 assistant 消息的**嵌套**
    /// 结果，没有独立的 `role == .tool` 消息。
    ///
    /// OpenAI / Anthropic 协议都要求同一次 assistant 回合里的每个
    /// tool_call 都有结果，于是下一轮请求会在模型看到新消息之前就被上游
    /// 拒绝——用户无法继续对话。
    private func settleUnansweredToolCalls(in conversationID: UUID, turnID: UUID) {
        let history = messages.messages(for: conversationID)
        // 已经落过结果的 tool_call。
        var answered = Set(history.compactMap { message -> String? in
            message.role == .tool ? message.toolCallID : nil
        })

        for assistant in history where assistant.role == .assistant {
            guard let toolCalls = assistant.toolCalls, !toolCalls.isEmpty else { continue }
            for toolCall in toolCalls where !answered.contains(toolCall.id) {
                answered.insert(toolCall.id)
                messages.insertMessage(
                    Message(
                        conversationID: conversationID,
                        role: .tool,
                        content: "Tool execution was cancelled because the turn was stopped.",
                        turnID: turnID,
                        toolCallID: toolCall.id
                    ),
                    to: conversationID
                )
            }
        }
    }

    /// 把「等待授权」的工具调用写成终态。
    ///
    /// 授权卡片由消息里的 `authorizationState == pendingAuthorization` 且
    /// `result.awaitingUserResponse == true` 判定（见 `ToolApprovalRowRenderer`），
    /// 回合被取消不会自动改写这些字段。不写回终态的话，卡片会一直留在界面
    /// 上，而背后的回合已经死了——用户点「允许」只会拿到 invalidResumeRequest。
    private func settlePendingAuthorization(in conversationID: UUID, runtime: TurnRuntime) {
        guard case .awaitingUser(_, let assistantMessageID, _, let suspension) = runtime.phase,
              let toolCallID = suspension.toolCallID,
              let message = messages.message(id: assistantMessageID, in: conversationID),
              let toolCall = message.toolCalls?.first(where: { $0.id == toolCallID }),
              toolCall.authorizationState == ToolCallAuthorizationState.pendingAuthorization.rawValue
        else { return }
        messages.updateToolCallResult(
            MessageToolResult(
                content: "Tool execution was cancelled because the turn was stopped.",
                isError: true
            ),
            toolCallID: toolCallID,
            assistantMessageID: assistantMessageID,
            in: conversationID,
            authorizationState: ToolCallAuthorizationState.userRejected.rawValue
        )
        if Self.verbose {
            Self.logger.info(
                "\(Self.t)回合取消：授权占位已写成终态 conversation=\(conversationID.uuidString.prefix(8)), tool=\(toolCall.name, privacy: .public)"
            )
        }
    }
}

extension AgentLoopManager {
    func launchAdvance(conversationID: UUID, turnID: UUID) {
        guard var runtime = runtimes[conversationID] else {
            Self.logger.error("\(Self.t)无法推进 AgentLoop：找不到会话运行时 conversation=\(conversationID.uuidString.prefix(8))")
            return
        }
        guard runtime.task == nil else {
            Self.logger.error("\(Self.t)无法推进 AgentLoop：会话仍有运行中的任务 conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))")
            return
        }
        if Self.verbose { Self.logger.info("\(Self.t)launchAdvance accepted conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8)), phase=\(String(describing: runtime.phase))") }
        runtime.task = Task { @MainActor [weak self] in
            guard let self else {
                Self.logger.error("\(Self.t)无法推进 AgentLoop：AgentLoopManager 已释放 conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))")
                return
            }
            await self.driveTurn(conversationID: conversationID, turnID: turnID)
        }
        runtimes[conversationID] = runtime
        if Self.verbose { Self.logger.info("\(Self.t)launchAdvance task installed conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))") }
    }

    private func waitForCompletion(conversationID: UUID, turnID: UUID) async -> AgentLoopOutcome {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if let runtime = runtimes[conversationID],
                   runtime.lastTurnID == turnID,
                   let outcome = finishableOutcome(for: runtime.phase) {
                    continuation.resume(returning: outcome)
                } else if Task.isCancelled {
                    continuation.resume(returning: .cancelled)
                } else {
                    completionWaiters[conversationID, default: []].append(
                        CompletionWaiter(turnID: turnID, continuation: continuation)
                    )
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self,
                      self.runtimes[conversationID]?.lastTurnID == turnID else { return }
                self.cancelTurn(in: conversationID)
            }
        }
    }

    func finishTurn(conversationID: UUID, turnID: UUID, outcome: AgentLoopOutcome) {
        guard var runtime = runtimes[conversationID],
              runtime.lastTurnID == turnID,
              finishableOutcome(for: runtime.phase) == outcome,
              !runtime.completionDelivered else {
            if Self.verbose {
                Self.logger.debug(
                    "\(Self.t)忽略重复或过期的 finishTurn conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))"
                )
            }
            return
        }
        runtime.completionDelivered = true
        runtime.task = nil
        runtimes[conversationID] = runtime
        let suspendedState = runtime.activeSuspension
        let waiters = completionWaiters[conversationID] ?? []
        let matchingWaiters = waiters.filter { $0.turnID == turnID }
        let remainingWaiters = waiters.filter { $0.turnID != turnID }
        if remainingWaiters.isEmpty {
            completionWaiters.removeValue(forKey: conversationID)
        } else {
            completionWaiters[conversationID] = remainingWaiters
        }
        let notificationTask = Task { @MainActor [weak self] in
            guard let self else {
                Self.logger.error("\(Self.t)无法完成 AgentLoop 回合：AgentLoopManager 已释放 conversation=\(conversationID.uuidString.prefix(8)), turn=\(turnID.uuidString.prefix(8))")
                return
            }
            await self.notifyTurnFinished(conversationID: conversationID, turnID: turnID, outcome: outcome)
            switch outcome {
            case .completed: self.notify(.completed(conversationID: conversationID, turnID: turnID))
            case .failed(let reason): self.notify(.failed(conversationID: conversationID, turnID: turnID, reason: reason))
            case .cancelled: self.notify(.cancelled(conversationID: conversationID, turnID: turnID))
            case .suspended:
                // finishTurn 通过异步任务投递通知；在 lifecycle hook await 期间，
                // 用户可能已经恢复同一回合。只发布仍然有效的挂起点，避免旧事件
                // 覆盖恢复后的状态或让 MessageSender 提前结束发送状态。
                let currentRuntime = self.runtimes[conversationID]
                let suspensionIsCurrent = !self.resumingConversations.contains(conversationID)
                    && currentRuntime?.lastTurnID == turnID
                    && currentRuntime?.phase.turnID == turnID
                    && currentRuntime?.activeSuspension?.suspensionID == suspendedState?.suspensionID
                    && self.state(for: conversationID) == .suspended
                if suspensionIsCurrent, let suspension = suspendedState {
                    self.notify(.suspended(conversationID: conversationID, turnID: turnID, suspension: suspension))
                }
            }
            matchingWaiters.forEach { $0.continuation.resume(returning: outcome) }
        }
        runtimes[conversationID]?.terminalNotificationTask = notificationTask
    }

    private func finishableOutcome(for phase: TurnPhase) -> AgentLoopOutcome? {
        switch phase {
        case .completed: return .completed
        case .failed(let reason): return .failed(reason)
        case .cancelled: return .cancelled
        case .awaitingUser: return .suspended("awaiting user response")
        default: return nil
        }
    }

    private func driveTurn(conversationID: UUID, turnID: UUID) async {
        guard let runtime = runtimes[conversationID] else {
            finishTurn(conversationID: conversationID, turnID: turnID, outcome: .failed("runtime not found"))
            return
        }
        guard runtime.lastTurnID == turnID, !Task.isCancelled else { return }
        if runtime.cancelRequested && !runtime.phase.isTerminal {
            let (updated, outcome) = TurnReducer.reduce(runtime, event: .cancel)
            runtimes[conversationID] = updated
            if let outcome { finishTurn(conversationID: conversationID, turnID: turnID, outcome: outcome) }
            return
        }
        switch runtime.phase {
        case .idle, .completed, .failed, .cancelled:
            finishTurn(conversationID: conversationID, turnID: turnID, outcome: extractOutcome(from: runtime.phase))
        case .requestingLLM(let currentTurnID):
            let result = await performLLMRequest(conversationID: conversationID, turnID: currentTurnID)
            guard !Task.isCancelled,
                  let activeRuntime = runtimes[conversationID],
                  activeRuntime.lastTurnID == currentTurnID,
                  activeRuntime.phase == .requestingLLM(turnID: currentTurnID),
                  !activeRuntime.cancelRequested else {
                // Provider 可能忽略 Task cancellation；此处仍必须丢弃迟到响应。
                return
            }
            let current = runtimes[conversationID] ?? TurnRuntime()
            switch result {
            case .cancelled:
                return
            case .success(let response, let assistantID):
                let finalToolCalls = response.toolCalls?.map {
                    MessageToolCall(id: $0.id, name: $0.name, arguments: $0.arguments)
                } ?? []
                // 先配对并清空投机状态，再推进状态机：取消未命中 Job 时
                // 迟到的终态事件不会落库，也不会被误当成 pending 调用完成。
                let consumption = consumeSpeculation(
                    conversationID: conversationID,
                    finalToolCalls: finalToolCalls
                )
                let (updated, outcome) = TurnReducer.reduce(current, event: .llmResponded(response: response, assistantMessageID: assistantID))
                runtimes[conversationID] = updated
                if let outcome {
                    finishTurn(conversationID: conversationID, turnID: currentTurnID, outcome: outcome)
                } else {
                    // 复用已完成的投机结果，其余调用交给 ToolManager。
                    let dispatchCalls = applyReusableSpeculativeResults(
                        consumption,
                        finalToolCalls: finalToolCalls,
                        conversationID: conversationID,
                        turnID: currentTurnID,
                        assistantMessageID: assistantID
                    )
                    // 当前 LLM 单步已完成。先释放 task，再发布工具事件，
                    // 确保 batchCompleted 到达时可以启动下一步 LLM。
                    runtimes[conversationID]?.task = nil
                    guard let activeRuntime = runtimes[conversationID],
                          !activeRuntime.phase.isTerminal else {
                        return
                    }
                    if case .requestingLLM = activeRuntime.phase {
                        continueAfterToolResults(
                            runtime: activeRuntime,
                            conversationID: conversationID,
                            turnID: currentTurnID
                        )
                    } else if !dispatchCalls.isEmpty {
                        notifyLLMResponse(
                            conversationID: conversationID,
                            turnID: currentTurnID,
                            assistantMessageID: assistantID,
                            toolCalls: dispatchCalls
                        )
                    }
                }
            case .failure(let error, let recoverable, let reasoningContent):
                let reason = String(describing: error)
                let event: TurnEvent = recoverable
                    ? .llmRetryableFailure(reason: reason)
                    : .llmFailed(reason: reason)
                discardSpeculation(conversationID: conversationID)
                let failureRuntime = runtimes[conversationID] ?? current
                var (updated, outcome) = TurnReducer.reduce(failureRuntime, event: event)
                if outcome != nil {
                    updated.lastFailure = AgentLoopFailure.from(
                        error: error,
                        providerID: current.modelRoute?.providerID,
                        modelName: current.modelRoute?.modelName
                    )
                }
                runtimes[conversationID] = updated
                if let outcome {
                    await appendError(
                        in: conversationID,
                        error: error,
                        turnID: currentTurnID,
                        reasoningContent: reasoningContent
                    )
                    finishTurn(conversationID: conversationID, turnID: currentTurnID, outcome: outcome)
                } else {
                    // 当前任务仍在进行中；释放本轮 Task 后再启动下一次 LLM 请求。
                    runtimes[conversationID]?.task = nil
                    launchAdvance(conversationID: conversationID, turnID: currentTurnID)
                }
            }
        case .executingTools(_, _, let pending):
            if pending.isEmpty { finishTurn(conversationID: conversationID, turnID: turnID, outcome: .failed("empty tool batch")) }
        case .waitingForToolJobs:
            // Job 运行由 ToolExecutionManager 驱动；等待期间不保留一个长期 Agent Task。
            break
        case .awaitingUser:
            finishTurn(conversationID: conversationID, turnID: turnID, outcome: .suspended(runtime.activeSuspension?.suspensionID ?? "unknown"))
        }
    }

    private func extractOutcome(from phase: TurnPhase) -> AgentLoopOutcome {
        switch phase {
        case .completed: return .completed
        case .failed(let reason): return .failed(reason)
        case .cancelled: return .cancelled
        default: return .failed("unexpected non-terminal state")
        }
    }
}
