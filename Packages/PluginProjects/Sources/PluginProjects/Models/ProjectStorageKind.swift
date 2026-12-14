import Foundation

/// 项目所在存储卷的类型。
///
/// 用于在 UI 上区分本机内置磁盘与外置设备（U 盘、移动硬盘、外置硬盘盒等），
/// 并把「目录已从磁盘上消失」这类异常状态单独标出来。
enum ProjectStorageKind: Equatable, Sendable {
    /// 本机内置磁盘。
    case internalDisk
    /// 外置设备（U 盘、移动硬盘、外置硬盘盒）。
    case externalDisk
    /// 网络卷（NAS、SMB/NFS 挂载）。
    case networkVolume
    /// 项目目录在磁盘上已不存在（目录被删除或移动）。
    case missingDirectory
    /// 目录仍存在，但所在卷不可达（设备被拔出、挂载点消失等）。
    case unreachableVolume

    /// 对应的 SF Symbol 名称。
    var symbolName: String {
        switch self {
        case .internalDisk: "folder"
        case .externalDisk: "externaldrive.fill"
        case .networkVolume: "network"
        case .missingDirectory: "folder.badge.questionmark"
        case .unreachableVolume: "exclamationmark.triangle.fill"
        }
    }

    /// 是否属于「项目不可用」状态。
    ///
    /// 这类项目的目录已经不在磁盘原位，界面需要给出显式标记而不是普通文件夹图标。
    var isUnavailable: Bool {
        switch self {
        case .missingDirectory, .unreachableVolume: true
        case .internalDisk, .externalDisk, .networkVolume: false
        }
    }

    /// 是否可以被判定为「已失效、可从项目列表中清理」。
    ///
    /// 只有 `missingDirectory`（目录在磁盘上确实不存在）才可清理。
    /// `unreachableVolume` 是「当前读不到」——U 盘被拔出、网络卷断开时
    /// 挂载点目录会整体消失，设备接回来项目就恢复有效；把它当成失效清理掉
    /// 等于丢用户数据。探测器已把「/Volumes 下挂载点缺失」归为不可达。
    var isCleanable: Bool {
        self == .missingDirectory
    }
}
