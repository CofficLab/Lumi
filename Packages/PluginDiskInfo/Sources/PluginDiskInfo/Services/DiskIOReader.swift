import Foundation
import IOKit

/// 读取全盘 I/O 累计计数器。
///
/// 数据源是 IORegistry 中每个 `IOBlockStorageDriver` 的 `Statistics` 字典，
/// 这里把所有驱动累加成一个总计数，再由 ViewModel 做差分得到实时速率。
enum DiskIOReader {
    struct Counters: Equatable, Sendable {
        var readBytes: UInt64 = 0
        var writeBytes: UInt64 = 0
        var readOperations: UInt64 = 0
        var writeOperations: UInt64 = 0
    }

    nonisolated static func currentCounters() -> Counters? {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOBlockStorageDriver"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS
        else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var total = Counters()
        var found = false

        while true {
            let service = IOIteratorNext(iterator)
            if service == 0 { break }
            defer { IOObjectRelease(service) }

            var reference: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &reference, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let dictionary = reference?.takeRetainedValue() as NSDictionary?,
                  let statistics = dictionary["Statistics"] as? NSDictionary
            else {
                continue
            }

            total.readBytes += uint64(statistics["Bytes (Read)"])
            total.writeBytes += uint64(statistics["Bytes (Write)"])
            total.readOperations += uint64(statistics["Operations (Read)"])
            total.writeOperations += uint64(statistics["Operations (Write)"])
            found = true
        }

        return found ? total : nil
    }

    private nonisolated static func uint64(_ value: Any?) -> UInt64 {
        if let number = value as? NSNumber { return number.uint64Value }
        if let value = value as? UInt64 { return value }
        if let value = value as? Int64 { return UInt64(max(value, 0)) }
        if let value = value as? Int { return UInt64(max(value, 0)) }
        return 0
    }
}
