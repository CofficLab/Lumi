import Foundation
import KitLLM
import ProviderLifecycleHooks
import ProviderMessage
import Testing

@testable import PluginMemory

/// 锁定 #1321 后台抽取调度：完成回合触发、快速回合合并、失败不传播、
/// 重试有上限、skip 生效、抽取走 utility 路由、与既有记忆去重。
@Suite("Memory Extraction Scheduler")
@MainActor
struct MemoryExtractionSchedulerTests {

    @MainActor
    private final class Recorder {
        var requests: [LLMRequest] = []
        var responses: [Result<String, Error>] = []
        var gated = false
        private var gate: CheckedContinuation<Void, Never>?

        func releaseGate() {
            gated = false
            gate?.resume()
            gate = nil
        }

        func complete(_ request: LLMRequest) async throws -> LLMResponse {
            requests.append(request)
            if gated {
                await withCheckedContinuation { gate = $0 }
            }
            guard !responses.isEmpty else { return LLMResponse(content: "[]") }
            switch responses.removeFirst() {
            case .success(let content):
                return LLMResponse(content: content)
            case .failure(let error):
                throw error
            }
        }
    }

    private let conversationID = UUID()
    private let turn1 = UUID()
    private let turn2 = UUID()
    private let projectPath: String? = nil

    private func makeStorage() -> (MemoryFileStorage, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("memory-extraction-\(UUID().uuidString)")
        return (MemoryFileStorage(rootURL: url), url)
    }

    private func turnMessages(turnID: UUID, user: String, assistant: String) -> [Message] {
        [
            Message(conversationID: conversationID, role: .user, content: user, turnID: turnID),
            Message(conversationID: conversationID, role: .assistant, content: assistant, turnID: turnID),
        ]
    }

    private func makeScheduler(
        storage: MemoryFileStorage,
        messages: [Message],
        recorder: Recorder,
        route: MemoryExtractionScheduler.Route? = MemoryExtractionScheduler.Route(
            providerID: "test-provider", modelID: "test-model",
            modelName: "test-model", projectPath: nil
        ),
        didMutate: @escaping () -> Void = {}
    ) -> MemoryExtractionScheduler {
        MemoryExtractionScheduler(
            storage: storage,
            snapshot: { _ in messages },
            resolveRoute: { _ in route },
            complete: { try await recorder.complete($0) },
            didMutate: didMutate
        )
    }

    private func substantialMessages() -> [Message] {
        [
            turnMessages(
                turnID: turn1,
                user: "I always edit with VS Code and prefer dark themes in every project.",
                assistant: "Noted: you use VS Code and prefer dark themes across projects."
            ),
            turnMessages(
                turnID: turn2,
                user: "Also, please keep replies short and direct in all future answers.",
                assistant: "Understood: replies will stay short and direct."
            ),
        ].flatMap { $0 }
    }

    @Test("completed 回合抽取候选并写入存储")
    func completedTurnSavesExtractedMemories() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        recorder.responses = [.success("""
        [{"type":"user","name":"Editor choice","description":"prefers VS Code","content":"Uses VS Code with dark themes."}]
        """)]
        var mutated = 0
        let scheduler = makeScheduler(
            storage: storage, messages: substantialMessages(),
            recorder: recorder, didMutate: { mutated += 1 }
        )

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        await task?.value

        let items = try await storage.list(scope: .global, projectPath: nil)
        #expect(items.count == 1)
        #expect(items.first?.name == "Editor choice")
        #expect(mutated == 1)
    }

    @Test("快速连续回合合并：进行中只跑一个任务，结束后补跑最新回合")
    func rapidTurnsCoalesce() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        recorder.gated = true
        recorder.responses = [.success("[]"), .success("[]")]
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder)

        let first = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        for _ in 0..<200 where recorder.requests.isEmpty {
            await Task.yield()
        }
        #expect(recorder.requests.count == 1)

        let second = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn2, endReason: .completed)
        )
        #expect(second == nil)

        recorder.releaseGate()
        await first?.value

        #expect(recorder.requests.count == 2)
        let secondInput = try #require(recorder.requests.last?.messages.last?.content)
        #expect(secondInput.contains("keep replies short and direct"))
    }

    @Test("失败 / 取消 / 挂起回合不抽取")
    func nonCompletedTurnsDoNotExtract() async {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder)

        for reason in [TurnEndReason.failed, .cancelled, .suspended] {
            let task = scheduler.handleTurnFinished(
                TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: reason)
            )
            #expect(task == nil)
            await task?.value
        }
        #expect(recorder.requests.isEmpty)
    }

    @Test("抽取失败不传播且重试有上限")
    func extractionFailureIsBoundedAndSwallowed() async {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        let error = NSError(domain: "test", code: 1)
        recorder.responses = [.failure(error), .failure(error), .failure(error)]
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder)

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        await task?.value

        #expect(recorder.requests.count == MemoryExtractionScheduler.maximumAttempts)
        let items = (try? await storage.list(scope: .global, projectPath: nil)) ?? []
        #expect(items.isEmpty)
    }

    @Test("skip 只跳过下一次完成回合的抽取")
    func skipsWhenRequested() async {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        recorder.responses = [.success("[]")]
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder)

        scheduler.skipNextExtraction(conversationID: conversationID)
        let skipped = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        #expect(skipped == nil)
        #expect(recorder.requests.isEmpty)

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn2, endReason: .completed)
        )
        await task?.value
        #expect(recorder.requests.count == 1)
    }

    @Test("与既有同名记忆去重：更新原条目而非新增")
    func deduplicatesAgainstExistingMemories() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try await storage.save(
            id: "keep-me", type: .user, name: "Editor Choice",
            description: "old", content: "old body", scope: .global, projectPath: nil
        )
        let recorder = Recorder()
        recorder.responses = [.success("""
        [{"type":"user","name":"editor  choice","description":"new","content":"new body"}]
        """)]
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder)

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        await task?.value

        let items = try await storage.list(scope: .global, projectPath: nil)
        #expect(items.count == 1)
        #expect(items.first?.id == "keep-me")
        #expect(items.first?.content == "new body")
    }

    @Test("抽取请求使用解析出的 utility 模型路由")
    func routesToUtilityModel() async throws {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        recorder.responses = [.success("[]")]
        let route = MemoryExtractionScheduler.Route(
            providerID: "p", modelID: "flash", modelName: "flash", projectPath: nil
        )
        let scheduler = makeScheduler(storage: storage, messages: substantialMessages(), recorder: recorder, route: route)

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        await task?.value

        let request = try #require(recorder.requests.first)
        #expect(request.providerID == "p")
        #expect(request.model == "flash")
        #expect(request.modelID?.modelID == "flash")
    }

    @Test("无实质内容的回合不抽取")
    func nonSubstantiveTurnSkipsExtraction() async {
        let (storage, root) = makeStorage()
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = Recorder()
        let messages = turnMessages(turnID: turn1, user: "hi", assistant: "ok")
        let scheduler = makeScheduler(storage: storage, messages: messages, recorder: recorder)

        let task = scheduler.handleTurnFinished(
            TurnLifecycleContext(conversationID: conversationID, turnID: turn1, endReason: .completed)
        )
        await task?.value
        #expect(recorder.requests.isEmpty)
    }
}
