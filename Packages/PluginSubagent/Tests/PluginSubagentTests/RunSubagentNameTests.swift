import Foundation
import KitAgentTool
import KitLLM
import ProviderAgentLoop
import ProviderConversation
import ProviderLifecycleHooks
import ProviderMessage
import ProviderToolManager
import Testing
@testable import PluginConversationManager
@testable import PluginSubagent

/// #1328 Task 1：`run_subagent` 的 `name` 参数在生产存储链路上生效。
///
/// 覆盖：显式名字写进卡片载荷；同会话重名（含「重启后」新工具实例
/// 只靠持久化载荷识别）被拒绝；缺省名字按下发顺序分配 agent-N；
/// 非法名字不创建子会话。
@MainActor
@Suite(.serialized)
struct RunSubagentNameTests {

    @Test("显式名字随委托卡片载荷持久化")
    func explicitNamePersistsInCard() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()

        let result = try await execute(
            fixture.makeTool(),
            conversationID: parentID,
            arguments: ["task": "Survey the codebase.", "description": "Survey", "name": "explorer"]
        )

        #expect(!result.isError)
        #expect(result.content.contains("Conclusion."))
        let payloads = fixture.cards(parentID: parentID)
        #expect(payloads.map(\.name) == ["explorer"])
        #expect(payloads.first?.label == "Survey")
    }

    @Test("同一父会话内重名被拒绝，抛出 ToolExecutionError")
    func duplicateNameRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()
        let tool = fixture.makeTool()
        _ = try await execute(
            tool,
            conversationID: parentID,
            arguments: ["task": "First.", "description": "First", "name": "explorer"]
        )

        do {
            _ = try await execute(
                tool,
                conversationID: parentID,
                arguments: ["task": "Second.", "description": "Second", "name": "explorer"]
            )
            Issue.record("expected duplicate name rejection")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("already exists"))
        }
        #expect(fixture.cards(parentID: parentID).count == 1)
    }

    @Test("重启后的新工具实例仍按持久化载荷拒绝重名")
    func duplicateRejectedAfterRelaunch() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()
        _ = try await execute(
            fixture.makeTool(),
            conversationID: parentID,
            arguments: ["task": "First.", "description": "First", "name": "explorer"]
        )

        // 新实例 = 内存占用为空，只剩已持久化的卡片载荷作为真源。
        let relaunched = fixture.makeTool()
        do {
            _ = try await execute(
                relaunched,
                conversationID: parentID,
                arguments: ["task": "Second.", "description": "Second", "name": "explorer"]
            )
            Issue.record("expected duplicate name rejection after relaunch")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("already exists"))
        }
    }

    @Test("缺省名字按 agent-N 递增分配并写入载荷")
    func defaultNamesIncrement() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()
        let tool = fixture.makeTool()

        for index in 1...2 {
            _ = try await execute(
                tool,
                conversationID: parentID,
                arguments: ["task": "Task \(index).", "description": "Task \(index)"]
            )
        }

        #expect(fixture.cards(parentID: parentID).compactMap(\.name) == ["agent-1", "agent-2"])
    }

    @Test("同一回合并发的缺省委托拿到互不相同的默认名")
    func concurrentDelegationsGetDistinctNames() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()
        let tool = fixture.makeTool()

        async let first = execute(
            tool,
            conversationID: parentID,
            arguments: ["task": "First.", "description": "First"]
        )
        async let second = execute(
            tool,
            conversationID: parentID,
            arguments: ["task": "Second.", "description": "Second"]
        )
        _ = try await [first, second]

        #expect(Set(fixture.cards(parentID: parentID).compactMap(\.name)) == ["agent-1", "agent-2"])
    }

    @Test("非法名字被拒绝且不创建子会话")
    func invalidNameRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let parentID = try await fixture.makeParentConversation()

        do {
            _ = try await execute(
                fixture.makeTool(),
                conversationID: parentID,
                arguments: ["task": "Work.", "description": "Work", "name": "Agent"]
            )
            Issue.record("expected invalid name rejection")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("Invalid subagent name"))
        }

        #expect(fixture.cards(parentID: parentID).isEmpty)
        let all = await fixture.manager.fetchConversationPage(
            limit: 100, beforeUpdatedAt: nil, beforeID: nil, includingChildConversations: true
        )
        #expect(all.map(\.id) == [parentID])
    }

    // MARK: - Helpers

    private func execute(
        _ tool: RunSubagentTool,
        conversationID: UUID,
        arguments: [String: Any]
    ) async throws -> ToolCallResult {
        var parsed: [String: ToolArgument] = [:]
        for (key, value) in arguments {
            parsed[key] = ToolArgument(value)
        }
        let context = ToolExecutionContext(
            jobID: UUID().uuidString,
            conversationID: conversationID,
            turnID: UUID()
        )
        return try await tool.executeResult(context: context, arguments: parsed)
    }

    @MainActor
    private struct Fixture {
        let directory: URL
        let store: ConversationStore
        let manager: ConversationManager
        let messages: DefaultMessageManager
        let agentLoop: ScriptedAgentLoop
        let toolManager: ToolManagerSpy

        func makeTool() -> RunSubagentTool {
            RunSubagentTool(
                conversations: manager,
                messages: messages,
                agentLoop: agentLoop,
                toolManager: toolManager
            )
        }

        func makeParentConversation() async throws -> UUID {
            try await manager.createConversationAndWait(
                title: "Root", projectPath: nil, modelID: nil, parentConversationID: nil
            )
        }

        func cards(parentID: UUID) -> [SubagentTimeline.Payload] {
            messages.messages(for: parentID)
                .filter(MessageTimelineEvent.isSubagentDelegation)
                .compactMap { SubagentTimeline.decodePayload(from: $0.metadata) }
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RunSubagentNameTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try ConversationStore(databaseRootURL: directory)
        let messages = DefaultMessageManager()
        let manager = ConversationManager(
            store: store, dataDirectory: directory, messageManager: messages
        )
        let agentLoop = ScriptedAgentLoop(messages: messages)
        return Fixture(
            directory: directory,
            store: store,
            manager: manager,
            messages: messages,
            agentLoop: agentLoop,
            toolManager: ToolManagerSpy()
        )
    }
}

// MARK: - Spies

/// 每个回合直接把一条助手结论写进消息存储，让 run_subagent 取到结论。
@MainActor
private final class ScriptedAgentLoop: AgentLoopProviding {
    private let messages: any MessageManaging

    init(messages: any MessageManaging) {
        self.messages = messages
    }

    func runTurn(in conversationID: UUID) async throws -> AgentLoopOutcome {
        messages.insertMessage(
            Message(
                conversationID: conversationID,
                role: .assistant,
                content: "Conclusion."
            ),
            to: conversationID
        )
        return .completed
    }

    func resumeTurn(
        in conversationID: UUID,
        request: AgentTurnResumeRequest
    ) async throws -> AgentLoopOutcome {
        .completed
    }

    func cancelTurn(in conversationID: UUID) {}

    func state(for conversationID: UUID) -> AgentLoopState { .idle }
    func suspension(for conversationID: UUID) -> AgentLoopSuspension? { nil }
    func isRunning(for conversationID: UUID) -> Bool { false }
    func currentTurnID(for conversationID: UUID) -> UUID? { nil }
    func setLifecycleHooks(_ hooks: (any LifecycleHooksProviding)?) {}
}

@MainActor
private final class ToolManagerSpy: ToolManagerProviding {
    func addToolManagerObserver(
        _ callback: @escaping (ToolManagerEvent) -> Void
    ) -> any ToolManagerObserverHandle {
        NoopToolManagerObserverHandle()
    }
    func addToolJobObserver(
        _ callback: @escaping (ToolJobEvent) -> Void
    ) -> any ToolJobObserverHandle {
        NoopToolJobObserverHandle()
    }
    func allTools() -> [any SuperAgentTool] { [] }
    func add(_ tool: any SuperAgentTool, pluginID: String) {}
    func remove(id: String) {}
    func toolsGroupedByPlugin() -> [(pluginID: String, tools: [any SuperAgentTool])] { [] }
    func tool(named name: String) -> (any SuperAgentTool)? { nil }
    func displayDescription(for toolCall: KitAgentTool.ToolCall) -> String? { nil }
    func riskLevel(for toolCall: KitAgentTool.ToolCall) -> CommandRiskLevel? { nil }
    func execute(
        _ toolCall: KitAgentTool.ToolCall,
        conversationID: UUID,
        turnID: UUID?
    ) async -> ToolCallResult {
        ToolCallResult(content: "")
    }
    func toolCalls(for turnID: UUID) async -> [ToolCallRecord] { [] }
    func toolCallResult(for toolCallID: String) async -> ToolCallResult? { nil }
    func deleteToolCalls(for conversationID: UUID) async {}
}

private final class NoopToolManagerObserverHandle: ToolManagerObserverHandle {
    func cancel() {}
}

private final class NoopToolJobObserverHandle: ToolJobObserverHandle {
    func cancel() {}
}
