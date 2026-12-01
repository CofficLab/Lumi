import Foundation
import KitAgentTool
import ProviderAgentLoop
import ProviderConversation
import ProviderLifecycleHooks
import ProviderMessage
import ProviderToolManager
import Testing
@testable import PluginConversationManager
@testable import PluginSubagent

/// #1328 Task 4：`send_subagent_message` 的 queue 语义。
///
/// 契约：目标按名字限定在当前树内（父→子、子→兄弟、子→lead）；
/// 消息以 `role == .user` 立即写入目标会话，带来源元数据（发送者名字与
/// 会话 ID）与「来自同伴、非用户」的包装文案；工具只返回受理回执
/// （消息 ID），不启动回合、不返回回复；未知/跨树/已删除/自身目标与空参数
/// 一律抛 `ToolExecutionError`。消息工具声明为只读并发能力，因此子会话的
/// 只读工具过滤器放行它，而 `run_subagent` 仍被排除。
@MainActor
@Suite(.serialized)
struct SendSubagentMessageToolTests {

    @Test("把消息以用户角色与来源元数据队列到子会话，返回受理回执")
    func queuesMessageIntoChildConversation() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .running
        )

        let result = try await fixture.executeTool(
            conversationID: rootID,
            arguments: [
                "to": "explorer",
                "message": "The function is still used by module X; do not delete it.",
            ]
        )
        #expect(result.isError == false)
        #expect(result.content.contains("queued"))

        let childMessages = fixture.messages.messages(for: explorer)
        #expect(childMessages.count == 1)
        let injected = try #require(childMessages.first)
        #expect(injected.role == .user)
        #expect(injected.content.contains("The function is still used by module X; do not delete it."))
        #expect(injected.content.contains("not from your user"))
        #expect(injected.content.contains("lead"))
        #expect(injected.metadata[AgentMessageProvenance.senderNameKey] == "lead")
        #expect(injected.metadata[AgentMessageProvenance.senderConversationIDKey] == rootID.uuidString)

        // 受理而非回复：回执给出消息 ID，目标会话里不出现助手消息。
        #expect(result.content.contains(injected.id.uuidString))
        #expect(childMessages.allSatisfy { $0.role != .assistant })
        // 父会话不新增用户消息。
        #expect(fixture.messages.messages(for: rootID).allSatisfy { $0.role != .user })
    }

    @Test("子代理可以给兄弟与 lead 发消息，来源标为发送者名字")
    func childCanMessageSiblingAndLead() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .running
        )
        let writer = try await fixture.seedDelegation(
            rootID: rootID, label: "Write", name: "writer", jobID: "job-2", status: .running
        )

        _ = try await fixture.executeTool(
            conversationID: explorer,
            arguments: ["to": "writer", "message": "Use the new API."]
        )
        let sibling = try #require(fixture.messages.messages(for: writer).first)
        #expect(sibling.metadata[AgentMessageProvenance.senderNameKey] == "explorer")
        #expect(sibling.metadata[AgentMessageProvenance.senderConversationIDKey] == explorer.uuidString)
        #expect(sibling.content.contains("Use the new API."))

        _ = try await fixture.executeTool(
            conversationID: explorer,
            arguments: ["to": "lead", "message": "Found it."]
        )
        let leadMessage = try #require(
            fixture.messages.messages(for: rootID).last(where: { $0.role == .user })
        )
        #expect(leadMessage.metadata[AgentMessageProvenance.senderNameKey] == "explorer")
        #expect(leadMessage.content.contains("Found it."))
    }

    @Test("未知名字抛 ToolExecutionError 且不写入任何会话")
    func unknownTargetThrows() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .running
        )

        do {
            _ = try await fixture.executeTool(
                conversationID: rootID,
                arguments: ["to": "ghost", "message": "Hello?"]
            )
            Issue.record("expected ToolExecutionError for an unknown target")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(let toolName, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(toolName == SendSubagentMessageTool.toolName)
            #expect(reason.contains("No subagent named \"ghost\""))
        }
        #expect(fixture.messages.messages(for: explorer).isEmpty)
        #expect(fixture.messages.messages(for: rootID).allSatisfy { $0.role != .user })
    }

    @Test("其他树的成员不能被寻址")
    func foreignTreeTargetRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootA = try await fixture.makeConversation(title: "Root A")
        let rootB = try await fixture.makeConversation(title: "Root B")
        _ = try await fixture.seedDelegation(
            rootID: rootA, label: "Alpha", name: "alpha", jobID: "job-a", status: .running
        )
        let bravo = try await fixture.seedDelegation(
            rootID: rootB, label: "Bravo", name: "bravo", jobID: "job-b", status: .running
        )

        do {
            _ = try await fixture.executeTool(
                conversationID: rootA,
                arguments: ["to": "bravo", "message": "Cross-tree hello."]
            )
            Issue.record("expected ToolExecutionError for a foreign-tree target")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("No subagent named \"bravo\""))
        }
        #expect(fixture.messages.messages(for: bravo).isEmpty)
    }

    @Test("已删除的子会话不再是可投递目标")
    func deletedTargetIsRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .completed
        )
        fixture.manager.deleteConversation(id: explorer)
        try await fixture.waitUntil {
            await fixture.store.fetchConversation(id: explorer) == nil
        }

        do {
            _ = try await fixture.executeTool(
                conversationID: rootID,
                arguments: ["to": "explorer", "message": "Still there?"]
            )
            Issue.record("expected ToolExecutionError for a deleted target")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("No subagent named \"explorer\""))
        }
    }

    @Test("把消息发给自己被拒绝")
    func selfTargetRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .running
        )

        for (caller, target) in [(rootID, "lead"), (explorer, "explorer")] {
            do {
                _ = try await fixture.executeTool(
                    conversationID: caller,
                    arguments: ["to": target, "message": "Note to self."]
                )
                Issue.record("expected ToolExecutionError for self target \(target)")
            } catch let error as ToolExecutionError {
                guard case .executionFailed(_, let reason) = error else {
                    Issue.record("unexpected error shape: \(error)")
                    continue
                }
                #expect(reason.contains("itself"))
            }
        }
        #expect(fixture.messages.messages(for: explorer).isEmpty)
    }

    @Test("空 to 或空 message 被拒绝")
    func missingArgumentsRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .running
        )

        for arguments in [
            ["to": "  ", "message": "Hello"],
            ["to": "explorer", "message": "   "],
        ] as [[String: String]] {
            do {
                _ = try await fixture.executeTool(conversationID: rootID, arguments: arguments)
                Issue.record("expected ToolExecutionError for arguments \(arguments)")
            } catch let error as ToolExecutionError {
                guard case .executionFailed(_, let reason) = error else {
                    Issue.record("unexpected error shape: \(error)")
                    continue
                }
                #expect(reason.contains("Missing or empty"))
            }
        }
        #expect(fixture.messages.messages(for: explorer).isEmpty)
    }

    @Test("followup 模式给空闲子会话起回合并返回 followup 回执")
    func followupModeStartsTurnForIdleChild() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .completed
        )
        fixture.loop.suppressed.insert(explorer)
        let coordinator = SubagentInboxCoordinator(agentLoop: fixture.loop)
        defer { coordinator.stop() }

        let result = try await fixture.executeTool(
            conversationID: rootID,
            arguments: ["to": "explorer", "message": "Wake up, plan changed.", "mode": "followup"],
            coordinator: coordinator
        )

        #expect(result.isError == false)
        #expect(result.content.contains("Followup mode"))
        try await fixture.waitUntil { fixture.loop.runTurnCalls == [explorer] }
        #expect(fixture.messages.messages(for: explorer).count == 1)
    }

    @Test("缺省 queue 模式永不启动回合")
    func queueModeNeverStartsTurn() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .completed
        )
        fixture.loop.suppressed.insert(explorer)
        let coordinator = SubagentInboxCoordinator(agentLoop: fixture.loop)
        defer { coordinator.stop() }

        let result = try await fixture.executeTool(
            conversationID: rootID,
            arguments: ["to": "explorer", "message": "Note for your next turn."],
            coordinator: coordinator
        )

        #expect(result.content.contains("Queue mode"))
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(fixture.loop.runTurnCalls.isEmpty)
        #expect(fixture.messages.messages(for: explorer).count == 1)
    }

    @Test("followup 缺少协调器时抛错且不写入目标会话")
    func followupWithoutCoordinatorThrows() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .completed
        )

        do {
            _ = try await fixture.executeTool(
                conversationID: rootID,
                arguments: ["to": "explorer", "message": "Hello.", "mode": "followup"]
            )
            Issue.record("expected ToolExecutionError when the coordinator is missing")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("coordinator"))
        }
        #expect(fixture.messages.messages(for: explorer).isEmpty)
    }

    @Test("未知 mode 被拒绝")
    func invalidModeRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1", status: .completed
        )
        let coordinator = SubagentInboxCoordinator(agentLoop: fixture.loop)
        defer { coordinator.stop() }

        do {
            _ = try await fixture.executeTool(
                conversationID: rootID,
                arguments: ["to": "explorer", "message": "Hello.", "mode": "later"],
                coordinator: coordinator
            )
            Issue.record("expected ToolExecutionError for an invalid mode")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(_, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(reason.contains("mode"))
            #expect(reason.contains("\"later\""))
        }
        #expect(fixture.messages.messages(for: explorer).isEmpty)
    }

    @Test("子会话工具表放行消息工具，仍排除委托与副作用工具")
    func childToolTableAllowsMessagingAndExcludesDelegation() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let sendTool = SendSubagentMessageTool(
            conversations: fixture.manager,
            messages: fixture.messages,
            toolManager: fixture.toolManager
        )
        let tools: [any SuperAgentTool] = [
            StubTool(name: "run_subagent", capability: .parallelReadOnly),
            sendTool,
            StubTool(name: "read_file", capability: .parallelReadOnly),
            StubTool(name: "write_file", capability: .serialSideEffect),
        ]

        let childToolNames = SubagentToolPolicy.childTools(from: tools).map(\.name)
        #expect(childToolNames.contains(SendSubagentMessageTool.toolName))
        #expect(childToolNames.contains("read_file"))
        #expect(childToolNames.contains("run_subagent") == false)
        #expect(childToolNames.contains("write_file") == false)
    }

    // MARK: - Helpers

    @MainActor
    private struct Fixture {
        let directory: URL
        let store: ConversationStore
        let manager: ConversationManager
        let messages: DefaultMessageManager
        let toolManager: SendToolManagerSpy
        let loop: SendLoopSpy

        func makeConversation(title: String, parentID: UUID? = nil) async throws -> UUID {
            try await manager.createConversationAndWait(
                title: title, projectPath: nil, modelID: nil, parentConversationID: parentID
            )
        }

        @discardableResult
        func seedDelegation(
            rootID: UUID,
            label: String,
            name: String?,
            jobID: String,
            status: ToolJobStatus
        ) async throws -> UUID {
            let childID = try await makeConversation(title: label, parentID: rootID)
            let payload = SubagentTimeline.Payload(
                label: label,
                parentConversationID: rootID,
                childConversationID: childID,
                jobID: jobID,
                name: name
            )
            messages.insertMessage(
                SubagentTimeline.message(conversationID: rootID, turnID: nil, payload: payload),
                to: rootID
            )
            let job = ToolJob(
                conversationID: rootID,
                toolCall: KitAgentTool.ToolCall(id: jobID, name: "run_subagent", arguments: "{}"),
                status: status,
                createdAt: Date(timeIntervalSince1970: 1_760_000_000),
                startedAt: Date(timeIntervalSince1970: 1_760_000_001)
            )
            toolManager.jobsByConversation[rootID, default: []].append(job)
            return childID
        }

        func executeTool(
            conversationID: UUID,
            arguments: [String: String],
            coordinator: SubagentInboxCoordinator? = nil
        ) async throws -> ToolCallResult {
            let tool = SendSubagentMessageTool(
                conversations: manager,
                messages: messages,
                toolManager: toolManager,
                coordinator: coordinator
            )
            var parsed: [String: ToolArgument] = [:]
            for (key, value) in arguments {
                parsed[key] = ToolArgument(value)
            }
            let context = ToolExecutionContext(
                jobID: "job-send",
                conversationID: conversationID,
                turnID: nil
            )
            return try await tool.executeResult(context: context, arguments: parsed)
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: directory)
        }

        private struct TimeoutError: Error {}

        func waitUntil(
            timeout: TimeInterval = 5,
            _ condition: @MainActor () async -> Bool
        ) async throws {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if await condition() { return }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            throw TimeoutError()
        }
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SendSubagentMessageToolTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try ConversationStore(databaseRootURL: directory)
        let messages = DefaultMessageManager()
        let manager = ConversationManager(
            store: store, dataDirectory: directory, messageManager: messages
        )
        return Fixture(
            directory: directory,
            store: store,
            manager: manager,
            messages: messages,
            toolManager: SendToolManagerSpy(),
            loop: SendLoopSpy()
        )
    }
}

@MainActor
private final class SendLoopSpy: AgentLoopProviding {
    var running: Set<UUID> = []
    var suppressed: Set<UUID> = []
    var runTurnCalls: [UUID] = []

    func runTurn(in conversationID: UUID) async throws -> AgentLoopOutcome {
        runTurnCalls.append(conversationID)
        return .completed
    }
    func resumeTurn(
        in conversationID: UUID,
        request: AgentTurnResumeRequest
    ) async throws -> AgentLoopOutcome { .completed }
    func cancelTurn(in conversationID: UUID) {}
    func state(for conversationID: UUID) -> AgentLoopState {
        running.contains(conversationID) ? .running : .idle
    }
    func suspension(for conversationID: UUID) -> AgentLoopSuspension? { nil }
    func isRunning(for conversationID: UUID) -> Bool { running.contains(conversationID) }
    func currentTurnID(for conversationID: UUID) -> UUID? { nil }
    func isAutoReplySuppressed(for conversationID: UUID) -> Bool {
        suppressed.contains(conversationID)
    }
    func setAutoReplySuppressed(_ suppressed: Bool, for conversationID: UUID) {
        if suppressed {
            self.suppressed.insert(conversationID)
        } else {
            self.suppressed.remove(conversationID)
        }
    }
    func setLifecycleHooks(_ hooks: (any LifecycleHooksProviding)?) {}
}

// MARK: - Stubs

private struct StubTool: SuperAgentTool, @unchecked Sendable {
    let name: String
    let capability: ToolExecutionCapability

    var executionCapability: ToolExecutionCapability { capability }

    func description(for language: LanguagePreference) -> String { name }
    func inputSchema(for language: LanguagePreference) -> [String: Any] {
        ["type": "object", "properties": [String: Any]()]
    }
    func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .low }
    func displayDescription(for arguments: [String: ToolArgument]) -> String { name }
    func execute(arguments: [String: ToolArgument]) async throws -> String { "" }
}

@MainActor
private final class SendToolManagerSpy: ToolManagerProviding {
    var jobsByConversation: [UUID: [ToolJob]] = [:]

    func addToolManagerObserver(
        _ callback: @escaping (ToolManagerEvent) -> Void
    ) -> any ToolManagerObserverHandle {
        NoopSendObserverHandle()
    }
    func addToolJobObserver(
        _ callback: @escaping (ToolJobEvent) -> Void
    ) -> any ToolJobObserverHandle {
        NoopSendObserverHandle()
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
    func jobs(forConversationID conversationID: UUID) -> [ToolJob] {
        jobsByConversation[conversationID] ?? []
    }
    func toolCalls(for turnID: UUID) async -> [ToolCallRecord] { [] }
    func toolCallResult(for toolCallID: String) async -> ToolCallResult? { nil }
    func deleteToolCalls(for conversationID: UUID) async {}
}

private final class NoopSendObserverHandle: ToolManagerObserverHandle, ToolJobObserverHandle {
    func cancel() {}
}
