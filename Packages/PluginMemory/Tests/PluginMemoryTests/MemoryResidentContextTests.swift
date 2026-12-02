import Foundation
import ProviderMessage
import Testing

@testable import PluginMemory

/// 锁定 #1321 常驻索引与回合开始预取：按项目分域、只消费就绪结果、
/// 写入后失效重建。
@Suite("Memory Resident Context")
@MainActor
struct MemoryResidentContextTests {

    private let conversationID = UUID()
    private let projectA = "/tmp/memory-resident-A"
    private let projectB = "/tmp/memory-resident-B"

    private func makeStorage() -> (MemoryFileStorage, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("memory-resident-\(UUID().uuidString)")
        return (MemoryFileStorage(rootURL: url), url)
    }

    private func makeContext(
        storage: MemoryFileStorage,
        projectPath: String?,
        userText: String = "",
        ttl: TimeInterval = 3_600
    ) -> MemoryResidentContext {
        MemoryResidentContext(
            storage: storage,
            snapshot: { [self] id in
                userText.isEmpty ? [] : [
                    Message(conversationID: id, role: .user, content: userText),
                ]
            },
            projectPath: { _ in projectPath },
            ttl: ttl
        )
    }

    @Test("索引包含全局与会话项目的记忆，不含其它项目")
    func indexIncludesGlobalAndCurrentProjectOnly() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "global-one", type: .user, name: "Global One", description: "g",
            content: "g", scope: .global, projectPath: nil
        )
        _ = try await storage.save(
            id: "proj-a", type: .project, name: "Project A", description: "a",
            content: "a", scope: .project, projectPath: projectA
        )
        _ = try await storage.save(
            id: "proj-b", type: .project, name: "Project B", description: "b",
            content: "b", scope: .project, projectPath: projectB
        )
        let context = makeContext(storage: storage, projectPath: projectA)

        let text = try #require(await context.indexText(for: conversationID, budgetTokens: nil))
        #expect(text.contains("Global One"))
        #expect(text.contains("Project A"))
        #expect(!text.contains("Project B"))
    }

    @Test("预取结果只在就绪后消费一次")
    func prefetchIsConsumedOnce() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "editor", type: .user, name: "Editor choice", description: "prefers VS Code",
            content: "Uses VS Code with dark themes.", scope: .global, projectPath: nil
        )
        let context = makeContext(storage: storage, projectPath: nil, userText: "Which editor does the user prefer?")

        await context.prefetch(for: conversationID)
        let recall = try #require(context.consumePrefetch(for: conversationID))
        #expect(recall.contains("Editor choice"))
        #expect(recall.contains("Uses VS Code"))
        #expect(context.consumePrefetch(for: conversationID) == nil)
    }

    @Test("未预取或无关查询时不产生召回内容")
    func prefetchNotReadyReturnsNil() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "editor", type: .user, name: "Editor choice", description: "prefers VS Code",
            content: "body", scope: .global, projectPath: nil
        )
        let unrelated = makeContext(storage: storage, projectPath: nil, userText: "今天天气怎么样")
        #expect(unrelated.consumePrefetch(for: conversationID) == nil)
        await unrelated.prefetch(for: conversationID)
        #expect(unrelated.consumePrefetch(for: conversationID) == nil)
    }

    @Test("invalidate 之后索引重建，能看到新写入的记忆")
    func invalidateRefreshesIndex() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let context = makeContext(storage: storage, projectPath: nil)
        #expect(await context.indexText(for: conversationID, budgetTokens: nil) == nil)

        _ = try await storage.save(
            id: "late", type: .user, name: "Late Memory", description: "d",
            content: "c", scope: .global, projectPath: nil
        )
        // 缓存 TTL 内不重建。
        #expect(await context.indexText(for: conversationID, budgetTokens: nil) == nil)

        context.invalidate()
        let text = try #require(await context.indexText(for: conversationID, budgetTokens: nil))
        #expect(text.contains("Late Memory"))
    }
}
