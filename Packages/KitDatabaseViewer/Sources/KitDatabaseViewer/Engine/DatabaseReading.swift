import Foundation

/// One open read-only database session. Implementations serialize access internally.
public protocol DatabaseSessionReading: AnyObject, Sendable {
    func fetchTables(includeSystem: Bool) async throws -> [SQLiteTableInfo]
    func fetchSchema(tableName: String) async throws -> SQLiteTableSchema
    func fetchPage(_ request: SQLitePageRequest) async throws -> SQLitePage
    func runQuery(_ sql: String, maxRows: Int) async throws -> SQLiteQueryResult
    func close() async
    var isSnapshotCopy: Bool { get }
}

public extension DatabaseSessionReading {
    var isSnapshotCopy: Bool { false }
}

/// Factory seam for opening database sessions (enables deterministic mock/gate testing in ViewModels).
public protocol DatabaseReading: Sendable {
    func openSession(path: String) async throws -> any DatabaseSessionReading
}

public struct SQLiteDatabaseReader: DatabaseReading {
    public static let supportedExtensions: Set<String> = ["sqlite", "sqlite3", "db"]

    public init() {}

    public static func supports(url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func isSQLiteDatabaseFile(at url: URL) -> Bool {
        SQLiteDatabaseEngine.hasSQLiteHeader(atPath: url.path)
    }

    public func openSession(path: String) async throws -> any DatabaseSessionReading {
        try await Task.detached(priority: .userInitiated) {
            try SQLiteDatabaseEngine.open(atPath: path)
        }.value
    }
}
