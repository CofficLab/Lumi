import Foundation
import KitAgentTool
import ProviderConversation
import ProviderMessage
import ProviderToolManager
import Testing
@testable import PluginConversationManager
@testable import PluginSubagent

/// #1328 Task 3：`list_subagents` 把注册表派生的树渲染成面向模型的紧凑表。
///
/// 契约：每个子代理一行（名字、Job 状态、耗时、可用方式、任务标签），
/// 状态取实时 Job；非终态标 `contactable`，终态标 `resumable`；耗时从
/// `startedAt`（未开始时取 `createdAt`）算到 `completedAt`（运行中算到
/// 当前时刻）；只列当前树，别树成员不可见；树为空返回空结果文案；
/// 上下文会话不存在时抛 `ToolExecutionError`。
@MainActor
@Suite(.serialized)
struct ListSubagentsToolTests {

    private static let base = Date(timeIntervalSince1970: 1_760_000_000)

    @Test("列出树内每个子代理：名字、状态、耗时、可用方式与任务标签")
    func listsMembersWithLiveFields() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        try await fixture.seedDelegation(
            rootID: rootID, label: "Explore auth flow", name: "explorer", jobID: "job-explore",
            status: .running, createdAt: Self.base, startedAt: Self.base.addingTimeInterval(10)
        )
        try await fixture.seedDelegation(
            rootID: rootID, label: "Draft summary", name: "writer", jobID: "job-write",
            status: .completed, createdAt: Self.base, startedAt: Self.base.addingTimeInterval(20),
            completedAt: Self.base.addingTimeInterval(86)
        )

        let result = try await fixture.executeTool(
            conversationID: rootID,
            now: Self.base.addingTimeInterval(144)
        )
        let text = result.content
        #expect(result.isError == false)
        #expect(text.contains("(2 subagents"))
        #expect(text.contains("root: lead"))

        let explorerRow = try #require(row(in: text, named: "explorer"))
        #expect(explorerRow.contains("running"))
        #expect(explorerRow.contains("2m 14s"))
        #expect(explorerRow.contains("contactable"))
        #expect(explorerRow.contains("Explore auth flow"))

        let writerRow = try #require(row(in: text, named: "writer"))
        #expect(writerRow.contains("completed"))
        #expect(writerRow.contains("1m 06s"))
        #expect(writerRow.contains("resumable"))
        #expect(writerRow.contains("Draft summary"))
    }

    @Test("可用方式跟随 Job 生命周期：非终态可联系，终态可恢复")
    func availabilityFollowsJobLifecycle() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let lifecycle: [(name: String, status: ToolJobStatus, expected: String)] = [
            ("alpha", .queued, "contactable"),
            ("bravo", .waitingForUser, "contactable"),
            ("charlie", .failed, "resumable"),
            ("delta", .cancelled, "resumable"),
            ("echo", .timedOut, "resumable"),
        ]
        for entry in lifecycle {
            try await fixture.seedDelegation(
                rootID: rootID, label: "Task \(entry.name)", name: entry.name,
                jobID: "job-\(entry.name)", status: entry.status,
                createdAt: Self.base, startedAt: Self.base, completedAt: Self.base.addingTimeInterval(5)
            )
        }

        let text = try await fixture.executeTool(conversationID: rootID, now: Self.base.addingTimeInterval(5)).content
        for entry in lifecycle {
            let row = try #require(row(in: text, named: entry.name))
            #expect(row.contains(entry.expected), "\(entry.name) should be \(entry.expected)")
        }
    }

    @Test("空树返回空结果文案并指向 run_subagent")
    func emptyTreeReturnsNoSubagentsMessage() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")

        let text = try await fixture.executeTool(conversationID: rootID, now: Self.base).content
        #expect(text.hasPrefix("No subagents"))
        #expect(text.contains("run_subagent"))
    }

    @Test("从任一子会话调用都列出整棵树")
    func listsWholeTreeFromChildConversation() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1",
            status: .running, createdAt: Self.base, startedAt: Self.base
        )

        let text = try await fixture.executeTool(
            conversationID: explorer, now: Self.base.addingTimeInterval(30)
        ).content
        #expect(text.contains("root: lead"))
        #expect(row(in: text, named: "explorer") != nil)
        #expect(row(in: text, named: "explorer")?.contains("Explore") == true)
    }

    @Test("其他树的成员不出现在本树清单里")
    func otherTreesAreNotListed() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootA = try await fixture.makeConversation(title: "Root A")
        let rootB = try await fixture.makeConversation(title: "Root B")
        try await fixture.seedDelegation(
            rootID: rootA, label: "Alpha task", name: "alpha", jobID: "job-a",
            status: .running, createdAt: Self.base, startedAt: Self.base
        )
        try await fixture.seedDelegation(
            rootID: rootB, label: "Bravo task", name: "bravo", jobID: "job-b",
            status: .running, createdAt: Self.base, startedAt: Self.base
        )

        let text = try await fixture.executeTool(conversationID: rootA, now: Self.base.addingTimeInterval(10)).content
        #expect(row(in: text, named: "alpha") != nil)
        #expect(row(in: text, named: "bravo") == nil)
        #expect(text.contains("bravo") == false)
        #expect(text.contains("(1 subagent,"))
    }

    @Test("上下文会话不存在时抛 ToolExecutionError 而不是返回失败字符串")
    func unavailableConversationThrows() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }

        do {
            _ = try await fixture.executeTool(conversationID: UUID(), now: Self.base)
            Issue.record("expected ToolExecutionError for a missing conversation")
        } catch let error as ToolExecutionError {
            guard case .executionFailed(let toolName, let reason) = error else {
                Issue.record("unexpected error shape: \(error)")
                return
            }
            #expect(toolName == ListSubagentsTool.toolName)
            #expect(reason.contains("no longer available"))
        }
    }

    @Test("尚未开始的队列成员从创建时间起计时")
    func queuedMemberElapsedCountsFromCreation() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        try await fixture.seedDelegation(
            rootID: rootID, label: "Pending", name: "pending", jobID: "job-q",
            status: .queued, createdAt: Self.base
        )

        let text = try await fixture.executeTool(conversationID: rootID, now: Self.base.addingTimeInterval(30)).content
        let row = try #require(row(in: text, named: "pending"))
        #expect(row.contains("queued"))
        #expect(row.contains("30s"))
        #expect(row.contains("contactable"))
    }

    @Test("工具声明的名字、只读能力与 schema 形状")
    func toolShape() throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let tool = ListSubagentsTool(
            conversations: fixture.manager,
            messages: fixture.messages,
            toolManager: fixture.toolManager
        )
        #expect(tool.name == "list_subagents")
        #expect(ListSubagentsTool.toolName == tool.name)
        #expect(tool.executionCapability == .parallelReadOnly)
        let schema = tool.inputSchema(for: .english)
        #expect(schema["type"] as? String == "object")
        let description = tool.description(for: .english)
        #expect(description.contains("\"lead\""))
        #expect(description.contains("contactable"))
        #expect(description.contains("resumable"))
    }

    // MARK: - Helpers

    /// 取以 `name` 开头的行（列间以空格分隔，名字列不补零）。
    private func row(in text: String, named name: String) -> String? {
        text.split(separator: "\n")
            .map(String.init)
            .first { $0.hasPrefix(name + " ") }
    }

    @MainActor
    private struct Fixture {
        let directory: URL
        let manager: ConversationManager
        let messages: DefaultMessageManager
        let toolManager: ListToolManagerSpy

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
            status: ToolJobStatus,
            createdAt: Date,
            startedAt: Date? = nil,
            completedAt: Date? = nil,
            updatedAt: Date? = nil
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
                createdAt: createdAt,
                startedAt: startedAt,
                updatedAt: updatedAt ?? createdAt,
                completedAt: completedAt
            )
            toolManager.jobsByConversation[rootID, default: []].append(job)
            return childID
        }

        func executeTool(conversationID: UUID, now: Date) async throws -> ToolCallResult {
            let tool = ListSubagentsTool(
                conversations: manager,
                messages: messages,
                toolManager: toolManager,
                now: { now }
            )
            let context = ToolExecutionContext(
                jobID: "job-list",
                conversationID: conversationID,
                turnID: nil
            )
            return try await tool.executeResult(context: context, arguments: [:])
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func makeFixture() throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ListSubagentsToolTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = try ConversationStore(databaseRootURL: directory)
        let messages = DefaultMessageManager()
        let manager = ConversationManager(
            store: store, dataDirectory: directory, messageManager: messages
        )
        return Fixture(
            directory: directory,
            manager: manager,
            messages: messages,
            toolManager: ListToolManagerSpy()
        )
    }
}

// MARK: - Spies

@MainActor
private final class ListToolManagerSpy: ToolManagerProviding {
    var jobsByConversation: [UUID: [ToolJob]] = [:]

    func addToolManagerObserver(
        _ callback: @escaping (ToolManagerEvent) -> Void
    ) -> any ToolManagerObserverHandle {
        NoopListObserverHandle()
    }
    func addToolJobObserver(
        _ callback: @escaping (ToolJobEvent) -> Void
    ) -> any ToolJobObserverHandle {
        NoopListObserverHandle()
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

private final class NoopListObserverHandle: ToolManagerObserverHandle, ToolJobObserverHandle {
    func cancel() {}
}
