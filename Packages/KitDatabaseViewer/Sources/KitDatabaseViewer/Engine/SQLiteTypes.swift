import Foundation

public enum SQLiteObjectType: String, Sendable, Equatable, Hashable {
    case table = "table"
    case view = "view"
}

public enum SQLiteValue: Sendable, Equatable, Hashable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var cellText: String {
        switch self {
        case .null:
            return "NULL"
        case .integer(let value):
            return String(value)
        case .real(let value):
            return Self.formatReal(value)
        case .text(let text):
            return text
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        case .blob(let data):
            return "<BLOB \(data.count) B>"
        }
    }

    public var copyText: String {
        switch self {
        case .null:
            return "NULL"
        case .text(let text):
            return text
        case .blob(let data):
            return data.base64EncodedString()
        default:
            return cellText
        }
    }

    public var detailText: String {
        switch self {
        case .blob(let data):
            let preview = hexString(maxBytes: 512)
            if data.count > 512 {
                return "\(preview) … (\(data.count) bytes)"
            }
            return preview.isEmpty ? "<empty BLOB>" : preview
        default:
            return cellText
        }
    }

    public func hexString(maxBytes: Int = 256) -> String {
        assert(maxBytes >= 0, "maxBytes must be >= 0")
        guard case .blob(let data) = self else { return "" }
        let safeLimit = max(0, min(4096, maxBytes, data.count))
        let bytes = data.prefix(safeLimit)
        let hexChars = Array("0123456789abcdef".utf8)
        var output = [UInt8]()
        output.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            output.append(hexChars[Int(byte >> 4)])
            output.append(hexChars[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }

    public var jsonCompatibleValue: Any {
        switch self {
        case .null:
            return NSNull()
        case .integer(let value):
            return NSNumber(value: value)
        case .real(let value):
            return value.isFinite ? NSNumber(value: value) : NSNull()
        case .text(let text):
            return text
        case .blob(let data):
            return "<BLOB \(data.count) bytes>" + (data.isEmpty ? "" : " 0x\(hexString(maxBytes: 64))")
        }
    }

    private static func formatReal(_ value: Double) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
        return String(value)
    }
}

public struct SQLiteColumnInfo: Sendable, Equatable, Hashable, Identifiable {
    public let cid: Int
    public let name: String
    public let declaredType: String
    public let notNull: Bool
    public let defaultValue: String?
    public let primaryKeyPosition: Int

    public var id: String { name }
    public var isPrimaryKey: Bool { primaryKeyPosition > 0 }

    public init(cid: Int, name: String, declaredType: String, notNull: Bool, defaultValue: String?, primaryKeyPosition: Int) {
        self.cid = cid
        self.name = name
        self.declaredType = declaredType
        self.notNull = notNull
        self.defaultValue = defaultValue
        self.primaryKeyPosition = primaryKeyPosition
    }
}

public struct SQLiteIndexInfo: Sendable, Equatable, Hashable, Identifiable {
    public let name: String
    public let isUnique: Bool
    public let origin: String
    public let columns: [String]
    public let sql: String?

    public var id: String { name }

    public init(name: String, isUnique: Bool, origin: String, columns: [String], sql: String?) {
        self.name = name
        self.isUnique = isUnique
        self.origin = origin
        self.columns = columns
        self.sql = sql
    }
}

public struct SQLiteForeignKeyInfo: Sendable, Equatable, Hashable, Identifiable {
    public let id: Int
    public let fromColumn: String
    public let toTable: String
    public let toColumn: String?
    public let onUpdate: String
    public let onDelete: String

    public init(id: Int, fromColumn: String, toTable: String, toColumn: String?, onUpdate: String, onDelete: String) {
        self.id = id
        self.fromColumn = fromColumn
        self.toTable = toTable
        self.toColumn = toColumn
        self.onUpdate = onUpdate
        self.onDelete = onDelete
    }
}

public struct SQLiteTableInfo: Sendable, Equatable, Hashable, Identifiable {
    public let name: String
    public let type: SQLiteObjectType
    public let sql: String?
    public let isVirtual: Bool

    public var id: String { name }

    public init(name: String, type: SQLiteObjectType, sql: String?, isVirtual: Bool = false) {
        self.name = name
        self.type = type
        self.sql = sql
        self.isVirtual = isVirtual
    }
}

public struct SQLiteTableSchema: Sendable, Equatable {
    public let table: SQLiteTableInfo
    public let columns: [SQLiteColumnInfo]
    public let indexes: [SQLiteIndexInfo]
    public let foreignKeys: [SQLiteForeignKeyInfo]

    public init(table: SQLiteTableInfo, columns: [SQLiteColumnInfo], indexes: [SQLiteIndexInfo], foreignKeys: [SQLiteForeignKeyInfo]) {
        self.table = table
        self.columns = columns
        self.indexes = indexes
        self.foreignKeys = foreignKeys
    }
}

public struct SQLitePageRequest: Sendable, Equatable {
    public static let maximumPageSize = 1000

    public let tableName: String
    public let offset: Int
    public let limit: Int
    public let sortColumn: String?
    public let sortAscending: Bool
    public let filterText: String

    public init(
        tableName: String,
        offset: Int = 0,
        limit: Int = 100,
        sortColumn: String? = nil,
        sortAscending: Bool = true,
        filterText: String = ""
    ) {
        assert(offset >= 0, "offset must be >= 0")
        assert((1...Self.maximumPageSize).contains(limit), "limit must be in 1...\(Self.maximumPageSize)")
        self.tableName = tableName
        self.offset = max(0, offset)
        self.limit = max(1, min(Self.maximumPageSize, limit))
        self.sortColumn = sortColumn
        self.sortAscending = sortAscending
        self.filterText = filterText
    }
}

public struct SQLitePage: Sendable, Equatable {
    public let request: SQLitePageRequest
    public let columns: [String]
    public let columnTypes: [String]
    public let primaryKeyColumns: Set<String>
    public let rows: [[SQLiteValue]]
    public let totalRowCount: Int

    public var firstRowNumber: Int { rows.isEmpty ? 0 : request.offset + 1 }
    public var lastRowNumber: Int { request.offset + rows.count }

    public init(
        request: SQLitePageRequest,
        columns: [String],
        columnTypes: [String],
        primaryKeyColumns: Set<String>,
        rows: [[SQLiteValue]],
        totalRowCount: Int
    ) {
        self.request = request
        self.columns = columns
        self.columnTypes = columnTypes
        self.primaryKeyColumns = primaryKeyColumns
        self.rows = rows
        self.totalRowCount = totalRowCount
    }
}

public struct SQLiteQueryResult: Sendable, Equatable {
    public let sql: String
    public let columns: [String]
    public let rows: [[SQLiteValue]]
    public let rowsAffected: Int
    public let statementCount: Int
    public let wasTruncated: Bool
    public let elapsedMilliseconds: Double

    public init(
        sql: String,
        columns: [String],
        rows: [[SQLiteValue]],
        rowsAffected: Int,
        statementCount: Int,
        wasTruncated: Bool,
        elapsedMilliseconds: Double
    ) {
        self.sql = sql
        self.columns = columns
        self.rows = rows
        self.rowsAffected = rowsAffected
        self.statementCount = statementCount
        self.wasTruncated = wasTruncated
        self.elapsedMilliseconds = elapsedMilliseconds
    }
}

public enum SQLiteDatabaseError: Error, LocalizedError, Equatable {
    case fileNotFound(String)
    case notSQLiteFile
    case openFailed(String)
    case queryFailed(String)
    case writeNotAllowed
    case queryTooLargeOrInterrupted
    case emptyQuery

    public var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "Database file not found at \(path)."
        case .notSQLiteFile:
            return "This file is not a valid SQLite database (missing SQLite format 3 header)."
        case .openFailed(let message):
            return "Could not open database: \(message)"
        case .queryFailed(let message):
            return message
        case .writeNotAllowed:
            return "Preview is read-only. INSERT, UPDATE, DELETE, and schema-changing statements are disabled."
        case .queryTooLargeOrInterrupted:
            return "Query was interrupted or exceeded the execution budget. Add a LIMIT or narrow the query."
        case .emptyQuery:
            return "Enter a SQL query to run."
        }
    }
}
