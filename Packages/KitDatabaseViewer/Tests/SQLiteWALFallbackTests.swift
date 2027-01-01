import Foundation
import SQLite3
import Testing
@testable import KitDatabaseViewer

@Suite("SQLiteWALFallback", .serialized)
struct SQLiteWALFallbackTests {
    private func makeCleanWALDatabase() throws -> (directory: URL, fileURL: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KitDBViewerWALTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("clean_wal.db")
        var db: OpaquePointer?
        guard sqlite3_open(fileURL.path, &db) == SQLITE_OK, let db else {
            throw TestFixtureError.sqlite("open WAL fixture failed")
        }
        do {
            try executeRawSQL("""
                PRAGMA journal_mode = WAL;
                CREATE TABLE items (id INTEGER PRIMARY KEY, name TEXT NOT NULL);
                INSERT INTO items (name) VALUES ('first'), ('second'), ('third');
                PRAGMA wal_checkpoint(TRUNCATE);
                """, on: db)
        } catch {
            sqlite3_close(db)
            throw error
        }
        sqlite3_close(db)
        try removeCheckpointedSidecars(for: fileURL)
        return (dir, fileURL)
    }

    private func snapshotTempDirCount() -> Int {
        let tmp = FileManager.default.temporaryDirectory
        let items = (try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? []
        return items.filter { $0.hasPrefix("KitDatabaseViewer-Snapshot-") }.count
    }

    private func removeCheckpointedSidecars(for fileURL: URL) throws {
        let walPath = fileURL.path + "-wal"
        if let attrs = try? FileManager.default.attributesOfItem(atPath: walPath),
           let size = (attrs[.size] as? NSNumber)?.int64Value, size > 0 {
            throw TestFixtureError.sqlite("refusing to delete non-empty WAL (\(size) bytes)")
        }
        try? FileManager.default.removeItem(atPath: walPath)
        try? FileManager.default.removeItem(atPath: fileURL.path + "-shm")
    }

    @Test func cleanWALWithoutShmOpensViaSnapshotWithoutTouchingOriginalAndCleansUp() async throws {
        let (dir, fileURL) = try makeCleanWALDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shmPath = fileURL.path + "-shm"
        let walPath = fileURL.path + "-wal"
        #expect(!FileManager.default.fileExists(atPath: shmPath))
        #expect(!FileManager.default.fileExists(atPath: walPath))

        let baselineSnapshots = snapshotTempDirCount()
        let session = try await SQLiteDatabaseReader().openSession(path: fileURL.path)
        #expect(session.isSnapshotCopy)
        #expect(snapshotTempDirCount() >= baselineSnapshots + 1)

        let tables = try await session.fetchTables(includeSystem: false)
        #expect(tables.contains { $0.name == "items" })

        let page = try await session.fetchPage(SQLitePageRequest(tableName: "items", offset: 0, limit: 50))
        #expect(page.totalRowCount == 3)
        #expect(page.rows.count == 3)

        await #expect(throws: SQLiteDatabaseError.writeNotAllowed) {
            _ = try await session.runQuery("UPDATE items SET name = 'mutated' WHERE 1", maxRows: 10)
        }

        #expect(!FileManager.default.fileExists(atPath: shmPath))
        #expect(!FileManager.default.fileExists(atPath: walPath))

        await session.close()
        #expect(snapshotTempDirCount() == baselineSnapshots)

        let verify = try await SQLiteDatabaseReader().openSession(path: fileURL.path)
        let verifyPage = try await verify.fetchPage(SQLitePageRequest(tableName: "items", offset: 0, limit: 50))
        #expect(verifyPage.totalRowCount == 3)
        let names = verifyPage.rows.compactMap { $0[1].cellText }
        #expect(Set(names) == Set(["first", "second", "third"]))
        await verify.close()
    }

    @Test func snapshotCopiesUncheckpointedWALFramesSoLatestCommittedRowsAreVisible() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KitDBViewerLiveWAL-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let liveURL = dir.appendingPathComponent("live.db")
        var writer: OpaquePointer?
        try #require(sqlite3_open(liveURL.path, &writer) == SQLITE_OK)
        try executeRawSQL("""
            PRAGMA journal_mode = WAL;
            PRAGMA wal_autocheckpoint = 0;
            CREATE TABLE metrics (v INTEGER NOT NULL);
            INSERT INTO metrics VALUES (10);
            INSERT INTO metrics VALUES (20), (30);
            """, on: writer!)

        let walData = try Data(contentsOf: URL(fileURLWithPath: liveURL.path + "-wal"))
        #expect(!walData.isEmpty)

        let copyDir = dir.appendingPathComponent("no_shm_copy", isDirectory: true)
        try FileManager.default.createDirectory(at: copyDir, withIntermediateDirectories: true)
        let copyURL = copyDir.appendingPathComponent("plain.db")
        try FileManager.default.copyItem(atPath: liveURL.path, toPath: copyURL.path)
        try FileManager.default.copyItem(atPath: liveURL.path + "-wal", toPath: copyURL.path + "-wal")
        #expect(!FileManager.default.fileExists(atPath: copyURL.path + "-shm"))

        let session = try await SQLiteDatabaseReader().openSession(path: copyURL.path)
        let page = try await session.fetchPage(SQLitePageRequest(tableName: "metrics", offset: 0, limit: 50))
        let values = page.rows.compactMap { $0.first?.integerValue }
        #expect(Set(values) == Set([10, 20, 30]))
        #expect(values.reduce(0, +) == 60)
        await session.close()

        sqlite3_close(writer)
    }

    @Test @MainActor func viewModelRefreshReloadsFreshSnapshotAndPreservesSelection() async throws {
        let (dir, fileURL) = try makeCleanWALDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }

        let baselineSnapshots = snapshotTempDirCount()
        let vm = DatabaseViewerViewModel()
        await vm.openAndWait(fileURL: fileURL)
        defer { vm.close() }

        #expect(vm.tablesError == nil)
        #expect(vm.selectedTableName == "items")
        #expect(vm.page?.totalRowCount == 3)
        #expect(snapshotTempDirCount() >= baselineSnapshots + 1)

        var writer: OpaquePointer?
        try #require(sqlite3_open(fileURL.path, &writer) == SQLITE_OK)
        try executeRawSQL("INSERT INTO items (name) VALUES ('fourth'), ('fifth'); PRAGMA wal_checkpoint(TRUNCATE);", on: writer!)
        sqlite3_close(writer)
        try removeCheckpointedSidecars(for: fileURL)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path + "-shm"))

        vm.refresh()
        for _ in 0..<50 {
            if vm.page?.totalRowCount == 5 { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        #expect(vm.tablesError == nil)
        #expect(vm.selectedTableName == "items")
        #expect(vm.page?.totalRowCount == 5)

        vm.close()
        for _ in 0..<50 {
            if snapshotTempDirCount() == baselineSnapshots { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(snapshotTempDirCount() == baselineSnapshots)
    }

    @Test func rollbackJournalDatabaseStillUsesDirectReadOnlySession() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let session = try await SQLiteDatabaseReader().openSession(path: fileURL.path)
        #expect(!session.isSnapshotCopy)
        let page = try await session.fetchPage(SQLitePageRequest(tableName: "users", offset: 0, limit: 10))
        #expect(page.totalRowCount == 230)
        await session.close()
    }

    @Test func fileSignatureChangesWhenWALFileAppearsOrGrows() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KitDBViewerSig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("sig.db")
        var db: OpaquePointer?
        try #require(sqlite3_open(fileURL.path, &db) == SQLITE_OK)
        try executeRawSQL("PRAGMA journal_mode = WAL; CREATE TABLE t(x);", on: db!)
        sqlite3_close(db)

        let beforeWAL = DatabaseViewerViewModel.fileSignature(for: fileURL)
        let walURL = URL(fileURLWithPath: fileURL.path + "-wal")
        try Data(repeating: 0x41, count: 4096).write(to: walURL)
        let afterWAL = DatabaseViewerViewModel.fileSignature(for: fileURL)
        #expect(beforeWAL != nil && afterWAL != nil && beforeWAL != afterWAL)
    }
}

private extension SQLiteValue {
    var integerValue: Int64? {
        if case .integer(let value) = self { return value }
        return nil
    }
}
