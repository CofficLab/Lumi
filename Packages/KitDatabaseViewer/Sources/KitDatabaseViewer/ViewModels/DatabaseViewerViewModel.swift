import Foundation
import SwiftUI

@MainActor
public final class DatabaseViewerViewModel: ObservableObject {
    public enum Section: String, CaseIterable, Identifiable, Sendable {
        case data
        case schema
        case query

        public var id: String { rawValue }
    }

    public struct SelectedCell: Equatable, Sendable {
        public let rowIndexInPage: Int
        public let columnIndex: Int
        public let columnName: String
        public let value: SQLiteValue

        public init(rowIndexInPage: Int, columnIndex: Int, columnName: String, value: SQLiteValue) {
            self.rowIndexInPage = rowIndexInPage
            self.columnIndex = columnIndex
            self.columnName = columnName
            self.value = value
        }
    }

    public static let allowedPageSizes = [50, 100, 500, 1000]

    @Published public private(set) var fileURL: URL?
    @Published public private(set) var tables: [SQLiteTableInfo] = []
    @Published public private(set) var selectedTableName: String?
    @Published public private(set) var schema: SQLiteTableSchema?
    @Published public private(set) var page: SQLitePage?
    @Published public private(set) var selectedCell: SelectedCell?

    @Published public private(set) var tablesError: String?
    @Published public private(set) var rowsError: String?
    @Published public private(set) var schemaError: String?
    @Published public private(set) var queryError: String?

    @Published public private(set) var activeTableLoads = 0
    @Published public private(set) var activeRowLoads = 0
    @Published public private(set) var activeSchemaLoads = 0
    @Published public private(set) var activeQueryRuns = 0

    @Published public private(set) var filterText = ""
    @Published public private(set) var sortColumn: String?
    @Published public private(set) var sortAscending = true
    @Published public private(set) var pageIndex = 0
    @Published public private(set) var pageSize: Int
    @Published public private(set) var showSystemTables = false
    @Published public private(set) var maxQueryRows: Int

    @Published public var sidebarFilterText = ""
    @Published public var selectedSection: Section = .data
    @Published public var queryText = ""

    @Published public private(set) var queryResult: SQLiteQueryResult?

    public var isLoadingTables: Bool { activeTableLoads > 0 }
    public var isLoadingRows: Bool { activeRowLoads > 0 }
    public var isLoadingSchema: Bool { activeSchemaLoads > 0 }
    public var isRunningQuery: Bool { activeQueryRuns > 0 }

    var hasOpenSessionForTesting: Bool { session != nil }

    public var visibleTables: [SQLiteTableInfo] {
        tables.filter { table in
            if !showSystemTables && table.name.hasPrefix("sqlite_") { return false }
            if sidebarFilterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
            return table.name.range(of: sidebarFilterText, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    public var canGoNextPage: Bool {
        guard let page else { return false }
        return lastRowIndexExclusive(of: page) < page.totalRowCount
    }

    public var canGoPreviousPage: Bool {
        pageIndex > 0
    }

    private let reader: any DatabaseReading
    private let filterDebounceNanoseconds: UInt64
    private let watchIntervalNanoseconds: UInt64

    private var session: (any DatabaseSessionReading)?
    private var fileGeneration = 0
    private var pageGeneration = 0
    private var schemaGeneration = 0
    private var queryGeneration = 0

    private var openTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    private var schemaTask: Task<Void, Never>?
    private var queryTask: Task<Void, Never>?
    private var filterDebounceTask: Task<Void, Never>?

    private var lastFileSignature: String?
    private var isDiskRefreshInFlight = false
    private var queryDraftEditedByUser = false

    public init(
        reader: any DatabaseReading = SQLiteDatabaseReader(),
        defaultPageSize: Int = 100,
        maxQueryRows: Int = 1000,
        filterDebounceNanoseconds: UInt64 = 250_000_000,
        watchIntervalNanoseconds: UInt64 = 1_500_000_000
    ) {
        assert((1...SQLitePageRequest.maximumPageSize).contains(defaultPageSize))
        assert(maxQueryRows > 0)
        self.reader = reader
        self.pageSize = max(1, min(SQLitePageRequest.maximumPageSize, defaultPageSize))
        self.maxQueryRows = max(1, min(10_000, maxQueryRows))
        self.filterDebounceNanoseconds = filterDebounceNanoseconds
        self.watchIntervalNanoseconds = watchIntervalNanoseconds
    }

    // MARK: - Lifecycle

    public func open(fileURL: URL) {
        let generation = resetForNewFile(fileURL)
        openTask?.cancel()
        openTask = Task { [weak self] in
            await self?.performInitialOpen(fileURL: fileURL, generation: generation)
        }
    }

    /// Idempotent entry for SwiftUI `.task`: reopens when the target file changed or
    /// the previous session was closed (e.g. after `close()` in `onDisappear`).
    public func openIfNeeded(fileURL: URL) {
        guard self.fileURL != fileURL || (session == nil && tablesError == nil) else { return }
        open(fileURL: fileURL)
    }

    /// Deterministic entry point that awaits initial table, schema, and page load before returning.
    public func openAndWait(fileURL: URL) async {
        let generation = resetForNewFile(fileURL)
        await performInitialOpen(fileURL: fileURL, generation: generation)
    }

    public func stopBackgroundWork() {
        openTask?.cancel()
        openTask = nil
        pageTask?.cancel()
        pageTask = nil
        schemaTask?.cancel()
        schemaTask = nil
        queryTask?.cancel()
        queryTask = nil
        filterDebounceTask?.cancel()
        filterDebounceTask = nil
    }

    public func close() {
        stopBackgroundWork()
        fileGeneration += 1
        pageGeneration += 1
        schemaGeneration += 1
        queryGeneration += 1
        let oldSession = session
        session = nil
        if let oldSession {
            Task { await oldSession.close() }
        }
    }

    public func runWatchLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: watchIntervalNanoseconds)
            if Task.isCancelled { break }
            await checkDiskChanges()
        }
    }

    // MARK: - Table selection & interactions

    public func selectTable(_ tableName: String) {
        guard selectedTableName != tableName || page == nil else { return }
        applyTableSelection(tableName)
        requestTableContentReload()
    }

    public func setSidebarFilter(_ text: String) {
        sidebarFilterText = text
    }

    public func setShowSystemTables(_ show: Bool) {
        showSystemTables = show
        guard !show, let current = selectedTableName, current.hasPrefix("sqlite_") else { return }
        if let first = visibleTables.first {
            selectTable(first.name)
        } else {
            applyTableSelection(nil)
            clearTableContent()
        }
    }

    public func setFilterText(_ text: String) {
        guard filterText != text else { return }
        filterText = text
        pageIndex = 0
        selectedCell = nil
        pageGeneration += 1
        pageTask?.cancel()
        filterDebounceTask?.cancel()

        if filterDebounceNanoseconds == 0 {
            requestPageReload()
        } else {
            let debounce = filterDebounceNanoseconds
            filterDebounceTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: debounce)
                guard !Task.isCancelled, let self else { return }
                self.requestPageReload()
            }
        }
    }

    public func toggleSort(for columnName: String) {
        if sortColumn == columnName {
            if sortAscending {
                sortAscending = false
            } else {
                sortColumn = nil
                sortAscending = true
            }
        } else {
            sortColumn = columnName
            sortAscending = true
        }
        pageIndex = 0
        selectedCell = nil
        requestPageReload()
    }

    public func setSort(column: String?, ascending: Bool) {
        sortColumn = column
        sortAscending = ascending
        pageIndex = 0
        selectedCell = nil
        requestPageReload()
    }

    public func goToPage(_ newIndex: Int) {
        let totalCount = max(0, page?.totalRowCount ?? 0)
        let safePageSize = max(1, pageSize)
        let maxIndex = totalCount > 0 ? min(1_000_000, (totalCount - 1) / safePageSize) : 0
        let clamped = max(0, min(maxIndex, min(1_000_000, newIndex)))
        guard clamped != pageIndex else { return }
        pageIndex = clamped
        selectedCell = nil
        requestPageReload()
    }

    public func nextPage() {
        guard canGoNextPage else { return }
        goToPage(pageIndex + 1)
    }

    public func previousPage() {
        guard canGoPreviousPage else { return }
        goToPage(pageIndex - 1)
    }

    public func setPageSize(_ newSize: Int) {
        assert((1...SQLitePageRequest.maximumPageSize).contains(newSize))
        let safe = max(1, min(SQLitePageRequest.maximumPageSize, newSize))
        guard safe != pageSize else { return }
        pageSize = safe
        pageIndex = 0
        selectedCell = nil
        requestPageReload()
    }

    public func selectCell(rowIndex: Int, columnIndex: Int, in page: SQLitePage? = nil) {
        let sourcePage = page ?? self.page
        guard let sourcePage else { return }
        guard rowIndex >= 0, rowIndex < sourcePage.rows.count,
              columnIndex >= 0, columnIndex < sourcePage.columns.count else { return }
        let row = sourcePage.rows[rowIndex]
        guard columnIndex < row.count else { return }
        selectedCell = SelectedCell(
            rowIndexInPage: rowIndex,
            columnIndex: columnIndex,
            columnName: sourcePage.columns[columnIndex],
            value: row[columnIndex]
        )
    }

    public func refresh() {
        guard session != nil, fileURL != nil else { return }
        Task {
            await self.reopenSnapshotSessionIfNeeded()
            await self.refreshMetadataAndContent()
        }
    }

    public func setQueryText(_ sql: String) {
        queryText = sql
        queryDraftEditedByUser = true
    }

    public func runQuery() {
        guard session != nil else { return }
        queryTask?.cancel()
        queryGeneration += 1
        let generation = queryGeneration
        let expectedFileGeneration = fileGeneration
        let sql = queryText
        queryTask = Task { [weak self] in
            await self?.performQuery(sql: sql, generation: generation, expectedFileGeneration: expectedFileGeneration)
        }
    }

    public func runQueryAndWait(_ sql: String) async {
        queryText = sql
        queryTask?.cancel()
        queryGeneration += 1
        let generation = queryGeneration
        await performQuery(sql: sql, generation: generation, expectedFileGeneration: fileGeneration)
    }

    /// Awaits a fresh row load using current filter/sort/page settings (useful for tests and toolbar actions).
    public func reloadRowsAndWait() async {
        pageGeneration += 1
        await performPageLoad(generation: pageGeneration)
    }

    public func reloadTablesAndWait() async {
        await refreshMetadataAndContent()
    }

    // MARK: - Initial open & reset

    private func resetForNewFile(_ url: URL) -> Int {
        stopBackgroundWork()
        fileGeneration += 1
        pageGeneration += 1
        schemaGeneration += 1
        queryGeneration += 1

        let oldSession = session
        session = nil
        if let oldSession {
            Task { await oldSession.close() }
        }

        fileURL = url
        tables = []
        selectedTableName = nil
        schema = nil
        page = nil
        selectedCell = nil
        tablesError = nil
        rowsError = nil
        schemaError = nil
        queryError = nil
        queryResult = nil
        filterText = ""
        sortColumn = nil
        sortAscending = true
        pageIndex = 0
        sidebarFilterText = ""
        queryText = ""
        queryDraftEditedByUser = false
        isDiskRefreshInFlight = false
        lastFileSignature = Self.fileSignature(for: url)
        return fileGeneration
    }

    private func performInitialOpen(fileURL: URL, generation: Int) async {
        activeTableLoads += 1
        let outcome: Result<(any DatabaseSessionReading, [SQLiteTableInfo]), Error>
        do {
            let newSession = try await reader.openSession(path: fileURL.path)
            do {
                let loadedTables = try await newSession.fetchTables(includeSystem: true)
                outcome = .success((newSession, loadedTables))
            } catch {
                Task { await newSession.close() }
                outcome = .failure(error)
            }
        } catch {
            outcome = .failure(error)
        }
        activeTableLoads -= 1

        switch outcome {
        case .success(let (newSession, loadedTables)):
            guard !Task.isCancelled, self.fileGeneration == generation,
                  self.fileURL == fileURL else {
                Task { await newSession.close() }
                return
            }
            self.session = newSession
            self.tables = loadedTables
            self.tablesError = nil

            let initialTable = loadedTables.first(where: { !$0.name.hasPrefix("sqlite_") })?.name
            applyTableSelection(initialTable)
            if initialTable != nil {
                await loadTableContentNow()
            }
        case .failure(let error):
            guard !(error is CancellationError), !Task.isCancelled,
                  self.fileGeneration == generation, self.fileURL == fileURL else { return }
            tablesError = Self.localizedMessage(for: error)
        }
    }

    private func applyTableSelection(_ tableName: String?) {
        selectedTableName = tableName
        selectedCell = nil
        pageIndex = 0
        filterText = ""
        sortColumn = nil
        sortAscending = true
        rowsError = nil
        schemaError = nil
        schema = nil
        if let tableName, !queryDraftEditedByUser {
            queryText = "SELECT * FROM \(Self.quotedIdentifier(tableName)) LIMIT \(pageSize);"
        }
    }

    private func clearTableContent() {
        schema = nil
        page = nil
        schemaError = nil
        rowsError = nil
        selectedCell = nil
    }

    // MARK: - Table content loading

    private func requestTableContentReload() {
        schemaTask?.cancel()
        pageTask?.cancel()
        filterDebounceTask?.cancel()
        schemaGeneration += 1
        pageGeneration += 1
        let sGen = schemaGeneration
        let pGen = pageGeneration
        schemaTask = Task { [weak self] in await self?.performSchemaLoad(generation: sGen) }
        pageTask = Task { [weak self] in await self?.performPageLoad(generation: pGen) }
    }

    private func loadTableContentNow() async {
        schemaGeneration += 1
        pageGeneration += 1
        let sGen = schemaGeneration
        let pGen = pageGeneration
        await performSchemaLoad(generation: sGen)
        await performPageLoad(generation: pGen)
    }

    private func requestPageReload() {
        pageTask?.cancel()
        pageGeneration += 1
        let generation = pageGeneration
        pageTask = Task { [weak self] in await self?.performPageLoad(generation: generation) }
    }

    private func performSchemaLoad(generation: Int) async {
        guard let session, let tableName = selectedTableName else { return }
        let expectedFileGeneration = fileGeneration
        activeSchemaLoads += 1
        defer { activeSchemaLoads -= 1 }

        do {
            let loaded = try await session.fetchSchema(tableName: tableName)
            guard !Task.isCancelled, self.session === session,
                  fileGeneration == expectedFileGeneration, schemaGeneration == generation,
                  selectedTableName == tableName else { return }
            schema = loaded
            schemaError = nil
        } catch {
            guard !Task.isCancelled, self.session === session,
                  fileGeneration == expectedFileGeneration, schemaGeneration == generation,
                  selectedTableName == tableName else { return }
            schemaError = Self.localizedMessage(for: error)
        }
    }

    private func performPageLoad(generation: Int) async {
        guard let session, let tableName = selectedTableName else { return }
        let expectedFileGeneration = fileGeneration
        let safePageIndex = max(0, min(1_000_000, pageIndex))
        let safePageSize = max(1, min(SQLitePageRequest.maximumPageSize, pageSize))
        let safeOffset = safePageIndex.multipliedReportingOverflow(by: safePageSize)
        let offset = safeOffset.overflow ? 0 : min(safeOffset.partialValue, Int(Int32.max))
        let request = SQLitePageRequest(
            tableName: tableName,
            offset: offset,
            limit: safePageSize,
            sortColumn: sortColumn,
            sortAscending: sortAscending,
            filterText: filterText
        )

        activeRowLoads += 1
        defer { activeRowLoads -= 1 }

        do {
            let loaded = try await session.fetchPage(request)
            guard !Task.isCancelled, self.session === session,
                  fileGeneration == expectedFileGeneration, pageGeneration == generation,
                  selectedTableName == tableName else { return }
            page = loaded
            rowsError = nil
        } catch {
            guard !Task.isCancelled, self.session === session,
                  fileGeneration == expectedFileGeneration, pageGeneration == generation,
                  selectedTableName == tableName else { return }
            rowsError = Self.localizedMessage(for: error)
        }
    }

    // MARK: - Refresh & disk watch

    private func refreshMetadataAndContent() async {
        guard let session else { return }
        let expectedFileGeneration = fileGeneration
        activeTableLoads += 1
        do {
            let loadedTables = try await session.fetchTables(includeSystem: true)
            guard self.session === session, fileGeneration == expectedFileGeneration else {
                activeTableLoads -= 1
                return
            }
            tables = loadedTables
            tablesError = nil
            activeTableLoads -= 1

            if let current = selectedTableName, loadedTables.contains(where: { $0.name == current }) {
                await loadTableContentNow()
            } else if let fallback = visibleTables.first?.name {
                applyTableSelection(fallback)
                await loadTableContentNow()
            } else {
                applyTableSelection(nil)
                clearTableContent()
            }
        } catch {
            guard self.session === session, fileGeneration == expectedFileGeneration else {
                activeTableLoads -= 1
                return
            }
            activeTableLoads -= 1
            tablesError = Self.localizedMessage(for: error)
        }
    }

    private func checkDiskChanges() async {
        guard let fileURL, session != nil, !isDiskRefreshInFlight else { return }
        let signature = Self.fileSignature(for: fileURL)
        guard let signature, signature != lastFileSignature else { return }

        isDiskRefreshInFlight = true
        defer { isDiskRefreshInFlight = false }
        lastFileSignature = signature

        let expectedFileGeneration = fileGeneration
        await reopenSnapshotSessionIfNeeded()
        guard let session else { return }
        do {
            let loadedTables = try await session.fetchTables(includeSystem: true)
            guard !Task.isCancelled, self.session === session, fileGeneration == expectedFileGeneration else { return }
            tables = loadedTables

            if let current = selectedTableName, loadedTables.contains(where: { $0.name == current }) {
                schemaGeneration += 1
                pageGeneration += 1
                let sGen = schemaGeneration
                let pGen = pageGeneration
                await performSchemaLoad(generation: sGen)
                await performPageLoad(generation: pGen)
            } else if let fallback = visibleTables.first?.name {
                applyTableSelection(fallback)
                await loadTableContentNow()
            } else {
                applyTableSelection(nil)
                clearTableContent()
            }
        } catch {
            // Silent refresh: keep last good rows on transient locks or mid-write file states.
            return
        }
    }

    // MARK: - SQL Query

    private func performQuery(sql: String, generation: Int, expectedFileGeneration: Int) async {
        guard let session else { return }
        activeQueryRuns += 1
        defer { activeQueryRuns -= 1 }

        do {
            let result = try await session.runQuery(sql, maxRows: maxQueryRows)
            guard !Task.isCancelled, self.session === session,
                  queryGeneration == generation, fileGeneration == expectedFileGeneration else { return }
            queryResult = result
            queryError = nil
        } catch {
            guard !Task.isCancelled, self.session === session,
                  queryGeneration == generation, fileGeneration == expectedFileGeneration else { return }
            queryResult = nil
            queryError = Self.localizedMessage(for: error)
        }
    }

    // MARK: - Formatting helpers

    public func rangeDescription(for page: SQLitePage) -> String {
        if page.rows.isEmpty {
            return DatabaseViewerLocalization.format("%d of %d rows", 0, page.totalRowCount)
        }
        return DatabaseViewerLocalization.format(
            "Rows %d–%d of %d",
            page.firstRowNumber,
            page.lastRowNumber,
            page.totalRowCount
        )
    }

    private func lastRowIndexExclusive(of page: SQLitePage) -> Int {
        page.request.offset + page.rows.count
    }

    private static func quotedIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    nonisolated static func fileSignature(for url: URL) -> String? {
        func part(_ path: String) -> String? {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? -1
            let modified = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
            return "\(size):\(modified)"
        }
        guard let mainPart = part(url.path) else { return nil }
        let walPart = part(url.path + "-wal") ?? "0:0"
        return "\(mainPart)|\(walPart)"
    }

    private func reopenSnapshotSessionIfNeeded() async {
        guard let fileURL, let currentSession = session, currentSession.isSnapshotCopy else { return }
        let expectedFileGeneration = fileGeneration
        do {
            let newSession = try await reader.openSession(path: fileURL.path)
            guard !Task.isCancelled, fileGeneration == expectedFileGeneration,
                  session === currentSession else {
                await newSession.close()
                return
            }
            session = newSession
            await currentSession.close()
        } catch {
            return
        }
    }

    public static func localizedMessage(for error: Error) -> String {
        if let dbError = error as? SQLiteDatabaseError {
            switch dbError {
            case .fileNotFound:
                return DatabaseViewerLocalization.string("Database file was not found on disk.")
            case .notSQLiteFile:
                return DatabaseViewerLocalization.string("This file is not a valid SQLite database.")
            case .writeNotAllowed:
                return DatabaseViewerLocalization.string("Preview is read-only. Write and schema-changing statements are disabled.")
            case .queryTooLargeOrInterrupted:
                return DatabaseViewerLocalization.string("Query was interrupted or exceeded the execution budget. Add a LIMIT or narrow the query.")
            case .emptyQuery:
                return DatabaseViewerLocalization.string("Enter a SQL query to run.")
            case .openFailed(let message), .queryFailed(let message):
                return message
            }
        }
        if error is CancellationError {
            return ""
        }
        return error.localizedDescription
    }
}
