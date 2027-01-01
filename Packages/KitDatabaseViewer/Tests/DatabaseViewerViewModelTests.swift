import Foundation
import SQLite3
import Testing
@testable import KitDatabaseViewer

@Suite("DatabaseViewerViewModel")
@MainActor
struct DatabaseViewerViewModelTests {
    private func makeRealViewModel(
        defaultPageSize: Int = 50,
        maxQueryRows: Int = 100
    ) -> DatabaseViewerViewModel {
        DatabaseViewerViewModel(
            defaultPageSize: defaultPageSize,
            maxQueryRows: maxQueryRows,
            filterDebounceNanoseconds: 0,
            watchIntervalNanoseconds: 60_000_000_000
        )
    }

    @Test func opensRealDatabaseAndLoadsDefaultTableSchemaAndPage() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }

        let vm = makeRealViewModel()
        await vm.openAndWait(fileURL: fileURL)
        defer { vm.close() }

        #expect(vm.tablesError == nil)
        #expect(vm.selectedTableName == "order details" || vm.tables.first(where: { !$0.name.hasPrefix("sqlite_") })?.name == vm.selectedTableName)
        #expect(vm.page != nil)
        #expect(vm.schema != nil)
        #expect(!vm.isLoadingTables)
        #expect(!vm.isLoadingRows)
        #expect(!vm.isLoadingSchema)

        // Select users table explicitly and verify pagination & sorting.
        vm.selectTable("users")
        try await waitUntil { vm.page?.totalRowCount == 230 && !vm.isLoadingRows }

        #expect(vm.page?.rows.count == 50)
        #expect(vm.pageSize == 50)
        #expect(vm.canGoNextPage)
        #expect(!vm.canGoPreviousPage)
        #expect(vm.rangeDescription(for: try #require(vm.page)) == DatabaseViewerLocalization.format("Rows %d–%d of %d", 1, 50, 230))

        vm.nextPage()
        try await waitUntil { vm.page?.request.offset == 50 && vm.page?.firstRowNumber == 51 && !vm.isLoadingRows }
        #expect(vm.page?.rows.count == 50)

        vm.toggleSort(for: "id")
        try await waitUntil { vm.page?.request.sortColumn == "id" && vm.page?.request.sortAscending == true && vm.page?.request.offset == 0 && !vm.isLoadingRows }
        #expect(vm.pageIndex == 0)
        #expect(vm.page?.rows.first?.first == .integer(1))

        vm.toggleSort(for: "id")
        try await waitUntil { vm.page?.request.sortColumn == "id" && vm.page?.request.sortAscending == false && !vm.isLoadingRows }
        #expect(vm.page?.rows.first?.first == .integer(230))

        vm.toggleSort(for: "id")
        try await waitUntil { vm.page?.request.sortColumn == nil && !vm.isLoadingRows }
        #expect(vm.sortColumn == nil)

        // Filter resets to page 0 and narrows totalRowCount.
        vm.setFilterText("张三")
        try await waitUntil { vm.page?.request.filterText == "张三" && vm.page?.totalRowCount == 1 && !vm.isLoadingRows }
        #expect(vm.page?.rows.first?[1] == .text("张三"))

        vm.setFilterText("")
        try await waitUntil { vm.page?.request.filterText == "" && vm.page?.totalRowCount == 230 && !vm.isLoadingRows }

        // Cell selection produces inspector state.
        vm.selectCell(rowIndex: 0, columnIndex: 1)
        #expect(vm.selectedCell?.columnName == "name")
        #expect(vm.selectedCell?.value == .text("张三"))

        // Schema & SQL query paths.
        vm.selectedSection = .query
        await vm.runQueryAndWait("SELECT count(*) AS n FROM users")
        #expect(vm.queryError == nil)
        #expect(vm.queryResult?.rows.first?.first == .integer(230))

        // Failed query clears old result and sets error message.
        await vm.runQueryAndWait("DROP TABLE users")
        #expect(vm.queryResult == nil)
        #expect(vm.queryError == DatabaseViewerLocalization.string("Preview is read-only. Write and schema-changing statements are disabled."))
        #expect(!vm.isRunningQuery)

        // Sidebar filter & system tables toggle.
        vm.setSidebarFilter("posts")
        #expect(vm.visibleTables.map(\.name) == ["posts"])
        vm.setSidebarFilter("")
        #expect(!vm.visibleTables.contains { $0.name.hasPrefix("sqlite_") })
        vm.setShowSystemTables(true)
        #expect(vm.visibleTables.contains { $0.name == "sqlite_sequence" })
    }

    @Test func openingInvalidFileSetsTablesErrorAndRecoversOnRetry() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KitDB-VMInvalid-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let badURL = dir.appendingPathComponent("corrupt.sqlite")
        try Data("not a sqlite file, definitely longer than 100 bytes ................................................".utf8).write(to: badURL)

        let vm = makeRealViewModel()
        defer { vm.close() }
        await vm.openAndWait(fileURL: badURL)
        #expect(vm.tablesError == DatabaseViewerLocalization.string("This file is not a valid SQLite database."))
        #expect(!vm.isLoadingTables)

        let goodURL = dir.appendingPathComponent("good.sqlite")
        let writable = try createWritableDatabase(at: goodURL)
        sqlite3_close(writable)
        await vm.openAndWait(fileURL: goodURL)
        #expect(vm.tablesError == nil)
        #expect(vm.tables.contains { $0.name == "users" })
    }

    @Test func stalePageLoadDoesNotOverwriteNewerTableSelection() async throws {
        let startedAlpha = AsyncGate()
        let gateOld = AsyncGate()
        let gateNew = AsyncGate()
        let session = MockDatabaseSession()
        session.tablesResult = [
            SQLiteTableInfo(name: "alpha", type: .table, sql: nil),
            SQLiteTableInfo(name: "beta", type: .table, sql: nil),
        ]
        session.pageResultFor = { request in
            SQLitePage(
                request: request,
                columns: ["table_marker"],
                columnTypes: ["TEXT"],
                primaryKeyColumns: [],
                rows: [[.text("\(request.tableName)-row")]],
                totalRowCount: 1
            )
        }
        session.pageHook = { request in
            if request.tableName == "alpha" {
                await startedAlpha.open()
                await gateOld.wait()
            } else if request.tableName == "beta" {
                await gateNew.wait()
            }
        }
        let reader = MockDatabaseReader { _ in session }
        let vm = DatabaseViewerViewModel(reader: reader, filterDebounceNanoseconds: 0, watchIntervalNanoseconds: 60_000_000_000)
        defer { vm.close() }

        let openTask = Task { await vm.openAndWait(fileURL: URL(fileURLWithPath: "/tmp/mock.sqlite")) }
        await startedAlpha.wait()
        vm.selectTable("beta")
        await gateNew.open()

        try await waitUntil { vm.page?.rows.first?.first == .text("beta-row") }
        #expect(vm.selectedTableName == "beta")

        // Release stale alpha load late: must NOT overwrite beta's page.
        await gateOld.open()
        _ = await openTask.value
        try await waitUntil { vm.activeRowLoads == 0 }
        #expect(vm.selectedTableName == "beta")
        #expect(vm.page?.rows.first?.first == .text("beta-row"))
        #expect(vm.rowsError == nil)
    }

    @Test func stalePageErrorDoesNotOverwriteNewerTableState() async throws {
        let startedFirst = AsyncGate()
        let gateOld = AsyncGate()
        let session = MockDatabaseSession()
        session.tablesResult = [
            SQLiteTableInfo(name: "first", type: .table, sql: nil),
            SQLiteTableInfo(name: "second", type: .table, sql: nil),
        ]
        session.pageResultFor = { request in
            SQLitePage(
                request: request,
                columns: ["ok"],
                columnTypes: [],
                primaryKeyColumns: [],
                rows: [[.integer(99)]],
                totalRowCount: 1
            )
        }
        session.pageHook = { request in
            if request.tableName == "first" {
                await startedFirst.open()
                await gateOld.wait()
                throw SQLiteDatabaseError.queryFailed("boom from stale table")
            }
        }
        let reader = MockDatabaseReader { _ in session }
        let vm = DatabaseViewerViewModel(reader: reader, filterDebounceNanoseconds: 0, watchIntervalNanoseconds: 60_000_000_000)
        defer { vm.close() }

        let openTask = Task { await vm.openAndWait(fileURL: URL(fileURLWithPath: "/tmp/mock2.sqlite")) }
        await startedFirst.wait()
        vm.selectTable("second")
        try await waitUntil { vm.page?.rows.first?.first == .integer(99) }

        await gateOld.open()
        _ = await openTask.value
        try await waitUntil { vm.activeRowLoads == 0 }
        #expect(vm.selectedTableName == "second")
        #expect(vm.rowsError == nil)
        #expect(vm.page?.rows.first?.first == .integer(99))
    }

    @Test func staleOpenForPreviousFileIsDiscardedAndClosed() async throws {
        let openStartedA = AsyncGate()
        let gateA = AsyncGate()
        let sessionA = MockDatabaseSession()
        sessionA.tablesResult = [SQLiteTableInfo(name: "fromA", type: .table, sql: nil)]
        let sessionB = MockDatabaseSession()
        sessionB.tablesResult = [SQLiteTableInfo(name: "fromB", type: .table, sql: nil)]

        let reader = MockDatabaseReader { path in
            if path.hasSuffix("A.sqlite") {
                await openStartedA.open()
                await gateA.wait()
                return sessionA
            }
            return sessionB
        }
        let urlA = URL(fileURLWithPath: "/tmp/A.sqlite")
        let urlB = URL(fileURLWithPath: "/tmp/B.sqlite")
        let vm = DatabaseViewerViewModel(reader: reader, filterDebounceNanoseconds: 0, watchIntervalNanoseconds: 60_000_000_000)
        defer { vm.close() }

        vm.open(fileURL: urlA)
        await openStartedA.wait()
        vm.open(fileURL: urlB)
        try await waitUntil { vm.selectedTableName == "fromB" }

        // Release file A's slow open late.
        await gateA.open()
        try await waitUntil { sessionA.isClosed && !vm.isLoadingTables }

        #expect(vm.fileURL == urlB)
        #expect(vm.tables.map(\.name) == ["fromB"])
        #expect(vm.selectedTableName == "fromB")
        #expect(vm.tablesError == nil)
        #expect(sessionA.isClosed, "stale session A must be closed, never leaked or attached")
        #expect(!sessionB.isClosed)
    }

    @Test func staleQuerySuccessAndErrorDoNotOverwriteNewerQueryResult() async throws {
        let slowStarted = AsyncGate()
        let slowGate = AsyncGate()
        let failingStarted = AsyncGate()
        let failingSlowGate = AsyncGate()
        let session = MockDatabaseSession()
        session.tablesResult = [SQLiteTableInfo(name: "t", type: .table, sql: nil)]
        session.queryHook = { sql in
            if sql == "SLOW_SUCCESS" {
                await slowStarted.open()
                await slowGate.wait()
                return SQLiteQueryResult(
                    sql: sql, columns: ["tag"], rows: [[.text("old")]],
                    rowsAffected: 0, statementCount: 1, wasTruncated: false, elapsedMilliseconds: 1
                )
            }
            if sql == "SLOW_FAIL" {
                await failingStarted.open()
                await failingSlowGate.wait()
                throw SQLiteDatabaseError.queryFailed("stale failure")
            }
            return SQLiteQueryResult(
                sql: sql, columns: ["tag"], rows: [[.text("new")]],
                rowsAffected: 0, statementCount: 1, wasTruncated: false, elapsedMilliseconds: 1
            )
        }
        let reader = MockDatabaseReader { _ in session }
        let vm = DatabaseViewerViewModel(reader: reader, filterDebounceNanoseconds: 0, watchIntervalNanoseconds: 60_000_000_000)
        defer { vm.close() }

        await vm.openAndWait(fileURL: URL(fileURLWithPath: "/tmp/mock3.sqlite"))
        #expect(vm.queryError == nil)

        // Old success arrives late after newer query completed.
        vm.setQueryText("SLOW_SUCCESS")
        vm.runQuery()
        await slowStarted.wait()
        await vm.runQueryAndWait("NEW_FAST")
        #expect(vm.queryResult?.rows.first?.first == .text("new"))

        await slowGate.open()
        try await waitUntil { vm.activeQueryRuns == 0 }
        #expect(vm.queryResult?.rows.first?.first == .text("new"))
        #expect(vm.queryError == nil)

        // Old failure arrives late after newer query completed: must NOT clear newer result or set error.
        vm.setQueryText("SLOW_FAIL")
        vm.runQuery()
        await failingStarted.wait()
        await vm.runQueryAndWait("NEW_FAST_2")
        #expect(vm.queryResult?.rows.first?.first == .text("new"))

        await failingSlowGate.open()
        try await waitUntil { vm.activeQueryRuns == 0 }
        #expect(vm.queryResult?.rows.first?.first == .text("new"))
        #expect(vm.queryError == nil)
        #expect(!vm.isRunningQuery)
    }

    @Test func stopBackgroundWorkCancelsInFlightLoadsWithoutCorruptingCounters() async throws {
        let startedTrigger = AsyncGate()
        let gate = AsyncGate()
        let session = MockDatabaseSession()
        session.tablesResult = [SQLiteTableInfo(name: "t", type: .table, sql: nil)]
        session.pageHook = { request in
            if request.filterText == "trigger" {
                await startedTrigger.open()
                await gate.wait()
            }
        }
        let reader = MockDatabaseReader { _ in session }
        let vm = DatabaseViewerViewModel(reader: reader, filterDebounceNanoseconds: 0, watchIntervalNanoseconds: 60_000_000_000)
        await vm.openAndWait(fileURL: URL(fileURLWithPath: "/tmp/mock4.sqlite"))
        vm.setFilterText("trigger")
        await startedTrigger.wait()

        vm.stopBackgroundWork()
        await gate.open()
        try await waitUntil { vm.activeRowLoads == 0 && vm.activeSchemaLoads == 0 && vm.activeTableLoads == 0 }
        #expect(vm.activeRowLoads == 0)
        #expect(vm.activeSchemaLoads == 0)
        #expect(vm.activeTableLoads == 0)
        vm.close()
    }

    @Test func closeThenOpenIfNeededReopensSessionCleanly() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }

        let vm = makeRealViewModel()
        vm.openIfNeeded(fileURL: fileURL)
        try await waitUntil { vm.page != nil && !vm.isLoadingRows }
        vm.selectTable("users")
        try await waitUntil { vm.selectedTableName == "users" && vm.page?.totalRowCount == 230 && !vm.isLoadingRows }
        #expect(vm.hasOpenSessionForTesting)

        vm.close()
        #expect(!vm.hasOpenSessionForTesting)
        vm.openIfNeeded(fileURL: fileURL)
        try await waitUntil { vm.page != nil && !vm.isLoadingRows && !vm.isLoadingTables && !vm.isLoadingSchema }
        #expect(vm.tablesError == nil)
        #expect(vm.hasOpenSessionForTesting)
        vm.selectTable("users")
        try await waitUntil { vm.selectedTableName == "users" && vm.page?.totalRowCount == 230 && !vm.isLoadingRows }
        #expect(vm.page?.rows.count == 50)
        #expect(vm.activeTableLoads == 0 && vm.activeRowLoads == 0 && vm.activeSchemaLoads == 0)
        vm.close()
    }

    private func waitUntil(
        timeoutNanoseconds: UInt64 = 3_000_000_000,
        condition: @MainActor () -> Bool
    ) async throws {
        let start = ContinuousClock.now
        while !condition() {
            if ContinuousClock.now - start > .nanoseconds(Int64(timeoutNanoseconds)) {
                Issue.record("Timed out waiting for ViewModel condition")
                return
            }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
    }
}
