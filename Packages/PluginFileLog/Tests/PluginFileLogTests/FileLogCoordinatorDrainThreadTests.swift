import Foundation
import Testing
@testable import PluginFileLog

/// 回归：OSLog 补读与 ditto 压缩不得占用协调器串行队列或主线程，异步停止与并发停止均可安全等待收尾。
@Suite(.serialized)
struct FileLogCoordinatorDrainThreadTests {
    private final class ReaderObservation: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var onCoordinatorQueue: [Bool] = []
        private(set) var onMainThread: [Bool] = []

        func record(onQueue: Bool, isMain: Bool) {
            lock.lock()
            onCoordinatorQueue.append(onQueue)
            onMainThread.append(isMain)
            lock.unlock()
        }
    }

    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("FileLogDrainThreadTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func logContents(in directory: URL) throws -> String {
        try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        .filter { $0.pathExtension == "log" }
        .map { try String(contentsOf: $0, encoding: .utf8) }
        .joined()
    }

    @Test("停止补读在协调器队列之外执行且记录不丢失")
    func stopTailDrainRunsOffCoordinatorQueue() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = FileLogCoordinator(logsDirectory: directory, pollInterval: 3_600)
        let observation = ReaderObservation()
        coordinator.logRecordReader = { _, _ in
            observation.record(onQueue: coordinator.isOnCoordinatorQueue, isMain: Thread.isMainThread)
            return [FileLogCoordinator.LogRecord(date: Date(), key: "tail-off-queue", line: "tail off queue line\n")]
        }
        coordinator.start()
        await coordinator.stopAndWaitAsync()

        #expect(!observation.onCoordinatorQueue.isEmpty)
        #expect(observation.onCoordinatorQueue.allSatisfy { !$0 })
        #expect(try logContents(in: directory).contains("tail off queue line"))
    }

    @Test("并发多次 stopAndWait 全部正常唤醒且收尾记录只写一次")
    func concurrentStopAndWaitCallersAllWake() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = FileLogCoordinator(logsDirectory: directory, pollInterval: 3_600)
        coordinator.logRecordReader = { _, _ in
            [FileLogCoordinator.LogRecord(date: Date(), key: "concurrent-stop-key", line: "concurrent stop line\n")]
        }
        coordinator.start()

        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<4 {
                group.addTask { coordinator.stopAndWait() }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                throw NSError(domain: "ConcurrentStopTimeout", code: 1)
            }
            try await group.next()
            group.cancelAll()
        }

        let contents = try logContents(in: directory)
        #expect(contents.components(separatedBy: "concurrent stop line").count - 1 == 1)
    }

    @Test("stopAndWaitAsync 可从主线程等待而不阻塞主线程")
    func stopAndWaitAsyncFromMainActorDoesNotBlockMainThread() async throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = FileLogCoordinator(logsDirectory: directory, pollInterval: 3_600)
        let observation = ReaderObservation()
        coordinator.logRecordReader = { _, _ in
            observation.record(onQueue: coordinator.isOnCoordinatorQueue, isMain: Thread.isMainThread)
            try? Thread.sleep(forTimeInterval: 0.05)
            return [FileLogCoordinator.LogRecord(date: Date(), key: "async-main-stop", line: "async main stop line\n")]
        }
        coordinator.start()

        try await Task { @MainActor in
            await coordinator.stopAndWaitAsync()
        }.value

        #expect(observation.onCoordinatorQueue.allSatisfy { !$0 })
        #expect(observation.onMainThread.allSatisfy { !$0 })
        #expect(try logContents(in: directory).contains("async main stop line"))
    }

    @Test("诊断导出补读不在协调器队列或主线程执行且归档包含补读记录")
    func diagnosticsExportDrainRunsOffCoordinatorAndMainThread() async throws {
        let root = makeDirectory()
        let logs = root.appendingPathComponent("logs", isDirectory: true)
        let extracted = root.appendingPathComponent("extracted", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let coordinator = FileLogCoordinator(logsDirectory: logs, pollInterval: 3_600)
        let observation = ReaderObservation()
        coordinator.logRecordReader = { _, _ in
            observation.record(onQueue: coordinator.isOnCoordinatorQueue, isMain: Thread.isMainThread)
            return [FileLogCoordinator.LogRecord(date: Date(), key: "export-off-main", line: "export off main line\n")]
        }
        coordinator.start()

        let archiveURL: URL = try await Task { @MainActor in
            try await coordinator.makeDiagnosticsArchive().url
        }.value

        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archiveURL.path, extracted.path]
        try process.run()
        process.waitUntilExit()
        try? FileManager.default.removeItem(at: archiveURL)
        #expect(process.terminationStatus == 0)

        let stagedLogs = try #require(
            try FileManager.default.contentsOfDirectory(at: extracted, includingPropertiesForKeys: nil)
                .first.map { $0.appendingPathComponent("logs", isDirectory: true) }
        )
        #expect(try logContents(in: stagedLogs).contains("export off main line"))
        #expect(observation.onCoordinatorQueue.allSatisfy { !$0 })
        #expect(observation.onMainThread.allSatisfy { !$0 })
    }
}
