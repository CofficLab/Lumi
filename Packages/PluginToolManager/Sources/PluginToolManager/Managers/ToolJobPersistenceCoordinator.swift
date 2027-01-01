import Foundation
import KitAgentTool
import ProviderToolManager

/// 按 Job 合并待写快照、用单个后台 worker 严格按序落盘的协调器。
///
/// 命令输出/进度分块到达时，同一 Job 在上一轮 `upsert` 尚未完成前通常已推进多个版本；
/// 中间版本对终态恢复毫无价值，只保留该 Job 最新一份待写快照即可，同时保证：
/// - 同一时刻只有一个 `upsert` 在执行，单批最多合并 64 个不同 Job，FIFO 顺序不乱；
/// - `result` 为 `nil` 的非终态更新不会把已入队的终态 `result` 覆盖掉（终态入队后状态不再变）；
/// - 整个 worker 不触碰 MainActor，`drain()` 可被 `AsyncSuperPlugin` 异步等待。
final class ToolJobPersistenceCoordinator: @unchecked Sendable {
    struct Snapshot: Sendable {
        let job: ToolJob
        let result: ToolCallResult?
        let cancelRequested: Bool
    }

    typealias Upsert = @Sendable ([ToolJobRecord]) async -> Void

    private let maxBatchSize = 64
    private let lock = NSLock()
    private var pendingOrder: [String] = []
    private var pendingHead = 0
    private var pendingByID: [String: Snapshot] = [:]
    private var workerRunning = false
    private var drainWaiters: [CheckedContinuation<Void, Never>] = []

    func enqueue(_ snapshot: Snapshot, upsert: @escaping Upsert) {
        lock.lock()
        if pendingByID[snapshot.job.id] == nil {
            pendingOrder.append(snapshot.job.id)
        }
        pendingByID[snapshot.job.id] = snapshot
        let shouldStartWorker = !workerRunning
        if shouldStartWorker {
            workerRunning = true
        }
        lock.unlock()

        if shouldStartWorker {
            startWorker(upsert: upsert)
        }
    }

    /// 等待当前已入队的所有快照（含 worker 正在写的那一份）全部完成 `upsert`。
    func drain() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumeImmediately: Bool = lock.withLock {
                guard workerRunning || pendingHead < pendingOrder.count else {
                    return true
                }
                drainWaiters.append(continuation)
                return false
            }
            if resumeImmediately {
                continuation.resume()
            }
        }
    }

    static func makeRecord(from snapshot: Snapshot) -> ToolJobRecord {
        let job = snapshot.job
        let argumentsJSON = job.toolCall.arguments
        return ToolJobRecord(
            id: job.id,
            toolCallID: job.toolCall.id,
            conversationID: job.conversationID,
            turnID: job.turnID,
            toolName: job.toolCall.name,
            argumentsJSON: argumentsJSON,
            argumentsHash: ToolJobRecord.makeArgumentsHash(argumentsJSON),
            status: job.status,
            createdAt: job.createdAt,
            startedAt: job.startedAt,
            updatedAt: job.updatedAt,
            latestOutput: ToolJobRecordStore.boundedOutput(job.latestOutput),
            outputByteCount: job.outputByteCount,
            processID: nil,
            cancelRequested: snapshot.cancelRequested,
            completedAt: job.completedAt,
            result: snapshot.result,
            errorMessage: job.errorMessage
        )
    }

    private func startWorker(upsert: @escaping Upsert) {
        Task.detached(priority: .utility) { [self] in
            while true {
                let step: (snapshots: [Snapshot], drainedWaiters: [CheckedContinuation<Void, Never>]?) = lock.withLock {
                    guard pendingHead < pendingOrder.count else {
                        pendingOrder = []
                        pendingHead = 0
                        pendingByID.removeAll(keepingCapacity: true)
                        workerRunning = false
                        let waiters = drainWaiters
                        drainWaiters.removeAll(keepingCapacity: true)
                        return ([], waiters)
                    }

                    let end = min(pendingOrder.count, pendingHead + maxBatchSize)
                    var snapshots: [Snapshot] = []
                    snapshots.reserveCapacity(end - pendingHead)
                    for index in pendingHead..<end {
                        if let snapshot = pendingByID.removeValue(forKey: pendingOrder[index]) {
                            snapshots.append(snapshot)
                        }
                    }
                    pendingHead = end
                    if pendingHead >= 256, pendingHead * 2 >= pendingOrder.count {
                        pendingOrder.removeFirst(pendingHead)
                        pendingHead = 0
                    }
                    return (snapshots, nil)
                }

                if let waiters = step.drainedWaiters {
                    for waiter in waiters {
                        waiter.resume()
                    }
                    return
                }
                guard !step.snapshots.isEmpty else { continue }
                let records = step.snapshots.map(Self.makeRecord)
                await upsert(records)
            }
        }
    }
}
