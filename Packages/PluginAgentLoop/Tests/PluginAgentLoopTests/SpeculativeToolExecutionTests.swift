import Foundation
import KitAgentTool
import KitLLM
import ProviderAgentLoop
import ProviderConversation
import ProviderLLMContext
import ProviderLLMManager
import ProviderMessage
import ProviderMessageStreaming
import ProviderToolManager
import Testing
@testable import PluginAgentLoop

// MARK: - Reducer

@Suite("投机工具执行的回合状态机")
struct SpeculativeToolCallReducerTests {

    private func startedRuntime(_ turnID: UUID) -> TurnRuntime {
        TurnReducer.reduce(TurnRuntime(), event: .startTurn(turnID: turnID)).0
    }

    private let readCall = MessageToolCall(id: "read-1", name: "read_file", arguments: #"{"path":"a.txt"}"#)

    @Test("流式参数完整时记录投机调用但不改变阶段")
    func readyEventRecordsCallWithoutPhaseChange() {
        let turnID = UUID()
        let (runtime, outcome) = TurnReducer.reduce(
            startedRuntime(turnID),
            event: .streamingToolCallReady(call: readCall)
        )

        #expect(outcome == nil)
        #expect(runtime.phase == .requestingLLM(turnID: turnID))
        #expect(runtime.speculativeToolCalls.map(\.id) == [readCall.id])
        #expect(runtime.speculativeToolCalls.first?.arguments == readCall.arguments)
    }

    @Test("同一调用的重复就绪事件只记录一次")
    func duplicateReadyEventIsIgnored() {
        let turnID = UUID()
        let once = TurnReducer.reduce(
            startedRuntime(turnID),
            event: .streamingToolCallReady(call: readCall)
        ).0
        let twice = TurnReducer.reduce(
            once,
            event: .streamingToolCallReady(call: readCall)
        ).0

        #expect(twice.speculativeToolCalls.count == 1)
    }

    @Test("非 requestingLLM 阶段的就绪事件被忽略")
    func readyEventIsIgnoredOutsideRequestingLLM() {
        let turnID = UUID()
        let assistantID = UUID()
        let phases: [TurnRuntime] = [
            TurnRuntime(),
            TurnRuntime(
                phase: .executingTools(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: [readCall]
                )
            ),
            TurnRuntime(
                phase: .awaitingUser(
                    turnID: turnID,
                    assistantMessageID: assistantID,
                    pendingToolCalls: [readCall],
                    suspension: AgentLoopSuspension(
                        suspensionID: "userInput:read-1",
                        conversationID: UUID(),
                        toolCallID: readCall.id,
                        kind: "userInput",
                        payload: "?"
                    )
                )
            ),
            TurnRuntime(phase: .completed),
            TurnRuntime(phase: .cancelled),
        ]

        for runtime in phases {
            let (updated, outcome) = TurnReducer.reduce(
                runtime,
                event: .streamingToolCallReady(call: readCall)
            )
            #expect(outcome == nil)
            #expect(updated.speculativeToolCalls.isEmpty, "phase=\(updated.phase) 不应记录投机调用")
            #expect(updated.phase == runtime.phase)
        }
    }

    @Test("llmResponded 后待执行集合包含全部最终调用")
    func llmRespondedKeepsAllFinalCallsPending() {
        let turnID = UUID()
        let assistantID = UUID()
        let speculative = TurnReducer.reduce(
            startedRuntime(turnID),
            event: .streamingToolCallReady(call: readCall)
        ).0
        let responded = TurnReducer.reduce(
            speculative,
            event: .llmResponded(
                response: LLMResponse(
                    content: "",
                    toolCalls: [LLMToolCall(id: readCall.id, name: readCall.name, arguments: readCall.arguments)]
                ),
                assistantMessageID: assistantID
            )
        )

        guard case let .executingTools(_, assistant, pending) = responded.0.phase else {
            Issue.record("应进入 executingTools，实际 \(responded.0.phase)")
            return
        }
        #expect(assistant == assistantID)
        #expect(pending.map(\.id) == [readCall.id])
        #expect(responded.0.speculativeToolCalls.map(\.id) == [readCall.id])
    }

    @Test("取消会清空投机状态")
    func cancelClearsSpeculation() {
        let turnID = UUID()
        var runtime = startedRuntime(turnID)
        runtime.speculativeToolCalls = [SpeculativeToolCall(id: "read-1", name: "read_file", arguments: "{}", jobID: "job-1")]
        runtime.speculativeResults["read-1"] = MessageToolResult(content: "result")

        let (cancelled, outcome) = TurnReducer.reduce(runtime, event: .cancel)

        #expect(outcome == .cancelled)
        #expect(cancelled.speculativeToolCalls.isEmpty)
        #expect(cancelled.speculativeResults.isEmpty)
    }

    @Test("LLM 失败会清空投机状态")
    func llmFailureClearsSpeculation() {
        let turnID = UUID()
        var runtime = startedRuntime(turnID)
        runtime.speculativeToolCalls = [SpeculativeToolCall(id: "read-1", name: "read_file", arguments: "{}", jobID: "job-1")]
        runtime.speculativeResults["read-1"] = MessageToolResult(content: "result")

        let (failed, outcome) = TurnReducer.reduce(runtime, event: .llmFailed(reason: "boom"))

        #expect(outcome != nil)
        #expect(failed.speculativeToolCalls.isEmpty)
        #expect(failed.speculativeResults.isEmpty)
    }

    @Test("可重试的 LLM 失败会清空投机状态并保持请求阶段")
    func retryableFailureClearsSpeculation() {
        let turnID = UUID()
        var runtime = startedRuntime(turnID)
        runtime.speculativeToolCalls = [SpeculativeToolCall(id: "read-1", name: "read_file", arguments: "{}", jobID: "job-1")]
        runtime.speculativeResults["read-1"] = MessageToolResult(content: "result")

        let (retrying, outcome) = TurnReducer.reduce(runtime, event: .llmRetryableFailure(reason: "partial json"))

        #expect(outcome == nil)
        #expect(retrying.phase == .requestingLLM(turnID: turnID))
        #expect(retrying.speculativeToolCalls.isEmpty)
        #expect(retrying.speculativeResults.isEmpty)
    }
}

// MARK: - Driver

@MainActor
@Suite("流式期间投机执行只读工具")
struct SpeculativeToolExecutionDriverTests {

    private struct Fixture {
        let messages: DefaultMessageManager
        let conversations: DefaultConversationManager
        let toolManager: SpeculativeToolManager
        let probe: SpeculationProbe
        let llm: ScriptedStreamingLLMManager
        let loop: AgentLoopManager
    }

    private func makeFixture(steps: [ScriptedStreamingLLMManager.Step]) -> Fixture {
        let messages = DefaultMessageManager()
        let conversations = DefaultConversationManager()
        let probe = SpeculationProbe()
        let toolManager = SpeculativeToolManager(probe: probe)
        toolManager.add(FakeSpeculativeTool(name: "read_file", capability: .parallelReadOnly))
        toolManager.add(FakeSpeculativeTool(name: "write_file", capability: .serialSideEffect))
        toolManager.add(FakeSpeculativeTool(name: "ask_user", capability: .interactive))
        let llm = ScriptedStreamingLLMManager(steps: steps, probe: probe)
        let loop = AgentLoopManager(
            messages: messages,
            llmManager: llm,
            toolManager: toolManager,
            streaming: DefaultMessageStreamingProviding(),
            conversations: conversations,
            contextProvider: PassthroughLLMContextProvider(messages: messages)
        )
        return Fixture(
            messages: messages,
            conversations: conversations,
            toolManager: toolManager,
            probe: probe,
            llm: llm,
            loop: loop
        )
    }

    private let readArguments = #"{"path":"a.txt"}"#

    @Test("只读工具在响应结束前提交执行")
    func readOnlyToolStartsBeforeStreamCompletes() async throws {
        let call = LLMToolCall(id: "read-1", name: "read_file", arguments: readArguments)
        let fixture = makeFixture(steps: [
            .init(
                chunks: [LLMStreamChunk(toolCalls: [call])],
                response: LLMResponse(
                    content: "",
                    toolCalls: [call],
                    stopReason: "tool_calls"
                )
            ),
            .init(response: LLMResponse(content: "完成")),
        ])

        let conversationID = UUID()
        let turn = Task { try await fixture.loop.runTurn(in: conversationID) }
        await waitUntil { fixture.probe.count("read-1") == 1 }

        #expect(fixture.probe.count("read-1") == 1)
        #expect(fixture.probe.sawSubmissionBeforeStreamEnd(step: 0), "投机提交必须发生在流结束之前")

        let turnID = try #require(fixture.loop.currentTurnID(for: conversationID))
        let job = try #require(fixture.toolManager.job(for: "job-read-1"))
        fixture.loop.handleToolJobEvent(
            .completed(
                jobID: job.id,
                result: ToolCallResult(content: "文件内容"),
                snapshot: ToolJob(
                    id: job.id,
                    conversationID: conversationID,
                    turnID: turnID,
                    toolCall: KitAgentTool.ToolCall(id: call.id, name: call.name, arguments: call.arguments),
                    status: .running
                )
            )
        )

        let outcome = try await turn.value
        #expect(outcome == .completed)
        #expect(fixture.probe.count("read-1") == 1, "投机已提交的调用不得再次分发")
        #expect(fixture.messages.messages(for: conversationID).contains {
            $0.role == .tool && $0.toolCallID == call.id && $0.content == "文件内容"
        })
    }

    @Test("已完成的投机结果在响应结束后被直接复用，不重复执行")
    func completedSpeculativeResultIsReused() async throws {
        let call = LLMToolCall(id: "read-1", name: "read_file", arguments: readArguments)
        let completer = SpeculativeJobCompleter()
        completer.toolCall = (call.id, call.name, call.arguments)
        completer.jobID = "job-read-1"
        completer.content = "投机结果"

        let fixture = makeFixture(steps: [
            .init(
                chunks: [LLMStreamChunk(toolCalls: [call])],
                response: LLMResponse(
                    content: "",
                    toolCalls: [call],
                    stopReason: "tool_calls"
                ),
                beforeReturn: { await completer.complete() }
            ),
            .init(response: LLMResponse(content: "完成")),
        ])
        completer.loop = fixture.loop
        let conversationID = UUID()
        completer.conversationID = conversationID

        let outcome = try await fixture.loop.runTurn(in: conversationID)

        #expect(outcome == .completed)
        #expect(fixture.probe.count("read-1") == 1, "复用的投机结果不得触发第二次提交")
        let assistant = try #require(
            fixture.messages.messages(for: conversationID).last { $0.role == .assistant && !($0.toolCalls ?? []).isEmpty }
        )
        #expect(assistant.toolCalls?.first?.result?.content == "投机结果")
        #expect(fixture.messages.messages(for: conversationID).contains {
            $0.role == .tool && $0.toolCallID == call.id && $0.content == "投机结果"
        })
    }

    @Test("参数不一致的投机结果被丢弃并重新分发调用")
    func mismatchedSpeculativeResultIsRedispatched() async throws {
        let speculative = LLMToolCall(id: "read-1", name: "read_file", arguments: readArguments)
        let final = LLMToolCall(id: "read-1", name: "read_file", arguments: #"{"path":"b.txt"}"#)
        let completer = SpeculativeJobCompleter()
        completer.toolCall = (speculative.id, speculative.name, speculative.arguments)
        completer.jobID = "job-read-1"
        completer.content = "错误的投机结果"

        let fixture = makeFixture(steps: [
            .init(
                chunks: [LLMStreamChunk(toolCalls: [speculative])],
                response: LLMResponse(content: "", toolCalls: [final], stopReason: "tool_calls"),
                beforeReturn: { await completer.complete() }
            ),
            .init(response: LLMResponse(content: "完成")),
        ])
        completer.loop = fixture.loop
        let conversationID = UUID()
        completer.conversationID = conversationID
        let dispatcher = AutoCompletingDispatcher(
            toolManager: fixture.toolManager,
            content: "最终结果"
        )
        dispatcher.attach(to: fixture.loop)

        let outcome = try await fixture.loop.runTurn(in: conversationID)

        #expect(outcome == .completed)
        #expect(fixture.toolManager.cancelledJobIDs.contains("job-read-1"), "不匹配的投机任务必须被取消")
        #expect(fixture.probe.count("read-1") == 2, "调用应重新分发一次")
        #expect(fixture.messages.messages(for: conversationID).contains {
            $0.role == .tool && $0.toolCallID == final.id && $0.content == "最终结果"
        })
        #expect(!fixture.messages.messages(for: conversationID).contains {
            $0.role == .tool && $0.content == "错误的投机结果"
        })
    }

    @Test("关闭开关后不再投机执行")
    func toggleOffDisablesSpeculation() async throws {
        let call = LLMToolCall(id: "read-1", name: "read_file", arguments: readArguments)
        let fixture = makeFixture(steps: [
            .init(chunks: [LLMStreamChunk(toolCalls: [call])], response: LLMResponse(content: "")),
        ])
        fixture.loop.speculativeToolExecutionEnabled = false

        let conversationID = UUID()
        let turnID = UUID()
        fixture.loop.runtimes[conversationID] = TurnRuntime(
            phase: .requestingLLM(turnID: turnID),
            lastTurnID: turnID
        )
        fixture.loop.considerSpeculativeToolCall(
            call,
            conversationID: conversationID,
            turnID: turnID
        )

        #expect(fixture.probe.ids().isEmpty)
        #expect(fixture.loop.runtimes[conversationID]?.speculativeToolCalls.isEmpty == true)
    }

    @Test("串行副作用、交互与需授权工具永远不会提前执行")
    func ineligibleToolsNeverSpeculate() {
        let turnID = UUID()
        let conversationID = UUID()
        let cases: [(name: String, arguments: String, decision: ToolAuthorizationDecision?)] = [
            ("write_file", "{}", nil),
            ("ask_user", "{}", nil),
            ("read_file", readArguments, .requiresUserApproval),
            ("read_file", readArguments, .blocked(reason: "chat")),
            ("read_file", "not-json", nil),
        ]

        for testCase in cases {
            let fixture = makeFixture(steps: [])
            fixture.loop.runtimes[conversationID] = TurnRuntime(
                phase: .requestingLLM(turnID: turnID),
                lastTurnID: turnID
            )
            if let decision = testCase.decision {
                fixture.toolManager.decisions[testCase.name] = decision
            }
            fixture.loop.considerSpeculativeToolCall(
                LLMToolCall(id: "call-1", name: testCase.name, arguments: testCase.arguments),
                conversationID: conversationID,
                turnID: turnID
            )

            #expect(
                fixture.probe.ids().isEmpty,
                "\(testCase.name) arguments=\(testCase.arguments) 不应投机执行，实际提交 \(fixture.probe.ids())"
            )
            #expect(fixture.loop.runtimes[conversationID]?.speculativeToolCalls.isEmpty == true)
        }
    }

    @Test("取消回合会终止投机任务并清空投机状态")
    func cancelTurnStopsSpeculativeJobs() {
        let fixture = makeFixture(steps: [])
        let conversationID = UUID()
        let turnID = UUID()
        fixture.loop.runtimes[conversationID] = TurnRuntime(
            phase: .requestingLLM(turnID: turnID),
            lastTurnID: turnID
        )
        fixture.loop.considerSpeculativeToolCall(
            LLMToolCall(id: "read-1", name: "read_file", arguments: readArguments),
            conversationID: conversationID,
            turnID: turnID
        )
        #expect(fixture.probe.count("read-1") == 1)

        fixture.loop.cancelTurn(in: conversationID)

        #expect(fixture.loop.state(for: conversationID) == .cancelled)
        #expect(fixture.toolManager.cancelledTurnIDs.contains(turnID))
        #expect(fixture.loop.runtimes[conversationID]?.speculativeToolCalls.isEmpty == true)
    }
}

// MARK: - Fixtures

/// 线程安全的提交观测点，供非 MainActor 的流式替身读取。
final class SpeculationProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var submittedIDs: [String] = []
    private var submissionsBeforeStreamEnd: [Int: Bool] = [:]

    func recordSubmission(_ id: String) {
        lock.lock()
        submittedIDs.append(id)
        lock.unlock()
    }

    func markStreamEnded(step: Int) {
        lock.lock()
        submissionsBeforeStreamEnd[step] = !submittedIDs.isEmpty
        lock.unlock()
    }

    func ids() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return submittedIDs
    }

    func count(_ id: String) -> Int {
        ids().filter { $0 == id }.count
    }

    func sawSubmissionBeforeStreamEnd(step: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return submissionsBeforeStreamEnd[step] ?? false
    }
}

/// 按脚本逐步返回流式响应；可在两次响应之间注入副作用。
@MainActor
private final class ScriptedStreamingLLMManager: LLMManaging, LLMStreamingProviding, @unchecked Sendable {
    struct Step {
        var chunks: [LLMStreamChunk] = []
        var response: LLMResponse
        var beforeReturn: (@Sendable () async -> Void)?
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var consumedSteps = 0
    private let probe: SpeculationProbe

    init(steps: [Step], probe: SpeculationProbe) {
        self.steps = steps
        self.probe = probe
    }

    var providerID: String { "scripted-speculation" }
    var providerInfo: LLMProviderInfo {
        LLMProviderInfo(
            id: providerID,
            displayName: "Scripted Speculation",
            defaultModel: "scripted-model",
            models: [LLMModelInfo(id: "scripted-model")],
            isLocal: true
        )
    }

    func complete(_ request: LLMRequest) async throws -> LLMResponse {
        try await streamComplete(request) { _ in }
    }

    func streamComplete(
        _ request: LLMRequest,
        onChunk: @escaping @Sendable (LLMStreamChunk) async -> Void
    ) async throws -> LLMResponse {
        let (step, stepIndex) = lock.withLock {
            let step = steps.isEmpty ? nil : steps.removeFirst()
            let index = consumedSteps
            consumedSteps += 1
            return (step, index)
        }

        guard let step else {
            return LLMResponse(content: "完成", model: request.model)
        }
        for chunk in step.chunks {
            await onChunk(chunk)
        }
        probe.markStreamEnded(step: stepIndex)
        if let beforeReturn = step.beforeReturn {
            await beforeReturn()
        }
        return step.response
    }

    func allProviders() -> [any SuperLLMProvider] { [self] }
    func provider(id: String) -> (any SuperLLMProvider)? { id == providerID ? self : nil }
    var providerCount: Int { 1 }
    func register(_ provider: any SuperLLMProvider) throws {}
    func unregister(id: String) {}
    var selectedProviderID: String? { providerID }
    var selectedModel: String? { "scripted-model" }
    func models(for providerID: String) -> [String] { ["scripted-model"] }
    func select(providerID: String, model: String?, reason: ModelSelectionReason) {}
}

/// 记录提交/取消的 ToolManager 替身。
@MainActor
private final class SpeculativeToolManager: ToolManagerProviding {
    private var tools: [String: any SuperAgentTool] = [:]
    private let probe: SpeculationProbe?
    var decisions: [String: ToolAuthorizationDecision] = [:]
    private(set) var cancellations: [String] = []
    private(set) var cancelledTurnIDs: [UUID] = []
    private var jobsByID: [String: ToolJob] = [:]

    var cancelledJobIDs: [String] { cancellations }

    init(probe: SpeculationProbe? = nil) {
        self.probe = probe
    }

    func add(_ tool: any SuperAgentTool) {
        tools[tool.name] = tool
    }

    func allTools() -> [any SuperAgentTool] { Array(tools.values) }
    func add(_ tool: any SuperAgentTool, pluginID: String) { tools[tool.name] = tool }
    func remove(id: String) { tools.removeValue(forKey: id) }
    func toolsGroupedByPlugin() -> [(pluginID: String, tools: [any SuperAgentTool])] {
        tools.isEmpty ? [] : [("test", Array(tools.values))]
    }
    func tool(named name: String) -> (any SuperAgentTool)? { tools[name] }
    func displayDescription(for toolCall: KitAgentTool.ToolCall) -> String? { toolCall.name }
    func riskLevel(for toolCall: KitAgentTool.ToolCall) -> CommandRiskLevel? { .safe }
    func authorizationDecision(
        for toolCall: KitAgentTool.ToolCall,
        conversationID: UUID
    ) -> ToolAuthorizationDecision {
        decisions[toolCall.name] ?? .autoApproved
    }

    @discardableResult
    func addToolManagerObserver(
        _ callback: @escaping (ToolManagerEvent) -> Void
    ) -> any ToolManagerObserverHandle {
        NoopToolManagerObserverHandle()
    }

    @discardableResult
    func addToolJobObserver(
        _ callback: @escaping (ToolJobEvent) -> Void
    ) -> any ToolJobObserverHandle {
        NoopToolJobObserverHandle()
    }

    @discardableResult
    func submit(
        _ toolCalls: [KitAgentTool.ToolCall],
        policy: ToolExecutionPolicy,
        conversationID: UUID,
        turnID: UUID?
    ) -> [ToolJob] {
        toolCalls.map { call in
            probe?.recordSubmission(call.id)
            let job = ToolJob(
                id: "job-\(call.id)",
                conversationID: conversationID,
                turnID: turnID,
                toolCall: call,
                status: .running
            )
            jobsByID[job.id] = job
            return job
        }
    }

    func job(for jobID: String) -> ToolJob? { jobsByID[jobID] }

    func cancelJob(_ jobID: String) {
        cancellations.append(jobID)
    }

    func cancelJobs(forTurnID turnID: UUID) {
        cancelledTurnIDs.append(turnID)
    }

    func execute(
        _ toolCall: KitAgentTool.ToolCall,
        conversationID: UUID,
        turnID: UUID?
    ) async -> ToolCallResult {
        ToolCallResult(content: "unused")
    }

    func toolCalls(for turnID: UUID) async -> [ToolCallRecord] { [] }
    func toolCallResult(for toolCallID: String) async -> ToolCallResult? { nil }
    func deleteToolCalls(for conversationID: UUID) async {}
}

/// 测试用最小工具：只声明能力与名称。
private struct FakeSpeculativeTool: SuperAgentTool {
    let name: String
    let capability: ToolExecutionCapability

    var executionCapability: ToolExecutionCapability { capability }

    func description(for language: LanguagePreference) -> String { name }
    func inputSchema(for language: LanguagePreference) -> [String: Any] { ["type": "object"] }
    func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }
    func displayDescription(for arguments: [String: ToolArgument]) -> String { name }
}

/// 在流式期间完成投机 Job 的辅助对象（模拟后台任务先于响应结束）。
@MainActor
private final class SpeculativeJobCompleter: @unchecked Sendable {
    weak var loop: AgentLoopManager?
    var conversationID: UUID?
    var toolCall: (id: String, name: String, arguments: String)?
    var jobID: String = ""
    var content: String = ""

    func complete() {
        guard let loop,
              let conversationID,
              let toolCall,
              let turnID = loop.currentTurnID(for: conversationID) else { return }
        loop.handleToolJobEvent(
            .completed(
                jobID: jobID,
                result: ToolCallResult(content: content),
                snapshot: ToolJob(
                    id: jobID,
                    conversationID: conversationID,
                    turnID: turnID,
                    toolCall: KitAgentTool.ToolCall(id: toolCall.id, name: toolCall.name, arguments: toolCall.arguments),
                    status: .running
                )
            )
        )
    }
}

/// 观察 `.toolCallsReceived` 并立即完成工具，模拟生产环境的 ToolCallsObserver。
@MainActor
private final class AutoCompletingDispatcher: @unchecked Sendable {
    private weak var loop: AgentLoopManager?
    private let toolManager: SpeculativeToolManager
    private let content: String
    private var handle: (any AgentLoopObserverHandle)?

    init(toolManager: SpeculativeToolManager, content: String) {
        self.toolManager = toolManager
        self.content = content
    }

    func attach(to loop: AgentLoopManager) {
        self.loop = loop
        handle = loop.addAgentLoopObserver { [weak self] event in
            guard let self,
                  case let .toolCallsReceived(conversationID, turnID, _, toolCalls) = event else { return }
            let calls = toolCalls.map { KitAgentTool.ToolCall(id: $0.id, name: $0.name, arguments: $0.arguments) }
            let jobs = self.toolManager.submit(
                calls,
                policy: .autoExecute,
                conversationID: conversationID,
                turnID: turnID
            )
            for job in jobs {
                self.loop?.handleToolJobEvent(
                    .completed(
                        jobID: job.id,
                        result: ToolCallResult(content: self.content),
                        snapshot: job
                    )
                )
            }
        }
    }
}

@MainActor
private final class NoopToolManagerObserverHandle: ToolManagerObserverHandle {
    func cancel() {}
}

@MainActor
private final class NoopToolJobObserverHandle: ToolJobObserverHandle {
    func cancel() {}
}

// MARK: - Helpers

@MainActor
private func waitUntil(
    timeoutNanoseconds: UInt64 = 2_000_000_000,
    _ condition: @MainActor () -> Bool
) async {
    let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
    while !condition() {
        if DispatchTime.now().uptimeNanoseconds > deadline { return }
        await Task.yield()
        try? await Task.sleep(nanoseconds: 2_000_000)
    }
}
