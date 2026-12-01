import Testing
@testable import PluginDiskInfo

@Suite("VolumeSnapshot")
struct VolumeSnapshotTests {
    private func makeVolume(
        total: Int64,
        available: Int64,
        importantUsage: Int64? = nil
    ) -> VolumeSnapshot {
        VolumeSnapshot(
            id: "test",
            name: "Macintosh HD",
            mountPath: "/",
            device: "/dev/disk3s1s1",
            fileSystem: "apfs",
            total: total,
            available: available,
            availableForImportantUsage: importantUsage,
            isInternal: true,
            isEjectable: false,
            isRemovable: false,
            isReadOnly: false,
            isLocal: true,
            isRoot: true,
            uuid: nil,
            creationDate: nil
        )
    }

    @Test("computes used bytes and usage fraction")
    func usage() {
        let volume = makeVolume(total: 1_000, available: 250)
        #expect(volume.used == 750)
        #expect(volume.usageFraction == 0.75)
    }

    @Test("computes purgeable space from important usage capacity")
    func purgeable() {
        let volume = makeVolume(total: 1_000, available: 250, importantUsage: 400)
        #expect(volume.purgeable == 150)
    }

    @Test("purgeable is nil without important usage capacity")
    func purgeableMissing() {
        let volume = makeVolume(total: 1_000, available: 250)
        #expect(volume.purgeable == nil)
    }

    @Test("guards against zero capacity")
    func zeroCapacity() {
        let volume = makeVolume(total: 0, available: 0)
        #expect(volume.usageFraction == 0)
        #expect(volume.used == 0)
    }
}

@Suite("DiskFormat")
struct DiskFormatTests {
    @Test("formats speed across units")
    func speed() {
        #expect(DiskFormat.speed(0) == "0 B/s")
        #expect(DiskFormat.speed(2_048) == "2.0 KB/s")
        #expect(DiskFormat.speed(5 * 1_024 * 1_024) == "5.0 MB/s")
    }

    @Test("formats percent")
    func percent() {
        #expect(DiskFormat.percent(0.5) == "50%")
        #expect(DiskFormat.percent(1.5) == "100%")
    }
}
