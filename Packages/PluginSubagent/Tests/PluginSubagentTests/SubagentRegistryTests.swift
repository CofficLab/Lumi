import Foundation
import KitAgentTool
import KitLLM
import ProviderAgentLoop
import ProviderConversation
import ProviderMessage
import ProviderToolManager
import Testing
@testable import PluginConversationManager
@testable import PluginSubagent

/// #1328 Task 2：`SubagentRegistry` 从已持久化的 `run_subagent` Job 与
/// 卡片载荷派生树，按名字解析成员。
///
/// 契约：树的根沿 `parentConversationID` 上溯得到，名字 `lead` 恒指向根；
/// 成员必须在根会话里有 run_subagent Job、有带名字的卡片载荷、子会话仍存在
/// 且挂在同一根下；别的树的成员、已删除的子会话、缺名旧卡片、缺 Job 的
/// 悬空载荷都不是可寻址成员。注册表不持有缓存，重启后从同一份数据重建。
@MainActor
@Suite(.serialized)
struct SubagentRegistryTests {

    // MARK: - 派生

    @Test("从 Job 与载荷派生成员：名字、子会话、Job、标签、状态")
    func membersDerivedFromJobsAndPayloads() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")

        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-explore", status: .running
        )
        let researcher = try await fixture.seedDelegation(
            rootID: rootID, label: "Research", name: "researcher", jobID: "job-research", status: .completed
        )

        let registry = fixture.makeRegistry()
        let members = try await registry.members(inTreeOf: rootID)

        #expect(Set(members.map(\.name)) == ["explorer", "researcher"])
        let explorerMember = try #require(members.first { $0.name == "explorer" })
        #expect(explorerMember.conversationID == explorer.childID)
        #expect(explorerMember.parentConversationID == rootID)
        #expect(explorerMember.jobID == "job-explore")
        #expect(explorerMember.label == "Explore")
        #expect(explorerMember.status == .running)
        let researcherMember = try #require(members.first { $0.name == "researcher" })
        #expect(researcherMember.status == .completed)
    }

    @Test("lead 恒指向树的根，从根或任一子会话解析结果一致")
    func leadResolvesToTreeRoot() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let child = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1"
        )
        let registry = fixture.makeRegistry()
        let fromRoot = try await registry.resolve(name: "lead", inTreeOf: rootID)
        let fromChild = try await registry.resolve(name: "lead", inTreeOf: child.childID)
        #expect(fromRoot == .lead(conversationID: rootID))
        #expect(fromChild == .lead(conversationID: rootID))
    }

    @Test("同一棵树内从任意成员出发都能按名字解析到成员")
    func nameResolvesWithinTreeFromAnyMember() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1"
        )
        let researcher = try await fixture.seedDelegation(
            rootID: rootID, label: "Research", name: "researcher", jobID: "job-2"
        )
        let registry = fixture.makeRegistry()

        for origin in [rootID, explorer.childID, researcher.childID] {
            let address = try await registry.resolve(name: "explorer", inTreeOf: origin)
            guard case .member(let member) = address else {
                Issue.record("expected member resolution from \(origin)")
                continue
            }
            #expect(member.conversationID == explorer.childID)
            #expect(member.parentConversationID == rootID)
        }
    }

    // MARK: - 拒绝

    @Test("其他树的成员不能按名字解析进本树")
    func foreignTreeMembersAreNotVisible() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootA = try await fixture.makeConversation(title: "Root A")
        let rootB = try await fixture.makeConversation(title: "Root B")
        _ = try await fixture.seedDelegation(
            rootID: rootA, label: "Explore", name: "explorer", jobID: "job-a"
        )
        _ = try await fixture.seedDelegation(
            rootID: rootB, label: "Research", name: "researcher", jobID: "job-b"
        )
        let registry = fixture.makeRegistry()

        let foreignNames = try await registry.members(inTreeOf: rootA).map(\.name)
        #expect(foreignNames == ["explorer"])
        await #expect(throws: SubagentRegistryError.unknownName("researcher")) {
            _ = try await registry.resolve(name: "researcher", inTreeOf: rootA)
        }
    }

    @Test("已删除的子会话不再是可寻址成员")
    func deletedChildIsNotAddressable() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1"
        )
        fixture.manager.deleteConversation(id: explorer.childID)
        // 删库行是异步级联，等真实存储里消失后再派生注册表。
        try await fixture.waitUntil {
            await fixture.store.fetchConversation(id: explorer.childID) == nil
        }

        let registry = fixture.makeRegistry()
        let members = try await registry.members(inTreeOf: rootID)
        #expect(members.isEmpty)
        await #expect(throws: SubagentRegistryError.unknownName("explorer")) {
            _ = try await registry.resolve(name: "explorer", inTreeOf: rootID)
        }
    }

    @Test("缺名旧卡片、缺 Job 的悬空载荷、缺载荷的 Job 都不是可寻址成员")
    func legacyAndUnpairedEntriesAreSkipped() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")

        // 缺名旧卡片：子会话存在，但载荷 name 为 nil。
        _ = try await fixture.seedDelegation(
            rootID: rootID, label: "Legacy", name: nil, jobID: "job-legacy"
        )
        // 缺 Job 的悬空载荷：只有卡片，没有对应 run_subagent Job。
        let orphanChild = try await fixture.makeConversation(title: "Orphan", parentID: rootID)
        fixture.insertCard(
            rootID: rootID, label: "Orphan", name: "orphan", childID: orphanChild, jobID: "job-orphan"
        )
        // 缺载荷的 Job：只有 Job，没有卡片。
        fixture.addJob(conversationID: rootID, jobID: "job-bare", name: "run_subagent", status: .running)
        // 唯一完整条目。
        _ = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1"
        )

        let registry = fixture.makeRegistry()
        let names = try await registry.members(inTreeOf: rootID).map(\.name)
        #expect(names == ["explorer"])
    }

    @Test("同树内重名（脏数据）解析时报歧义")
    func ambiguousDuplicateNamesAreRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        _ = try await fixture.seedDelegation(
            rootID: rootID, label: "First", name: "explorer", jobID: "job-1"
        )
        _ = try await fixture.seedDelegation(
            rootID: rootID, label: "Second", name: "explorer", jobID: "job-2"
        )
        let registry = fixture.makeRegistry()

        let members = try await registry.members(inTreeOf: rootID)
        #expect(members.count == 2)
        await #expect(throws: SubagentRegistryError.ambiguousName("explorer")) {
            _ = try await registry.resolve(name: "explorer", inTreeOf: rootID)
        }
    }

    @Test("不存在的会话上溯时报 conversationNotFound")
    func missingConversationIsRejected() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let missingID = UUID()

        await #expect(throws: SubagentRegistryError.conversationNotFound(missingID)) {
            _ = try await fixture.makeRegistry().treeRoot(for: missingID)
        }
    }

    // MARK: - 重建

    @Test("注册表不持有缓存，重启后从同一份持久化数据重建")
    func rebuiltRegistryUsesOnlyDurableData() async throws {
        let fixture = try makeFixture()
        defer { fixture.cleanup() }
        let rootID = try await fixture.makeConversation(title: "Root")
        let explorer = try await fixture.seedDelegation(
            rootID: rootID, label: "Explore", name: "explorer", jobID: "job-1"
        )

        let before = try await fixture.makeRegistry().resolve(name: "explorer", inTreeOf: rootID)
        #expect(before.conversationID == explorer.childID)

        let after = try await fixture.makeRegistry().resolve(name: "explorer", inTreeOf: rootID)
        #expect(after == before)
    }

    // MARK: - Helpers

    @MainActor
    private struct Fixture {
        let directory: URL
        let store: ConversationStore
        let manager: ConversationManager
        let messages: DefaultMessageManager
        let toolManager: RegistryToolManagerSpy

        func makeRegistry() -> SubagentRegistry {
            SubagentRegistry(
                conversations: manager,
                messages: messages,
                toolManager: toolManager
            )
        }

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
            status: ToolJobStatus = .running
        ) async throws -> (childID: UUID, jobID: String) {
            let childID = try await makeConversation(title: label, parentID: rootID)
            insertCard(
                rootID: rootID, label: label, name: name, childID: childID, jobID: jobID
            )
            addJob(conversationID: rootID, jobID: jobID, name: "run_subagent", status: status)
            return (childID, jobID)
        }

        func insertCard(rootID: UUID, label: String, name: String?, childID: UUID, jobID: String) {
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
        }

        func addJob(
            conversationID: UUID,
            jobID: String,
            name: String,
            status: ToolJobStatus
        ) {
            let job = ToolJob(
                conversationID: conversationID,
                toolCall: KitAgentTool.ToolCall(id: jobID, name: name, arguments: "{}"),
                status: status
            )
            toolManager.jobsByConversation[conversationID, default: []].append(job)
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
            .appendingPathComponent("SubagentRegistryTests-\(UUID().uuidString)", isDirectory: true)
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
            toolManager: RegistryToolManagerSpy()
        )
    }
}

// MARK: - Spies

@MainActor
private final class RegistryToolManagerSpy: ToolManagerProviding {
    var jobsByConversation: [UUID: [ToolJob]] = [:]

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
    func jobs(forConversationID conversationID: UUID) -> [ToolJob] {
        jobsByConversation[conversationID] ?? []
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
