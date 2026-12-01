import Foundation
import IOKit

/// 收集卷与物理磁盘信息。
///
/// 卷走 Foundation 的 `URLResourceValues` + `statfs`，物理磁盘走 IOKit 的
/// `IOBlockStorageDevice` 属性。两条路径都不依赖 `system_profiler` / `diskutil`
/// 之类的命令行工具，因此也能在沙盒 / App Store 构建里运行。
enum DiskInfoService {

    // MARK: - Volumes

    nonisolated static func loadVolumes() -> [VolumeSnapshot] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeUUIDStringKey,
            .volumeCreationDateKey,
            .volumeIsInternalKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeIsReadOnlyKey,
            .volumeIsLocalKey,
            .volumeIsBrowsableKey,
            .volumeIsRootFileSystemKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]

        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: []
        ) else {
            return []
        }

        let mountTable = mountInfoTable()

        var volumes: [VolumeSnapshot] = []
        for url in urls {
            let path = url.path
            // APFS 的系统辅助卷（Preboot / VM / Recovery / Update）对用户没有意义。
            if path.hasPrefix("/System/Volumes/") { continue }

            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  let total = values.volumeTotalCapacity, total > 0
            else { continue }

            // 只保留 Finder 可见的卷：过滤掉 devfs、模拟器 / cryptex 之类的内部挂载。
            guard values.volumeIsBrowsable ?? true else { continue }

            let stat = mountTable[path]
            let resolvedName = values.volumeName.flatMap { $0.isEmpty ? nil : $0 }
                ?? url.lastPathComponent

            volumes.append(
                VolumeSnapshot(
                    id: values.volumeUUIDString ?? path,
                    name: resolvedName,
                    mountPath: path,
                    device: stat?.device ?? "",
                    fileSystem: stat?.fileSystem ?? "",
                    total: Int64(total),
                    available: Int64(values.volumeAvailableCapacity ?? 0),
                    availableForImportantUsage: values.volumeAvailableCapacityForImportantUsage,
                    isInternal: values.volumeIsInternal ?? true,
                    isEjectable: values.volumeIsEjectable ?? false,
                    isRemovable: values.volumeIsRemovable ?? false,
                    isReadOnly: values.volumeIsReadOnly ?? false,
                    isLocal: values.volumeIsLocal ?? true,
                    isRoot: values.volumeIsRootFileSystem ?? (path == "/"),
                    uuid: values.volumeUUIDString,
                    creationDate: values.volumeCreationDate
                )
            )
        }

        return volumes.sorted { lhs, rhs in
            if lhs.isRoot != rhs.isRoot { return lhs.isRoot }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Physical disks

    nonisolated static func loadPhysicalDisks() -> [PhysicalDisk] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOBlockStorageDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var disks: [PhysicalDisk] = []
        var index = 0

        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            index += 1

            let properties = properties(of: service)
            let characteristics = properties?["Device Characteristics"] as? [String: Any] ?? [:]
            let protocolCharacteristics = characteristics["Protocol Characteristics"] as? [String: Any] ?? [:]
            let media = findWholeMedia(in: service, depth: 0)

            let product = characteristics["Product Name"] as? String
            let vendor = characteristics["Vendor Name"] as? String
            let serial = (characteristics["Serial Number"] as? String)
                ?? (properties?["Serial Number"] as? String)
            let firmware = (characteristics["Firmware Revision"] as? String)
                ?? (properties?["Firmware Revision"] as? String)
            let medium = characteristics["Medium Type"] as? String
            let interconnect = protocolCharacteristics["Physical Interconnect"] as? String
            let location = protocolCharacteristics["Physical Interconnect Location"] as? String

            // 既没有型号也没有容量的服务多半是虚拟 / 空壳设备。
            guard product != "Disk Image", product != nil || media?.size != nil else { continue }

            disks.append(
                PhysicalDisk(
                    id: media?.bsdName ?? "disk-service-\(index)",
                    bsdName: media?.bsdName,
                    productName: product,
                    vendorName: vendor,
                    serialNumber: serial,
                    firmwareRevision: firmware,
                    mediumType: medium,
                    interconnect: interconnect,
                    location: location,
                    size: media?.size
                )
            )
        }

        return disks.sorted { ($0.size ?? 0) > ($1.size ?? 0) }
    }

    // MARK: - IORegistry helpers

    private struct MediaInfo {
        let bsdName: String?
        let size: Int64?
    }

    /// 从 `IOBlockStorageDevice` 向下找整盘 `IOMedia`（`Whole == true`），
    /// 读取 BSD 名与容量。层级：device → driver → IOMedia。
    private nonisolated static func findWholeMedia(in service: io_object_t, depth: Int) -> MediaInfo? {
        guard depth < 5 else { return nil }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let child = IOIteratorNext(iterator)
            if child == 0 { break }
            defer { IOObjectRelease(child) }

            if IOObjectConformsTo(child, "IOMedia") != 0 {
                let props = properties(of: child)
                let isWhole = (props?["Whole"] as? NSNumber)?.boolValue ?? false
                if isWhole {
                    let bsdName = props?["BSD Name"] as? String
                    let size = (props?["Size"] as? NSNumber)?.int64Value
                    return MediaInfo(bsdName: bsdName, size: size)
                }
            }

            if let found = findWholeMedia(in: child, depth: depth + 1) {
                return found
            }
        }
        return nil
    }

    private nonisolated static func properties(of service: io_object_t) -> [String: Any]? {
        var reference: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &reference, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = reference?.takeRetainedValue() as NSDictionary?
        else {
            return nil
        }
        return dictionary as? [String: Any]
    }

    // MARK: - Mount table

    /// 一次性取出所有挂载点 → (设备, 文件系统) 的映射。
    ///
    /// 不用 `statfs(...)` 函数：它和同名 struct 冲突，在 Swift 里无法可靠解析；
    /// `getmntinfo` 直接返回挂载表，语义也更贴合这里「按挂载点查」的需求。
    private nonisolated static func mountInfoTable() -> [String: (device: String, fileSystem: String)] {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&buffer, MNT_NOWAIT)
        guard count > 0, let buffer else { return [:] }

        var table: [String: (device: String, fileSystem: String)] = [:]
        for index in 0..<Int(count) {
            var entry = buffer[index]
            let mountPoint = cString(&entry.f_mntonname)
            table[mountPoint] = (cString(&entry.f_mntfromname), cString(&entry.f_fstypename))
        }
        return table
    }

    /// 把 C 的定长字符数组（如 `f_mntfromname: (CChar, …)`）转成 Swift String。
    private nonisolated static func cString<T>(_ tuple: inout T) -> String {
        withUnsafeBytes(of: &tuple) { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: CChar.self) else {
                return ""
            }
            return String(cString: base)
        }
    }
}
