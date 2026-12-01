import Foundation

/// 一次测速可选的目标位置。
struct DiskSpeedTarget: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// 测试文件写入的目录。
    let directory: URL

    var path: String { directory.path }
}

enum DiskSpeedTestPhase: Equatable, Sendable {
    case preparing
    case writing
    case reading
}

/// 测速过程中的一次进度上报。
struct DiskSpeedProgress: Equatable, Sendable {
    let phase: DiskSpeedTestPhase
    /// 整体进度 0...1（写占前半程，读占后半程）。
    let fraction: Double
    /// 最新一段的瞬时吞吐（字节/秒）。
    let bytesPerSecond: Double
    /// 第几轮（从 1 开始）。
    let pass: Int
}

/// 测速结果。
struct DiskSpeedResult: Equatable, Sendable {
    let targetName: String
    let targetPath: String
    let fileBytes: Int64
    let writePasses: Int
    let readPasses: Int
    let writeBytesPerSecond: Double
    let readBytesPerSecond: Double
    let writeDuration: TimeInterval
    let readDuration: TimeInterval
    let completedAt: Date
}

/// 常见 ProRes 工作负载的码率门槛，用于 Blackmagic 风格的 “Will it work?” 对照。
struct DiskSpeedWorkload: Identifiable, Sendable {
    let id: String
    let name: String
    /// 所需顺序写入速度（10 进制 MB/s，各格式标称码率）。
    let megabytesPerSecond: Double

    /// 按实测写入速度判断是否胜任。
    func isSupported(byWriteBytesPerSecond bytes: Double) -> Bool {
        bytes / 1_000_000 >= megabytesPerSecond
    }

    static let commonProRes: [DiskSpeedWorkload] = [
        DiskSpeedWorkload(id: "prores-1080p30", name: "ProRes 422 HQ · 1080p30", megabytesPerSecond: 27.5),
        DiskSpeedWorkload(id: "prores-4k30", name: "ProRes 422 HQ · 4K30", megabytesPerSecond: 110),
        DiskSpeedWorkload(id: "prores-8k30", name: "ProRes 422 HQ · 8K30", megabytesPerSecond: 440),
        DiskSpeedWorkload(id: "prores-4444-4k60", name: "ProRes 4444 XQ · 4K60", megabytesPerSecond: 500),
    ]
}

/// 表盘刻度的取值：把峰值向上取整到常用档位，读数才稳定。
enum DiskSpeedScale {
    private static let steps: [Double] = [100, 250, 500, 1000, 2000, 4000, 6000, 8000, 12_000, 16_000, 24_000]

    static func niceMax(for peakBytesPerSecond: Double) -> Double {
        let mebibyte = 1024.0 * 1024.0
        let peakInMB = max(0, peakBytesPerSecond) / mebibyte
        let step = steps.first { $0 >= peakInMB } ?? steps[steps.count - 1]
        return step * mebibyte
    }
}
