import Foundation
import KitAgentTool
import ProviderToolManager
import Testing
@testable import PluginToolManager

/// 门闩：测试线程通过 `open()` 放行，worker 通过 `wait()` 挂起，无超时轮询。
private final class Latch: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var continuations: [CheckedContinuation<Void, Never>] = []

    func open() {
        lock.lock()
        isOpen = true
        let pending = continuations
        continuations.removeAll()
        lock.unlock()
        for continuation in pending {
            continuation.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
                return
            }
            continuations.append(continuation)
            lock.unlock()
        }
    }
}

private final class UpsertRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var records: [ToolJobRecord] = []
    private var onMainThreadFlags: [Bool] = []
    private(set) var completedCount = 0
    private var activeWrites = 0
    private var maxConcurrentWrites = 0

    func recordStart(_ record: ToolJobRecord) -> Int {
        lock.lock()
        defer { lock.unlock() }
        records.append(record)
        onMainThreadFlags.append(Thread.isMainThread)
        activeWrites += 1
        maxConcurrentWrites = max(maxConcurrentWrites, activeWrites)
        return records.count
    }

    func recordFinish() {
        lock.lock()
        activeWrites -= 1
        completedCount += 1
        lock.unlock()
    }

    var snapshot: (count: Int, allOffMain: Bool, last: ToolJobRecord?, maxConcurrent: Int, completed: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (records.count, onMainThreadFlags.allSatisfy { !$0 }, records.last, maxConcurrentWrites, completedCount)
    }
}

/// ToolJob 输出/进度快照持久化合并与异步排空回归：同一 Job 高频快照合批为最新一份，
/// 不同 Job 不丢且严格单 worker 串行，drain 等待在途慢写真正落盘后才返回。
struct ToolJobPersistenceCoalescingTests {
    private func makeSnapshot(
        jobID: String,
        output: String,
        status: ToolJobStatus = .running,
        result: ToolCallResult? = nil,
        cancelRequested: Bool = false,
        updatedAt: Date = Date()
    ) -> ToolJobPersistenceCoordinator.Snapshot {
        let job = ToolJob(
            id: jobID,
            conversationID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            turnID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
            toolCall: ToolCall(id: jobID, name: "shell", arguments: "{\"command\":\"ls\"}"),
            status: status,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: updatedAt,
            completedAt: status.isTerminal ? updatedAt : nil,
            latestOutput: output,
            outputByteCount: output.utf8.count
        )
        return ToolJobPersistenceCoordinator.Snapshot(
            job: job,
            result: result,
            cancelRequested: cancelRequested
        )
    }

    @Test("同一 Job 爆发式快照在慢写期间合并为最新一份且写线程不在主线程", .timeLimit(.minutes(1)))
    func sameJobBurstCoalescesToLatestSnapshotOffMain() async {
        let coordinator = ToolJobPersistenceCoordinator()
        let recorder = UpsertRecorder()
        let firstStarted = Latch()
        let releaseFirst = Latch()

        coordinator.enqueue(makeSnapshot(jobID: "job-1", output: "chunk-0")) { records in
            for record in records {
                let index = recorder.recordStart(record)
                if index == 1 {
                    firstStarted.open()
                    await releaseFirst.wait()
                }
                recorder.recordFinish()
            }
        }

        await firstStarted.wait()
        for index in 1..<200 {
            coordinator.enqueue(
                makeSnapshot(
                    jobID: "job-1",
                    output: "chunk-\(index)",
                    cancelRequested: index == 199,
                    updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))
                ),
                upsert: { records in
                    for record in records {
                        _ = recorder.recordStart(record)
                        recorder.recordFinish()
                    }
                }
            )
        }

        let mid = recorder.snapshot
        #expect(mid.count == 1, "首个慢写未完成时不应有第二个 upsert 并发执行")

        releaseFirst.open()
        await coordinator.drain()

        let final = recorder.snapshot
        #expect(final.count == 2, "199 个中间快照应合并为 1 次最新快照写入，实际共 \(final.count) 次")
        #expect(final.completed == 2, "drain 返回时所有已入队 upsert 必须已完成")
        #expect(final.allOffMain, "upsert 与 record 构造不得占用 MainActor")
        #expect(final.maxConcurrent == 1)
        #expect(final.last?.latestOutput == "chunk-199")
        #expect(final.last?.cancelRequested == true)
        #expect(final.last?.argumentsHash.isEmpty == false)
    }

    @Test("不同 Job 的快照互不丢弃且单 worker 严格串行落盘", .timeLimit(.minutes(1)))
    func distinctJobsAllPersistedSequentially() async {
        let coordinator = ToolJobPersistenceCoordinator()
        let recorder = UpsertRecorder()
        let ids = (0..<12).map { "job-\($0)" }

        for id in ids {
            coordinator.enqueue(makeSnapshot(jobID: id, output: id)) { records in
                for record in records {
                    _ = recorder.recordStart(record)
                    try? await Task.sleep(nanoseconds: 2_000_000)
                    recorder.recordFinish()
                }
            }
        }
        await coordinator.drain()

        let final = recorder.snapshot
        #expect(final.count == ids.count)
        #expect(final.completed == ids.count)
        #expect(final.maxConcurrent == 1)
        #expect(final.allOffMain)
    }

    @Test("在途慢写期间积压的不同 Job 合并为一次批量 upsert 且保持 FIFO 顺序", .timeLimit(.minutes(1)))
    func pendingDistinctJobsMergeIntoSingleBatchUpsert() async {
        let coordinator = ToolJobPersistenceCoordinator()
        let recorder = BatchCallRecorder()
        let firstStarted = Latch()
        let releaseFirst = Latch()
        let upsert: ToolJobPersistenceCoordinator.Upsert = { records in
            let callIndex = recorder.recordBatch(records.map(\.id))
            if callIndex == 1 {
                firstStarted.open()
                await releaseFirst.wait()
            }
        }

        coordinator.enqueue(makeSnapshot(jobID: "job-0", output: "0"), upsert: upsert)
        await firstStarted.wait()
        for index in 1...20 {
            coordinator.enqueue(makeSnapshot(jobID: "job-\(index)", output: "\(index)"), upsert: upsert)
        }

        releaseFirst.open()
        await coordinator.drain()

        let batches = recorder.batches
        #expect(batches.count == 2, "在途慢写期间积压的 20 个不同 Job 应合并为一次批量 upsert，实际批次：\(batches)")
        #expect(batches.first == ["job-0"])
        #expect(batches.last == (1...20).map { "job-\($0)" })
    }

    @Test("终态快照的 result 与大输出截断在 makeRecord 中保留", .timeLimit(.minutes(1)))
    func terminalSnapshotPreservesResultAndBoundsOutput() {
        let longOutput = String(repeating: "a", count: 80 * 1024)
        let result = ToolCallResult(content: "done")
        let snapshot = makeSnapshot(
            jobID: "terminal-1",
            output: longOutput,
            status: .completed,
            result: result
        )
        let record = ToolJobPersistenceCoordinator.makeRecord(from: snapshot)
        #expect(record.status == .completed)
        #expect(record.result?.content == "done")
        #expect(record.latestOutput.utf8.count <= 64 * 1024)
        #expect(record.argumentsHash == ToolJobRecord.makeArgumentsHash("{\"command\":\"ls\"}"))
    }

    @MainActor
    @Test("异步 drainPersistenceAsync 落盘终态且退出后拒收新写入", .timeLimit(.minutes(1)))
    func asyncDrainPersistsTerminalStateAndBlocksFurtherWrites() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AsyncDrainTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = ToolJobRecordStore(databaseRootURL: directory)
        let manager = ToolManager()
        manager.jobRecordStore = store
        manager.add(BurstOutputForCoalescingTests(), pluginID: "test")
        let jobs = manager.submit(
            [ToolCall(id: "async-drain-1", name: "coalescing_burst", arguments: "{}")],
            policy: .autoExecute,
            conversationID: UUID(),
            turnID: UUID()
        )
        let jobID = try #require(jobs.first?.id)
        let result = await manager.waitForJobResult(jobID: jobID)
        #expect(result?.content == "done")

        await manager.toolExecutionManager.drainPersistenceAsync()
        let durable = await store.fetchRecord(forJobID: jobID)
        #expect(durable?.status == .completed)
        #expect(durable?.result?.content == "done")

        let late = manager.submit(
            [ToolCall(id: "late-1", name: "coalescing_burst", arguments: "{}")],
            policy: .autoExecute,
            conversationID: UUID(),
            turnID: UUID()
        )
        #expect(late.isEmpty)
    }
}

private final class BatchCallRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [[String]] = []

    func recordBatch(_ ids: [String]) -> Int {
        lock.lock()
        defer { lock.unlock() }
        recorded.append(ids)
        return recorded.count
    }

    var batches: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

private struct BurstOutputForCoalescingTests: SuperAgentTool, @unchecked Sendable {
    let name = "coalescing_burst"
    func description(for language: LanguagePreference) -> String { name }
    func inputSchema(for language: LanguagePreference) -> [String: Any] { [:] }
    func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel { .safe }
    func displayDescription(for arguments: [String: ToolArgument]) -> String { name }
    func execute(arguments: [String: ToolArgument]) async throws -> String { "done" }
    func executeResult(context: ToolExecutionContext, arguments: [String: ToolArgument]) async throws -> ToolCallResult {
        for index in 0..<150 {
            await context.reportOutput(.stdout, "line-\(index)\n")
        }
        return ToolCallResult(content: "done")
    }
}
