import Foundation

public enum MLXDownloadStatus: Equatable, Sendable {
    case idle
    case downloading
    case paused
    case completed
    case failed(String)
}

public struct MLXDownloadProgress: Equatable, Sendable {
    public var fractionCompleted: Double = 0
    public var completedFiles: Int = 0
    public var totalFiles: Int = 0
    public var downloadedBytes: Int64 = 0
    public var totalBytes: Int64 = 0
    public var speed: Double?

    public var percentLabel: String { "\(Int(fractionCompleted * 100))%" }

    public var speedLabel: String {
        guard let speed, speed > 0 else { return "" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return "\(formatter.string(fromByteCount: Int64(speed)))/s"
    }
}

struct MLXHFFileEntry: Decodable, Sendable, Equatable {
    let type: String
    let path: String
    let size: Int64?
}

enum MLXDownloadError: LocalizedError, Equatable {
    case invalidModelID(String)
    case invalidResponse
    case httpError(Int)
    case noFilesAvailable
    case missingRequiredFiles
    case incompleteFile(String)
    /// `requiredBytes` 为 0 表示写入中途空间耗尽，此时无法给出准确缺口。
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case networkUnreachable(String)

    var errorDescription: String? {
        switch self {
        case .invalidModelID(let id): return "无效的模型 ID：\(id)"
        case .invalidResponse: return "无法读取 Hugging Face 模型文件列表"
        case .httpError(let code): return "Hugging Face 请求失败（HTTP \(code)）"
        case .noFilesAvailable: return "模型没有可下载的文件"
        case .missingRequiredFiles: return "模型缺少 MLX 所需的配置文件"
        case .incompleteFile(let path): return "模型文件未完整下载：\(path)"
        case .insufficientDiskSpace(let requiredBytes, let availableBytes):
            guard requiredBytes > 0 else { return "磁盘空间不足，下载已中断。请清理磁盘后重试。" }
            let need = ByteCountFormatter.string(fromByteCount: requiredBytes, countStyle: .file)
            let have = ByteCountFormatter.string(fromByteCount: availableBytes, countStyle: .file)
            return "磁盘空间不足：还需要 \(need)，可用仅 \(have)。请清理磁盘后重试。"
        case .networkUnreachable(let detail):
            return "无法连接 Hugging Face（\(detail)）。请检查网络或代理设置后重试。"
        }
    }
}
