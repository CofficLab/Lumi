import Foundation

/// 一个已挂载卷的快照。
struct VolumeSnapshot: Identifiable, Equatable, Sendable {
    /// 卷 UUID；拿不到 UUID 时回退到挂载路径，保证列表稳定。
    let id: String
    let name: String
    let mountPath: String
    /// 挂载来源设备，如 `/dev/disk3s1s1`。
    let device: String
    /// 文件系统类型，如 `apfs`、`exfat`、`ntfs`。
    let fileSystem: String
    let total: Int64
    let available: Int64
    /// 包含可清除空间在内的可用容量（Finder 展示的口径）。
    let availableForImportantUsage: Int64?
    let isInternal: Bool
    let isEjectable: Bool
    let isRemovable: Bool
    let isReadOnly: Bool
    let isLocal: Bool
    let isRoot: Bool
    let uuid: String?
    let creationDate: Date?

    var used: Int64 { max(0, total - available) }

    /// 可清除空间 = “重要用途可用容量” − 当前可用容量，拿不到时为 nil。
    var purgeable: Int64? {
        guard let availableForImportantUsage else { return nil }
        return max(0, availableForImportantUsage - available)
    }

    var usageFraction: Double {
        guard total > 0 else { return 0 }
        return min(1, Double(used) / Double(total))
    }
}

/// 一块物理磁盘（由 `IOBlockStorageDevice` 描述）。
struct PhysicalDisk: Identifiable, Equatable, Sendable {
    let id: String
    let bsdName: String?
    let productName: String?
    let vendorName: String?
    let serialNumber: String?
    let firmwareRevision: String?
    /// 介质类型，如 `Solid State` / `Rotational`。
    let mediumType: String?
    /// 物理接口，如 `PCI-Express` / `SATA` / `USB`。
    let interconnect: String?
    /// 接口位置，如 `Internal` / `External`。
    let location: String?
    let size: Int64?

    var isExternal: Bool {
        location?.localizedCaseInsensitiveContains("external") == true
    }
}
