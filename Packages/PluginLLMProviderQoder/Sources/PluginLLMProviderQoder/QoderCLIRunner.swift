import Foundation

struct QoderCLIRunResult: Sendable {
    let exitStatus: Int32
    let stdout: String
    let stderr: String
}

/// 封装 Process 的非 Sendable 引用，所有状态读写与 terminate 都经同一把锁保护。
private final class QoderProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var exitStatus: Int32?
    private var continuations: [CheckedContinuation<Int32, Never>] = []
    private var timedOut = false

    init(process: Process) {
        self.process = process
    }

    func complete(status: Int32) {
        lock.lock()
        if exitStatus == nil { exitStatus = status }
        let conts = continuations
        continuations.removeAll()
        let resolved = exitStatus ?? status
        lock.unlock()
        for cont in conts { cont.resume(returning: resolved) }
    }

    func waitExit() async -> Int32 {
        await withCheckedContinuation { cont in
            lock.lock()
            if let status = exitStatus {
                lock.unlock()
                cont.resume(returning: status)
            } else {
                continuations.append(cont)
                lock.unlock()
            }
        }
    }

    func terminate(timeout: Bool) {
        lock.lock()
        if timeout { timedOut = true }
        let running = exitStatus == nil
        lock.unlock()
        if running, process.isRunning {
            process.terminate()
            Task.detached { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.forceKillIfRunning()
            }
        }
    }

    private func forceKillIfRunning() {
        lock.lock()
        let shouldKill = exitStatus == nil && process.isRunning
        lock.unlock()
        if shouldKill {
            kill(process.processIdentifier, SIGKILL)
        }
    }

    var didTimeOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return timedOut
    }
}

private final class BoundedTextBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private let limit: Int
    private var storage = ""

    init(limit: Int) {
        self.limit = max(1024, limit)
    }

    func append(_ chunk: String) {
        lock.lock()
        storage += chunk
        if storage.count > limit {
            storage = String(storage.suffix(limit))
        }
        lock.unlock()
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

enum QoderCLIRunner {
    static func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: URL,
        timeoutSeconds: TimeInterval = 600,
        onStdoutLine: (@Sendable (String) async -> Void)? = nil
    ) async throws -> QoderCLIRunResult {
        try FileManager.default.createDirectory(
            at: workingDirectory,
            withIntermediateDirectories: true
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = workingDirectory

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let box = QoderProcessBox(process: process)
        process.terminationHandler = { finished in
            box.complete(status: finished.terminationStatus)
        }

        let stderrBuffer = BoundedTextBuffer(limit: 16_384)
        let stdoutBuffer = BoundedTextBuffer(limit: 2_000_000)
        let stderrHandle = stderrPipe.fileHandleForReading
        let stdoutHandle = stdoutPipe.fileHandleForReading

        let stderrTask = Task.detached {
            do {
                for try await line in stderrHandle.bytes.lines {
                    stderrBuffer.append(String(line) + "\n")
                }
            } catch {}
        }

        do {
            try process.run()
        } catch {
            box.complete(status: -1)
            try? stderrHandle.close()
            try? stdoutHandle.close()
            stderrTask.cancel()
            throw QoderProviderError.launchFailed(error.localizedDescription)
        }

        // 父进程持有的写端必须关闭，否则子进程退出后读取端可能收不到 EOF。
        try? stdoutPipe.fileHandleForWriting.close()
        try? stderrPipe.fileHandleForWriting.close()

        let timeoutTask = Task.detached {
            let nanos = UInt64(max(1, timeoutSeconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            box.terminate(timeout: true)
        }

        // 管道读取与行消费解耦：onStdoutLine（含 MainActor 流式 UI 回调）慢时不反压 pipe 读端，
        // 避免子进程 libuv stdout 写队列积压扩大、退出时丢弃末尾 result 帧；消费侧单 Task 保证严格 FIFO。
        let (lineStream, lineContinuation) = AsyncStream<String>.makeStream(bufferingPolicy: .unbounded)
        let consumerTask = Task {
            for await line in lineStream {
                if Task.isCancelled { break }
                if let onStdoutLine {
                    await onStdoutLine(line)
                }
            }
        }

        let exitStatus: Int32 = try await withTaskCancellationHandler {
            do {
                for try await line in stdoutHandle.bytes.lines {
                    if Task.isCancelled || box.didTimeOut { break }
                    let text = String(line)
                    stdoutBuffer.append(text + "\n")
                    lineContinuation.yield(text)
                }
            } catch {
                lineContinuation.finish()
                consumerTask.cancel()
                box.terminate(timeout: false)
                timeoutTask.cancel()
                if Task.isCancelled { throw CancellationError() }
                throw QoderProviderError.upstreamFailure("读取输出流失败：\(error.localizedDescription)")
            }
            lineContinuation.finish()
            if box.didTimeOut {
                consumerTask.cancel()
            } else {
                await consumerTask.value
            }
            let status = await box.waitExit()
            timeoutTask.cancel()
            _ = await stderrTask.value
            return status
        } onCancel: {
            lineContinuation.finish()
            consumerTask.cancel()
            box.terminate(timeout: false)
        }

        timeoutTask.cancel()
        if Task.isCancelled {
            throw CancellationError()
        }
        if box.didTimeOut {
            throw QoderProviderError.timeout
        }
        return QoderCLIRunResult(
            exitStatus: exitStatus,
            stdout: stdoutBuffer.text,
            stderr: stderrBuffer.text
        )
    }
}
