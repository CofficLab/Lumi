import Darwin
import Foundation

enum DiskSpeedTestError: LocalizedError {
    case notEnoughSpace
    case cannotCreateFile(String)
    case writeFailed(String)
    case readFailed(String)

    var errorDescription: String? {
        switch self {
        case .notEnoughSpace:
            return DiskInfoLocalization.string("Not enough free space to run the test.")
        case .cannotCreateFile(let detail):
            return "\(DiskInfoLocalization.string("Couldn’t create the test file on this disk.")) \(detail)"
        case .writeFailed(let detail):
            return "\(DiskInfoLocalization.string("Couldn’t write the test file.")) \(detail)"
        case .readFailed(let detail):
            return "\(DiskInfoLocalization.string("Couldn’t read the test file.")) \(detail)"
        }
    }
}

/// 顺序读写测速。
///
/// 与 Blackmagic Disk Speed Test 的做法一致：在目标磁盘上持续写入一段时间，
/// 再持续读回，用「总字节数 ÷ 实际耗时」得到持续吞吐。
/// - 使用 `F_NOCACHE` 绕过统一缓存，避免写完立刻读回时测到内存速度；
/// - 文件固定大小、原地多轮重写，磁盘占用不会随轮数增长；
/// - 每 80 ms 上报一次瞬时速度，供表盘实时刷新。
enum DiskSpeedTester {
    static let maxFileBytes: Int64 = 512 * 1024 * 1024
    static let minFileBytes: Int64 = 64 * 1024 * 1024
    static let maxPasses = 6
    static let targetPhaseDuration: TimeInterval = 1.5

    /// 单次系统调用传输量，足够大以摊薄调用开销。
    private static let chunkSize = 4 * 1024 * 1024

    static func run(
        target: DiskSpeedTarget,
        fileBytes overrideBytes: Int64? = nil,
        phaseDuration: TimeInterval = targetPhaseDuration,
        progress: @escaping @Sendable (DiskSpeedProgress) async -> Void
    ) async throws -> DiskSpeedResult {
        let free = freeBytes(at: target.directory)
        guard free > minFileBytes * 3 else { throw DiskSpeedTestError.notEnoughSpace }
        let fileBytes = overrideBytes.map { max(1, $0) } ?? plannedFileSize(freeBytes: free)

        let fileURL = target.directory.appendingPathComponent(".lumi-speedtest-\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        await progress(DiskSpeedProgress(phase: .preparing, fraction: 0, bytesPerSecond: 0, pass: 0))

        let fd = open(fileURL.path, O_RDWR | O_CREAT | O_TRUNC, 0o600)
        guard fd >= 0 else { throw DiskSpeedTestError.cannotCreateFile(errnoText()) }
        defer { close(fd) }

        // 绕过统一缓存，让读写直接落在磁盘上。
        _ = fcntl(fd, F_NOCACHE, 1)

        var buffer = [UInt8](repeating: 0x5A, count: chunkSize)
        let write = try await measureWrite(
            fd: fd,
            fileBytes: fileBytes,
            phaseDuration: phaseDuration,
            buffer: &buffer,
            progress: progress
        )
        try Task.checkCancellation()

        let read = try await measureRead(
            fd: fd,
            fileBytes: fileBytes,
            phaseDuration: phaseDuration,
            buffer: &buffer,
            progress: progress
        )

        return DiskSpeedResult(
            targetName: target.name,
            targetPath: target.path,
            fileBytes: fileBytes,
            writePasses: write.passes,
            readPasses: read.passes,
            writeBytesPerSecond: write.bytesPerSecond,
            readBytesPerSecond: read.bytesPerSecond,
            writeDuration: write.duration,
            readDuration: read.duration,
            completedAt: Date()
        )
    }

    /// 按剩余空间决定测试文件大小：最多取 1/10 可用空间，夹在 64 MiB...512 MiB 之间。
    static func plannedFileSize(freeBytes: Int64) -> Int64 {
        let budget = max(0, freeBytes / 10)
        return max(minFileBytes, min(maxFileBytes, budget))
    }

    // MARK: - Write

    private static func measureWrite(
        fd: Int32,
        fileBytes: Int64,
        phaseDuration: TimeInterval,
        buffer: inout [UInt8],
        progress: @escaping @Sendable (DiskSpeedProgress) async -> Void
    ) async throws -> (bytesPerSecond: Double, duration: TimeInterval, passes: Int) {
        let clock = ContinuousClock()
        let startedAt = clock.now
        var totalBytes: Int64 = 0
        var bytesAtLastReport: Int64 = 0
        var lastReport = startedAt
        var passes = 0

        while true {
            try Task.checkCancellation()
            guard lseek(fd, 0, SEEK_SET) >= 0 else {
                throw DiskSpeedTestError.writeFailed(errnoText())
            }

            var offset: Int64 = 0
            while offset < fileBytes {
                try Task.checkCancellation()
                let count = Int(min(Int64(buffer.count), fileBytes - offset))
                let written = buffer.withUnsafeBytes { raw in
                    Darwin.write(fd, raw.baseAddress, count)
                }
                guard written > 0 else {
                    throw DiskSpeedTestError.writeFailed(errnoText())
                }
                offset += Int64(written)
                totalBytes += Int64(written)

                let now = clock.now
                if now - lastReport > .milliseconds(80) {
                    let window = seconds(now - lastReport)
                    let phaseElapsed = seconds(now - startedAt)
                    let fraction = 0.5 * min(1, phaseElapsed / max(phaseDuration, 0.01))
                    let instant = window > 0 ? Double(totalBytes - bytesAtLastReport) / window : 0
                    await progress(DiskSpeedProgress(
                        phase: .writing,
                        fraction: fraction,
                        bytesPerSecond: instant,
                        pass: passes + 1
                    ))
                    lastReport = now
                    bytesAtLastReport = totalBytes
                }
            }

            passes += 1
            if seconds(clock.now - startedAt) >= phaseDuration || passes >= maxPasses {
                break
            }
        }

        // 把数据刷到物理介质，既让随后的读测试读到磁盘数据，也让写入吞吐包含落盘成本。
        guard fsync(fd) == 0 else { throw DiskSpeedTestError.writeFailed(errnoText()) }

        let duration = seconds(clock.now - startedAt)
        let bytesPerSecond = duration > 0 ? Double(totalBytes) / duration : 0
        await progress(DiskSpeedProgress(phase: .writing, fraction: 0.5, bytesPerSecond: bytesPerSecond, pass: passes))
        return (bytesPerSecond, duration, passes)
    }

    // MARK: - Read

    private static func measureRead(
        fd: Int32,
        fileBytes: Int64,
        phaseDuration: TimeInterval,
        buffer: inout [UInt8],
        progress: @escaping @Sendable (DiskSpeedProgress) async -> Void
    ) async throws -> (bytesPerSecond: Double, duration: TimeInterval, passes: Int) {
        let clock = ContinuousClock()
        let startedAt = clock.now
        var totalBytes: Int64 = 0
        var bytesAtLastReport: Int64 = 0
        var lastReport = startedAt
        var passes = 0

        while true {
            try Task.checkCancellation()
            guard lseek(fd, 0, SEEK_SET) >= 0 else {
                throw DiskSpeedTestError.readFailed(errnoText())
            }

            var offset: Int64 = 0
            while offset < fileBytes {
                try Task.checkCancellation()
                let count = Int(min(Int64(buffer.count), fileBytes - offset))
                let read = buffer.withUnsafeMutableBytes { raw in
                    Darwin.read(fd, raw.baseAddress, count)
                }
                guard read > 0 else {
                    throw DiskSpeedTestError.readFailed(errnoText())
                }
                offset += Int64(read)
                totalBytes += Int64(read)

                let now = clock.now
                if now - lastReport > .milliseconds(80) {
                    let window = seconds(now - lastReport)
                    let phaseElapsed = seconds(now - startedAt)
                    let fraction = 0.5 + 0.5 * min(1, phaseElapsed / max(phaseDuration, 0.01))
                    let instant = window > 0 ? Double(totalBytes - bytesAtLastReport) / window : 0
                    await progress(DiskSpeedProgress(
                        phase: .reading,
                        fraction: fraction,
                        bytesPerSecond: instant,
                        pass: passes + 1
                    ))
                    lastReport = now
                    bytesAtLastReport = totalBytes
                }
            }

            passes += 1
            if seconds(clock.now - startedAt) >= phaseDuration || passes >= maxPasses {
                break
            }
        }

        let duration = seconds(clock.now - startedAt)
        let bytesPerSecond = duration > 0 ? Double(totalBytes) / duration : 0
        await progress(DiskSpeedProgress(phase: .reading, fraction: 1, bytesPerSecond: bytesPerSecond, pass: passes))
        return (bytesPerSecond, duration, passes)
    }

    // MARK: - Helpers

    static func freeBytes(at directory: URL) -> Int64 {
        let values = try? directory.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return Int64(important)
        }
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }

    private static func errnoText() -> String {
        String(cString: strerror(errno))
    }
}
