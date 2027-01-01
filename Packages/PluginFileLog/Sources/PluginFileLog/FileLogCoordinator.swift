import Foundation
import OSLog
import LumiLoggingKit
import ProviderDiagnostics

/// 磁盘日志协调器
///
/// 通过 OSLogStore 订阅 Lumi 及其插件子 subsystem 的日志条目，
/// 异步写入磁盘文件。支持自动轮转和过期清理。
///
/// ## 设计
///
/// ```text
/// 现有代码（零改动）
///   AppLogger.core.info("\(self.t)...")
///   SomePlugin.logger.error("...")
///         │
///         ▼
/// os.Logger → 系统统一日志（Console.app / log stream 可查）
///         │
///         ▼
/// FileLogCoordinator（OSLogStore 轮询）
///         │
///         ▼
/// ~/Library/Application Support/com.coffic.Lumi/db_debug_v1/com.coffic.lumi.plugin.file-log/
///   ├── 2026-05-02_10-36-00.log
///   ├── 2026-05-02_11-02-33.log
///   └── ...
/// ```
final class FileLogCoordinator: @unchecked Sendable, SuperLog, DiagnosticsProviding {
    static let shared = FileLogCoordinator()

    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "plugin.file-log")
    nonisolated public static let emoji = "📝"
    nonisolated(unsafe) static var verbose: Bool = false

    // MARK: - Constants

    private let subsystem = "com.coffic.lumi"
    private let directoryOverride: URL?
    private let maxFileSize: Int
    private let maxDirectorySize: Int
    private let maxRetentionDays: Int
    private let pollInterval: TimeInterval
    private let writeDelay: TimeInterval

    // MARK: - State

    private let queue = DispatchQueue(label: "com.coffic.lumi.file-log", qos: .utility)
    private let pollQueue = DispatchQueue(label: "com.coffic.lumi.file-log.poll", qos: .utility)
    private var currentFileHandle: FileHandle?
    private var currentFilePath: URL?
    private var isRunning = false
    private var isFileLoggingDisabled = false
    private var lastPolledDate = Date.distantPast
    private var pollTimer: DispatchSourceTimer?
    private var pendingRecords: [LogRecord] = []

    /// 已写入记录的键集合，用于去重。
    ///
    /// - Important: 必须有上界。该集合此前只增不减，长时间运行的 App
    ///   会持续累积（每条日志一个字符串），造成内存泄漏。
    private var seenRecordKeys: Set<String> = []
    private var seenRecordKeyOrder: [String] = []

    /// `seenRecordKeys` 的最大容量。
    ///
    /// 远大于单次轮询可能读到的条数，保证去重不会误伤。
    static let seenRecordKeysCapacity = 20_000

    /// 已持久化记录的时间高水位。
    ///
    /// - Important: OSLogStore 的读取是累计的，`position(date:)` 不裁剪范围，
    ///   因此仅靠有界去重集合无法挡住被 FIFO 淘汰的旧记录——每轮都会把它们
    ///   当成新日志再写一次（#927）。早于该高水位的记录一律丢弃，保证同一条
    ///   OSLog 记录最多持久化一次，与去重集合是否淘汰 key 无关。
    private var persistedHighWatermark = Date.distantPast

    private var pollInFlight = false
    private var tailDrainInFlight = false
    private let queueSpecificKey = DispatchSpecificKey<UInt8>()

    /// 测试观察：判断当前是否在协调器串行写队列上。
    var isOnCoordinatorQueue: Bool {
        DispatchQueue.getSpecific(key: queueSpecificKey) != nil
    }

    /// stop 已发起但仍在等待在途轮询结果落盘（#472）。
    private var isStopping = false

    /// 读取 OSLog 的实现；测试可替换为假数据，避免依赖真实 logd。
    var logRecordReader: (String, Date) -> [LogRecord]? = { subsystem, sinceDate in
        FileLogCoordinator.readLogRecords(subsystem: subsystem, since: sinceDate)
    }

    /// 心跳节流计数：每次 OSLog 轮询 tick 自增，每 N 次打一条日志。
    private var pollTickCount = 0
    private let pollTickLogEvery = 10

    private static let includedSubsystemPrefixes = [
        "com.coffic.lumi",
        "com.kit.llm",
    ]

    // MARK: - Log Directory

    private var logsDirectory: URL {
        directoryOverride ?? FileLogRuntimeBridge.logsDirectory ?? fallbackDirectory
    }

    var logsDirectoryURL: URL { logsDirectory }

    private var fallbackDirectory: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let bundleID = Bundle.main.bundleIdentifier ?? "com.coffic.lumi"
        return appSupport
            .appendingPathComponent(bundleID, isDirectory: true)
            .appendingPathComponent(FileLogPlugin.pluginID, isDirectory: true)
    }

    // MARK: - Public Lifecycle

    init(
        logsDirectory: URL? = nil,
        maxFileSize: Int = 5 * 1024 * 1024,
        maxDirectorySize: Int = 50 * 1024 * 1024,
        maxRetentionDays: Int = 7,
        pollInterval: TimeInterval = 15.0,
        writeDelay: TimeInterval = 1.0
    ) {
        self.directoryOverride = logsDirectory
        self.maxFileSize = maxFileSize
        self.maxDirectorySize = maxDirectorySize
        self.maxRetentionDays = maxRetentionDays
        self.pollInterval = pollInterval
        self.writeDelay = writeDelay
        queue.setSpecific(key: queueSpecificKey, value: 1)
    }

    /// 启动磁盘日志收集
    func start() {
        queue.async { [self] in
            guard !isRunning, !isStopping else { return }
            isRunning = true
            isFileLoggingDisabled = false
            // 起点取「当前时刻 - writeDelay」：writeDelay 只用于让刚写入的日志
            // 在 logd 里落稳，不应让读窗口整体后移一轮。
            lastPolledDate = Date().addingTimeInterval(-writeDelay)
            pendingRecords = []
            seenRecordKeys = []
            seenRecordKeyOrder = []
            persistedHighWatermark = .distantPast
            if Self.verbose { Self.logger.info("\(Self.t)启动 OSLog 轮询(间隔 \(self.pollInterval)s)，写入 \(self.logsDirectory.path)") }
            purgeExpiredLogs()
            purgeOversizedLogs()
            rotateLogFile()
            schedulePollTimer()
        }
    }

    /// 停止磁盘日志收集并 flush 剩余条目
    func stop() {
        queue.async { [self] in
            stopOnQueue()
        }
    }

    /// 同步停止日志收集，用于卸载/关闭前确保剩余条目落盘且文件句柄已经关闭。
    ///
    /// 在途轮询的结果也要等落盘后才返回（#472），因此不能在 `queue` 上
    /// 同步等待回调——用信号量在调用线程上等收尾完成。
    private var stopWaitSemaphores: [DispatchSemaphore] = []
    private var stopWaitContinuations: [CheckedContinuation<Void, Never>] = []

    /// 异步等待停止收尾：不阻塞 MainActor（供 `AsyncSuperPlugin` / 卸载通知使用）。
    func stopAndWaitAsync() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { [self] in
                guard self.isRunning || self.isStopping || self.tailDrainInFlight else {
                    continuation.resume()
                    return
                }
                self.stopWaitContinuations.append(continuation)
                self.stopOnQueue()
            }
        }
    }

    func stopAndWait() {
        let semaphore = DispatchSemaphore(value: 0)
        queue.async { [self] in
            guard self.isRunning || self.isStopping || self.tailDrainInFlight else {
                semaphore.signal()
                return
            }
            self.stopWaitSemaphores.append(semaphore)
            self.stopOnQueue()
        }
        // 有界等待：OSLog/logd 异常缓慢时也不让调用线程（可能是主线程）永久挂死。
        _ = semaphore.wait(timeout: .now() + 15)
    }

    private func stopOnQueue() {
        guard isRunning else { return }
        isRunning = false
        pollTimer?.cancel()
        pollTimer = nil
        if pollInFlight {
            // 在途读取的结果必须落盘后再关文件，交由轮询回调触发停止补读（#472）。
            isStopping = true
            return
        }
        startTailDrainOnQueue()
    }

    /// 停止收尾第一步：把最后一次 OSLog 读取放到 `pollQueue`，避免 2~3 秒的
    /// `getEntries` 阻塞串行 `queue`（否则期间所有状态/写盘调度都排在它后面）。
    private func startTailDrainOnQueue() {
        guard !tailDrainInFlight else { return }
        guard !isFileLoggingDisabled else {
            finishStopOnQueue()
            return
        }
        tailDrainInFlight = true
        isStopping = true
        let startDate = lastPolledDate
        let subsystem = self.subsystem
        let readRecords = self.logRecordReader

        pollQueue.async { [self] in
            let records = readRecords(subsystem, startDate)
            self.queue.async { [self] in
                self.tailDrainInFlight = false
                if let records, !self.isFileLoggingDisabled {
                    _ = self.ingest(records, upTo: .distantFuture)
                }
                self.finishStopOnQueue()
            }
        }
    }

    /// 停止收尾第二步：所有补读与在途轮询结果已 ingest，写盘并在关闭文件时 fsync。
    /// 运行在 `queue` 上。
    private func finishStopOnQueue() {
        isStopping = false
        tailDrainInFlight = false
        writePendingRecords(upTo: .distantFuture)
        closeCurrentFile()
        let semaphores = stopWaitSemaphores
        stopWaitSemaphores.removeAll()
        for semaphore in semaphores {
            semaphore.signal()
        }
        let continuations = stopWaitContinuations
        stopWaitContinuations.removeAll()
        for continuation in continuations {
            continuation.resume()
        }
    }

    // MARK: - Log Rotation

    private func rotateLogFile() {
        closeCurrentFile()
        guard !isFileLoggingDisabled else { return }

        do {
            try Self.prepareLogsDirectory(logsDirectory)
        } catch {
            handleFileWriteFailure(error)
            return
        }

        let filename = Self.logFilename(
            for: Date(),
            processID: ProcessInfo.processInfo.processIdentifier
        )
        let filePath = logsDirectory.appendingPathComponent(filename)

        guard FileManager.default.createFile(atPath: filePath.path, contents: nil) else {
            handleFileWriteFailure(CocoaError(.fileWriteUnknown))
            return
        }

        do {
            currentFileHandle = try FileHandle(forWritingTo: filePath)
        } catch {
            handleFileWriteFailure(error)
            return
        }
        currentFilePath = filePath

        // 写入 header
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"

        #if DEBUG
        let environment = "Debug"
        #else
        let environment = "Production"
        #endif

        let majorVersion = version.split(separator: ".").first.flatMap { Int($0) } ?? 1

        let header = """
        === Lumi Log ===
        Version: \(version) (\(build))
        Environment: \(environment)
        Database Version: v\(majorVersion)
        Date: \(Date())
        ===

        """
        writeData(Data(header.utf8))
    }

    static func prepareLogsDirectory(_ directory: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func closeCurrentFile() {
        guard let handle = currentFileHandle else { return }
        currentFileHandle = nil
        currentFilePath = nil
        var closeError: Error?
        do {
            try handle.synchronize()
        } catch {
            closeError = error
        }

        do {
            try handle.close()
        } catch {
            closeError = closeError ?? error
        }

        if let closeError {
            handleFileWriteFailure(closeError)
        }
    }

    // MARK: - Polling

    private func schedulePollTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            self?.startPollIfNeeded()
        }
        timer.resume()
        pollTimer = timer
    }

    private func startPollIfNeeded() {
        guard isRunning, !isFileLoggingDisabled, !pollInFlight else { return }

        pollInFlight = true
        let startDate = lastPolledDate
        let pollDate = Date()
        let subsystem = self.subsystem
        let readRecords = self.logRecordReader

        pollQueue.async { [weak self] in
            let records = readRecords(subsystem, startDate)

            self?.queue.async { [weak self] in
                guard let self else { return }
                self.pollInFlight = false
                if self.isStopping {
                    // 停止时仍在途的读取结果不能丢（#472）：先落盘再收尾。
                    if let records, !self.isFileLoggingDisabled {
                        _ = self.ingest(records, upTo: .distantFuture)
                    }
                    self.startTailDrainOnQueue()
                    return
                }
                guard self.isRunning, !self.isFileLoggingDisabled else { return }
                guard let records else { return }

                // 写盘 cutoff 用 `pollDate` 而非 `pollDate - writeDelay`。
                //
                // - Note: `writeDelay` 的本意是「等日志在 logd 里落稳再读」，
                //   属于**读取**阶段的延迟。读到的记录其产生时刻必然早于
                //   `pollDate`，再减一次 `writeDelay` 会让每条日志额外
                //   多等一轮（实测平均落盘延迟 6.86s），并使 pending 持续积压。
                let wroteRecords = self.ingest(records, upTo: pollDate)
                if wroteRecords {
                    self.flushCurrentFile()
                    if !self.isFileLoggingDisabled {
                        self.checkFileSize()
                    }
                }

                self.pollTickCount += 1
                if Self.verbose, self.pollTickCount % self.pollTickLogEvery == 0 {
                    Self.logger.info("\(Self.t)tick #\(self.pollTickCount) OSLog 轮询完成，本轮读到 \(records.count) 条，待写 \(self.pendingRecords.count) 条")
                }
            }
        }
    }

    /// 处理一轮 OSLog 读取结果：去重后把新记录排入待写队列，并写盘。
    ///
    /// 调用方必须运行在 `queue` 上。
    @discardableResult
    private func ingest(_ records: [LogRecord], upTo cutoff: Date) -> Bool {
        // 读窗口推进到「本次实际读到的最后一条日志时间」。
        //
        // - Important: 不能用 `pollDate - writeDelay`——那会让读窗口
        //   永远滞后于实际进度，导致重复读取窗口内的旧条目。
        let latestReadDate = records.map(\.date).max()
        if let latest = latestReadDate, latest > lastPolledDate {
            lastPolledDate = latest
        }

        // 早于高水位的记录已经持久化过：OSLogStore 累计读取会把它们再返回一次，
        // 若只靠集合去重，被淘汰的 key 会重新入库并重复写盘（#927）。
        // 同一时间戳的边界记录仍交由 `seenRecordKeys` 去重。
        for record in records
        where record.date >= persistedHighWatermark && !seenRecordKeys.contains(record.key) {
            seenRecordKeys.insert(record.key)
            seenRecordKeyOrder.append(record.key)
            pendingRecords.append(record)
        }
        if let latest = latestReadDate, latest > persistedHighWatermark {
            persistedHighWatermark = latest
        }
        trimSeenRecordKeys()

        return writePendingRecords(upTo: cutoff)
    }

    /// 同步执行一轮读取结果处理，供测试在不启动定时器的情况下复现累计读取。
    func ingestPolledRecords(_ records: [LogRecord], pollDate: Date) {
        queue.sync { [self] in
            guard isRunning, !isFileLoggingDisabled else { return }
            let wroteRecords = ingest(records, upTo: pollDate)
            if wroteRecords {
                flushCurrentFile()
                checkFileSize()
            }
        }
    }

    private static func readLogRecords(subsystem: String, since date: Date) -> [LogRecord]? {
        let store: OSLogStore
        do {
            store = try OSLogStore(scope: .currentProcessIdentifier)
        } catch {
            return nil
        }

        let position = store.position(date: date)
        guard let entries = try? store.getEntries(
            at: position,
            matching: Self.subsystemPredicate(for: subsystem)
        ) else { return nil }

        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"

        // `getEntries(at:)` 实际返回自启动以来的累计全量日志（position 不裁剪范围）。
        // 必须先按日期过滤再求值 composedMessage / 格式化——否则每 15 秒会把整个
        // 进程历史日志全部格式化两遍（line 和 key 各一次）再靠去重集合丢弃。
        var records: [LogRecord] = []
        for entry in entries where entry.date >= date {
            let message = entry.composedMessage
            let key = Self.recordKey(for: entry, message: message)
            let line = Self.formatEntry(entry, message: message, formatter: formatter)
            records.append(LogRecord(date: entry.date, key: key, line: line))
        }

        return records
    }

    private static func formatEntry(
        _ entry: OSLogEntry,
        message: String,
        formatter: DateFormatter
    ) -> String {
        let time = formatter.string(from: entry.date)
        if let logEntry = entry as? OSLogEntryLog {
            let level = logEntry.level.stringValue
            return "[\(time)] [\(level)] [\(logEntry.category)] \(message)\n"
        }
        return "[\(time)] \(message)\n"
    }

    struct LogRecord {
        let date: Date
        let key: String
        let line: String

        init(date: Date, key: String? = nil, line: String) {
            self.date = date
            self.key = key ?? "\(date.timeIntervalSinceReferenceDate)|\(line)"
            self.line = line
        }
    }

    static func recordsReadyToWrite(_ records: [LogRecord], upTo cutoff: Date) -> (ready: [LogRecord], pending: [LogRecord]) {
        let orderedRecords = records
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.date == rhs.element.date {
                    return lhs.offset < rhs.offset
                }
                return lhs.element.date < rhs.element.date
            }

        var ready: [LogRecord] = []
        var pending: [LogRecord] = []
        ready.reserveCapacity(orderedRecords.count)
        pending.reserveCapacity(orderedRecords.count)

        for record in orderedRecords.map(\.element) {
            if record.date <= cutoff {
                ready.append(record)
            } else {
                pending.append(record)
            }
        }

        return (ready, pending)
    }

    static func recordKey(for entry: OSLogEntry, message: String) -> String {
        let category = (entry as? OSLogEntryLog)?.category ?? ""
        return "\(entry.date.timeIntervalSinceReferenceDate)|\(category)|\(message)"
    }

    static func subsystemPredicate(for rootSubsystem: String) -> NSPredicate {
        let prefixes = includedSubsystemPrefixes.map { prefix in
            let effectivePrefix = prefix == "com.coffic.lumi" ? rootSubsystem : prefix
            return NSCompoundPredicate(orPredicateWithSubpredicates: [
                NSPredicate(format: "subsystem == %@", effectivePrefix),
                NSPredicate(format: "subsystem BEGINSWITH %@", "\(effectivePrefix)."),
            ])
        }
        return NSCompoundPredicate(orPredicateWithSubpredicates: prefixes)
    }

    static func logFilename(for date: Date, processID: Int32) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return "\(formatter.string(from: date))_pid-\(processID).log"
    }

    // MARK: - Write

    private func writeData(_ data: Data) {
        guard let handle = currentFileHandle, !isFileLoggingDisabled else { return }
        do {
            try handle.write(contentsOf: data)
        } catch {
            handleFileWriteFailure(error)
        }
    }

    /// 裁剪 `seenRecordKeys`，避免长时间运行时无界增长。
    ///
    /// 按插入顺序淘汰最旧的键（FIFO）。容量远大于单次轮询可能读到的条数，
    /// 因此淘汰不会导致近期日志被重复写入。
    private func trimSeenRecordKeys() {
        guard seenRecordKeyOrder.count > Self.seenRecordKeysCapacity else { return }
        let overflow = seenRecordKeyOrder.count - Self.seenRecordKeysCapacity
        for key in seenRecordKeyOrder.prefix(overflow) {
            seenRecordKeys.remove(key)
        }
        seenRecordKeyOrder.removeFirst(overflow)
    }

    @discardableResult
    private func writePendingRecords(upTo cutoff: Date) -> Bool {
        let result = Self.recordsReadyToWrite(pendingRecords, upTo: cutoff)
        pendingRecords = result.pending

        for record in result.ready {
            writeData(Data(record.line.utf8))
        }

        return !result.ready.isEmpty
    }

    private func flushCurrentFile() {
        // FileHandle.write(contentsOf:) 直接执行 POSIX write 写入内核页缓存，没有用户态
        // 缓冲需要 flush；这里再调 synchronize() 只是每轮多一次 fsync 落盘（融合进
        // closeCurrentFile 的关闭 fsync，由内核统一回写脏页，避免周期性 I/O 尖刺）。
    }

    private func handleFileWriteFailure(_: Error) {
        guard !isFileLoggingDisabled else { return }
        isFileLoggingDisabled = true
        isRunning = false
        pollTimer?.cancel()
        pollTimer = nil

        let handle = currentFileHandle
        currentFileHandle = nil
        currentFilePath = nil
        try? handle?.close()
    }

    private func checkFileSize() {
        guard let path = currentFilePath,
              let attrs = try? FileManager.default.attributesOfItem(atPath: path.path),
              let size = attrs[.size] as? Int,
              size > maxFileSize else { return }
        rotateLogFile()
        purgeOversizedLogs()
    }

    // MARK: - Cleanup

    private func purgeExpiredLogs() {
        let files = logFiles(in: logsDirectory)

        let cutoff = Calendar.current.date(
            byAdding: .day, value: -maxRetentionDays, to: Date()
        )!

        for file in files {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let creationDate = attrs[.creationDate] as? Date,
                  creationDate < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func purgeOversizedLogs() {
        var files = logFiles(in: logsDirectory)
        var totalSize = files.reduce(0) { total, file in
            total + ((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }

        guard totalSize > maxDirectorySize else { return }

        files.sort { lhs, rhs in
            let lhsDate = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let rhsDate = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return lhsDate < rhsDate
        }

        for file in files where totalSize > maxDirectorySize {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            try? FileManager.default.removeItem(at: file)
            totalSize -= size
        }
    }

    private func logFiles(in directory: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey, .fileSizeKey],
            options: .skipsHiddenFiles
        ))?.filter { $0.pathExtension.lowercased() == "log" } ?? []
    }

    static func migrateLegacyDirectory(
        from legacyDirectory: URL,
        to currentDirectory: URL,
        fileManager: FileManager = .default
    ) throws {
        guard legacyDirectory.standardizedFileURL != currentDirectory.standardizedFileURL,
              fileManager.fileExists(atPath: legacyDirectory.path) else { return }

        try prepareLogsDirectory(currentDirectory, fileManager: fileManager)
        // 不能跳过隐藏文件：否则 `.important.log` 不会被迁移，而下面判断目录为空时
        // 同样看不见它，最终 `removeItem` 会递归删掉从未检查过的内容（#999）。
        let legacyFiles = try fileManager.contentsOfDirectory(
            at: legacyDirectory,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension.lowercased() == "log" }

        for legacyFile in legacyFiles {
            var destination = currentDirectory.appendingPathComponent(legacyFile.lastPathComponent)
            if fileManager.fileExists(atPath: destination.path) {
                let baseName = legacyFile.deletingPathExtension().lastPathComponent
                let extensionName = legacyFile.pathExtension
                let suffix = UUID().uuidString
                let migratedName = extensionName.isEmpty
                    ? "\(baseName)-legacy-\(suffix)"
                    : "\(baseName)-legacy-\(suffix).\(extensionName)"
                destination = currentDirectory.appendingPathComponent(migratedName)
            }
            try fileManager.moveItem(at: legacyFile, to: destination)
        }

        // 只有包含隐藏条目在内的完整枚举确认目录为空才删除；`removeItem` 对目录是
        // 递归删除，跳过隐藏文件时的空数组不能当作“目录已空”。
        if (try? fileManager.contentsOfDirectory(
            at: legacyDirectory,
            includingPropertiesForKeys: nil
        ).isEmpty) == true {
            try? fileManager.removeItem(at: legacyDirectory)
        }
    }

    // MARK: - Diagnostics Export

    func makeDiagnosticsArchive() async throws -> DiagnosticsArchive {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<DiagnosticsArchive, Error>) in
            queue.async { [self] in
                let buildArchive: () -> Void = { [self] in
                    self.queue.async { [self] in
                        _ = self.writePendingRecords(upTo: .distantFuture)
                        // 文件暂存与 ditto 压缩放到全局并发队列，不占用协调器串行队列。
                        DispatchQueue.global(qos: .utility).async { [self] in
                            do {
                                let archive = try self.makeDiagnosticsArchiveOnQueue()
                                continuation.resume(returning: archive)
                            } catch {
                                continuation.resume(throwing: error)
                            }
                        }
                    }
                }
                guard self.isRunning, !self.isFileLoggingDisabled else {
                    buildArchive()
                    return
                }
                // OSLog 补读放在 `pollQueue`，完成后回到 `queue` 串行 ingest 再归档。
                let startDate = self.lastPolledDate
                let subsystem = self.subsystem
                let readRecords = self.logRecordReader
                self.pollQueue.async { [self] in
                    let records = readRecords(subsystem, startDate)
                    self.queue.async { [self] in
                        if let records, !self.isFileLoggingDisabled {
                            _ = self.ingest(records, upTo: .distantFuture)
                        }
                        buildArchive()
                    }
                }
            }
        }
    }

    private func makeDiagnosticsArchiveOnQueue() throws -> DiagnosticsArchive {
        let fileManager = FileManager.default
        let stagingDirectory = fileManager.temporaryDirectory
            .appendingPathComponent("LumiDiagnostics-\(UUID().uuidString)", isDirectory: true)
        let stagedLogsDirectory = stagingDirectory.appendingPathComponent("logs", isDirectory: true)
        try fileManager.createDirectory(at: stagedLogsDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: stagingDirectory) }

        for source in logFiles(in: logsDirectory) {
            let destination = stagedLogsDirectory.appendingPathComponent(source.lastPathComponent)
            try fileManager.copyItem(at: source, to: destination)
        }

        let manifest = DiagnosticManifest(
            exportedAt: Date(),
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            build: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown",
            environment: Self.environmentName,
            operatingSystem: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: Self.architectureName,
            processID: ProcessInfo.processInfo.processIdentifier,
            logFileCount: logFiles(in: logsDirectory).count
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: stagingDirectory.appendingPathComponent("manifest.json"), options: .atomic)

        let filename = "Lumi-Diagnostics-\(Self.archiveTimestamp()).zip"
        let archiveURL = fileManager.temporaryDirectory.appendingPathComponent(filename)
        try? fileManager.removeItem(at: archiveURL)
        try runDittoArchive(source: stagingDirectory, destination: archiveURL)
        return DiagnosticsArchive(url: archiveURL, filename: filename)
    }

    private func runDittoArchive(source: URL, destination: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, destination.path]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        // 先并发排空 stderr 再 waitUntilExit，避免错误输出填满 64KB 管道缓冲后子进程卡死。
        let stderrBox = LockedData()
        let drainGroup = DispatchGroup()
        drainGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            stderrBox.store(data)
            drainGroup.leave()
        }
        defer {
            try? errorPipe.fileHandleForReading.close()
            try? errorPipe.fileHandleForWriting.close()
        }
        do {
            try process.run()
        } catch {
            // 子进程未拉起时也要先关掉管道写端让后台读循环读到 EOF，只由读者 leave 一次。
            try? errorPipe.fileHandleForWriting.close()
            drainGroup.wait()
            throw error
        }
        process.waitUntilExit()
        drainGroup.wait()
        guard process.terminationStatus == 0 else {
            let error = String(data: stderrBox.value(), encoding: .utf8)
                ?? "ditto exited with status \(process.terminationStatus)"
            throw FileLogError.archiveCreationFailed(error.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private static var environmentName: String {
        #if DEBUG
        return "Debug"
        #else
        return "Production"
        #endif
    }

    private static var architectureName: String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    private static func archiveTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        return formatter.string(from: Date())
    }

    private struct DiagnosticManifest: Codable {
        let exportedAt: Date
        let version: String
        let build: String
        let environment: String
        let operatingSystem: String
        let architecture: String
        let processID: Int32
        let logFileCount: Int
    }

    private enum FileLogError: LocalizedError {
        case archiveCreationFailed(String)

        var errorDescription: String? {
            switch self {
            case let .archiveCreationFailed(message):
                return "无法创建诊断日志压缩包：\(message)"
            }
        }
    }
}

// MARK: - OSLogEntryLog.Level String Representation

extension OSLogEntryLog.Level {
    var stringValue: String {
        switch self {
        case .undefined:    return "VERBOSE"
        case .debug:        return "DEBUG"
        case .info:         return "INFO"
        case .notice:       return "NOTICE"
        case .error:        return "ERROR"
        case .fault:        return "FAULT"
        @unknown default:   return "UNKNOWN"
        }
    }
}

private final class LockedData: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func store(_ newValue: Data) {
        lock.lock()
        data = newValue
        lock.unlock()
    }

    func value() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return data
    }
}
