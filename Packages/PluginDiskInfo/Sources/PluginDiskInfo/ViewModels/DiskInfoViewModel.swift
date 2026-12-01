import Foundation
import SwiftUI

@MainActor
final class DiskInfoViewModel: ObservableObject {
    static let historyLength = 60

    @Published private(set) var volumes: [VolumeSnapshot] = []
    @Published private(set) var physicalDisks: [PhysicalDisk] = []

    @Published private(set) var readBytesPerSecond: Double = 0
    @Published private(set) var writeBytesPerSecond: Double = 0
    @Published private(set) var readIOPS: Double = 0
    @Published private(set) var writeIOPS: Double = 0
    @Published private(set) var readHistory: [Double] = Array(repeating: 0, count: historyLength)
    @Published private(set) var writeHistory: [Double] = Array(repeating: 0, count: historyLength)

    @Published private(set) var lastUpdated: Date?
    @Published private(set) var hasLoaded = false

    let speedTest = DiskSpeedTestViewModel()

    private var ioTimer: Timer?
    private var inventoryTimer: Timer?
    private var lastCounters: DiskIOReader.Counters?
    private var lastSampleTime: Date?

    init() {}

    var isActive: Bool {
        readBytesPerSecond + writeBytesPerSecond > 0
    }

    func start() {
        guard ioTimer == nil else { return }

        reloadInventory()
        sampleIO()

        ioTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleIO()
            }
        }
        inventoryTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadInventory()
            }
        }
    }

    func stop() {
        ioTimer?.invalidate()
        ioTimer = nil
        inventoryTimer?.invalidate()
        inventoryTimer = nil
        lastCounters = nil
        lastSampleTime = nil
        speedTest.cancel()
    }

    func reloadInventory() {
        volumes = DiskInfoService.loadVolumes()
        physicalDisks = DiskInfoService.loadPhysicalDisks()
        speedTest.syncTargets(from: volumes)
        lastUpdated = Date()
        hasLoaded = true
    }

    private func sampleIO() {
        guard let counters = DiskIOReader.currentCounters() else { return }
        let now = Date()
        defer {
            lastCounters = counters
            lastSampleTime = now
        }

        guard let previous = lastCounters, let previousTime = lastSampleTime else { return }
        let interval = now.timeIntervalSince(previousTime)
        guard interval > 0 else { return }

        let readBytes = delta(counters.readBytes, previous.readBytes)
        let writeBytes = delta(counters.writeBytes, previous.writeBytes)
        let readOps = delta(counters.readOperations, previous.readOperations)
        let writeOps = delta(counters.writeOperations, previous.writeOperations)

        readBytesPerSecond = Double(readBytes) / interval
        writeBytesPerSecond = Double(writeBytes) / interval
        readIOPS = Double(readOps) / interval
        writeIOPS = Double(writeOps) / interval
        readHistory = Self.append(readBytesPerSecond, to: readHistory)
        writeHistory = Self.append(writeBytesPerSecond, to: writeHistory)
    }

    /// 计数器可能因设备上下线而回退，回退时按 0 处理，避免出现巨大负值。
    private func delta(_ current: UInt64, _ previous: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }

    private static func append(_ value: Double, to history: [Double]) -> [Double] {
        Array((history + [value]).suffix(historyLength))
    }
}
