import Foundation
import Testing
@testable import PluginDiskInfo

@Suite("Disk speed planning")
struct DiskSpeedPlanningTests {
    @Test func fileSizeStaysWithinBounds() {
        #expect(DiskSpeedTester.plannedFileSize(freeBytes: 0) == DiskSpeedTester.minFileBytes)
        #expect(DiskSpeedTester.plannedFileSize(freeBytes: 1_000_000_000) == 100_000_000)
        #expect(DiskSpeedTester.plannedFileSize(freeBytes: 1_000_000_000_000) == DiskSpeedTester.maxFileBytes)
    }

    @Test func scaleRoundsUpToNiceStep() {
        let mebibyte = 1024.0 * 1024.0
        #expect(DiskSpeedScale.niceMax(for: 0) == 100 * mebibyte)
        #expect(DiskSpeedScale.niceMax(for: 730 * mebibyte) == 1000 * mebibyte)
        #expect(DiskSpeedScale.niceMax(for: 5000 * mebibyte) == 6000 * mebibyte)
        #expect(DiskSpeedScale.niceMax(for: 99_999 * mebibyte) == 24_000 * mebibyte)
    }

    @Test func workloadsAreSortedAndMeasuredAgainstWriteSpeed() {
        let workloads = DiskSpeedWorkload.commonProRes
        #expect(workloads.map(\.megabytesPerSecond) == workloads.map(\.megabytesPerSecond).sorted())
        #expect(workloads[0].isSupported(byWriteBytesPerSecond: 30_000_000))
        #expect(!workloads[0].isSupported(byWriteBytesPerSecond: 20_000_000))
        #expect(workloads[workloads.count - 1].isSupported(byWriteBytesPerSecond: 600_000_000))
    }
}

@Suite("Disk speed test run")
struct DiskSpeedTestRunTests {
    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var phases: [DiskSpeedTestPhase] = []

        func record(_ phase: DiskSpeedTestPhase) {
            lock.lock()
            phases.append(phase)
            lock.unlock()
        }

        var seen: [DiskSpeedTestPhase] {
            lock.lock()
            defer { lock.unlock() }
            return phases
        }
    }

    @Test func writesAndReadsTemporaryFile() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("disk-speed-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let target = DiskSpeedTarget(id: "temp", name: "Temp", directory: directory)
        let recorder = Recorder()

        let result = try await DiskSpeedTester.run(
            target: target,
            fileBytes: 8 * 1024 * 1024,
            phaseDuration: 0.2
        ) { update in
            recorder.record(update.phase)
        }

        #expect(result.fileBytes == 8 * 1024 * 1024)
        #expect(result.writeBytesPerSecond > 0)
        #expect(result.readBytesPerSecond > 0)
        #expect(result.writePasses >= 1)
        #expect(result.readPasses >= 1)

        let phases = recorder.seen
        #expect(phases.contains(.preparing))
        #expect(phases.contains(.writing))
        #expect(phases.contains(.reading))

        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(leftovers.isEmpty)
    }
}
