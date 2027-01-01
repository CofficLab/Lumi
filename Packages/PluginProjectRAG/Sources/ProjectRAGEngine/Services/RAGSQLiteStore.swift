import CSQLite
import CryptoKit
import Foundation

/// vec0.dylib 随 SQLite 3.51.3 构建；CSQLite target 编译的也是 3.51.3，两者同源。
private let ragVec0MinimumSQLiteVersionNumber = 3_051_003

/// SQLite blob 绑定约定。
///
/// `Data.withUnsafeBytes` 只保证 buffer 指针在闭包内有效，而 `sqlite3_step`
/// 在闭包外执行。默认的 nil destructor 对应 `SQLITE_STATIC`，SQLite 不会复制
/// 数据并会在 step 时解引用已失效的指针；因此这里统一使用 `SQLITE_TRANSIENT`，
/// 让 SQLite 在 bind 返回前复制（回归 #1111）。
enum RAGSQLiteBlobBinding {
    /// Swift 未导入 `SQLITE_TRANSIENT` 宏，按 C 定义取 `(sqlite3_destructor_type)-1`。
    static let transientDestructor: sqlite3_destructor_type = unsafeBitCast(
        -1,
        to: sqlite3_destructor_type.self
    )

    /// 绑定后 SQLite 会立即复制，调用方无需让 buffer 存活到 step。
    @discardableResult
    static func bind(
        _ statement: OpaquePointer?,
        index: Int32,
        bytes: UnsafeRawBufferPointer
    ) -> Int32 {
        sqlite3_bind_blob(
            statement,
            index,
            bytes.baseAddress,
            Int32(bytes.count),
            transientDestructor
        )
    }

    @discardableResult
    static func bind(
        _ statement: OpaquePointer?,
        index: Int32,
        data: Data
    ) -> Int32 {
        data.withUnsafeBytes { buffer in
            bind(statement, index: index, bytes: buffer)
        }
    }
}

final class RAGSQLiteStore: @unchecked Sendable {
    private var db: OpaquePointer?
    private let dbURL: URL
    /// 全部入口共享的单一连接锁。
    ///
    /// 这个 store 只持有一个 SQLite connection，而索引既可以由 idle scheduler
    /// 触发，也可以由项目生命周期 Hook 触发。不同项目的 `replaceFileChunks`
    /// 若在同一连接上交错执行，后到的 `BEGIN TRANSACTION` 会直接失败
    /// （cannot start a transaction within a transaction），使该项目的索引
    /// 整轮失败。所有触碰 `db` 的入口都必须先拿这把锁，用跨项目互斥
    /// 换掉连接级事务冲突。
    private let lock = NSRecursiveLock()
    /// 事务嵌套深度：仅由持有 `lock` 的代码读写，保证组合批量方法复用已开启的事务。
    private var transactionDepth = 0
    private var cachedVectorInsertStmt: OpaquePointer?
    private var cachedUpsertFileStateStmt: OpaquePointer?
    private var sqliteVecPathLoaded: String?
    private static let vecTableName = "rag_vec_chunks"
    package(set) public var runtimeInfo: RAGRuntimeInfo = RAGRuntimeInfo(
        vectorBackend: .sqliteVec,
        sqliteVecPath: nil,
        note: "初始化中"
    )

    init(dbURL: URL) throws {
        self.dbURL = dbURL
        try open()
    }

    deinit {
        finalizeCachedStatements()
        if let db {
            sqlite3_close(db)
        }
    }

    func journalModeForTesting() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA journal_mode;", -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW, let text = sqlite3_column_text(statement, 0) else {
            return nil
        }
        return String(cString: text)
    }

    func totalChangesForTesting() -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return 0 }
        return Int(sqlite3_total_changes(db))
    }

    func migrate() throws {
        lock.lock()
        defer { lock.unlock() }
        try execute(RAGSQL.createFilesTable)
        try execute(RAGSQL.createChunksTable)
        try addChunkLineRangeColumnsIfNeeded()
        try execute(RAGSQL.createChunksProjectIndex)
        try execute(RAGSQL.createChunksFileIndex)
        try execute(RAGSQL.createIndexStateTable)
        try execute(RAGSQL.createMetaTable)
    }

    func configureVectorBackend(embeddingDimension: Int, embeddingModel: String? = nil) throws {
        lock.lock()
        defer { lock.unlock() }
        guard db != nil else { return }
        runtimeInfo = try detectRuntimeInfo(embeddingDimension: embeddingDimension, embeddingModel: embeddingModel)
    }

    func fetchIndexedFileStates(projectPath: String) throws -> [String: RAGIndexedFileState] {
        lock.lock()
        defer { lock.unlock() }
        let sql = RAGSQL.fetchFileStates
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare fetchIndexedFileStates failed")
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)

        var states: [String: RAGIndexedFileState] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let filePathPtr = sqlite3_column_text(statement, 0),
                let hashPtr = sqlite3_column_text(statement, 2)
            else { continue }
            let filePath = String(cString: filePathPtr)
            let mtime = sqlite3_column_double(statement, 1)
            let contentHash = String(cString: hashPtr)
            states[filePath] = RAGIndexedFileState(
                filePath: filePath,
                modifiedTime: mtime,
                contentHash: contentHash
            )
        }
        return states
    }

    func replaceFileChunks(
        projectPath: String,
        filePath: String,
        modifiedTime: Double,
        contentHash: String,
        chunks: [RAGChunk],
        embeddings: [[Float]],
        embeddingDimension: Int
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        guard chunks.count == embeddings.count else {
            throw RAGError.dbError("replaceFileChunks 参数异常：chunks/embeddings 数量不一致")
        }
        try runInTransaction {
            try deleteChunks(projectPath: projectPath, filePath: filePath)

            let insertSQL = RAGSQL.insertChunk
            var insertStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK else {
                throw dbError("prepare replaceFileChunks insert failed")
            }
            defer { sqlite3_finalize(insertStmt) }

            let createdAt = Date().timeIntervalSince1970
            for (chunk, embedding) in zip(chunks, embeddings) {
                guard embedding.count == embeddingDimension else {
                    throw RAGError.dbError("embedding 维度不匹配，期望 \(embeddingDimension)，实际 \(embedding.count)")
                }
                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)

                sqlite3_bind_text(insertStmt, 1, (projectPath as NSString).utf8String, -1, nil)
                sqlite3_bind_text(insertStmt, 2, (filePath as NSString).utf8String, -1, nil)
                sqlite3_bind_int64(insertStmt, 3, Int64(chunk.index))
                sqlite3_bind_text(insertStmt, 4, (chunk.content as NSString).utf8String, -1, nil)
                sqlite3_bind_text(insertStmt, 5, (contentHash as NSString).utf8String, -1, nil)
                sqlite3_bind_double(insertStmt, 6, modifiedTime)
                if let lineRange = chunk.lineRange {
                    sqlite3_bind_int64(insertStmt, 7, Int64(lineRange.startLine))
                    sqlite3_bind_int64(insertStmt, 8, Int64(lineRange.endLine))
                } else {
                    sqlite3_bind_null(insertStmt, 7)
                    sqlite3_bind_null(insertStmt, 8)
                }

                let embeddingData = embedding.toData()
                _ = RAGSQLiteBlobBinding.bind(insertStmt, index: 9, data: embeddingData)
                sqlite3_bind_int64(insertStmt, 10, Int64(embeddingDimension))
                sqlite3_bind_double(insertStmt, 11, createdAt)

                guard sqlite3_step(insertStmt) == SQLITE_DONE else {
                    throw dbError("insert rag_chunks failed")
                }

                if runtimeInfo.vectorBackend == .sqliteVec {
                    let chunkID = sqlite3_last_insert_rowid(db)
                    try upsertVectorIndex(rowID: chunkID, embedding: embedding)
                }
            }

            try upsertFileState(
                projectPath: projectPath,
                filePath: filePath,
                modifiedTime: modifiedTime,
                contentHash: contentHash
            )
        }
    }

    func deleteFileState(projectPath: String, filePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let sql = RAGSQL.deleteFileState
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare deleteFileState failed")
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        sqlite3_bind_text(statement, 2, (filePath as NSString).utf8String, -1, nil)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("deleteFileState failed")
        }
    }

    func upsertFileStateOnly(
        projectPath: String,
        filePath: String,
        modifiedTime: Double,
        contentHash: String
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        try upsertFileState(
            projectPath: projectPath,
            filePath: filePath,
            modifiedTime: modifiedTime,
            contentHash: contentHash
        )
    }

    func deleteChunks(projectPath: String, filePath: String) throws {
        lock.lock()
        defer { lock.unlock() }
        let chunkIDs = try fetchChunkIDs(projectPath: projectPath, filePath: filePath)
        let sql = RAGSQL.deleteChunksByFile
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare deleteChunks failed")
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        sqlite3_bind_text(statement, 2, (filePath as NSString).utf8String, -1, nil)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("deleteChunks failed")
        }

        if runtimeInfo.vectorBackend == .sqliteVec {
            try deleteVectorRows(rowIDs: chunkIDs)
        }
    }

    func upsertProjectIndexState(
        projectPath: String,
        fileCount: Int,
        chunkCount: Int,
        embeddingModel: String,
        embeddingDimension: Int
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        let sql = RAGSQL.upsertProjectIndexState
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare upsertProjectIndexState failed")
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        sqlite3_bind_double(statement, 2, Date().timeIntervalSince1970)
        sqlite3_bind_int64(statement, 3, Int64(fileCount))
        sqlite3_bind_int64(statement, 4, Int64(chunkCount))
        sqlite3_bind_text(statement, 5, (embeddingModel as NSString).utf8String, -1, nil)
        sqlite3_bind_int64(statement, 6, Int64(embeddingDimension))

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("upsertProjectIndexState failed")
        }
    }

    func loadChunks(projectPath: String?, limit: Int? = nil) throws -> [RAGStoredChunk] {
        lock.lock()
        defer { lock.unlock() }
        var sql = "SELECT id, content, file_path, start_line, end_line, embedding FROM rag_chunks"
        if projectPath != nil {
            sql += " WHERE project_path = ?"
        }
        sql += " ORDER BY id DESC"
        if let limit {
            sql += " LIMIT \(max(limit, 1))"
        }
        sql += ";"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare loadChunks failed")
        }
        defer { sqlite3_finalize(statement) }

        if let projectPath {
            sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        }

        var chunks: [RAGStoredChunk] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let contentPtr = sqlite3_column_text(statement, 1),
                let filePathPtr = sqlite3_column_text(statement, 2),
                let embeddingPtr = sqlite3_column_blob(statement, 5)
            else { continue }

            let id = sqlite3_column_int64(statement, 0)
            let content = String(cString: contentPtr)
            let filePath = String(cString: filePathPtr)
            let bytes = Int(sqlite3_column_bytes(statement, 5))
            let data = Data(bytes: embeddingPtr, count: bytes)
            let embedding = [Float](data: data)
            let lineRange = readLineRange(statement: statement, startColumn: 3, endColumn: 4)

            chunks.append(
                RAGStoredChunk(
                    id: id,
                    content: content,
                    filePath: filePath,
                    embedding: embedding,
                    lineRange: lineRange
                )
            )
        }

        return chunks
    }

    func loadCandidateChunks(
        projectPath: String?,
        queryTerms: [String],
        lexicalLimit: Int = 2500,
        fallbackLimit: Int = 6500
    ) throws -> [RAGStoredChunk] {
        lock.lock()
        defer { lock.unlock() }
        let terms = Array(Set(queryTerms.filter { !$0.isEmpty }))
        guard !terms.isEmpty else {
            return try loadChunks(projectPath: projectPath, limit: fallbackLimit)
        }

        var params: [String] = []
        var whereParts: [String] = []
        if let projectPath {
            whereParts.append("project_path = ?")
            params.append(projectPath)
        }

        var termConds: [String] = []
        for _ in terms {
            termConds.append("LOWER(content) LIKE ?")
            termConds.append("LOWER(file_path) LIKE ?")
        }
        whereParts.append("(" + termConds.joined(separator: " OR ") + ")")
        for term in terms {
            let pattern = "%\(term.lowercased())%"
            params.append(pattern)
            params.append(pattern)
        }

        let sql = """
        SELECT id, content, file_path, start_line, end_line, embedding
        FROM rag_chunks
        WHERE \(whereParts.joined(separator: " AND "))
        ORDER BY id DESC
        LIMIT \(max(lexicalLimit, 1));
        """
        let lexical = try queryChunks(sql: sql, params: params)
        if lexical.count >= lexicalLimit {
            return lexical
        }

        let remainingLimit = max(fallbackLimit - lexical.count, 0)
        guard remainingLimit > 0 else { return lexical }
        let fallback = try loadChunks(projectPath: projectPath, limit: remainingLimit)
        var merged: [RAGStoredChunk] = []
        // 按数据库 chunk id 去重。文件路径 + 内容前 80 字符不是唯一标识，
        // 相同前缀的不同 chunk 会互相覆盖，且在评分前就丢掉候选（回归 #1115）。
        var seen = Set<Int64>()
        merged.reserveCapacity(lexical.count + fallback.count)

        for item in lexical + fallback {
            if seen.insert(item.id).inserted {
                merged.append(item)
            }
        }
        return merged
    }

    func fetchProjectIndexState(projectPath: String) throws -> RAGProjectIndexState? {
        lock.lock()
        defer { lock.unlock() }
        let sql = RAGSQL.fetchProjectIndexState
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare fetchProjectIndexState failed")
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)

        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        guard
            let pathPtr = sqlite3_column_text(statement, 0),
            let modelPtr = sqlite3_column_text(statement, 4)
        else {
            return nil
        }

        return RAGProjectIndexState(
            projectPath: String(cString: pathPtr),
            lastIndexedAt: sqlite3_column_double(statement, 1),
            fileCount: Int(sqlite3_column_int64(statement, 2)),
            chunkCount: Int(sqlite3_column_int64(statement, 3)),
            embeddingModel: String(cString: modelPtr),
            embeddingDimension: Int(sqlite3_column_int64(statement, 5))
        )
    }

    func countProjectFiles(projectPath: String) throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        return try querySingleInt(
            sql: RAGSQL.countProjectFiles,
            param: projectPath
        )
    }

    func countProjectChunks(projectPath: String) throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        return try querySingleInt(
            sql: RAGSQL.countProjectChunks,
            param: projectPath
        )
    }

    func searchNearestVectors(queryEmbedding: [Float], limit: Int) throws -> [RAGVectorMatch]? {
        lock.lock()
        defer { lock.unlock() }
        guard runtimeInfo.vectorBackend == .sqliteVec else { return nil }
        guard !queryEmbedding.isEmpty else { return [] }

        let sql = """
        SELECT rowid, distance
        FROM \(Self.vecTableName)
        WHERE embedding MATCH ? AND k = ?;
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare sqlite-vec ANN query failed")
        }
        defer { sqlite3_finalize(statement) }

        let queryData = queryEmbedding.toData()
        _ = RAGSQLiteBlobBinding.bind(statement, index: 1, data: queryData)
        sqlite3_bind_int64(statement, 2, Int64(max(limit, 1)))

        var rows: [RAGVectorMatch] = []
        while true {
            let step = sqlite3_step(statement)
            if step == SQLITE_ROW {
                rows.append(
                    RAGVectorMatch(
                        chunkId: sqlite3_column_int64(statement, 0),
                        distance: Float(sqlite3_column_double(statement, 1))
                    )
                )
                continue
            }
            if step == SQLITE_DONE { break }

            throw dbError("sqlite-vec ANN query failed with SQLite status \(step)")
        }
        return rows
    }

    func loadChunksByIDs(_ chunkIDs: [Int64], projectPath: String?) throws -> [RAGStoredChunk] {
        lock.lock()
        defer { lock.unlock() }
        guard !chunkIDs.isEmpty else { return [] }
        let placeholders = Array(repeating: "?", count: chunkIDs.count).joined(separator: ", ")
        var sql = """
        SELECT id, content, file_path, start_line, end_line, embedding
        FROM rag_chunks
        WHERE id IN (\(placeholders))
        """
        if projectPath != nil {
            sql += " AND project_path = ?"
        }
        sql += ";"

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare loadChunksByIDs failed")
        }
        defer { sqlite3_finalize(statement) }

        var bindIndex: Int32 = 1
        for id in chunkIDs {
            sqlite3_bind_int64(statement, bindIndex, id)
            bindIndex += 1
        }
        if let projectPath {
            sqlite3_bind_text(statement, bindIndex, (projectPath as NSString).utf8String, -1, nil)
        }

        var byID: [Int64: RAGStoredChunk] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let contentPtr = sqlite3_column_text(statement, 1),
                let filePathPtr = sqlite3_column_text(statement, 2),
                let embeddingPtr = sqlite3_column_blob(statement, 5)
            else { continue }

            let id = sqlite3_column_int64(statement, 0)
            let content = String(cString: contentPtr)
            let filePath = String(cString: filePathPtr)
            let bytes = Int(sqlite3_column_bytes(statement, 5))
            let data = Data(bytes: embeddingPtr, count: bytes)
            let embedding = [Float](data: data)
            let lineRange = readLineRange(statement: statement, startColumn: 3, endColumn: 4)
            byID[id] = RAGStoredChunk(
                id: id,
                content: content,
                filePath: filePath,
                embedding: embedding,
                lineRange: lineRange
            )
        }

        return chunkIDs.compactMap { byID[$0] }
    }

    static func contentHash(_ content: String) -> String {
        let digest = SHA256.hash(data: Data(content.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Private

    private func open() throws {
        try FileManager.default.createDirectory(
            at: dbURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var pointer: OpaquePointer?
        if sqlite3_open(dbURL.path, &pointer) != SQLITE_OK {
            let message = pointer.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(pointer)
            throw RAGError.dbError(message)
        }
        // 默认 DELETE + FULL 每次 autocommit 都建回滚日志、双写并 fsync 主库。
        // WAL + NORMAL 让提交只追加 WAL，消除后台索引/向量回灌的 pwrite/fsync 风暴。
        sqlite3_exec(
            pointer,
            "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA temp_store=MEMORY; PRAGMA cache_size=-8192;",
            nil,
            nil,
            nil
        )
        sqlite3_busy_timeout(pointer, 5_000)
        db = pointer
    }

    /// 可重入事务：外层负责 BEGIN/COMMIT，内层调用共享同一事务与连接锁。
    private func runInTransaction(_ body: () throws -> Void) throws {
        lock.lock()
        defer { lock.unlock() }
        let isOutermost = transactionDepth == 0
        if isOutermost {
            try execute("BEGIN IMMEDIATE TRANSACTION;")
        }
        transactionDepth += 1
        do {
            try body()
            transactionDepth -= 1
            if isOutermost {
                try execute("COMMIT;")
            }
        } catch {
            transactionDepth -= 1
            if isOutermost {
                transactionDepth = 0
                try? execute("ROLLBACK;")
            }
            throw error
        }
    }

    private func finalizeCachedStatements() {
        if let cachedVectorInsertStmt {
            sqlite3_finalize(cachedVectorInsertStmt)
            self.cachedVectorInsertStmt = nil
        }
        if let cachedUpsertFileStateStmt {
            sqlite3_finalize(cachedUpsertFileStateStmt)
            self.cachedUpsertFileStateStmt = nil
        }
    }

    private func addChunkLineRangeColumnsIfNeeded() throws {
        let sql = "PRAGMA table_info(rag_chunks);"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare rag_chunks schema inspection failed")
        }
        defer { sqlite3_finalize(statement) }

        var columns = Set<String>()
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(statement, 1) else { continue }
            columns.insert(String(cString: namePtr))
        }

        if !columns.contains("start_line") {
            try execute("ALTER TABLE rag_chunks ADD COLUMN start_line INTEGER;")
        }
        if !columns.contains("end_line") {
            try execute("ALTER TABLE rag_chunks ADD COLUMN end_line INTEGER;")
        }
    }

    private func readLineRange(
        statement: OpaquePointer?,
        startColumn: Int32,
        endColumn: Int32
    ) -> RAGLineRange? {
        guard sqlite3_column_type(statement, startColumn) != SQLITE_NULL,
              sqlite3_column_type(statement, endColumn) != SQLITE_NULL else {
            return nil
        }
        return RAGLineRange(
            startLine: Int(sqlite3_column_int64(statement, startColumn)),
            endLine: Int(sqlite3_column_int64(statement, endColumn))
        )
    }

    private func execute(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<Int8>?
        if sqlite3_exec(db, sql, nil, nil, &errorMessage) != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "execute failed"
            sqlite3_free(errorMessage)
            throw RAGError.dbError(message)
        }
    }

    private func upsertFileState(
        projectPath: String,
        filePath: String,
        modifiedTime: Double,
        contentHash: String
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        if cachedUpsertFileStateStmt == nil {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, RAGSQL.upsertFileState, -1, &statement, nil) == SQLITE_OK else {
                throw dbError("prepare upsertFileState failed")
            }
            cachedUpsertFileStateStmt = statement
        }
        guard let statement = cachedUpsertFileStateStmt else {
            throw dbError("upsertFileState statement unavailable")
        }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }

        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        sqlite3_bind_text(statement, 2, (filePath as NSString).utf8String, -1, nil)
        sqlite3_bind_double(statement, 3, modifiedTime)
        sqlite3_bind_text(statement, 4, (contentHash as NSString).utf8String, -1, nil)
        sqlite3_bind_double(statement, 5, Date().timeIntervalSince1970)

        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("upsertFileState failed")
        }
    }

    func removeFileIndexesBatch(projectPath: String, filePaths: [String]) throws {
        guard !filePaths.isEmpty else { return }
        let batchSize = 200
        for start in stride(from: 0, to: filePaths.count, by: batchSize) {
            let end = min(start + batchSize, filePaths.count)
            try runInTransaction {
                for filePath in filePaths[start..<end] {
                    try deleteChunks(projectPath: projectPath, filePath: filePath)
                    try deleteFileState(projectPath: projectPath, filePath: filePath)
                }
            }
        }
    }

    func upsertFileStatesBatch(
        projectPath: String,
        updates: [(filePath: String, modifiedTime: Double, contentHash: String)]
    ) throws {
        guard !updates.isEmpty else { return }
        let batchSize = 200
        for start in stride(from: 0, to: updates.count, by: batchSize) {
            let end = min(start + batchSize, updates.count)
            try runInTransaction {
                for update in updates[start..<end] {
                    try upsertFileState(
                        projectPath: projectPath,
                        filePath: update.filePath,
                        modifiedTime: update.modifiedTime,
                        contentHash: update.contentHash
                    )
                }
            }
        }
    }

    private func querySingleInt(sql: String, param: String) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare querySingleInt failed")
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, (param as NSString).utf8String, -1, nil)

        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func dbError(_ message: String) -> RAGError {
        let sqliteMessage = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
        return .dbError("\(message): \(sqliteMessage)")
    }

    private func queryChunks(sql: String, params: [String]) throws -> [RAGStoredChunk] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare queryChunks failed")
        }
        defer { sqlite3_finalize(statement) }

        for (idx, param) in params.enumerated() {
            sqlite3_bind_text(statement, Int32(idx + 1), (param as NSString).utf8String, -1, nil)
        }

        var rows: [RAGStoredChunk] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard
                let contentPtr = sqlite3_column_text(statement, 1),
                let filePathPtr = sqlite3_column_text(statement, 2),
                let embeddingPtr = sqlite3_column_blob(statement, 5)
            else { continue }

            let id = sqlite3_column_int64(statement, 0)
            let content = String(cString: contentPtr)
            let filePath = String(cString: filePathPtr)
            let bytes = Int(sqlite3_column_bytes(statement, 5))
            let data = Data(bytes: embeddingPtr, count: bytes)
            let embedding = [Float](data: data)
            let lineRange = readLineRange(statement: statement, startColumn: 3, endColumn: 4)
            rows.append(
                RAGStoredChunk(
                    id: id,
                    content: content,
                    filePath: filePath,
                    embedding: embedding,
                    lineRange: lineRange
                )
            )
        }
        return rows
    }

    private func detectRuntimeInfo(embeddingDimension: Int, embeddingModel: String?) throws -> RAGRuntimeInfo {
        guard db != nil else {
            throw RAGError.dbError("RAG 数据库未就绪，无法启用 sqlite-vec")
        }

        let existingCandidates = bundledSQLiteVecCandidates()
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard !existingCandidates.isEmpty else {
            throw RAGError.dbError("未找到 vec0.dylib；RAG 必须使用 sqlite-vec，扩展应随应用打包")
        }

        let runtimeVersion = sqlite3_libversion_number()
        guard runtimeVersion >= ragVec0MinimumSQLiteVersionNumber else {
            let versionStr = String(cString: sqlite3_libversion())
            throw RAGError.dbError("SQLite \(versionStr) 低于 vec0 所需 3.51.3；RAG 不支持 Swift 向量检索回退")
        }

        var failures: [String] = []
        for path in existingCandidates {
            do {
                try loadSQLiteExtension(at: path)
                try prepareVectorTable(dimension: embeddingDimension, model: embeddingModel)
                sqliteVecPathLoaded = path
                return RAGRuntimeInfo(
                    vectorBackend: .sqliteVec,
                    sqliteVecPath: path,
                    note: "sqlite-vec 已加载，ANN 检索已启用"
                )
            } catch {
                failures.append("\(path): \(error.localizedDescription)")
            }
        }

        throw RAGError.dbError("sqlite-vec 加载失败；RAG 不支持 Swift 向量检索回退: \(failures.joined(separator: " | "))")
    }

    private func bundledSQLiteVecCandidates() -> [String] {
        var candidates: [String] = []
        let libraryNames = ["vec0.dylib"]

        #if SWIFT_PACKAGE
        if let packageResource = Bundle.module.url(forResource: "vec0", withExtension: "dylib") {
            candidates.append(packageResource.path)
        }
        #endif

        // 优先：App Frameworks 目录。Hardened Runtime 下动态库应作为代码签名后放在这里。
        let main = Bundle.main
        if let frameworksPath = main.privateFrameworksPath {
            for name in libraryNames {
                candidates.append((frameworksPath as NSString).appendingPathComponent(name))
            }
        }

        // 兜底：App bundle 内的其它可能路径。
        if let builtInPlugInsPath = main.builtInPlugInsPath {
            for name in libraryNames {
                candidates.append((builtInPlugInsPath as NSString).appendingPathComponent(name))
            }
        }

        let resourcePath = main.resourcePath ?? main.bundlePath
        for name in libraryNames {
            candidates.append((resourcePath as NSString).appendingPathComponent(name))
        }

        // 开发阶段兜底：数据库目录同级（便于本地调试），正式分发不依赖该路径
        let dbDir = dbURL.deletingLastPathComponent().path
        for name in libraryNames {
            candidates.append((dbDir as NSString).appendingPathComponent(name))
        }

        var unique: [String] = []
        var seen = Set<String>()
        for path in candidates where seen.insert(path).inserted {
            unique.append(path)
        }
        return unique
    }

    private func fetchChunkIDs(projectPath: String, filePath: String) throws -> [Int64] {
        let sql = RAGSQL.fetchChunkIDsByFile
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare fetchChunkIDs failed")
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_text(statement, 1, (projectPath as NSString).utf8String, -1, nil)
        sqlite3_bind_text(statement, 2, (filePath as NSString).utf8String, -1, nil)

        var ids: [Int64] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            ids.append(sqlite3_column_int64(statement, 0))
        }
        return ids
    }

    private func deleteVectorRows(rowIDs: [Int64]) throws {
        guard !rowIDs.isEmpty, runtimeInfo.vectorBackend == .sqliteVec else { return }
        // vec0 的 `WHERE rowid IN (...)` 会走 vec0Filter_fullscan；逐个点删 rowid 走主键查找。
        let sql = "DELETE FROM \(Self.vecTableName) WHERE rowid = ?;"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare deleteVectorRows failed")
        }
        defer { sqlite3_finalize(statement) }

        for id in rowIDs {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
            sqlite3_bind_int64(statement, 1, id)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw dbError("deleteVectorRows failed")
            }
        }
    }

    private func upsertVectorIndex(rowID: Int64, embedding: [Float]) throws {
        guard runtimeInfo.vectorBackend == .sqliteVec else { return }
        lock.lock()
        defer { lock.unlock() }
        if cachedVectorInsertStmt == nil {
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, RAGSQL.upsertVectorIndex, -1, &statement, nil) == SQLITE_OK else {
                throw dbError("prepare upsertVectorIndex failed")
            }
            cachedVectorInsertStmt = statement
        }
        guard let statement = cachedVectorInsertStmt else {
            throw dbError("upsertVectorIndex statement unavailable")
        }
        defer {
            sqlite3_reset(statement)
            sqlite3_clear_bindings(statement)
        }

        sqlite3_bind_int64(statement, 1, rowID)
        let data = embedding.toData()
        _ = RAGSQLiteBlobBinding.bind(statement, index: 2, data: data)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("upsertVectorIndex failed")
        }
    }

    /// Task 3.1：vec0 表跨启动持久化。维度/模型一致且行数完整 → 不 DROP、不回灌；
    /// 表缺失、维度/模型变化、或 vec 与 chunks 行数不一致（上次崩溃在半途）→ 重建回灌。
    private func prepareVectorTable(dimension: Int, model: String?) throws {
        let storedDimension = metaValue(key: "vector_dimension").flatMap(Int.init)
        let storedModel = metaValue(key: "embedding_model")
        let modelMatches = model == nil || storedModel == model

        if vectorTableExists(), storedDimension == dimension, modelMatches {
            let vectorCount = try countRows(in: Self.vecTableName)
            let chunkCount = try countRows(in: "rag_chunks")
            if vectorCount == chunkCount {
                return
            }
        }

        try runInTransaction {
            finalizeCachedStatements()
            try execute(RAGSQL.dropVectorTable)
            try execute(RAGSQL.createVectorTable(dimension: dimension))
            try rebuildVectorTableFromChunks(dimension: dimension)
            try setMetaValue(key: "vector_dimension", value: String(dimension))
            if let model {
                try setMetaValue(key: "embedding_model", value: model)
            }
        }
    }

    private func vectorTableExists() -> Bool {
        let sql = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = '\(Self.vecTableName)';"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func countRows(in table: String) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM \(table);", -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare countRows(\(table)) failed")
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw dbError("countRows(\(table)) failed")
        }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func metaValue(key: String) -> String? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, RAGSQL.fetchMeta, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, (key as NSString).utf8String, -1, nil)
        guard sqlite3_step(statement) == SQLITE_ROW, let pointer = sqlite3_column_text(statement, 0) else {
            return nil
        }
        return String(cString: pointer)
    }

    private func setMetaValue(key: String, value: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, RAGSQL.upsertMeta, -1, &statement, nil) == SQLITE_OK else {
            throw dbError("prepare setMetaValue failed")
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, (key as NSString).utf8String, -1, nil)
        sqlite3_bind_text(statement, 2, (value as NSString).utf8String, -1, nil)
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw dbError("setMetaValue failed")
        }
    }

    /// 重建回灌时跳过与目标维度不兼容的历史向量（issue #602）：换模型后
    /// `rag_chunks` 里仍是旧维度的 embedding，逐条塞进 `float[N]` 新表会让
    /// 整个初始化反复失败，模型迁移逻辑永远没有机会执行。被跳过的行保留
    /// 在 `rag_chunks` 里，对应项目会经 modelMismatch 全量重建回灌新向量。
    private func rebuildVectorTableFromChunks(dimension: Int) throws {
        let sql = RAGSQL.rebuildVectorFromChunks
        var queryStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &queryStmt, nil) == SQLITE_OK else {
            throw dbError("prepare rebuildVectorTableFromChunks failed")
        }
        defer { sqlite3_finalize(queryStmt) }

        let insertSQL = RAGSQL.upsertVectorIndex
        var insertStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &insertStmt, nil) == SQLITE_OK else {
            throw dbError("prepare rebuildVectorTableFromChunks insert failed")
        }
        defer { sqlite3_finalize(insertStmt) }

        let expectedBytes = dimension * MemoryLayout<Float>.size
        while sqlite3_step(queryStmt) == SQLITE_ROW {
            let rowID = sqlite3_column_int64(queryStmt, 0)
            guard let blob = sqlite3_column_blob(queryStmt, 1) else { continue }
            let bytes = Int(sqlite3_column_bytes(queryStmt, 1))
            guard bytes == expectedBytes else { continue }

            sqlite3_reset(insertStmt)
            sqlite3_clear_bindings(insertStmt)
            sqlite3_bind_int64(insertStmt, 1, rowID)
            sqlite3_bind_blob(insertStmt, 2, blob, Int32(bytes), nil)
            guard sqlite3_step(insertStmt) == SQLITE_DONE else {
                throw dbError("rebuildVectorTableFromChunks upsert failed")
            }
        }
    }

    /// 当前 sqlite-vec 向量表的行数（诊断与测试观察用）。
    func vectorIndexRowCount() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard runtimeInfo.vectorBackend == .sqliteVec else { return 0 }
        return try countRows(in: Self.vecTableName)
    }

    private func loadSQLiteExtension(at path: String) throws {
        guard let db else { throw RAGError.dbError("数据库未打开") }

        let enableCode = sqlite3_enable_load_extension(db, 1)
        guard enableCode == SQLITE_OK else {
            throw dbError("启用 SQLite 扩展加载失败")
        }

        // SQLite 会自动为扩展路径补全平台后缀（macOS 上追加 .dylib），
        // 因此传入的路径不应包含 .dylib，否则会变成 vec0.dylib.dylib。
        let extPath: String
        if path.hasSuffix(".dylib") {
            extPath = String(path.dropLast(".dylib".count))
        } else {
            extPath = path
        }

        var errorPointer: UnsafeMutablePointer<CChar>?
        let loadCode = extPath.withCString { cPath in
            sqlite3_load_extension(db, cPath, nil, &errorPointer)
        }
        sqlite3_enable_load_extension(db, 0)

        guard loadCode == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? "未知错误"
            if let errorPointer {
                sqlite3_free(errorPointer)
            }
            throw RAGError.dbError("加载 sqlite-vec 失败: \(message)")
        }
    }
}
