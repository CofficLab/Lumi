import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class SQLiteConnectionHandle: @unchecked Sendable {
    var pointer: OpaquePointer?
    var temporaryDirectory: URL?

    init(pointer: OpaquePointer, temporaryDirectory: URL? = nil) {
        self.pointer = pointer
        self.temporaryDirectory = temporaryDirectory
    }

    func close() {
        if let pointer {
            sqlite3_close_v2(pointer)
            self.pointer = nil
        }
        if let temporaryDirectory {
            try? FileManager.default.removeItem(at: temporaryDirectory)
            self.temporaryDirectory = nil
        }
    }

    deinit {
        close()
    }
}

private final class SQLiteProgressBudget {
    var remaining: Int
    var exhausted = false

    init(remaining: Int) {
        self.remaining = remaining
    }
}

private enum SQLBindValue {
    case integer(Int64)
    case text(String)
}

public actor SQLiteDatabaseEngine: DatabaseSessionReading {
    private static let headerBytes = Array("SQLite format 3\0".utf8)
    private static let maxBlobReadBytes = 16 * 1024 * 1024
    private static let maxStatementOpcodes = 20_000_000

    private var handle: SQLiteConnectionHandle?
    public nonisolated let path: String
    public nonisolated let isSnapshotCopy: Bool

    private init(handle: SQLiteConnectionHandle, path: String, isSnapshotCopy: Bool) {
        self.handle = handle
        self.path = path
        self.isSnapshotCopy = isSnapshotCopy
    }

    public static func hasSQLiteHeader(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return false
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let fileSize = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        if fileSize == 0 {
            return true
        }
        guard let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else { return false }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: headerBytes.count) else { return false }
        return Array(data.prefix(headerBytes.count)) == headerBytes
    }

    public static func open(atPath path: String) throws -> SQLiteDatabaseEngine {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            throw SQLiteDatabaseError.fileNotFound(path)
        }
        guard hasSQLiteHeader(atPath: path) else {
            throw SQLiteDatabaseError.notSQLiteFile
        }

        do {
            return try openDirectReadOnly(atPath: path)
        } catch {
            return try openSnapshot(atPath: path)
        }
    }

    private static func openDirectReadOnly(atPath path: String) throws -> SQLiteDatabaseEngine {
        var pointer: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let rc = sqlite3_open_v2(path, &pointer, flags, nil)
        guard rc == SQLITE_OK, let opened = pointer else {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let pointer { sqlite3_close_v2(pointer) }
            throw SQLiteDatabaseError.openFailed(message)
        }

        sqlite3_busy_timeout(opened, 3000)
        do {
            try validateReadableConnection(opened)
        } catch {
            sqlite3_close_v2(opened)
            throw error
        }

        return SQLiteDatabaseEngine(
            handle: SQLiteConnectionHandle(pointer: opened),
            path: path,
            isSnapshotCopy: false
        )
    }

    private static func openSnapshot(atPath path: String) throws -> SQLiteDatabaseEngine {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KitDatabaseViewer-Snapshot-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: tempDir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        do {
            let copyURL = tempDir.appendingPathComponent("snapshot.db")
            try FileManager.default.copyItem(atPath: path, toPath: copyURL.path)
            for suffix in ["-wal", "-journal"] where FileManager.default.fileExists(atPath: path + suffix) {
                try FileManager.default.copyItem(atPath: path + suffix, toPath: copyURL.path + suffix)
            }

            var pointer: OpaquePointer?
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
            let rc = sqlite3_open_v2(copyURL.path, &pointer, flags, nil)
            guard rc == SQLITE_OK, let opened = pointer else {
                let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
                if let pointer { sqlite3_close_v2(pointer) }
                throw SQLiteDatabaseError.openFailed(message)
            }

            sqlite3_busy_timeout(opened, 3000)
            do {
                try validateReadableConnection(opened)
            } catch {
                sqlite3_close_v2(opened)
                throw error
            }

            return SQLiteDatabaseEngine(
                handle: SQLiteConnectionHandle(pointer: opened, temporaryDirectory: tempDir),
                path: path,
                isSnapshotCopy: true
            )
        } catch {
            try? FileManager.default.removeItem(at: tempDir)
            throw error
        }
    }

    // sqlite3_open_v2 惰性读取 schema：WAL 无 -shm 时 open/PRAGMA 均成功，首次读 sqlite_master 才报 CANTOPEN。
    private static func validateReadableConnection(_ db: OpaquePointer) throws {
        let pragmaRC = sqlite3_exec(db, "PRAGMA query_only = ON;", nil, nil, nil)
        guard pragmaRC == SQLITE_OK else {
            throw SQLiteDatabaseError.openFailed(String(cString: sqlite3_errmsg(db)))
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT name, type FROM sqlite_master LIMIT 5", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            let message = String(cString: sqlite3_errmsg(db))
            if let stmt { sqlite3_finalize(stmt) }
            throw SQLiteDatabaseError.openFailed(message)
        }
        defer { sqlite3_finalize(stmt) }

        while true {
            let stepRC = sqlite3_step(stmt)
            if stepRC == SQLITE_DONE { break }
            guard stepRC == SQLITE_ROW else {
                throw SQLiteDatabaseError.openFailed(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    public func close() {
        handle?.close()
        handle = nil
    }

    private func databasePointer() throws -> OpaquePointer {
        guard let pointer = handle?.pointer else {
            throw SQLiteDatabaseError.openFailed("Database session is closed.")
        }
        return pointer
    }

    // MARK: - Metadata

    public func fetchTables(includeSystem: Bool = false) async throws -> [SQLiteTableInfo] {
        let db = try databasePointer()
        let sql = """
            SELECT name, type, sql FROM sqlite_master
            WHERE type IN ('table', 'view') AND (?1 != 0 OR name NOT LIKE 'sqlite_%')
            ORDER BY CASE type WHEN 'table' THEN 0 ELSE 1 END, name COLLATE NOCASE ASC
            """
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [SQLBindValue.integer(includeSystem ? 1 : 0)])

        var tables: [SQLiteTableInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(stmt, 0),
                  let typePtr = sqlite3_column_text(stmt, 1) else { continue }
            let name = String(cString: namePtr)
            let typeRaw = String(cString: typePtr)
            let type: SQLiteObjectType = typeRaw == "view" ? .view : .table
            let createSQL = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
            let normalizedSQL = createSQL?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
            let isVirtual = normalizedSQL.hasPrefix("CREATE VIRTUAL TABLE")
            tables.append(SQLiteTableInfo(name: name, type: type, sql: createSQL, isVirtual: isVirtual))
        }
        try checkStepError(on: db)
        return tables
    }

    public func fetchSchema(tableName: String) async throws -> SQLiteTableSchema {
        let db = try databasePointer()
        guard let table = try fetchTableInfo(named: tableName, on: db) else {
            throw SQLiteDatabaseError.queryFailed("Table or view '\(tableName)' does not exist.")
        }
        let columns = try fetchColumnInfos(tableName: tableName, on: db)

        var indexes: [SQLiteIndexInfo] = []
        let indexListSQL = "SELECT name, \"unique\", origin FROM pragma_index_list(?1) ORDER BY seq"
        let indexStmt = try prepare(indexListSQL, on: db)
        bind(indexStmt, [.text(tableName)])
        var rawIndexes: [(String, Bool, String)] = []
        while sqlite3_step(indexStmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(indexStmt, 0) else { continue }
            let name = String(cString: namePtr)
            let unique = sqlite3_column_int(indexStmt, 1) != 0
            let origin = sqlite3_column_text(indexStmt, 2).map { String(cString: $0) } ?? ""
            rawIndexes.append((name, unique, origin))
        }
        sqlite3_finalize(indexStmt)

        for (name, unique, origin) in rawIndexes {
            let indexColumns = try fetchIndexColumns(indexName: name, on: db)
            let indexSQL = try fetchIndexSQL(indexName: name, on: db)
            indexes.append(SQLiteIndexInfo(
                name: name,
                isUnique: unique,
                origin: origin,
                columns: indexColumns,
                sql: indexSQL
            ))
        }

        let fkSQL = "SELECT id, \"from\", \"table\", \"to\", on_update, on_delete FROM pragma_foreign_key_list(?1) ORDER BY id, seq"
        let fkStmt = try prepare(fkSQL, on: db)
        defer { sqlite3_finalize(fkStmt) }
        bind(fkStmt, [.text(tableName)])
        var foreignKeys: [SQLiteForeignKeyInfo] = []
        while sqlite3_step(fkStmt) == SQLITE_ROW {
            let id = Int(sqlite3_column_int(fkStmt, 0))
            let fromColumn = sqlite3_column_text(fkStmt, 1).map { String(cString: $0) } ?? ""
            let toTable = sqlite3_column_text(fkStmt, 2).map { String(cString: $0) } ?? ""
            let toColumn = sqlite3_column_text(fkStmt, 3).map { String(cString: $0) }
            let onUpdate = sqlite3_column_text(fkStmt, 4).map { String(cString: $0) } ?? "NO ACTION"
            let onDelete = sqlite3_column_text(fkStmt, 5).map { String(cString: $0) } ?? "NO ACTION"
            foreignKeys.append(SQLiteForeignKeyInfo(
                id: id,
                fromColumn: fromColumn,
                toTable: toTable,
                toColumn: toColumn,
                onUpdate: onUpdate,
                onDelete: onDelete
            ))
        }

        return SQLiteTableSchema(table: table, columns: columns, indexes: indexes, foreignKeys: foreignKeys)
    }

    // MARK: - Page browsing

    public func fetchPage(_ request: SQLitePageRequest) async throws -> SQLitePage {
        let db = try databasePointer()
        let columnsInfo = try fetchColumnInfos(tableName: request.tableName, on: db)
        guard !columnsInfo.isEmpty else {
            throw SQLiteDatabaseError.queryFailed("Table or view '\(request.tableName)' does not exist or has no columns.")
        }
        let validNames = Set(columnsInfo.map(\.name))
        let quotedTable = Self.quoteIdentifier(request.tableName)

        let trimmedFilter = request.filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        var whereSQL = ""
        var filterValues: [SQLBindValue] = []
        if !trimmedFilter.isEmpty {
            let pattern = "%\(Self.escapeLikePattern(trimmedFilter))%"
            let castConditions = columnsInfo.map { column in
                "CAST(\(Self.quoteIdentifier(column.name)) AS TEXT) LIKE ? ESCAPE '\\'"
            }
            whereSQL = "WHERE (\(castConditions.joined(separator: " OR ")))"
            filterValues = columnsInfo.map { _ in .text(pattern) }
        }

        let countSQL = "SELECT COUNT(*) FROM \(quotedTable) \(whereSQL)"
        let countStmt = try prepare(countSQL, on: db)
        bind(countStmt, filterValues)
        var totalCount = 0
        if sqlite3_step(countStmt) == SQLITE_ROW {
            totalCount = Int(sqlite3_column_int64(countStmt, 0))
        }
        sqlite3_finalize(countStmt)

        var orderSQL = ""
        if let sortColumn = request.sortColumn, validNames.contains(sortColumn) {
            orderSQL = " ORDER BY \(Self.quoteIdentifier(sortColumn)) \(request.sortAscending ? "ASC" : "DESC")"
        }

        let pageSQL = "SELECT * FROM \(quotedTable) \(whereSQL)\(orderSQL) LIMIT ? OFFSET ?"
        let stmt = try prepare(pageSQL, on: db)
        defer { sqlite3_finalize(stmt) }

        for (index, value) in filterValues.enumerated() {
            bindSingle(stmt, at: Int32(index + 1), value: value)
        }
        let limitIndex = Int32(filterValues.count + 1)
        bindSingle(stmt, at: limitIndex, value: .integer(Int64(request.limit)))
        bindSingle(stmt, at: limitIndex + 1, value: .integer(Int64(request.offset)))

        let columnCount = Int(sqlite3_column_count(stmt))
        var columnNames: [String] = []
        var columnTypes: [String] = []
        columnNames.reserveCapacity(columnCount)
        columnTypes.reserveCapacity(columnCount)
        for i in 0..<columnCount {
            let idx = Int32(i)
            let name = sqlite3_column_name(stmt, idx).map { String(cString: $0) } ?? "column_\(i + 1)"
            let declared = sqlite3_column_decltype(stmt, idx).map { String(cString: $0) } ?? ""
            columnNames.append(name)
            columnTypes.append(declared.isEmpty ? Self.inferredTypeLabel(from: columnsInfo, columnName: name) : declared)
        }

        var rows: [[SQLiteValue]] = []
        rows.reserveCapacity(request.limit)
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(readRow(stmt, columnCount: columnCount))
            if rows.count >= request.limit { break }
        }
        try checkStepError(on: db)

        let pkColumns = Set(columnsInfo.filter(\.isPrimaryKey).map(\.name))
        return SQLitePage(
            request: request,
            columns: columnNames,
            columnTypes: columnTypes,
            primaryKeyColumns: pkColumns,
            rows: rows,
            totalRowCount: totalCount
        )
    }

    // MARK: - Ad-hoc SQL query

    public func runQuery(_ sql: String, maxRows: Int = 1000) async throws -> SQLiteQueryResult {
        assert(maxRows > 0, "maxRows must be > 0")
        let safeMaxRows = max(1, min(10_000, maxRows))
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SQLiteDatabaseError.emptyQuery }

        let db = try databasePointer()
        let budget = SQLiteProgressBudget(remaining: Self.maxStatementOpcodes)
        let budgetPointer = Unmanaged.passUnretained(budget).toOpaque()
        sqlite3_progress_handler(db, 10_000, { opaque -> Int32 in
            guard let opaque else { return 0 }
            let budget = Unmanaged<SQLiteProgressBudget>.fromOpaque(opaque).takeUnretainedValue()
            budget.remaining -= 10_000
            if budget.remaining <= 0 {
                budget.exhausted = true
                return 1
            }
            return 0
        }, budgetPointer)
        defer { sqlite3_progress_handler(db, 0, nil, nil) }

        let start = ContinuousClock.now
        let cSQL = Array(sql.utf8CString)
        var lastColumns: [String] = []
        var lastRows: [[SQLiteValue]] = []
        var lastTruncated = false
        var statementCount = 0
        var rowsAffected = 0

        try cSQL.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            let startRaw = UnsafeRawPointer(base)
            let endRaw = startRaw.advanced(by: max(0, cSQL.count - 1))
            var cursorRaw = startRaw

            while cursorRaw < endRaw {
                try Task.checkCancellation()
                let statementStartRaw = cursorRaw
                var stmt: OpaquePointer?
                var tailChar: UnsafePointer<CChar>?
                let remaining = Int(endRaw - cursorRaw)
                guard remaining > 0 else { break }

                let rc = sqlite3_prepare_v2(
                    db,
                    cursorRaw.assumingMemoryBound(to: CChar.self),
                    Int32(remaining),
                    &stmt,
                    &tailChar
                )
                guard let tailRaw = tailChar.map({ UnsafeRawPointer($0) }), tailRaw > cursorRaw else {
                    if let stmt { sqlite3_finalize(stmt) }
                    throw makeSQLiteError(db: db, code: rc, budget: budget)
                }
                let statementLength = Int(tailRaw - statementStartRaw)
                cursorRaw = tailRaw

                guard let prepared = stmt else { continue }
                let statementSQL = String(
                    decoding: UnsafeRawBufferPointer(start: statementStartRaw, count: statementLength),
                    as: UTF8.self
                )
                if sqlite3_stmt_readonly(prepared) == 0 || Self.isForbiddenStatementPrefix(sql: statementSQL) {
                    sqlite3_finalize(prepared)
                    throw SQLiteDatabaseError.writeNotAllowed
                }
                statementCount += 1
                let outcome = try executePrepared(prepared, maxRows: safeMaxRows, db: db, budget: budget)
                rowsAffected = Int(sqlite3_changes(db))
                if !outcome.columns.isEmpty {
                    lastColumns = outcome.columns
                    lastRows = outcome.rows
                    lastTruncated = outcome.wasTruncated
                } else if statementCount == 1 {
                    lastColumns = []
                    lastRows = []
                    lastTruncated = false
                }
            }
        }

        if statementCount == 0 {
            throw SQLiteDatabaseError.emptyQuery
        }

        let elapsed = start.duration(to: ContinuousClock.now)
        let elapsedMS = Double(elapsed.components.seconds) * 1000
            + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000
        return SQLiteQueryResult(
            sql: sql,
            columns: lastColumns,
            rows: lastRows,
            rowsAffected: rowsAffected,
            statementCount: statementCount,
            wasTruncated: lastTruncated,
            elapsedMilliseconds: elapsedMS
        )
    }

    // MARK: - Private helpers

    private func executePrepared(
        _ stmt: OpaquePointer,
        maxRows: Int,
        db: OpaquePointer,
        budget: SQLiteProgressBudget
    ) throws -> (columns: [String], rows: [[SQLiteValue]], wasTruncated: Bool) {
        defer { sqlite3_finalize(stmt) }
        let columnCount = Int(sqlite3_column_count(stmt))
        var columns: [String] = []
        if columnCount > 0 {
            columns.reserveCapacity(columnCount)
            for i in 0..<columnCount {
                let name = sqlite3_column_name(stmt, Int32(i)).map { String(cString: $0) } ?? "column_\(i + 1)"
                columns.append(name)
            }
        }

        var rows: [[SQLiteValue]] = []
        var wasTruncated = false
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            if rc != SQLITE_ROW {
                throw makeSQLiteError(db: db, code: rc, budget: budget)
            }
            if rows.count >= maxRows {
                wasTruncated = true
                break
            }
            if columnCount > 0 {
                rows.append(readRow(stmt, columnCount: columnCount))
            }
        }
        return (columns, rows, wasTruncated)
    }

    private func fetchTableInfo(named name: String, on db: OpaquePointer) throws -> SQLiteTableInfo? {
        let sql = "SELECT name, type, sql FROM sqlite_master WHERE name = ?1 AND type IN ('table', 'view') LIMIT 1"
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [.text(name)])
        guard sqlite3_step(stmt) == SQLITE_ROW, let namePtr = sqlite3_column_text(stmt, 0) else { return nil }
        let foundName = String(cString: namePtr)
        let typeRaw = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "table"
        let createSQL = sqlite3_column_text(stmt, 2).map { String(cString: $0) }
        let isVirtual = createSQL?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix("CREATE VIRTUAL TABLE") ?? false
        return SQLiteTableInfo(name: foundName, type: typeRaw == "view" ? .view : .table, sql: createSQL, isVirtual: isVirtual)
    }

    private func fetchColumnInfos(tableName: String, on db: OpaquePointer) throws -> [SQLiteColumnInfo] {
        let sql = "SELECT cid, name, type, \"notnull\", dflt_value, pk FROM pragma_table_info(?1) ORDER BY cid"
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [.text(tableName)])
        var columns: [SQLiteColumnInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let cid = Int(sqlite3_column_int(stmt, 0))
            guard let namePtr = sqlite3_column_text(stmt, 1) else { continue }
            let name = String(cString: namePtr)
            let type = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let notNull = sqlite3_column_int(stmt, 3) != 0
            let defaultValue = sqlite3_column_text(stmt, 4).map { String(cString: $0) }
            let pk = Int(sqlite3_column_int(stmt, 5))
            columns.append(SQLiteColumnInfo(
                cid: cid,
                name: name,
                declaredType: type,
                notNull: notNull,
                defaultValue: defaultValue,
                primaryKeyPosition: pk
            ))
        }
        return columns
    }

    private func fetchIndexColumns(indexName: String, on db: OpaquePointer) throws -> [String] {
        let stmt = try prepare("SELECT name FROM pragma_index_info(?1) ORDER BY seqno", on: db)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [.text(indexName)])
        var names: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 0) {
                names.append(String(cString: ptr))
            }
        }
        return names
    }

    private func fetchIndexSQL(indexName: String, on db: OpaquePointer) throws -> String? {
        let stmt = try prepare("SELECT sql FROM sqlite_master WHERE type = 'index' AND name = ?1 LIMIT 1", on: db)
        defer { sqlite3_finalize(stmt) }
        bind(stmt, [.text(indexName)])
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_text(stmt, 0).map { String(cString: $0) }
    }

    private func prepare(_ sql: String, on db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            if let stmt { sqlite3_finalize(stmt) }
            throw SQLiteDatabaseError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        return stmt
    }

    private func bind(_ stmt: OpaquePointer, _ values: [SQLBindValue]) {
        for (index, value) in values.enumerated() {
            bindSingle(stmt, at: Int32(index + 1), value: value)
        }
    }

    private func bindSingle(_ stmt: OpaquePointer, at index: Int32, value: SQLBindValue) {
        switch value {
        case .integer(let value):
            sqlite3_bind_int64(stmt, index, value)
        case .text(let text):
            sqlite3_bind_text(stmt, index, text, Int32(text.utf8.count), sqliteTransient)
        }
    }

    private func readRow(_ stmt: OpaquePointer, columnCount: Int) -> [SQLiteValue] {
        var row: [SQLiteValue] = []
        row.reserveCapacity(columnCount)
        for i in 0..<columnCount {
            row.append(readValue(stmt, columnIndex: Int32(i)))
        }
        return row
    }

    private func readValue(_ stmt: OpaquePointer, columnIndex: Int32) -> SQLiteValue {
        switch sqlite3_column_type(stmt, columnIndex) {
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(stmt, columnIndex))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(stmt, columnIndex))
        case SQLITE_TEXT:
            guard let textPtr = sqlite3_column_text(stmt, columnIndex) else { return .text("") }
            let byteCount = max(0, Int(sqlite3_column_bytes(stmt, columnIndex)))
            let buffer = UnsafeBufferPointer(
                start: UnsafeRawPointer(textPtr).assumingMemoryBound(to: UInt8.self),
                count: byteCount
            )
            return .text(String(decoding: buffer, as: UTF8.self))
        case SQLITE_BLOB:
            let byteCount = max(0, min(Self.maxBlobReadBytes, Int(sqlite3_column_bytes(stmt, columnIndex))))
            guard byteCount > 0, let blobPtr = sqlite3_column_blob(stmt, columnIndex) else { return .blob(Data()) }
            return .blob(Data(bytes: blobPtr, count: byteCount))
        default:
            return .null
        }
    }

    private func checkStepError(on db: OpaquePointer) throws {
        let extended = sqlite3_extended_errcode(db)
        if extended == SQLITE_OK || extended == SQLITE_DONE || extended == SQLITE_ROW {
            return
        }
        throw SQLiteDatabaseError.queryFailed(String(cString: sqlite3_errmsg(db)))
    }

    private func makeSQLiteError(db: OpaquePointer, code: Int32, budget: SQLiteProgressBudget) -> SQLiteDatabaseError {
        if code == SQLITE_INTERRUPT || budget.exhausted {
            return .queryTooLargeOrInterrupted
        }
        if (code & 0xFF) == SQLITE_READONLY {
            return .writeNotAllowed
        }
        return .queryFailed(String(cString: sqlite3_errmsg(db)))
    }

    private static func inferredTypeLabel(from columns: [SQLiteColumnInfo], columnName: String) -> String {
        columns.first(where: { $0.name == columnName })?.declaredType ?? ""
    }

    private static func quoteIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func escapeLikePattern(_ input: String) -> String {
        var output = ""
        output.reserveCapacity(input.count)
        for character in input {
            if character == "\\" || character == "%" || character == "_" {
                output.append("\\")
            }
            output.append(character)
        }
        return output
    }

    private static func isForbiddenStatementPrefix(sql: String) -> Bool {
        var scalars = stripLeadingTrivia(sql)
        let keyword = consumeWord(&scalars)
        let blocked = ["BEGIN", "COMMIT", "ROLLBACK", "END", "SAVEPOINT", "RELEASE", "ATTACH", "DETACH", "VACUUM", "REINDEX", "ANALYZE"]
        if blocked.contains(keyword) { return true }
        guard keyword == "PRAGMA" else { return false }

        skipSpaces(&scalars)
        let firstToken = consumePragmaToken(&scalars)
        skipSpaces(&scalars)
        var pragmaName = firstToken
        if scalars.first == "." {
            scalars.removeFirst()
            skipSpaces(&scalars)
            pragmaName = consumePragmaToken(&scalars)
        }
        skipSpaces(&scalars)
        // Assignment form (`PRAGMA x = ...`) is never read-only for preview purposes.
        if scalars.first == "=" { return true }

        let allowed: Set<String> = [
            "table_info", "table_xinfo", "table_list",
            "index_list", "index_info", "index_xinfo",
            "foreign_key_list", "foreign_key_check",
            "integrity_check", "quick_check", "compile_options",
            "page_count", "page_size", "database_list", "collation_list",
        ]
        return !allowed.contains(pragmaName.lowercased())
    }

    private static func stripLeadingTrivia(_ sql: String) -> String.UnicodeScalarView {
        var scalars = sql.unicodeScalars
        while let first = scalars.first {
            if CharacterSet.whitespacesAndNewlines.contains(first) || first == ";" {
                scalars.removeFirst()
            } else if first == "-" {
                scalars.removeFirst()
                guard scalars.first == "-" else { break }
                while let c = scalars.first, c != "\n" { scalars.removeFirst() }
            } else if first == "/" {
                scalars.removeFirst()
                guard scalars.first == "*" else { break }
                scalars.removeFirst()
                while let c = scalars.first {
                    scalars.removeFirst()
                    if c == "*", scalars.first == "/" {
                        scalars.removeFirst()
                        break
                    }
                }
            } else {
                break
            }
        }
        return scalars
    }

    private static func skipSpaces(_ scalars: inout String.UnicodeScalarView) {
        while let first = scalars.first, CharacterSet.whitespacesAndNewlines.contains(first) {
            scalars.removeFirst()
        }
    }

    private static func consumeWord(_ scalars: inout String.UnicodeScalarView) -> String {
        var word = ""
        while let first = scalars.first {
            let value = first.value
            let isLetter = (value >= 65 && value <= 90) || (value >= 97 && value <= 122)
            if isLetter {
                word.append(String(first).uppercased())
                scalars.removeFirst()
            } else {
                break
            }
        }
        return word
    }

    private static func consumePragmaToken(_ scalars: inout String.UnicodeScalarView) -> String {
        if let opener = scalars.first, opener == "\"" || opener == "`" || opener == "[" {
            let closer: Unicode.Scalar = opener == "[" ? "]" : opener
            scalars.removeFirst()
            var result = ""
            while let c = scalars.first {
                scalars.removeFirst()
                if c == closer { break }
                result.append(String(c))
            }
            return result
        }
        var result = ""
        while let c = scalars.first {
            let v = c.value
            let isAlphaNum = (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || c == "_"
            if isAlphaNum {
                result.append(String(c))
                scalars.removeFirst()
            } else {
                break
            }
        }
        return result
    }
}
