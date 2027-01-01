import Foundation
import Testing
@testable import ProjectRAGEngine

/// 增量索引写放大治理回归：未变化文件零 SQLite 写、mtime touch 攒批刷新、删除走批量事务入口。
@Suite("RAG 增量索引写合并", .serialized)
struct RAGWriteCoalescingTests {

    @Test("内容哈希与 mtime 都未变化的文件不产生任何文件状态写入", .timeLimit(.minutes(1)))
    func unchangedFilesPerformZeroStateWrites() async throws {
        let fixture = try makeProjectFixture(fileNames: ["A.swift", "B.swift", "C.swift"])
        defer { fixture.cleanup() }
        let store = CountingRAGStore()
        let embedding = RAGEmbeddingFactory.makeProvider()
        let indexer = RAGIndexer(store: store, embeddingProvider: embedding)

        let first = try await indexer.indexProjectIncrementally(at: fixture.projectPath)
        #expect(first.indexedFiles == 3)
        #expect(store.replaceFileChunksCalls == 3)

        store.resetCounters()
        let second = try await indexer.indexProjectIncrementally(at: fixture.projectPath)
        #expect(second.indexedFiles == 0)
        #expect(second.skippedFiles == 3)
        #expect(store.replaceFileChunksCalls == 0)
        #expect(store.singleUpsertCalls == 0)
        #expect(store.batchUpsertCalls == 0)
        #expect(store.removeBatchCalls == 0)
    }

    @Test("仅 mtime 变化时哈希不变且只触发一次批量刷新", .timeLimit(.minutes(1)))
    func touchedMTimeUsesSingleBatchFlush() async throws {
        let fixture = try makeProjectFixture(fileNames: ["A.swift", "B.swift", "C.swift"])
        defer { fixture.cleanup() }
        let store = CountingRAGStore()
        let embedding = RAGEmbeddingFactory.makeProvider()
        let indexer = RAGIndexer(store: store, embeddingProvider: embedding)
        _ = try await indexer.indexProjectIncrementally(at: fixture.projectPath)
        store.resetCounters()

        let touchedMTime = Date().addingTimeInterval(180)
        for name in ["A.swift", "B.swift"] {
            try FileManager.default.setAttributes(
                [.modificationDate: touchedMTime],
                ofItemAtPath: fixture.project.appendingPathComponent(name).path
            )
        }

        let stats = try await indexer.indexProjectIncrementally(at: fixture.projectPath)
        #expect(stats.indexedFiles == 0)
        #expect(store.batchUpsertCalls == 1)
        #expect(store.batchUpsertedItems == 2)
        #expect(store.singleUpsertCalls == 0)
        #expect(store.replaceFileChunksCalls == 0)
        let states = try store.fetchIndexedFileStates(projectPath: fixture.projectPath)
        for state in states.values where state.filePath.hasSuffix("A.swift") || state.filePath.hasSuffix("B.swift") {
            #expect(abs(state.modifiedTime - touchedMTime.timeIntervalSince1970) < 0.01)
        }
    }

    @Test("删除文件走 removeFileIndexesBatch 协议入口一次提交而非逐条删除", .timeLimit(.minutes(1)))
    func removedFilesUseBatchDeletionRequirement() async throws {
        let fixture = try makeProjectFixture(fileNames: ["A.swift", "B.swift", "C.swift"])
        defer { fixture.cleanup() }
        let store = CountingRAGStore()
        let embedding = RAGEmbeddingFactory.makeProvider()
        let indexer = RAGIndexer(store: store, embeddingProvider: embedding)
        _ = try await indexer.indexProjectIncrementally(at: fixture.projectPath)
        store.resetCounters()

        try FileManager.default.removeItem(at: fixture.project.appendingPathComponent("A.swift"))
        try FileManager.default.removeItem(at: fixture.project.appendingPathComponent("B.swift"))
        _ = try await indexer.indexProjectIncrementally(at: fixture.projectPath)

        #expect(store.removeBatchCalls == 1)
        #expect(store.singleDeleteStateCalls == 0)
        #expect(Set(store.removedPathsInLastBatch.map { URL(fileURLWithPath: $0).lastPathComponent }) == ["A.swift", "B.swift"])
        #expect(store.states.count == 1)
    }

    @Test("SQLite 存储启用 WAL、相同状态幂等 upsert 零脏页写入且批量分块生效")
    func sqliteStoreWALAndConditionalUpsertAvoidDirtyRewrites() throws {
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("rag-write-coalesce-db-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dbDir) }
        let store = try RAGSQLiteStore(dbURL: dbDir.appendingPathComponent("rag.sqlite"))
        try store.migrate()
        store.runtimeInfo = RAGRuntimeInfo(vectorBackend: .swiftCosine)

        #expect(store.journalModeForTesting()?.lowercased() == "wal")

        try store.upsertFileStateOnly(projectPath: "p", filePath: "seed", modifiedTime: 10, contentHash: "h1")
        let baselineChanges = store.totalChangesForTesting()
        try store.upsertFileStateOnly(projectPath: "p", filePath: "seed", modifiedTime: 10, contentHash: "h1")
        #expect(store.totalChangesForTesting() == baselineChanges, "mtime 与哈希相同的 upsert 不应产生 SQLite 行变更")
        try store.upsertFileStateOnly(projectPath: "p", filePath: "seed", modifiedTime: 11, contentHash: "h1")
        #expect(store.totalChangesForTesting() == baselineChanges + 1)

        for file in ["F1.swift", "F2.swift"] {
            try store.replaceFileChunks(
                projectPath: "p",
                filePath: file,
                modifiedTime: 10,
                contentHash: "hash-\(file)",
                chunks: [RAGChunk(index: 0, content: "let x = 1")],
                embeddings: [[0.1, 0.2]],
                embeddingDimension: 2
            )
        }
        let chunksBefore = try store.countProjectChunks(projectPath: "p")
        try store.removeFileIndexesBatch(projectPath: "p", filePaths: ["F1.swift", "nonexistent.swift"])
        #expect(try store.countProjectFiles(projectPath: "p") == 2) // seed + F2.swift（不存在路径幂等跳过）
        #expect(try store.countProjectChunks(projectPath: "p") == chunksBefore - 1)
        #expect(try store.loadChunks(projectPath: "p").allSatisfy { $0.filePath != "F1.swift" })

        // 250 条跨 200 条分块边界：全部落库且哈希与 mtime 一致。
        let updates = (0..<250).map { (filePath: "batch-\($0).swift", modifiedTime: Double($0), contentHash: "bh-\($0)") }
        try store.upsertFileStatesBatch(projectPath: "p", updates: updates)
        let fetched = try store.fetchIndexedFileStates(projectPath: "p")
        #expect(updates.allSatisfy { fetched[$0.filePath]?.contentHash == $0.contentHash && fetched[$0.filePath]?.modifiedTime == $0.modifiedTime })
    }

    private func makeProjectFixture(fileNames: [String]) throws -> (project: URL, projectPath: String, cleanup: () -> Void) {
        let project = FileManager.default.temporaryDirectory
            .appendingPathComponent("rag-coalesce-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        for name in fileNames {
            let body = "func \(name.replacingOccurrences(of: ".", with: "_"))Feature() { let value = 42 }\n"
            try body.write(to: project.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let normalized = RAGPathUtils.normalizeProjectPath(project.path)
        return (project, normalized, { try? FileManager.default.removeItem(at: project) })
    }
}

private final class CountingRAGStore: RAGStore, @unchecked Sendable {
    var states: [String: RAGIndexedFileState] = [:]
    private var stateOwner: [String: String] = [:]
    var chunkCounts: [String: Int] = [:]
    var replaceFileChunksCalls = 0
    var singleUpsertCalls = 0
    var batchUpsertCalls = 0
    var batchUpsertedItems = 0
    var removeBatchCalls = 0
    var removedPathsInLastBatch: [String] = []
    var singleDeleteStateCalls = 0

    func resetCounters() {
        replaceFileChunksCalls = 0
        singleUpsertCalls = 0
        batchUpsertCalls = 0
        batchUpsertedItems = 0
        removeBatchCalls = 0
        removedPathsInLastBatch = []
        singleDeleteStateCalls = 0
    }

    func fetchIndexedFileStates(projectPath: String) throws -> [String: RAGIndexedFileState] {
        states.filter { stateOwner[$0.key] == projectPath }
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
        replaceFileChunksCalls += 1
        states[filePath] = RAGIndexedFileState(filePath: filePath, modifiedTime: modifiedTime, contentHash: contentHash)
        stateOwner[filePath] = projectPath
        chunkCounts[filePath] = chunks.count
    }

    func deleteChunks(projectPath: String, filePath: String) throws {
        chunkCounts[filePath] = 0
    }

    func deleteFileState(projectPath: String, filePath: String) throws {
        singleDeleteStateCalls += 1
        states.removeValue(forKey: filePath)
        stateOwner.removeValue(forKey: filePath)
    }

    func upsertFileStateOnly(projectPath: String, filePath: String, modifiedTime: Double, contentHash: String) throws {
        singleUpsertCalls += 1
        states[filePath] = RAGIndexedFileState(filePath: filePath, modifiedTime: modifiedTime, contentHash: contentHash)
        stateOwner[filePath] = projectPath
    }

    func removeFileIndexesBatch(projectPath: String, filePaths: [String]) throws {
        removeBatchCalls += 1
        removedPathsInLastBatch = filePaths
        for filePath in filePaths {
            states.removeValue(forKey: filePath)
            stateOwner.removeValue(forKey: filePath)
            chunkCounts[filePath] = 0
        }
    }

    func upsertFileStatesBatch(
        projectPath: String,
        updates: [(filePath: String, modifiedTime: Double, contentHash: String)]
    ) throws {
        batchUpsertCalls += 1
        batchUpsertedItems += updates.count
        for update in updates {
            states[update.filePath] = RAGIndexedFileState(
                filePath: update.filePath,
                modifiedTime: update.modifiedTime,
                contentHash: update.contentHash
            )
            stateOwner[update.filePath] = projectPath
        }
    }

    func upsertProjectIndexState(projectPath: String, fileCount: Int, chunkCount: Int, embeddingModel: String, embeddingDimension: Int) throws {}
    func loadChunks(projectPath: String?, limit: Int?) throws -> [RAGStoredChunk] { [] }
    func loadCandidateChunks(projectPath: String?, queryTerms: [String], lexicalLimit: Int, fallbackLimit: Int) throws -> [RAGStoredChunk] { [] }
    func loadChunksByIDs(_ chunkIDs: [Int64], projectPath: String?) throws -> [RAGStoredChunk] { [] }
    func fetchProjectIndexState(projectPath: String) throws -> RAGProjectIndexState? { nil }
    func countProjectFiles(projectPath: String) throws -> Int { states.count }
    func countProjectChunks(projectPath: String) throws -> Int { chunkCounts.values.reduce(0, +) }
    func searchNearestVectors(queryEmbedding: [Float], limit: Int) throws -> [RAGVectorMatch]? { nil }
}
