import Foundation
import SQLite3
import Testing
@testable import KitDatabaseViewer

@Suite("SQLiteDatabaseEngine")
struct SQLiteEngineTests {
    @Test func opensReadOnlyAndListsTablesAndViews() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(SQLiteDatabaseReader.supports(url: fileURL))
        #expect(SQLiteDatabaseReader.supports(url: URL(fileURLWithPath: "/tmp/x.SQLITE3")))
        #expect(SQLiteDatabaseReader.supports(url: URL(fileURLWithPath: "/tmp/x.db")))
        #expect(!SQLiteDatabaseReader.supports(url: URL(fileURLWithPath: "/tmp/x.txt")))
        #expect(SQLiteDatabaseReader.isSQLiteDatabaseFile(at: fileURL))

        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        let nonSystem = try await engine.fetchTables(includeSystem: false)
        let names = nonSystem.map(\.name)
        #expect(!names.contains("sqlite_sequence"))
        #expect(names.contains("users"))
        #expect(names.contains("posts"))
        #expect(names.contains("active_users"))
        #expect(names.contains("order details"))
        #expect(names.contains("weird \"name\""))
        // Tables must come before views.
        let firstViewIndex = nonSystem.firstIndex { $0.type == .view }
        let lastTableIndex = nonSystem.lastIndex { $0.type == .table }
        #expect(firstViewIndex != nil && lastTableIndex != nil)
        if let firstViewIndex, let lastTableIndex {
            #expect(lastTableIndex < firstViewIndex)
        }

        let withSystem = try await engine.fetchTables(includeSystem: true)
        #expect(withSystem.contains { $0.name == "sqlite_sequence" })
    }

    @Test func fetchSchemaReturnsColumnsIndexesForeignKeysAndDDL() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        let schema = try await engine.fetchSchema(tableName: "users")
        #expect(schema.columns.count == 7)
        let idCol = try #require(schema.columns.first { $0.name == "id" })
        #expect(idCol.isPrimaryKey)
        let nameCol = try #require(schema.columns.first { $0.name == "name" })
        #expect(nameCol.notNull)
        let ageCol = try #require(schema.columns.first { $0.name == "age" })
        #expect(ageCol.defaultValue != nil)
        #expect(schema.primaryKeyNamesForTesting == ["id"])

        let uniqueIndex = schema.indexes.first { $0.name == "idx_users_email" }
        #expect(uniqueIndex?.isUnique == true)
        #expect(uniqueIndex?.columns == ["email"])
        #expect(schema.indexes.contains { $0.name == "idx_users_age" && !$0.isUnique })
        #expect(schema.table.sql?.contains("CREATE TABLE users") == true)

        let postsSchema = try await engine.fetchSchema(tableName: "posts")
        #expect(postsSchema.foreignKeys.count == 1)
        let fk = try #require(postsSchema.foreignKeys.first)
        #expect(fk.fromColumn == "user_id")
        #expect(fk.toTable == "users")
        #expect(fk.toColumn == "id")
        #expect(fk.onDelete == "CASCADE")
        #expect(fk.onUpdate == "CASCADE")
    }

    @Test func fetchPageHandlesPaginationSortingAndEscaping() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        let firstPage = try await engine.fetchPage(SQLitePageRequest(tableName: "users", offset: 0, limit: 100))
        #expect(firstPage.rows.count == 100)
        #expect(firstPage.totalRowCount == 230)
        #expect(firstPage.firstRowNumber == 1)
        #expect(firstPage.lastRowNumber == 100)
        #expect(firstPage.primaryKeyColumns.contains("id"))

        let lastPage = try await engine.fetchPage(SQLitePageRequest(tableName: "users", offset: 200, limit: 100))
        #expect(lastPage.rows.count == 30)
        #expect(lastPage.firstRowNumber == 201)
        #expect(lastPage.lastRowNumber == 230)

        let sortedDesc = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", offset: 0, limit: 10, sortColumn: "id", sortAscending: false
        ))
        #expect(sortedDesc.rows.first?.first == .integer(230))

        // Sort column that is NOT a real column must be ignored safely (no SQL injection).
        let badSort = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", offset: 0, limit: 5,
            sortColumn: "id; DROP TABLE users; --", sortAscending: true
        ))
        #expect(badSort.rows.count == 5)
        #expect(badSort.totalRowCount == 230)

        // Filter escaping: literal % and _ must not act as wildcards.
        let literalFilter = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", filterText: "100%_literal"
        ))
        #expect(literalFilter.totalRowCount == 1)
        #expect(literalFilter.rows.first?[1] == .text("100%_literal"))

        let percentFilter = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", filterText: "%"
        ))
        #expect(percentFilter.totalRowCount == 1)

        let chineseFilter = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", filterText: "张三"
        ))
        #expect(chineseFilter.totalRowCount == 1)

        let injectionFilter = try await engine.fetchPage(SQLitePageRequest(
            tableName: "users", filterText: "'; DROP TABLE users; --"
        ))
        #expect(injectionFilter.totalRowCount == 0)

        let quotedTablePage = try await engine.fetchPage(SQLitePageRequest(
            tableName: "weird \"name\"", limit: 10
        ))
        #expect(quotedTablePage.rows.first?.first == .text("quoted-table-ok"))

        let spaceTablePage = try await engine.fetchPage(SQLitePageRequest(
            tableName: "order details", limit: 10
        ))
        #expect(spaceTablePage.totalRowCount == 2)

        // Reading a view also works.
        let viewPage = try await engine.fetchPage(SQLitePageRequest(tableName: "active_users", limit: 5))
        #expect(viewPage.columns == ["id", "name"])
        #expect(viewPage.rows.count == 5)
    }

    @Test func runQueryBlocksWritesTransactionsAndRejectsMalformedFiles() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        let writeStatements = [
            "INSERT INTO users (name) VALUES ('bad')",
            "UPDATE users SET name = 'x'",
            "DELETE FROM users",
            "DROP TABLE users",
            "ALTER TABLE users ADD COLUMN extra TEXT",
            "CREATE TABLE evil (id INT)",
            "BEGIN",
            "BEGIN IMMEDIATE",
            "COMMIT",
            "ROLLBACK",
            "SAVEPOINT s1",
            "RELEASE s1",
            "PRAGMA writable_schema = ON",
            "PRAGMA journal_mode = WAL",
            "PRAGMA foreign_keys = OFF",
            "PRAGMA cache_size = -1",
            "PRAGMA main.writable_schema = ON",
            "PRAGMA schema_version = 99",
            "ATTACH DATABASE '/tmp/should-never-attach.db' AS evil",
            "DETACH DATABASE main",
            "VACUUM",
            "REINDEX",
            "/* leading comment */ BEGIN TRANSACTION",
            "-- line comment\nCOMMIT",
            "SELECT 1; DROP TABLE users;",
            "SELECT 1; INSERT INTO users (name) VALUES ('x');",
            "SELECT ';'; DELETE FROM posts;",
        ]
        for statement in writeStatements {
            await #expect(throws: SQLiteDatabaseError.writeNotAllowed) {
                _ = try await engine.runQuery(statement)
            }
        }

        let pragmaRead = try await engine.runQuery("PRAGMA table_info('users');", maxRows: 20)
        #expect(pragmaRead.rows.count == 7)
        let pragmaSchemaRead = try await engine.runQuery("PRAGMA main.integrity_check;", maxRows: 5)
        #expect(pragmaSchemaRead.rows.first?.first == .text("ok"))

        let after = try await engine.fetchPage(SQLitePageRequest(tableName: "users", limit: 1))
        #expect(after.totalRowCount == 230)

        // Multi-statement with semicolons inside string literals and comments.
        let multi = try await engine.runQuery("SELECT ';' AS semi; /* ; ; */ SELECT 42 AS answer;", maxRows: 10)
        #expect(multi.statementCount == 2)
        #expect(multi.columns == ["answer"])
        #expect(multi.rows == [[.integer(42)]])
        #expect(!multi.wasTruncated)

        let truncated = try await engine.runQuery("SELECT * FROM users", maxRows: 5)
        #expect(truncated.rows.count == 5)
        #expect(truncated.wasTruncated)

        let exact = try await engine.runQuery("SELECT * FROM users LIMIT 20", maxRows: 20)
        #expect(exact.rows.count == 20)
        #expect(!exact.wasTruncated)

        await #expect(throws: SQLiteDatabaseError.emptyQuery) {
            _ = try await engine.runQuery("  -- only a comment\n ; ; ")
        }
        await #expect(throws: SQLiteDatabaseError.emptyQuery) {
            _ = try await engine.runQuery("   ")
        }
    }

    @Test func rejectsMissingAndNonSQLiteFilesWithoutCreatingThem() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KitDB-Missing-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let missingURL = dir.appendingPathComponent("does-not-exist.sqlite")
        #expect(throws: SQLiteDatabaseError.fileNotFound(missingURL.path)) {
            _ = try SQLiteDatabaseEngine.open(atPath: missingURL.path)
        }
        #expect(!FileManager.default.fileExists(atPath: missingURL.path))

        let fakeURL = dir.appendingPathComponent("fake.sqlite")
        try Data("This is definitely not a SQLite database header at all........".utf8).write(to: fakeURL)
        #expect(!SQLiteDatabaseReader.isSQLiteDatabaseFile(at: fakeURL))
        #expect(throws: SQLiteDatabaseError.notSQLiteFile) {
            _ = try SQLiteDatabaseEngine.open(atPath: fakeURL.path)
        }
    }

    @Test func externalWritesAreVisibleThroughOpenReadOnlySession() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        let before = try await engine.fetchPage(SQLitePageRequest(tableName: "users", filterText: "external-added-row"))
        #expect(before.totalRowCount == 0)

        var externalDB: OpaquePointer?
        #expect(sqlite3_open(fileURL.path, &externalDB) == SQLITE_OK)
        if let externalDB {
            try executeRawSQL("INSERT INTO users (name, email) VALUES ('external-added-row', 'ext@example.com')", on: externalDB)
            sqlite3_close(externalDB)
        }

        let after = try await engine.fetchPage(SQLitePageRequest(tableName: "users", filterText: "external-added-row"))
        #expect(after.totalRowCount == 1)
    }

    @Test func queryExecutionBudgetInterruptsRunawayQueries() async throws {
        let (dir, fileURL) = try makeFixtureDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let engine = try SQLiteDatabaseEngine.open(atPath: fileURL.path)
        defer { Task { await engine.close() } }

        // Cartesian join of many CROSS JOINs with heavy recursive CTE is bounded by the progress handler.
        await #expect(throws: SQLiteDatabaseError.queryTooLargeOrInterrupted) {
            _ = try await engine.runQuery("""
            WITH RECURSIVE cnt(x) AS (
                SELECT 1
                UNION ALL
                SELECT x + 1 FROM cnt
            )
            SELECT count(*) FROM cnt;
            """, maxRows: 10)
        }

        // After an interrupted query, subsequent queries still work (progress handler removed).
        let ok = try await engine.runQuery("SELECT 1 AS ok")
        #expect(ok.rows.first?.first == .integer(1))
    }

    @Test func exporterEscapesCSVAndProducesValidJSONAndTSV() throws {
        let columns = ["id", "name", "note"]
        let row: [SQLiteValue] = [.integer(7), .text("hello, \"world\""), .null]
        let csv = DatabaseRowExporter.csvString(columns: columns, row: row)
        #expect(csv == "id,name,note\n7,\"hello, \"\"world\"\"\",")
        #expect(!csv.contains("hello, \"world\"") || csv.contains("\"\""))

        let tsv = DatabaseRowExporter.tsvString(row: [.text("a\tb\nc"), .null, .integer(3)])
        #expect(tsv == "a b c\tNULL\t3")

        let json = DatabaseRowExporter.jsonString(columns: ["a", "b"], row: [.integer(5), .text("中文")])
        let obj = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(obj["a"] as? Int == 5)
        #expect(obj["b"] as? String == "中文")

        #expect(SQLiteValue.blob(Data([0xDE, 0xAD, 0xBE, 0xEF])).hexString() == "deadbeef")
        #expect(SQLiteValue.text("line1\nline2").cellText == "line1 line2")
        #expect(SQLiteValue.text("hello").copyText == "hello")
        #expect(SQLiteValue.null.isNull)
    }

    @Test func localizationCatalogHasEnglishSimplifiedAndTraditionalChinese() throws {
        func stringsTable(_ lang: String) throws -> [String: String] {
            let lproj = try #require(Bundle.module.path(forResource: lang, ofType: "lproj"))
            let stringsFile = URL(fileURLWithPath: lproj).appendingPathComponent("Localizable.strings").path
            let dict = NSDictionary(contentsOfFile: stringsFile) as? [String: String]
            return try #require(dict, "missing or invalid Localizable.strings for \(lang) at \(stringsFile)")
        }

        let en = try stringsTable("en")
        let zhHans = try stringsTable("zh-Hans")
        let zhHant = try stringsTable("zh-Hant")
        #expect(en.count >= 60)
        #expect(zhHans.count == en.count)
        #expect(zhHant.count == en.count)
        for key in en.keys {
            #expect((zhHans[key] ?? "").isEmpty == false, "missing zh-Hans for \(key)")
            #expect((zhHant[key] ?? "").isEmpty == false, "missing zh-Hant for \(key)")
        }
        #expect(en["Tables"] == "Tables")
        #expect(zhHans["Tables"] == "表")
        #expect(zhHant["Tables"] == "資料表")

        // Preferred language on this host resolves deterministically to non-empty catalog text.
        let resolved = DatabaseViewerLocalization.string("Tables")
        #expect(!resolved.isEmpty)
        #expect(resolved != "Tables" || Locale.preferredLanguages.first?.hasPrefix("en") == true)
    }
}

private extension SQLiteTableSchema {
    var primaryKeyNamesForTesting: Set<String> {
        Set(columns.filter(\.isPrimaryKey).map(\.name))
    }
}
