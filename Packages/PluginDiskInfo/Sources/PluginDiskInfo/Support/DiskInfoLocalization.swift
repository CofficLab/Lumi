import Foundation
import LumiLocalizationKit

enum DiskInfoLocalization {
    static func string(_ key: String, bundle: Bundle = .module, locale: Locale = .current) -> String {
        LumiLocalization.string(key, bundle: bundle, locale: locale)
    }
}

enum DiskFormat {
    /// 容量展示（1000 进制，和 Finder / 系统信息一致）。
    static func capacity(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        let value = max(0, bytesPerSecond)
        if value < 1_024 {
            return String(format: "%.0f B/s", value)
        }
        if value < 1_024 * 1_024 {
            return String(format: "%.1f KB/s", value / 1_024)
        }
        if value < 1_024 * 1_024 * 1_024 {
            return String(format: "%.1f MB/s", value / (1_024 * 1_024))
        }
        return String(format: "%.2f GB/s", value / (1_024 * 1_024 * 1_024))
    }

    static func iops(_ value: Double) -> String {
        String(format: "%.0f IOPS", max(0, value))
    }

    static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", min(1, max(0, fraction)) * 100)
    }
}
