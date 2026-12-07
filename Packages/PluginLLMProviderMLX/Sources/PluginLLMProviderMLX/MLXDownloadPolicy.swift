import Foundation

/// Hugging Face 访问端点。
///
/// 官方站点在部分网络环境下不可达；镜像站提供同构的 API 与文件路径。
/// 下载链路按 ``MLXEndpoint/all`` 顺序尝试，一旦某个端点成功就记住它，
/// 后续文件下载直接复用，避免每个文件都重新试错。
enum MLXEndpoint: String, CaseIterable, Sendable {
    case official = "https://huggingface.co"
    case mirror = "https://hf-mirror.com"

    /// 尝试顺序：官方优先，失败后回退镜像。
    static let all: [MLXEndpoint] = [.official, .mirror]

    /// 仓库文件树 API。
    func treeURL(modelID: String) throws -> URL {
        let (owner, name) = try Self.split(modelID: modelID)
        return try Self.url("\(rawValue)/api/models/\(owner)/\(name)/tree/main?recursive=true", modelID: modelID)
    }

    /// 单个文件的下载地址。
    func fileURL(modelID: String, path: String) throws -> URL {
        let (owner, name) = try Self.split(modelID: modelID)
        let encodedPath = path.split(separator: "/")
            .map { Self.encode(String($0)) }
            .joined(separator: "/")
        return try Self.url(
            "\(rawValue)/\(owner)/\(name)/resolve/main/\(encodedPath)?download=true",
            modelID: modelID
        )
    }

    private static func split(modelID: String) throws -> (String, String) {
        let parts = modelID.split(separator: "/").map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            throw MLXDownloadError.invalidModelID(modelID)
        }
        return (encode(parts[0]), encode(parts[1]))
    }

    private static func encode(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? component
    }

    private static func url(_ string: String, modelID: String) throws -> URL {
        guard let url = URL(string: string) else { throw MLXDownloadError.invalidModelID(modelID) }
        return url
    }
}

/// 下载前的磁盘空间判定。
enum MLXDiskSpacePolicy {
    /// 写入后仍需为系统保留的余量。
    ///
    /// 把卷写满会让 macOS 整体进入异常状态（无法创建临时文件、App 崩溃），
    /// 因此即使模型刚好放得下也要拒绝。
    static let reserveBytes: Int64 = 2 * 1_073_741_824

    struct Verdict: Equatable, Sendable {
        /// 还需要写入的字节数（已扣除磁盘上已有的分片）。
        let requiredBytes: Int64
        /// 卷当前可用字节数。
        let availableBytes: Int64

        var isSufficient: Bool { availableBytes >= requiredBytes + reserveBytes }
    }

    /// - Parameters:
    ///   - totalBytes: 模型完整体积。
    ///   - alreadyOnDiskBytes: 目标目录里已存在的字节数（续传时大于 0）。
    ///   - availableBytes: 卷可用空间。
    static func evaluate(
        totalBytes: Int64,
        alreadyOnDiskBytes: Int64,
        availableBytes: Int64
    ) -> Verdict {
        Verdict(
            requiredBytes: max(0, totalBytes - max(0, alreadyOnDiskBytes)),
            availableBytes: max(0, availableBytes)
        )
    }

    /// 读取卷可用空间；优先取「重要用途可用量」，它已扣除系统预留。
    static func availableCapacity(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 {
            return Int64(important)
        }
        return Int64(values?.volumeAvailableCapacity ?? 0)
    }
}

/// 下载进度的取值规则。
enum MLXProgressPolicy {
    /// 下载过程中的显示上限。
    ///
    /// 全部字节写完不等于模型可用：还要校验文件完整性并写入完成标记。
    /// 留 1% 让「写完」到「可用」之间有可见的过渡，避免进度条先到 100%
    /// 再卡住，用户会以为界面死了。
    static let inProgressCap: Double = 0.99

    /// 计算展示比例。
    ///
    /// - Parameter floor: 续传前的比例；保证进度条不因重新拉取文件列表而回退。
    static func fraction(
        downloadedBytes: Int64,
        totalBytes: Int64,
        completedFiles: Int,
        totalFiles: Int,
        floor: Double?
    ) -> Double {
        let raw: Double
        if totalBytes > 0 {
            raw = min(1, Double(max(0, downloadedBytes)) / Double(totalBytes))
        } else if totalFiles > 0 {
            raw = Double(max(0, completedFiles)) / Double(totalFiles)
        } else {
            raw = 0
        }
        return max(floor ?? 0, min(inProgressCap, raw))
    }
}

extension MLXDownloadError {
    /// 把底层错误翻译成用户可行动的下载错误。
    ///
    /// 无法识别时返回 `nil`，由调用方回退到原始描述。
    static func mapped(from error: Error) -> MLXDownloadError? {
        if let downloadError = error as? MLXDownloadError { return downloadError }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return .networkUnreachable("网络未连接或已断开")
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .networkUnreachable("无法解析或连接 Hugging Face")
            case .timedOut:
                return .networkUnreachable("连接超时")
            default:
                return .networkUnreachable(urlError.localizedDescription)
            }
        }

        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == NSFileWriteOutOfSpaceError {
            return .insufficientDiskSpace(requiredBytes: 0, availableBytes: 0)
        }

        return nil
    }
}
