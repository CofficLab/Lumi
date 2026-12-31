import Foundation
import SQLite3
@testable import KitDatabaseViewer

enum TestFixtureError: Error, CustomStringConvertible {
    case sqlite(String)

    var description: String {
        switch self {
        case .sqlite(let message): return message
        }
    }
}

func executeRawSQL(_ sql: String, on db: OpaquePointer) throws {
    var errMsg: UnsafeMutablePointer<CChar>?
    let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
    if rc != SQLITE_OK {
        let message = errMsg.map { String(cString: $0) } ?? "unknown sqlite error"
        sqlite3_free(errMsg)
        throw TestFixtureError.sqlite(message)
    }
}

func createWritableDatabase(at url: URL) throws -> OpaquePointer {
    var db: OpaquePointer?
    let rc = sqlite3_open(url.path, &db)
    guard rc == SQLITE_OK, let db else {
        throw TestFixtureError.sqlite("open failed rc=\(rc)")
    }
    do {
        try executeRawSQL(#"""
        PRAGMA foreign_keys = ON;
        CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            email TEXT,
            age INTEGER DEFAULT 18,
            avatar BLOB,
            score REAL,
            bio TEXT
        );
        CREATE UNIQUE INDEX idx_users_email ON users(email);
        CREATE INDEX idx_users_age ON users(age);
        CREATE TABLE posts (
            id INTEGER PRIMARY KEY,
            user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE ON UPDATE CASCADE,
            title TEXT NOT NULL
        );
        CREATE VIEW active_users AS SELECT id, name FROM users WHERE age >= 18;
        CREATE TABLE "order details" ("item id" INTEGER PRIMARY KEY, "note text" TEXT);
        INSERT INTO "order details" ("item id", "note text") VALUES (1, 'hello'), (2, '世界');
        CREATE TABLE "weird ""name""" (v TEXT);
        INSERT INTO "weird ""name""" VALUES ('quoted-table-ok');
        """#, on: db)

        var insertStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO users (name, email, age, avatar, score, bio) VALUES (?, ?, ?, ?, ?, ?)", -1, &insertStmt, nil) == SQLITE_OK else {
            throw TestFixtureError.sqlite("prepare insert failed")
        }
        defer { sqlite3_finalize(insertStmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

        for i in 1...230 {
            sqlite3_reset(insertStmt)
            sqlite3_clear_bindings(insertStmt)
            let name: String
            switch i {
            case 1: name = "张三"
            case 2: name = "李四"
            case 3: name = "100%_literal"
            case 4: name = "O'Reilly"
            default: name = String(format: "user_%03d", i)
            }
            let email = "user\(i)@example.com"
            let age = Int32(10 + (i % 50))
            sqlite3_bind_text(insertStmt, 1, name, -1, transient)
            sqlite3_bind_text(insertStmt, 2, email, -1, transient)
            sqlite3_bind_int(insertStmt, 3, age)
            var blob: [UInt8] = [0x00, 0x01, 0xFF, 0x7F, UInt8(i % 256)]
            _ = blob.withUnsafeMutableBytes { raw in
                sqlite3_bind_blob(insertStmt, 4, raw.baseAddress, Int32(raw.count), transient)
            }
            sqlite3_bind_double(insertStmt, 5, Double(i) * 1.5)
            if i.isMultiple(of: 7) {
                sqlite3_bind_null(insertStmt, 6)
            } else {
                sqlite3_bind_text(insertStmt, 6, "bio of \(i)", -1, transient)
            }
            guard sqlite3_step(insertStmt) == SQLITE_DONE else {
                throw TestFixtureError.sqlite("insert row \(i) failed")
            }
        }
        try executeRawSQL("INSERT INTO posts (id, user_id, title) VALUES (1, 1, 'first post'), (2, 2, 'second post');", on: db)
        return db
    } catch {
        sqlite3_close(db)
        throw error
    }
}

func makeFixtureDatabase(in subdirectory: String = #function) throws -> (directory: URL, fileURL: URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("KitDatabaseViewerTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fileURL = dir.appendingPathComponent("fixture.sqlite")
    let db = try createWritableDatabase(at: fileURL)
    sqlite3_close(db)
    return (dir, fileURL)
}

actor AsyncGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { continuation in
            if isOpen {
                continuation.resume()
            } else {
                waiters.append(continuation)
            }
        }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

final class MockDatabaseSession: DatabaseSessionReading, @unchecked Sendable {
    private let lock = NSLock()
    private var _isClosed = false
    private var _fetchPageCalls = 0
    private var _runQueryCalls = 0
    private var _tablesResult: [SQLiteTableInfo] = []
    private var _schemaByTable: [String: SQLiteTableSchema] = [:]

    var isClosed: Bool { lock.withLock { _isClosed } }
    var fetchPageCalls: Int { lock.withLock { _fetchPageCalls } }
    var runQueryCalls: Int { lock.withLock { _runQueryCalls } }

    var tablesResult: [SQLiteTableInfo] {
        get { lock.withLock { _tablesResult } }
        set { lock.withLock { _tablesResult = newValue } }
    }
    var schemaByTable: [String: SQLiteTableSchema] {
        get { lock.withLock { _schemaByTable } }
        set { lock.withLock { _schemaByTable = newValue } }
    }
    var pageResultFor: @Sendable (SQLitePageRequest) -> SQLitePage = { request in
        SQLitePage(
            request: request,
            columns: ["id"],
            columnTypes: ["INTEGER"],
            primaryKeyColumns: ["id"],
            rows: [[.integer(Int64(request.offset + 1))]],
            totalRowCount: 1
        )
    }
    var pageHook: @Sendable (SQLitePageRequest) async throws -> Void = { _ in }
    var queryHook: @Sendable (String) async throws -> SQLiteQueryResult = { sql in
        SQLiteQueryResult(
            sql: sql,
            columns: ["result"],
            rows: [[.text(sql)]],
            rowsAffected: 0,
            statementCount: 1,
            wasTruncated: false,
            elapsedMilliseconds: 1
        )
    }
    var tablesHook: @Sendable () async throws -> Void = {}

    func fetchTables(includeSystem: Bool) async throws -> [SQLiteTableInfo] {
        try await tablesHook()
        return tablesResult
    }

    func fetchSchema(tableName: String) async throws -> SQLiteTableSchema {
        if let schema = schemaByTable[tableName] {
            return schema
        }
        return SQLiteTableSchema(
            table: SQLiteTableInfo(name: tableName, type: .table, sql: "CREATE TABLE \(tableName) (id INTEGER)"),
            columns: [SQLiteColumnInfo(cid: 0, name: "id", declaredType: "INTEGER", notNull: false, defaultValue: nil, primaryKeyPosition: 1)],
            indexes: [],
            foreignKeys: []
        )
    }

    func fetchPage(_ request: SQLitePageRequest) async throws -> SQLitePage {
        lock.withLock { _fetchPageCalls += 1 }
        try await pageHook(request)
        try Task.checkCancellation()
        return pageResultFor(request)
    }

    func runQuery(_ sql: String, maxRows: Int) async throws -> SQLiteQueryResult {
        lock.withLock { _runQueryCalls += 1 }
        return try await queryHook(sql)
    }

    func close() async {
        lock.withLock { _isClosed = true }
    }
}

final class MockDatabaseReader: DatabaseReading, @unchecked Sendable {
    private let lock = NSLock()
    private var _sessions: [MockDatabaseSession] = []
    private let handler: @Sendable (String) async throws -> MockDatabaseSession

    init(handler: @escaping @Sendable (String) async throws -> MockDatabaseSession) {
        self.handler = handler
    }

    var sessions: [MockDatabaseSession] {
        lock.withLock { _sessions }
    }

    func openSession(path: String) async throws -> any DatabaseSessionReading {
        let session = try await handler(path)
        lock.withLock { _sessions.append(session) }
        return session
    }
}
