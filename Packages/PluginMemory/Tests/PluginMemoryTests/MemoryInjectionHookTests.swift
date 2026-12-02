import Foundation
import KitLLM
import ProviderLifecycleHooks
import ProviderMessage
import Testing

@testable import PluginMemory

/// 锁定 #1321 willSendToLLM 注入：有界索引插在最新 user 之前、预算受控、
/// 预取召回只注入一次、无 user 锚点时追加到末尾。
@Suite("Memory Injection Hook")
@MainActor
struct MemoryInjectionHookTests {

    private let conversationID = UUID()

    private func makeStorage() -> (MemoryFileStorage, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("memory-hook-\(UUID().uuidString)")
        return (MemoryFileStorage(rootURL: url), url)
    }

    private func makeHook(
        storage: MemoryFileStorage,
        userText: String = ""
    ) -> MemoryLifecycleHooks {
        let resident = MemoryResidentContext(
            storage: storage,
            snapshot: { [conversationID] id in
                guard id == conversationID, !userText.isEmpty else { return [] }
                return [Message(conversationID: id, role: .user, content: userText)]
            },
            projectPath: { _ in nil },
            ttl: 3_600
        )
        let scheduler = MemoryExtractionScheduler(
            storage: storage,
            snapshot: { _ in [] },
            resolveRoute: { _ in nil },
            complete: { _ in LLMResponse(content: "[]") },
            didMutate: {}
        )
        return MemoryLifecycleHooks(scheduler: scheduler, resident: resident)
    }

    private func messages() -> [LLMMessage] {
        [
            LLMMessage(role: .user, content: "first question"),
            LLMMessage(role: .assistant, content: "first answer"),
            LLMMessage(role: .user, content: "second question"),
        ]
    }

    @Test("索引注入在最新 user 消息之前")
    func injectsIndexBeforeLastUserMessage() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "editor", type: .user, name: "Editor choice", description: "prefers VS Code",
            content: "body", scope: .global, projectPath: nil
        )
        let hook = makeHook(storage: storage)
        let context = WillSendToLLMContext(messages: messages(), conversationID: conversationID)

        let result = await hook.willSendToLLM(context)
        #expect(result.messages.count == 4)
        #expect(result.messages[2].role == .system)
        #expect(result.messages[2].content.contains("Memory Index"))
        #expect(result.messages[2].content.contains("Editor choice"))
        #expect(result.messages[3].content == "second question")
    }

    @Test("预取召回只注入一次")
    func consumesPrefetchedRecallOnce() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "editor", type: .user, name: "Editor choice", description: "prefers VS Code",
            content: "Uses VS Code with dark themes.", scope: .global, projectPath: nil
        )
        let hook = makeHook(storage: storage, userText: "Which editor does the user prefer?")
        hook.turnStarted(TurnLifecycleContext(conversationID: conversationID, turnID: UUID()))
        // 等待预取任务完成。
        for _ in 0..<200 {
            await Task.yield()
        }

        let context = WillSendToLLMContext(messages: messages(), conversationID: conversationID)
        let first = await hook.willSendToLLM(context)
        let injected = first.messages.dropLast().filter { $0.role == .system }
        #expect(injected.contains { $0.content.contains("Relevant Memories") })
        #expect(injected.contains { $0.content.contains("Uses VS Code") })

        let second = await hook.willSendToLLM(context)
        #expect(!second.messages.contains { $0.role == .system && $0.content.contains("Relevant Memories") })
    }

    @Test("注入内容遵守 token 预算")
    func respectsTokenBudget() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        for index in 0..<30 {
            _ = try await storage.save(
                id: "m\(index)", type: .user, name: "Memory \(index)",
                description: String(repeating: "detail ", count: 6),
                content: "body", scope: .global, projectPath: nil
            )
        }
        let hook = makeHook(storage: storage)
        let budget = 100
        let context = WillSendToLLMContext(
            messages: messages(), conversationID: conversationID, injectedContentTokenBudget: budget
        )
        let result = await hook.willSendToLLM(context)
        let injected = result.messages.filter { $0.role == .system }
        #expect(injected.count == 1)
        #expect(injected[0].content.count <= budget * 4)
    }

    @Test("没有 user 锚点时注入追加到末尾")
    func appendsWhenNoUserAnchor() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "editor", type: .user, name: "Editor choice", description: "prefers VS Code",
            content: "body", scope: .global, projectPath: nil
        )
        let hook = makeHook(storage: storage)
        let context = WillSendToLLMContext(
            messages: [LLMMessage(role: .assistant, content: "answer")],
            conversationID: conversationID
        )
        let result = await hook.willSendToLLM(context)
        #expect(result.messages.count == 2)
        #expect(result.messages.last?.content.contains("Memory Index") == true)
    }
}
