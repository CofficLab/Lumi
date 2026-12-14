import Combine
import Foundation
import KitDownload
import KitLLM

@MainActor
public final class MLXDownloadManager: ObservableObject {
    public static let shared = MLXDownloadManager()
    nonisolated public static let downloadSpeedLimitKey = "mlx.download.maxBytesPerSecond"

    @Published public private(set) var status: MLXDownloadStatus = .idle
    @Published public private(set) var progress = MLXDownloadProgress()
    @Published public private(set) var downloadingModelID: String?
    @Published public private(set) var currentFileName: String?
    @Published public private(set) var currentFileSize: Int64 = 0
    @Published public private(set) var currentFileDownloadedBytes: Int64 = 0
    @Published public private(set) var downloadSpeedLimit: Int?

    private let downloadManager: KitDownload.DownloadManager
    private var stateSubject: CurrentValueSubject<LLMModelDownloadState, Never>?
    /// 缓存目录的磁盘扫描结果缓存。
    ///
    /// 进度事件（底层每 64KB 一次）只读缓存，扫描本身只在结构性变化时
    /// 重算，避免把进度回调放大成持续的全目录扫描。
    private let cacheIndex = MLXDownloadCacheIndex()
    /// 排队等待下载的模型；按入队顺序串行执行。
    ///
    /// 过去开始新下载会直接取消进行中的下载，用户在界面上点了第二个模型
    /// 就会静默丢掉第一个的进度。改为排队后已下载的分片与进行中的任务都
    /// 不再被隐式破坏。
    private var queue = MLXDownloadQueue()
    private var drainTask: Task<Void, Never>?
    private var downloadTask: Task<Void, Never>?
    private var downloadKitCancellation: Task<Void, Never>?
    var activeOperationID: UUID?
    private var pausedModelID: String?
    /// 最近一次失败的模型 id。
    ///
    /// 失败时 `downloadingModelID` 已清空，若不另外记住出错的模型，发布出去的
    /// 状态就不知道该把失败原因显示在哪一行（#411 同类问题）。
    private var failedModelID: String?
    private var isPauseRequested = false
    private var isShutdown = false
    private var resumeFloorFraction: Double?
    /// 当前可用的 Hugging Face 端点；失败后切到镜像并记住。
    private var preferredEndpoint: MLXEndpoint = .official

    private init() {
        let initialLimit = Self.readSpeedLimit()
        downloadSpeedLimit = initialLimit
        downloadManager = KitDownload.DownloadManager(configuration: .init(
            downloadDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("lumi-mlx-download"),
            maxConcurrentDownloads: 1,
            timeoutInterval: 3600,
            enableResume: true,
            maxBytesPerSecond: initialLimit
        ))
    }

    public var downloadState: LLMModelDownloadState {
        makeDownloadState()
    }

    /// 已完成的磁盘扫描次数。
    ///
    /// 诊断与回归测试用：下载进度事件不应让它增长——进度只更新字节数与
    /// 比例，不触发全目录扫描。
    var cacheScanCount: Int {
        cacheIndex.scanCount
    }

    /// 作废缓存扫描结果，下次读取时重新扫描磁盘。
    func invalidateCacheSnapshot() {
        cacheIndex.invalidate()
    }

    public var downloadStatePublisher: AnyPublisher<LLMModelDownloadState, Never> {
        if stateSubject == nil {
            stateSubject = CurrentValueSubject(downloadState)
        }
        return stateSubject!.eraseToAnyPublisher()
    }

    public var modelCacheDirectoryURL: URL {
        MLXModelPaths.modelsDirectory
    }

    public func deleteDownloadedModel(modelID: String) throws {
        if MLXRuntime.shared.isModelResident(modelID: modelID) {
            throw MLXProviderError.modelInUse(modelID)
        }
        let directory = MLXModelPaths.modelDirectory(for: modelID)
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.removeItem(at: directory)
        cacheIndex.invalidate()
        refreshDownloadState()
    }

    /// 显式刷新下载状态：磁盘可能已被外部改动，重算缓存扫描结果。
    public func refreshDownloadState() {
        cacheIndex.invalidate()
        stateSubject?.send(downloadState)
    }

    public func configure(rootDirectory: URL) {
        isShutdown = false
        MLXModelPaths.configure(rootDirectory: rootDirectory)
        // 模型根目录变了：此前的扫描结果指向旧目录，必须作废。
        cacheIndex.invalidate()
    }

    public func download(modelID: String) async {
        guard !isShutdown else { return }
        guard MLXProviderCatalog.registrations.contains(where: { $0.id == modelID }) else {
            fail(MLXDownloadError.invalidModelID(modelID), modelID: modelID)
            return
        }
        // 同一模型已在下载：等它结束，不重复入队。
        if downloadingModelID == modelID, status == .downloading, let task = downloadTask {
            await task.value
            return
        }
        if !queue.contains(modelID) {
            queue.enqueue(modelID)
        }
        if let drain = drainTask {
            await drain.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.drainQueue()
        }
        drainTask = task
        await task.value
    }

    public func pause() {
        guard status == .downloading, let modelID = downloadingModelID else { return }
        isPauseRequested = true
        pausedModelID = modelID
        resumeFloorFraction = progress.fractionCompleted
        progress.speed = nil
        status = .paused
        downloadTask?.cancel()
        downloadTask = nil
        cancelDownloadKit()
        refreshDownloadState()
    }

    public func resume() async {
        // 不要求当前状态仍是 `.paused`：暂停期间用户可能已开始另一个模型的
        // 下载，此时暂停的模型仍要能插回队首，否则它再也点不了「继续」。
        guard let modelID = pausedModelID else { return }
        isPauseRequested = false
        // 暂停的模型插回队首，剩余队列保持原有顺序排在它之后。
        queue.requeueFirst(modelID)
        if let drain = drainTask {
            await drain.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.drainQueue()
        }
        drainTask = task
        await task.value
    }

    public func cancel() {
        queue.removeAll()
        cancel(resetPublishedState: true)
    }

    public func shutdown() {
        guard !isShutdown else { return }
        isShutdown = true
        queue.removeAll()
        cancel(resetPublishedState: true)
    }

    public func updateDownloadSpeed(bytesPerSecond: Int?) {
        // 0 与负值统一按「不限速」处理：限速器把非正速率视为死等，
        // 直接透传会让下载静默停住。
        let normalized: Int? = (bytesPerSecond ?? 0) > 0 ? bytesPerSecond : nil
        downloadSpeedLimit = normalized
        MLXProviderPluginLocalStore.shared.setDownloadSpeedLimit(normalized)
        let manager = downloadManager
        Task { await manager.setMaxBytesPerSecond(normalized) }
        refreshDownloadState()
    }

    nonisolated public func currentSpeedLimitBytes() -> Int {
        return max(0, MLXProviderPluginLocalStore.shared.downloadSpeedLimit ?? 0)
    }

    /// 串行消费下载队列。
    ///
    /// 暂停时保留剩余队列，由 ``resume()`` 继续；取消与关闭则清空队列。
    private func drainQueue() async {
        while !isShutdown, !Task.isCancelled, let modelID = queue.dequeue() {
            await runQueuedDownload(modelID: modelID)
            if status == .paused { break }
        }
        drainTask = nil
    }

    private func runQueuedDownload(modelID: String) async {
        // 上一次 pause / cancel 触发的底层取消可能还没落地，先等它收尾，
        // 否则新任务会和残留的写入并发。
        await awaitDownloadKitCancellation()
        let operationID = UUID()
        activeOperationID = operationID
        isPauseRequested = false
        failedModelID = nil
        let resumeFloor = pausedModelID == modelID ? resumeFloorFraction : nil
        if pausedModelID == modelID { pausedModelID = nil }
        resumeFloorFraction = resumeFloor
        downloadingModelID = modelID
        status = .downloading
        progress = MLXDownloadProgress()
        refreshDownloadState()

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runDownload(modelID: modelID, operationID: operationID)
        }
        downloadTask = task
        await task.value
        downloadTask = nil
    }

    private func runDownload(modelID: String, operationID: UUID) async {
        do {
            let files = try await fetchFiles(modelID: modelID)
            guard !files.isEmpty else { throw MLXDownloadError.noFilesAvailable }
            guard files.contains(where: { $0.path == "config.json" }),
                  files.contains(where: { $0.path == "tokenizer.json" }) else {
                throw MLXDownloadError.missingRequiredFiles
            }

            let modelDirectory = MLXModelPaths.modelDirectory(for: modelID)
            try FileManager.default.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
            let totalBytes = files.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
            try verifyDiskSpace(totalBytes: totalBytes, modelDirectory: modelDirectory)
            progress.totalFiles = files.count
            progress.totalBytes = totalBytes
            progress.completedFiles = 0
            progress.downloadedBytes = 0

            var completedBytes: Int64 = 0
            var completedFiles = 0
            for file in files {
                try Task.checkCancellation()
                guard activeOperationID == operationID else { return }

                let destination = destinationURL(for: file.path, in: modelDirectory)
                let localSize = fileSize(at: destination)
                if let expectedSize = file.size, localSize == expectedSize {
                    completedBytes += expectedSize
                    completedFiles += 1
                    publishProgress(
                        operationID: operationID,
                        completedBytes: completedBytes,
                        currentBytes: 0,
                        completedFiles: completedFiles,
                        totalFiles: files.count,
                        totalBytes: totalBytes,
                        speed: nil
                    )
                    continue
                }

                currentFileName = file.path
                currentFileSize = file.size ?? 0
                currentFileDownloadedBytes = max(0, localSize)
                let task = KitDownload.DownloadTask(
                    id: "mlx-\(modelID)-\(file.path)",
                    url: try preferredEndpoint.fileURL(modelID: modelID, path: file.path),
                    destination: destination,
                    expectedSize: file.size
                )
                let completedBytesBeforeCurrentFile = completedBytes
                let completedFilesBeforeCurrentFile = completedFiles

                _ = try await downloadManager.download(task) { [weak self] fileProgress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.currentFileDownloadedBytes = fileProgress.downloadedBytes
                        self.publishProgress(
                            operationID: operationID,
                            completedBytes: completedBytesBeforeCurrentFile,
                            currentBytes: fileProgress.downloadedBytes,
                            completedFiles: completedFilesBeforeCurrentFile,
                            totalFiles: files.count,
                            totalBytes: totalBytes,
                            speed: fileProgress.bytesPerSecond
                        )
                    }
                }

                let finalSize = fileSize(at: destination)
                if let expectedSize = file.size, finalSize != expectedSize {
                    throw MLXDownloadError.incompleteFile(file.path)
                }
                completedBytes += file.size ?? finalSize
                completedFiles += 1
                publishProgress(
                    operationID: operationID,
                    completedBytes: completedBytes,
                    currentBytes: 0,
                    completedFiles: completedFiles,
                    totalFiles: files.count,
                    totalBytes: totalBytes,
                    speed: nil
                )
            }

            try MLXModelDownloader.markComplete(directory: modelDirectory)
            // 模型已落盘：缓存内容变了，下一次状态求值必须重新扫描。
            cacheIndex.invalidate()
            guard activeOperationID == operationID, !Task.isCancelled else { return }
            progress.fractionCompleted = 1
            progress.downloadedBytes = max(progress.downloadedBytes, totalBytes)
            progress.completedFiles = files.count
            progress.speed = nil
            status = .completed
            downloadingModelID = nil
            pausedModelID = nil
            resumeFloorFraction = nil
            activeOperationID = nil
            currentFileName = nil
            currentFileSize = 0
            currentFileDownloadedBytes = 0
            refreshDownloadState()
        } catch {
            guard activeOperationID == operationID else { return }
            if isPauseRequested {
                status = .paused
                pausedModelID = modelID
                return
            }
            if status == .idle || isShutdown { return }
            status = .failed(Self.message(for: error))
            failedModelID = modelID
            downloadingModelID = nil
            activeOperationID = nil
            currentFileName = nil
            currentFileSize = 0
            currentFileDownloadedBytes = 0
            resumeFloorFraction = nil
            refreshDownloadState()
        }
    }

    /// 下载前确认卷剩余空间足够容纳尚未写入的部分。
    private func verifyDiskSpace(totalBytes: Int64, modelDirectory: URL) throws {
        guard totalBytes > 0 else { return }
        let available = MLXDiskSpacePolicy.availableCapacity(at: modelDirectory)
        // 读不到可用空间时不做判定：查询失败不该把所有下载都拦下。
        guard available > 0 else { return }
        let verdict = MLXDiskSpacePolicy.evaluate(
            totalBytes: totalBytes,
            alreadyOnDiskBytes: Self.currentCacheSizeBytes(in: modelDirectory),
            availableBytes: available
        )
        guard verdict.isSufficient else {
            throw MLXDownloadError.insufficientDiskSpace(
                requiredBytes: verdict.requiredBytes,
                availableBytes: verdict.availableBytes
            )
        }
    }

    private func fail(_ error: MLXDownloadError, modelID: String? = nil) {
        status = .failed(error.localizedDescription)
        failedModelID = modelID
        refreshDownloadState()
    }

    private static func message(for error: Error) -> String {
        MLXDownloadError.mapped(from: error)?.localizedDescription ?? error.localizedDescription
    }

    /// 拉取仓库文件树；当前端点不通时回退到另一个端点。
    private func fetchFiles(modelID: String) async throws -> [MLXHFFileEntry] {
        let candidates = [preferredEndpoint] + MLXEndpoint.all.filter { $0 != preferredEndpoint }
        var lastError: Error = MLXDownloadError.invalidResponse
        for endpoint in candidates {
            do {
                let entries = try await fetchFiles(modelID: modelID, from: endpoint)
                preferredEndpoint = endpoint
                return entries
            } catch let error as MLXDownloadError {
                // 只有传输层失败才值得换端点；HTTP 404 之类的业务错误换站也一样。
                switch error {
                case .networkUnreachable, .invalidResponse:
                    lastError = error
                default:
                    throw error
                }
            } catch {
                lastError = error
            }
        }
        throw MLXDownloadError.mapped(from: lastError) ?? lastError
    }

    private func fetchFiles(modelID: String, from endpoint: MLXEndpoint) async throws -> [MLXHFFileEntry] {
        let url = try endpoint.treeURL(modelID: modelID)
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw MLXDownloadError.invalidResponse }
        guard http.statusCode == 200 else { throw MLXDownloadError.httpError(http.statusCode) }
        let entries = try JSONDecoder().decode([MLXHFFileEntry].self, from: data)
        return entries
            .filter { $0.type == "file" && Self.isRequiredFile($0.path) }
            .sorted { $0.path < $1.path }
    }

    private func destinationURL(for path: String, in directory: URL) -> URL {
        path.split(separator: "/").reduce(directory) { url, component in
            url.appendingPathComponent(String(component), isDirectory: false)
        }
    }

    /// 模型仓库里真正需要落盘的文件。
    ///
    /// 排除其他框架的权重（onnx / flax / tf / pytorch）与文档，只保留
    /// MLX 加载路径会读到的后缀。纯函数，不依赖主 actor。
    nonisolated static func isRequiredFile(_ path: String) -> Bool {
        let lower = path.lowercased()
        let filename = lower.split(separator: "/").last.map(String.init) ?? lower
        if ["readme.md", "license"].contains(filename) || lower.contains("/.git/") {
            return false
        }
        if ["onnx/", "flax_", "tf_", "pytorch_"].contains(where: { lower.contains($0) }) {
            return false
        }
        return [".safetensors", ".json", ".txt", ".py", ".jinja", ".model", ".tiktoken"]
            .contains(where: { filename.hasSuffix($0) })
    }

    func publishProgress(
        operationID: UUID,
        completedBytes: Int64,
        currentBytes: Int64,
        completedFiles: Int,
        totalFiles: Int,
        totalBytes: Int64,
        speed: Double?
    ) {
        guard activeOperationID == operationID else { return }
        progress.completedFiles = completedFiles
        progress.totalFiles = totalFiles
        progress.downloadedBytes = min(totalBytes, max(0, completedBytes + currentBytes))
        progress.totalBytes = totalBytes
        progress.speed = speed
        progress.fractionCompleted = MLXProgressPolicy.fraction(
            downloadedBytes: progress.downloadedBytes,
            totalBytes: totalBytes,
            completedFiles: completedFiles,
            totalFiles: totalFiles,
            floor: resumeFloorFraction
        )
        // 进度事件只更新字节数与比例，发布状态时**不得**作废缓存扫描结果：
        // 底层每 64KB 回调一次，若每次都 invalidate 会把进度放大成持续的全目录
        // 扫描（#1125）。模型集合与缓存大小只在结构性变化时重算。
        publishDownloadState()
    }

    /// 发布当前下载状态，读取缓存的磁盘扫描结果，不作废缓存。
    ///
    /// 与 ``refreshDownloadState()`` 的区别：后者用于结构性变化（完成 / 删除 /
    /// 取消 / 显式刷新），会先作废缓存再求值；本方法供高频进度事件使用，只读缓存。
    private func publishDownloadState() {
        stateSubject?.send(downloadState)
    }

    /// 发布出去的模型 id：进行中取当前模型，失败态保留出错的模型。
    private var publishedModelID: String? {
        if let downloadingModelID { return downloadingModelID }
        guard case .failed = status else { return nil }
        return failedModelID
    }

    private func makeDownloadState() -> LLMModelDownloadState {
        // 磁盘扫描结果走缓存索引：进度事件（底层每 64KB 一次）只读缓存，
        // 扫描本身只在结构性变化时重算。
        let cache = cacheIndex.snapshot { scanDownloadCache() }
        return LLMModelDownloadState(
            status: mapStatus(status),
            modelID: publishedModelID,
            progress: LLMModelDownloadProgress(
                fractionCompleted: progress.fractionCompleted,
                completedFiles: progress.completedFiles,
                totalFiles: progress.totalFiles,
                downloadedBytes: progress.downloadedBytes,
                totalBytes: progress.totalBytes,
                speedBytesPerSecond: progress.speed
            ),
            currentFileName: currentFileName,
            downloadedModelIDs: cache.downloadedModelIDs,
            downloadedModelSizesBytes: cache.downloadedModelSizesBytes,
            cacheSizeBytes: cache.cacheSizeBytes,
            speedLimitBytesPerSecond: downloadSpeedLimit
        )
    }

    /// 扫描下载缓存：逐模型检查完成标记 + 递归统计缓存目录大小。
    ///
    /// 这是全量磁盘操作，只在结构性变化后被调用一次。
    private func scanDownloadCache() -> MLXDownloadCacheIndex.Snapshot {
        cacheScanner()
    }

    /// 缓存扫描实现。
    ///
    /// 默认走真实的磁盘扫描；测试可替换为计数桩，断言进度事件不会触发扫描。
    var cacheScanner: () -> MLXDownloadCacheIndex.Snapshot = {
        var downloadedModelIDs = Set<String>()
        var downloadedModelSizesBytes: [String: Int64] = [:]
        for model in MLXProviderCatalog.availableRegistrations {
            let directory = MLXModelPaths.modelDirectory(for: model.id)
            guard MLXModelDownloader.isComplete(directory: directory) else { continue }
            downloadedModelIDs.insert(model.id)
            downloadedModelSizesBytes[model.id] = MLXDownloadManager.currentCacheSizeBytes(in: directory)
        }
        return MLXDownloadCacheIndex.Snapshot(
            downloadedModelIDs: downloadedModelIDs,
            downloadedModelSizesBytes: downloadedModelSizesBytes,
            cacheSizeBytes: MLXDownloadManager.currentCacheSizeBytes(in: MLXModelPaths.modelsDirectory)
        )
    }

    private func mapStatus(_ status: MLXDownloadStatus) -> LLMModelDownloadStatus {
        switch status {
        case .idle: return .idle
        case .downloading: return .downloading
        case .paused: return .paused
        case .completed: return .completed
        case .failed(let message): return .failed(message)
        }
    }

    /// 递归统计缓存目录的总字节数。
    ///
    /// 这是全量磁盘操作：只应在结构性变化后被调用一次（见 ``cacheIndex``）。
    private static func currentCacheSizeBytes(in directory: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        return enumerator.reduce(into: Int64(0)) { total, item in
            guard let url = item as? URL,
                  let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
                  values.isDirectory != true else { return }
            total += Int64(values.fileSize ?? 0)
        }
    }

    private func fileSize(at url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true else { return 0 }
        return Int64(values.fileSize ?? 0)
    }

    private func cancel(resetPublishedState: Bool) {
        isPauseRequested = false
        pausedModelID = nil
        activeOperationID = nil
        downloadTask?.cancel()
        downloadTask = nil
        cancelDownloadKit()
        if resetPublishedState {
            status = .idle
            downloadingModelID = nil
            failedModelID = nil
            currentFileName = nil
            currentFileSize = 0
            currentFileDownloadedBytes = 0
            progress = MLXDownloadProgress()
            resumeFloorFraction = nil
            refreshDownloadState()
        }
    }

    private func cancelDownloadKit() {
        let manager = downloadManager
        downloadKitCancellation = Task { await manager.cancelAll() }
    }

    private func awaitDownloadKitCancellation() async {
        if let cancellation = downloadKitCancellation {
            await cancellation.value
            downloadKitCancellation = nil
        }
    }

    private static func readSpeedLimit() -> Int? {
        MLXProviderPluginLocalStore.shared.downloadSpeedLimit
    }
}
