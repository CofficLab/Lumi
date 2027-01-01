import Foundation
import os
import ProviderMessage
import LumiLoggingKit
import SQLite3
import SwiftData

/// `sqlite3_bind_text` 的析构回调：告诉 SQLite「绑定后请自行拷贝一份」。
///
/// Swift 的 SQLite3 模块没有导出 `SQLITE_TRANSIENT` 宏，这里按其定义
/// （即 `(void*)-1`）构造等价值。
private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Message storage service using SwiftData
///
/// Manages message persistence with SQLite database in plugin directory.
/// Thread-safe via an internal `NSLock`: each method creates its own
/// `ModelContext(container)` and serializes the context's create/read/update
/// through the lock to avoid concurrent `save` conflicts.
/// 复刻自旧版 `MessageManagerPlugin/Sources/Service/MessageStore.swift`，
/// 模型从 `LumiChatMessage` 换成新版 `ProviderMessage.Message`。
public final class MessageStore: SuperLog, @unchecked Sendable {
    public nonisolated static let emoji = "💬"
    public nonisolated static let verbose = false
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "message.store")

    // MARK: - Properties

    private let container: ModelContainer
    /// 消息库文件路径——日统计聚合的原生 SQL 快路径直接读它。
    private let databaseURL: URL
    /// internal 而非 private：测试需要占住存储锁，验证工具结果写回不再让
    /// MainActor 同步等待 SwiftData（issue #1229）。
    let lock = NSLock()

    // MARK: - Initialization

    public init(databaseRootURL: URL) throws {
        // `databaseRootURL` 已是插件专属数据目录，数据库文件固定为 messages.sqlite。
        let databaseURL = databaseRootURL.appendingPathComponent("messages.sqlite")
        self.databaseURL = databaseURL
        self.container = try Self.makeContainer(
            databaseRootURL: databaseRootURL,
            databaseURL: databaseURL
        )
    }

    /// Runs `body` while holding the store lock, making each operation atomic
    /// with respect to other callers.
    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    static func makeContainer(databaseRootURL: URL, databaseURL: URL) throws -> ModelContainer {
        let schema = Schema([MessageModel.self])
        // `databaseRootURL` 已是插件专属数据目录（由调用方通过
        // `StorageProviding.pluginDataDirectory(for:)` 传入），直接作为数据库目录，
        // 不再追加插件名子目录（对齐 ConversationStore 的写法）。
        let dbDir = databaseRootURL
        let dbURL = databaseURL
        let fileManager = FileManager.default

        do {
            quarantineFileIfItBlocksDirectory(at: dbDir)
            try fileManager.createDirectory(at: dbDir, withIntermediateDirectories: true)
        } catch {
            throw MessageStoreError.initializationFailed("消息数据库目录: \(error.localizedDescription)")
        }

        let config = ModelConfiguration(
            schema: schema,
            url: dbURL,
            allowsSave: true,
            cloudKitDatabase: .none
        )

        do {
            let container = try ModelContainer(for: schema, configurations: [config])
            Self.ensureConversationLookupIndex(at: dbURL)
            return container
        } catch {
            if Self.verbose {
                Self.logger.error("\(Self.t)打开消息数据库失败，准备重建：\(error.localizedDescription)")
            }
            quarantinePersistentStore(at: dbURL)
        }

        // 重建尝试
        do {
            try fileManager.createDirectory(at: dbDir, withIntermediateDirectories: true)
            let container = try ModelContainer(for: schema, configurations: [config])
            Self.ensureConversationLookupIndex(at: dbURL)
            return container
        } catch {
            throw MessageStoreError.initializationFailed("MessageManagerPlugin 数据库重建失败: \(error.localizedDescription)")
        }
    }

    /// 建立「按会话 + 时间倒序」取消息所需的复合索引。
    ///
    /// ## 为什么必须手工建
    ///
    /// SwiftData 的 `#Index` 宏要求 macOS 15，而本插件最低支持 macOS 14，
    /// 因此直接用 SQLite 建等效索引（与 `HTTPExchangeStore.ensureStartedAtIndex` 同构）。
    ///
    /// ## 不建会怎样
    ///
    /// SwiftData 不会为「等值列 + 排序列」的组合自动建索引。没有这个索引时，
    /// 按会话取消息的查询计划是 `SCAN ZMESSAGEMODEL` + `USE TEMP B-TREE FOR ORDER BY`：
    /// 每次切换会话都要把整张消息表（生产库 5.6 万行 / 400MB）扫一遍再排序，
    /// 实测单次 180–270ms；建上索引后降到 0–34ms。
    ///
    /// 列顺序与排序方向必须与查询一致：等值的 `ZCONVERSATIONID` 在前，
    /// 排序列 `ZCREATEDAT DESC, ZID DESC` 在后，索引才能同时承担过滤与排序，
    /// 不再需要临时 B-tree。`ZID` 作为次级排序键保证同一时间戳下的稳定分页。
    private static func ensureConversationLookupIndex(at url: URL) {
        var database: OpaquePointer?
        let openResult = sqlite3_open_v2(
            url.path,
            &database,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        )
        guard openResult == SQLITE_OK, let database else {
            if let database {
                Self.logger.error("消息库 SQLite 索引连接失败: \(String(cString: sqlite3_errmsg(database)))")
                sqlite3_close(database)
            } else {
                Self.logger.error("消息库 SQLite 索引连接失败，错误码: \(openResult)")
            }
            return
        }
        defer { sqlite3_close(database) }

        let sql = """
        CREATE INDEX IF NOT EXISTS ZMESSAGE_CONVERSATION_CREATED \
        ON ZMESSAGEMODEL (ZCONVERSATIONID, ZCREATEDAT DESC, ZID DESC)
        """
        var errorMessage: UnsafeMutablePointer<Int8>?
        let result = sqlite3_exec(database, sql, nil, nil, &errorMessage)
        guard result == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(database))
            sqlite3_free(errorMessage)
            Self.logger.error("消息库 SQLite 索引创建失败: \(message)")
            return
        }
    }

    private static func quarantinePersistentStore(at dbURL: URL) {
        let fileManager = FileManager.default
        let storeURLs = [
            dbURL,
            URL(fileURLWithPath: dbURL.path + "-shm"),
            URL(fileURLWithPath: dbURL.path + "-wal"),
        ]

        for url in storeURLs where fileManager.fileExists(atPath: url.path) {
            quarantineFile(at: url)
        }
    }

    private static func quarantineFileIfItBlocksDirectory(at url: URL) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            return
        }

        quarantineFile(at: url)
    }

    private static func quarantineFile(at url: URL) {
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + ".corrupt-\(Int(Date().timeIntervalSince1970))")
        do {
            try FileManager.default.moveItem(at: url, to: destination)
        } catch {
            if Self.verbose {
                Self.logger.error("\(Self.t)隔离消息数据库文件失败：\(error.localizedDescription)")
            }
        }
    }

    // MARK: - Create / Insert

    /// Insert a new message
    @discardableResult
    func insertMessage(_ message: Message) throws -> MessageModel {
        try locked {
            let context = ModelContext(container)
            let model = MessageModel.from(message: message)
            context.insert(model)
            try context.save()
            return model
        }
    }

    // MARK: - Migration Import (#394)

    /// 迁移去重快照：返回库中全部消息 id（只物化 id 列，不读正文）。
    func existingMessageIDs() -> Set<UUID> {
        locked {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<MessageModel>()
            descriptor.propertiesToFetch = [\.id]
            let models = (try? context.fetch(descriptor)) ?? []
            return Set(models.compactMap { UUID(uuidString: $0.id) })
        }
    }

    /// 批量导入 v4 迁移消息：跳过 `existingIDs` 中已存在的 id，单事务保存。
    ///
    /// 返回实际插入的数量与 id，供调用方更新去重快照；重复迁移不产生重复数据。
    func importMessages(
        _ messages: [Message],
        existingIDs: Set<UUID>
    ) throws -> (inserted: Int, insertedIDs: [UUID]) {
        try locked {
            let context = ModelContext(container)
            var insertedIDs: [UUID] = []
            for message in messages where !existingIDs.contains(message.id) {
                context.insert(MessageModel.from(message: message))
                insertedIDs.append(message.id)
            }
            guard !insertedIDs.isEmpty else { return (0, []) }
            try context.save()
            return (insertedIDs.count, insertedIDs)
        }
    }

    // MARK: - Read

    /// 返回某会话全部消息（按 createdAt 升序）。
    func fetchMessages(conversationId: UUID) -> [Message] {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.conversationId == conversationIdString },
                sortBy: [SortDescriptor(\.createdAt, order: .forward)]
            )

            do {
                let models = try context.fetch(descriptor)
                let messages = models.compactMap { $0.toMessage() }
                if Self.verbose {
                    let metrics = Self.messageMetrics(messages)
                    Self.logger.info("\(Self.t)fetchMessages materialized conversation=\(conversationId.uuidString.prefix(8)) messages=\(messages.count) contentChars=\(metrics.contentChars) metadataChars=\(metrics.metadataChars) reasoningChars=\(metrics.reasoningChars) toolCallArgumentChars=\(metrics.toolCallArgumentChars)")
                }
                return messages
            } catch {
                Self.logger.error("\(Self.t)查询消息失败：\(error.localizedDescription)")
                return []
            }
        }
    }

    /// 返回某会话全部消息，但**只保留 LLM 上下文需要的字段**。
    ///
    /// ## 为什么需要这个窄读取
    ///
    /// `fetchMessages` 会把**每一列**都物化，并逐条 JSON 解码
    /// `metadataJson` 与 `toolCallsJson`。但 LLM 回合
    /// （`LLMContextProvider.prepareContext` → `llmHistory` →
    /// `messagesForLLM`）只需要 `content` + `reasoningContent` + `toolCalls`。
    ///
    /// 生产库实测被浪费掉的体积：
    ///
    /// | 列 | 体积 | LLM 需要吗 |
    /// |---|---|---|
    /// | `ZTOOLCALLSJSON` | 281 MB | 需要 |
    /// | `ZCONTENT` | 121 MB | 需要 |
    /// | `ZREASONINGCONTENT` | 54 MB | 需要 |
    /// | `ZRAWSTREAMEVENTSJSON` | 47 MB | **不需要** |
    /// | `ZMETADATAJSON` | 35 MB | 只抽需要的键 |
    ///
    /// `rawStreamEventsJSON` 在每次 LLM 回合里被读取、拷贝、JSON 解码，
    /// 然后永远不用；`metadataJson` 只抽下面三个键，不整份解码。
    ///
    /// ## 必须保留的 metadata：时间线标记与附件
    ///
    /// `llmHistory` 在读取之后才过滤 `MessageTimelineEvent.isTimelineEvent`，
    /// 该判断依赖 `renderKind` 或 `metadata["lumi.timelineEvent"]`。因此窄读取
    /// 必须带上 `ZRENDERKIND`，并用 SQL 的 `json_extract` 取出这个键，
    /// 否则 Finder 卡片等界面事件会被当成普通历史发送给模型。
    ///
    /// `imageAttachments` / `fileAttachments` 同样必须保留：`Message.llmMessage`
    /// 从 metadata 解码它们，把图片挂上请求、把文件正文注入用户消息。
    /// 窄读取若丢掉这两个键，用户发送的附件就到不了模型。
    ///
    /// ## 为什么用原生 SQL 而不是 SwiftData
    ///
    /// SwiftData 没有「只 SELECT 部分列」的机制 —— `propertiesToFetch` 只影响
    /// faulting 行为，不改变 SQLite 实际读取的行数据（已在
    /// `ProviderToolManager` 的 `ToolJobPropertiesToFetchTests` 中实测否证：
    /// 只快 1.3 倍）。所以必须用原生 SQL 直接 SELECT 需要的列。
    ///
    /// UI 渲染路径继续用 `fetchMessages`，行为不变。
    func fetchMessagesForLLMContext(conversationId: UUID) -> [Message] {
        locked {
            var database: OpaquePointer?
            guard sqlite3_open_v2(
                databaseURL.path,
                &database,
                SQLITE_OPEN_READONLY,
                nil
            ) == SQLITE_OK, let database else {
                if let database { sqlite3_close(database) }
                return []
            }
            defer { sqlite3_close(database) }

            // `ZRENDERKIND` 与 metadata 里的时间线标记必须保留：
            // `llmHistory` 依赖它们过滤 Finder 卡片等仅用于界面的消息。
            // 附件两个键同样必须保留：`llmMessage` 靠它们把图片/文件注入请求。
            // 只从 metadata JSON 中抽取这三个键，避免解码整份 35MB 数据。
            let sql = """
            SELECT ZID, ZCONVERSATIONID, ZTURNID, ZROLE, ZCONTENT, ZCREATEDAT, \
            ZISERROR, ZTOOLCALLID, ZREASONINGCONTENT, ZTOOLCALLSJSON, \
            ZINPUTTOKENCOUNT, ZOUTPUTTOKENCOUNT, ZCACHEDINPUTTOKENCOUNT, \
            ZCACHEWRITEINPUTTOKENCOUNT, ZCACHETOTALINPUTTOKENCOUNT, ZSTOPREASON, \
            ZRENDERKIND, \
            CASE WHEN json_valid(ZMETADATAJSON) \
            THEN json_extract(ZMETADATAJSON, '$."lumi.timelineEvent"') END, \
            CASE WHEN json_valid(ZMETADATAJSON) \
            THEN json_extract(ZMETADATAJSON, '$.imageAttachments') END, \
            CASE WHEN json_valid(ZMETADATAJSON) \
            THEN json_extract(ZMETADATAJSON, '$.fileAttachments') END, \
            ZTHINKINGSIGNATURE \
            FROM ZMESSAGEMODEL WHERE ZCONVERSATIONID = ? ORDER BY ZCREATEDAT ASC
            """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
                return []
            }
            defer { sqlite3_finalize(statement) }

            let conversationIdString = conversationId.uuidString
            sqlite3_bind_text(statement, 1, conversationIdString, -1, sqliteTransient)

            var messages: [Message] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                guard let message = Self.decodeLLMContextRow(statement) else { continue }
                messages.append(message)
            }
            return messages
        }
    }

    /// 把一行 SQLite 记录解码成 LLM 上下文用的 `Message`。
    private static func decodeLLMContextRow(_ statement: OpaquePointer?) -> Message? {
        guard let statement else { return nil }
        guard let idPointer = sqlite3_column_text(statement, 0),
              let conversationPointer = sqlite3_column_text(statement, 1),
              let rolePointer = sqlite3_column_text(statement, 3) else {
            return nil
        }

        guard let id = UUID(uuidString: String(cString: idPointer)),
              let conversationID = UUID(uuidString: String(cString: conversationPointer)),
              let role = MessageRole(rawValue: String(cString: rolePointer)) else {
            return nil
        }

        func text(at index: Int32) -> String? {
            guard let pointer = sqlite3_column_text(statement, index) else { return nil }
            return String(cString: pointer)
        }
        func optionalInt(at index: Int32) -> Int? {
            guard sqlite3_column_type(statement, index) != SQLITE_NULL else { return nil }
            return Int(sqlite3_column_int(statement, index))
        }

        let toolCalls: [MessageToolCall]? = text(at: 9).flatMap {
            try? JSONDecoder().decode([MessageToolCall].self, from: Data($0.utf8))
        }

        // 只还原 LLM 上下文需要的键：时间线标记用于过滤界面事件，
        // 附件由 `Message.llmMessage` 解码注入请求；其余 metadata 不物化。
        var metadata: [String: String] = [:]
        if let timelineEvent = text(at: 17) {
            metadata[MessageTimelineEvent.metadataKey] = timelineEvent
        }
        if let imageAttachments = text(at: 18) {
            metadata[UserAttachmentMetadata.imageAttachmentsKey] = imageAttachments
        }
        if let fileAttachments = text(at: 19) {
            metadata[UserAttachmentMetadata.fileAttachmentsKey] = fileAttachments
        }

        return Message(
            id: id,
            conversationID: conversationID,
            role: role,
            content: text(at: 4) ?? "",
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5)),
            turnID: text(at: 2).flatMap(UUID.init(uuidString:)),
            metadata: metadata,
            isError: sqlite3_column_int(statement, 6) != 0,
            renderKind: text(at: 16),
            toolCallID: text(at: 7),
            reasoningContent: text(at: 8),
            thinkingSignature: text(at: 20),
            toolCalls: toolCalls,
            inputTokenCount: optionalInt(at: 10),
            outputTokenCount: optionalInt(at: 11),
            cachedInputTokenCount: optionalInt(at: 12),
            cacheWriteInputTokenCount: optionalInt(at: 13),
            cacheTotalInputTokenCount: optionalInt(at: 14),
            stopReason: text(at: 15)
        )
    }

    /// 返回某会话第一条**非空白**用户消息，供自动标题等轻量读取使用。
    ///
    /// 契约与 `MessageManaging.firstUserMessage` 的默认实现一致：跳过正文
    /// trim 后为空的消息。纯附件消息的正文为空（`""`），若只按 `role == user`
    /// 取最早一条，最早的纯附件空白消息会挡住其后真正的文本消息，会话因此
    /// 永远拿不到标题（#838）。
    ///
    /// 空正文在 SQL 谓词里排除（不物化纯附件空白行）；纯空白正文（如只输入
    /// 空格再带附件）SwiftData 谓词无法 trim，故按时间升序取出非空正文后在
    /// Swift 侧用 `trimmingCharacters` 过滤，取第一条非空白者。
    func fetchFirstUserMessage(conversationId: UUID) -> Message? {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString
            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> {
                    $0.conversationId == conversationIdString
                        && $0.role == "user"
                        && $0.content != ""
                },
                sortBy: [
                    SortDescriptor(\.createdAt, order: .forward),
                    SortDescriptor(\.id, order: .forward),
                ]
            )
            let models = (try? context.fetch(descriptor)) ?? []
            return models.first {
                !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }?.toMessage()
        }
    }

    /// Fetch a single page of messages for a conversation.
    ///
    /// - Parameters:
    ///   - limit: Maximum number of messages to return.
    ///   - beforeMessageID: If provided, returns the page immediately before this message.
    ///     When `nil`, returns the latest page.
    ///   - includesToolMessages: When `false`, tool-result messages (role == "tool") are
    ///     excluded by the SQL predicate and do not count toward `limit`. These messages
    ///     carry the payloads sent to the LLM and are usually not needed by the UI.
    func fetchMessagePage(
        conversationId: UUID,
        limit: Int,
        beforeMessageID: UUID? = nil,
        includesToolMessages: Bool = true
    ) -> [Message] {
        guard limit > 0 else { return [] }

        return locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString

            if let beforeMessageID {
                guard let pivot = Self.fetchMessageLocked(id: beforeMessageID, in: context) else { return [] }
                let pivotCreatedAt = pivot.createdAt.timeIntervalSince1970
                let pivotID = beforeMessageID.uuidString

                var descriptor = FetchDescriptor<MessageModel>(
                    predicate: #Predicate<MessageModel> {
                        $0.conversationId == conversationIdString &&
                        (
                            $0.createdAt < pivotCreatedAt ||
                            ($0.createdAt == pivotCreatedAt && $0.id < pivotID)
                        ) &&
                        (includesToolMessages || $0.role != "tool")
                    },
                    sortBy: [
                        SortDescriptor(\.createdAt, order: .reverse),
                        SortDescriptor(\.id, order: .reverse),
                    ]
                )
                descriptor.fetchLimit = limit

                do {
                    let models = try context.fetch(descriptor)
                    return models.reversed().compactMap { $0.toMessage() }
                } catch {
                    Self.logger.error("\(Self.t)查询消息分页失败：\(error.localizedDescription)")
                    return []
                }
            }

            var descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> {
                    $0.conversationId == conversationIdString &&
                    (includesToolMessages || $0.role != "tool")
                },
                sortBy: [
                    SortDescriptor(\.createdAt, order: .reverse),
                    SortDescriptor(\.id, order: .reverse),
                ]
            )
            descriptor.fetchLimit = limit

            do {
                let models = try context.fetch(descriptor)
                return models.reversed().compactMap { $0.toMessage() }
            } catch {
                Self.logger.error("\(Self.t)查询消息分页失败：\(error.localizedDescription)")
                return []
            }
        }
    }

    /// Whether there are earlier messages before the given message.
    ///
    /// 只回答布尔值，不走 `fetchMessagePage` 的 `.toMessage()`（避免为一个布尔值
    /// 物化 11 条完整消息并逐条解码 metadata/toolCalls JSON、读取大正文列）：
    /// - 无游标：纯 SQL `fetchCount`（`COUNT(*)`），不物化任何 `MessageModel`；
    /// - 有游标：pivot 只投影 `createdAt` 列，候选只投影 `id` 列且 `fetchLimit = 1`。
    /// 写入口径保证 `id`/`conversationId`/`role` 恒可还原，结果与原分页空判一致。
    func hasEarlierMessages(
        conversationId: UUID,
        beforeMessageID: UUID? = nil,
        includesToolMessages: Bool = true
    ) -> Bool {
        let pageSize = 10

        return locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString

            if let beforeMessageID {
                let pivotID = beforeMessageID.uuidString
                var pivotDescriptor = FetchDescriptor<MessageModel>(
                    predicate: #Predicate<MessageModel> { $0.id == pivotID }
                )
                pivotDescriptor.fetchLimit = 1
                pivotDescriptor.propertiesToFetch = [\.createdAt]
                let pivotModels = (try? context.fetch(pivotDescriptor)) ?? []
                guard let pivotCreatedAt = pivotModels.first?.createdAt else { return false }

                var descriptor = FetchDescriptor<MessageModel>(
                    predicate: #Predicate<MessageModel> {
                        $0.conversationId == conversationIdString &&
                        (
                            $0.createdAt < pivotCreatedAt ||
                            ($0.createdAt == pivotCreatedAt && $0.id < pivotID)
                        ) &&
                        (includesToolMessages || $0.role != "tool")
                    },
                    sortBy: [
                        SortDescriptor(\.createdAt, order: .reverse),
                        SortDescriptor(\.id, order: .reverse),
                    ]
                )
                descriptor.fetchLimit = 1
                descriptor.propertiesToFetch = [\.id]
                let models = (try? context.fetch(descriptor)) ?? []
                return !models.isEmpty
            }

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> {
                    $0.conversationId == conversationIdString &&
                    (includesToolMessages || $0.role != "tool")
                }
            )
            let count = (try? context.fetchCount(descriptor)) ?? 0
            return count > pageSize
        }
    }

    /// Count messages for a conversation without materializing message bodies.
    func messageCount(conversationId: UUID) -> Int {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString
            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.conversationId == conversationIdString }
            )

            do {
                let count = try context.fetchCount(descriptor)
                if Self.verbose {
                    Self.logger.info("\(Self.t)messageCount fetchCount conversation=\(conversationId.uuidString.prefix(8)) count=\(count) materializedMessages=false")
                }
                return count
            } catch {
                Self.logger.error("\(Self.t)统计消息数量失败：\(error.localizedDescription)")
                return 0
            }
        }
    }

    /// 按本地自然日聚合消息条数或 token 总数。
    ///
    /// - Parameters:
    ///   - since: 只统计创建时间不早于该时刻的消息。
    ///   - excludingIDs: 这些消息 id **不计入**磁盘侧结果——它们由调用方按 pending
    ///     口径补计，于是「同一条消息恰好被算一次」。
    ///   - countTokens: 为 true 时聚合 token 总数，否则聚合消息条数。
    ///
    /// - Important: 磁盘侧**按 id 排除** pending，而不是「先算进磁盘、再回报哪些
    ///   已落盘让调用方跳过」。两种做法在单次快照下等价，但排除法与两侧快照的
    ///   先后顺序无关：pending 里的消息无论此刻是否已落盘，都只由 pending 侧计一次。
    ///   旧做法在「消息已移出 pending、磁盘尚不可见」的窗口会两侧都不计 → 少算。
    ///
    /// - Important: 走原生 SQL 只取「创建时间 + token 数」，不物化整表。旧实现用
    ///   SwiftData 取回区间内全部行（生产库 5.6 万行 / 400MB → 4.6 秒），且全程
    ///   持有存储层写锁，把所有消息写入堵住近 5 秒。
    func dailyAggregate(
        since: Date,
        excludingIDs: Set<String>,
        countTokens: Bool
    ) -> [Date: Int] {
        dailyAggregate(
            since: since,
            excludingIDs: excludingIDs,
            countTokens: countTokens,
            conversationIDs: nil
        )
    }

    /// 按会话集合过滤的日聚合。
    ///
    /// ## `conversationIDs` 的三种取值
    ///
    /// - `nil`：不限会话，统计全部消息；
    /// - 空数组：该范围内没有任何会话，结果为空（不是「统计全部」）；
    /// - 非空数组：只统计这些会话里的消息。
    ///
    /// 会话 ID 数量可能超过 SQLite 的变量上限，因此按块执行多条查询后合并——
    /// 每个会话只属于一块，不会被重复计数。
    func dailyAggregate(
        since: Date,
        excludingIDs: Set<String>,
        countTokens: Bool,
        conversationIDs: [String]?
    ) -> [Date: Int] {
        if let counts = dailyAggregateViaSQL(
            since: since,
            excludingIDs: excludingIDs,
            countTokens: countTokens,
            conversationIDs: conversationIDs
        ) {
            return counts
        }
        // 原生 SQL 不可用（库结构变化 / 连接失败）→ 回退到 SwiftData 口径（慢但一致）。
        return dailyAggregateViaCoreData(
            since: since,
            excludingIDs: excludingIDs,
            countTokens: countTokens,
            conversationIDs: conversationIDs
        )
    }

    /// 返回指定日期（含）以来、按本地自然日聚合的消息数。
    func dailyMessageCounts(since: Date) -> [Date: Int] {
        dailyAggregate(since: since, excludingIDs: [], countTokens: false)
    }

    /// 返回指定日期（含）以来、按本地自然日聚合的输入与输出 token 总数。
    func dailyTokenCounts(since: Date) -> [Date: Int] {
        dailyAggregate(since: since, excludingIDs: [], countTokens: true)
    }

    /// 原生 SQL 快路径：只读「创建时间 + token 数」，逐行在 Swift 侧按自然日聚合。
    ///
    /// - Important: 这条路径**不持有存储层写锁**——它只读 SQLite，不碰 SwiftData
    ///   的 ModelContext。WAL 模式下读不阻塞写，聚合因此不会拖住消息落盘。
    ///
    /// - Returns: nil 表示这条路不可用（连接失败 / 语句失败 / 库结构不符），
    ///   调用方应回退到 SwiftData 口径。
    private func dailyAggregateViaSQL(
        since: Date,
        excludingIDs: Set<String>,
        countTokens: Bool,
        conversationIDs: [String]?
    ) -> [Date: Int]? {
        // 排除条件用绑定参数，参数个数受 SQLite 变量上限约束；pending 缓冲无上限，
        // 极端情况下改走回退路径。
        guard excludingIDs.count <= Self.maxExcludedIDsForSQL else { return nil }

        var database: OpaquePointer?
        let openResult = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READWRITE,
            nil
        )
        guard openResult == SQLITE_OK, let database else {
            if let database { sqlite3_close(database) }
            return nil
        }
        defer { sqlite3_close(database) }
        // 可能与 SwiftData 侧的写入撞上：短暂等待而不是立刻失败。
        sqlite3_busy_timeout(database, 2000)

        // - Important: 只在 WAL 模式下走这条路。回滚日志模式下，独立连接的读事务
        //   会持共享锁，从而挡住 SwiftData 的写事务——那等于把「聚合阻塞写入」
        //   的老问题从存储层锁换成 SQLite 文件锁。CoreData 默认用 WAL，
        //   非 WAL 时回退到 CoreData 自己的连接（由 CoreData 内部协调锁）。
        guard Self.isWALMode(database) else { return nil }

        // 会话集合为空数组 = 该范围内没有任何会话 → 结果必然为空。
        // 这里必须与「不限会话」区分开，否则会退化成全量统计。
        let chunks: [[String]]
        if let conversationIDs {
            guard !conversationIDs.isEmpty else { return [:] }
            chunks = Self.chunked(conversationIDs, into: Self.maxConversationIDsPerChunk)
        } else {
            chunks = [[]]
        }

        var merged: [Date: Int] = [:]
        for chunk in chunks {
            guard let counts = Self.runDailyAggregate(
                database: database,
                since: since,
                excludingIDs: excludingIDs,
                countTokens: countTokens,
                conversationIDs: chunk
            ) else {
                // 任一块失败 → 整体回退，而不是返回半份统计。
                return nil
            }
            for (day, value) in counts {
                merged[day, default: 0] += value
            }
        }
        return merged
    }

    /// 执行一次聚合查询并把结果按自然日归并。
    ///
    /// `conversationIDs` 为空数组表示不限会话；非空时追加 `ZCONVERSATIONID IN (...)`。
    private static func runDailyAggregate(
        database: OpaquePointer,
        since: Date,
        excludingIDs: Set<String>,
        countTokens: Bool,
        conversationIDs: [String]
    ) -> [Date: Int]? {
        let sql = dailyAggregateSQL(
            countTokens: countTokens,
            excludingCount: excludingIDs.count,
            conversationCount: conversationIDs.count
        )
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        sqlite3_bind_double(statement, index, since.timeIntervalSince1970)
        index += 1
        for identifier in excludingIDs.sorted() {
            sqlite3_bind_text(statement, index, identifier, -1, sqliteTransient)
            index += 1
        }
        for identifier in conversationIDs {
            sqlite3_bind_text(statement, index, identifier, -1, sqliteTransient)
            index += 1
        }

        var counts: [Date: Int] = [:]
        var dayIndex = DayStartIndex()
        var stepResult = sqlite3_step(statement)
        while stepResult == SQLITE_ROW {
            let timestamp = sqlite3_column_double(statement, 0)
            let value = countTokens
                ? Int(sqlite3_column_int(statement, 1)) + Int(sqlite3_column_int(statement, 2))
                : 1
            // 0-token 的消息在 token 口径下不计入；若某天因此没有任何 token，
            // 该日不应出现在结果里（与旧口径一致）。
            if value > 0 {
                let day = dayIndex.dayStart(for: timestamp)
                counts[Date(timeIntervalSince1970: day), default: 0] += value
            }
            stepResult = sqlite3_step(statement)
        }
        // 中途失败（BUSY / IOERR）时结果是残缺的，必须回退而不是返回半份统计。
        guard stepResult == SQLITE_DONE else { return nil }
        return counts
    }

    /// SwiftData 回退路径：原生 SQL 不可用时使用，慢但口径一致。
    private func dailyAggregateViaCoreData(
        since: Date,
        excludingIDs: Set<String>,
        countTokens: Bool,
        conversationIDs: [String]?
    ) -> [Date: Int] {
        // 范围里没有任何会话 → 结果必然为空，不要把全量拉出来再过滤。
        if let conversationIDs, conversationIDs.isEmpty { return [:] }
        let allowed = conversationIDs.map(Set.init)

        return locked {
            let context = ModelContext(container)
            let timestamp = since.timeIntervalSince1970
            var descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.createdAt >= timestamp }
            )
            descriptor.propertiesToFetch = countTokens
                ? [\.id, \.createdAt, \.inputTokenCount, \.outputTokenCount]
                : [\.id, \.createdAt]

            guard let models = try? context.fetch(descriptor) else {
                // 取不到磁盘数据：全部交给 pending 侧补齐，diskCounts 为空。
                return [:]
            }

            let calendar = Calendar.current
            var counts: [Date: Int] = [:]
            for model in models {
                let value = countTokens
                    ? (model.inputTokenCount ?? 0) + (model.outputTokenCount ?? 0)
                    : 1
                guard value > 0 else { continue }
                if excludingIDs.contains(model.id) { continue }
                if let allowed, !allowed.contains(model.conversationId) { continue }
                let day = calendar.startOfDay(for: Date(timeIntervalSince1970: model.createdAt))
                counts[day, default: 0] += value
            }
            return counts
        }
    }

    /// 聚合查询语句。
    ///
    /// - Important: 只 SELECT `ZCREATEDAT`（与 token 列）。SwiftData 生成的表把正文
    ///   `ZCONTENT` 排在 `ZCREATEDAT` **之后**，读正文列必须顺着记录跨过 overflow
    ///   页；只取前面的列则完全不碰正文，代价与正文体积无关。
    private static func dailyAggregateSQL(
        countTokens: Bool,
        excludingCount: Int,
        conversationCount: Int = 0
    ) -> String {
        let columns = countTokens
            ? "ZCREATEDAT, ZINPUTTOKENCOUNT, ZOUTPUTTOKENCOUNT"
            : "ZCREATEDAT"
        var sql = "SELECT \(columns) FROM ZMESSAGEMODEL WHERE ZCREATEDAT >= ?"
        if excludingCount > 0 {
            let placeholders = Array(repeating: "?", count: excludingCount).joined(separator: ",")
            sql += " AND ZID NOT IN (\(placeholders))"
        }
        if conversationCount > 0 {
            let placeholders = Array(repeating: "?", count: conversationCount).joined(separator: ",")
            sql += " AND ZCONVERSATIONID IN (\(placeholders))"
        }
        return sql
    }

    /// 读当前连接的日志模式，返回是否为 WAL。
    private static func isWALMode(_ database: OpaquePointer) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "PRAGMA journal_mode", -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              let text = sqlite3_column_text(statement, 0) else {
            return false
        }
        return String(cString: text).lowercased() == "wal"
    }

    // MARK: - Model Speed Stats

    /// 速度聚合的原始样本行：只搬运聚合需要的轻量列。
    ///
    /// `durationMs` 已完成「streaming 优先、latency 回退（含旧版 metadata 兜底）」
    /// 的选择；可信度过滤（>1000 tps 剔除）在聚合时统一执行。
    private struct SpeedSampleRow {
        var providerID: String?
        var modelName: String?
        var outputTokens: Int
        var durationMs: Double
        var createdAt: Date
    }

    /// 按模型聚合的生成速度统计（跨会话）。
    ///
    /// 与 `dailyAggregate` 同模式：优先走原生 SQL 快路径（WAL + busy timeout，
    /// 不持存储锁），不可用（库结构变化 / 连接失败 / 排除集合超限）时回退
    /// SwiftData 口径。`excludingIDs` 用于 pending 缓冲去重。
    func modelSpeedStats(since: Date, excludingIDs: Set<String>) -> [ModelSpeedStat] {
        if let stats = modelSpeedStatsViaSQL(since: since, excludingIDs: excludingIDs) {
            return stats
        }
        return modelSpeedStatsViaCoreData(since: since, excludingIDs: excludingIDs)
    }

    /// 原生 SQL 快路径；失败返回 nil 供调用方回退。
    private func modelSpeedStatsViaSQL(
        since: Date,
        excludingIDs: Set<String>
    ) -> [ModelSpeedStat]? {
        guard excludingIDs.count <= Self.maxExcludedIDsForSQL else { return nil }

        var database: OpaquePointer?
        let openResult = sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_READWRITE,
            nil
        )
        guard openResult == SQLITE_OK, let database else {
            if let database { sqlite3_close(database) }
            return nil
        }
        defer { sqlite3_close(database) }
        sqlite3_busy_timeout(database, 2000)
        guard Self.isWALMode(database) else { return nil }

        // 主查询只取强类型列。旧版把计时写进 metadata（#1029），那批历史样本
        // 由随后的补齐查询单独覆盖——metadata JSON 列较重，不能进主查询。
        guard let rows = Self.runModelSpeedQuery(
            database: database,
            since: since,
            excludingIDs: excludingIDs
        ) else { return nil }

        // 存在「有 token 数但两个时长列都无效」的行时，补一次 metadata 兜底查询。
        var allRows = rows
        if Self.hasRowsMissingTypedDuration(database: database, since: since) {
            guard let legacyRows = Self.runLegacyTimingQuery(
                database: database,
                since: since,
                excludingIDs: excludingIDs
            ) else { return nil }
            allRows.append(contentsOf: legacyRows)
        }

        return Self.aggregateSpeedRows(allRows)
    }

    /// 主查询：assistant 消息的强类型速度列。
    private static func runModelSpeedQuery(
        database: OpaquePointer,
        since: Date,
        excludingIDs: Set<String>
    ) -> [SpeedSampleRow]? {
        var sql = """
        SELECT ZPROVIDERID, ZMODELNAME, ZOUTPUTTOKENCOUNT, ZSTREAMINGDURATIONMS, ZLATENCYMS, ZCREATEDAT
        FROM ZMESSAGEMODEL
        WHERE ZROLE = 'assistant' AND ZCREATEDAT >= ?
        """
        if excludingIDs.count > 0 {
            let placeholders = Array(repeating: "?", count: excludingIDs.count).joined(separator: ",")
            sql += " AND ZID NOT IN (\(placeholders))"
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        sqlite3_bind_double(statement, index, since.timeIntervalSince1970)
        index += 1
        for identifier in excludingIDs.sorted() {
            sqlite3_bind_text(statement, index, identifier, -1, sqliteTransient)
            index += 1
        }

        var rows: [SpeedSampleRow] = []
        var stepResult = sqlite3_step(statement)
        while stepResult == SQLITE_ROW {
            let tokens = sqlite3_column_int64(statement, 2)
            // 时长选择与 Message.speedDurationMs 同口径：streaming 有效直接用，
            // 否则回退 latency；都不有效时该行留给 metadata 兜底查询。
            let streamingNull = sqlite3_column_type(statement, 3) == SQLITE_NULL
            let latencyNull = sqlite3_column_type(statement, 4) == SQLITE_NULL
            let streaming = streamingNull ? 0 : sqlite3_column_double(statement, 3)
            let latency = latencyNull ? 0 : sqlite3_column_double(statement, 4)
            let durationMs: Double?
            if !streamingNull, streaming > 0 {
                durationMs = streaming
            } else if !latencyNull, latency > 0 {
                durationMs = latency
            } else {
                durationMs = nil
            }

            if durationMs != nil, tokens > 0 {
                rows.append(SpeedSampleRow(
                    providerID: sqlite3_column_text(statement, 0).map { String(cString: $0) },
                    modelName: sqlite3_column_text(statement, 1).map { String(cString: $0) },
                    outputTokens: Int(tokens),
                    durationMs: durationMs ?? 0,
                    createdAt: Date(timeIntervalSince1970: sqlite3_column_double(statement, 5))
                ))
            }
            stepResult = sqlite3_step(statement)
        }
        // 中途失败（BUSY / IOERR）时结果是残缺的，必须回退而不是返回半份统计。
        guard stepResult == SQLITE_DONE else { return nil }
        return rows
    }

    /// 是否存在「有 token 数但强类型时长都无效」的行（旧版 metadata 计时样本）。
    private static func hasRowsMissingTypedDuration(
        database: OpaquePointer,
        since: Date
    ) -> Bool {
        let sql = """
        SELECT COUNT(*)
        FROM ZMESSAGEMODEL
        WHERE ZROLE = 'assistant' AND ZCREATEDAT >= ? AND ZOUTPUTTOKENCOUNT > 0
          AND (ZSTREAMINGDURATIONMS IS NULL OR ZSTREAMINGDURATIONMS <= 0)
          AND (ZLATENCYMS IS NULL OR ZLATENCYMS <= 0)
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_double(statement, 1, since.timeIntervalSince1970)
        guard sqlite3_step(statement) == SQLITE_ROW else { return false }
        return sqlite3_column_int64(statement, 0) > 0
    }

    /// metadata 兜底查询：旧版把计时写进 metadata JSON（#1029），
    /// 强类型列齐全的历史响应不应被整体丢弃。
    private static func runLegacyTimingQuery(
        database: OpaquePointer,
        since: Date,
        excludingIDs: Set<String>
    ) -> [SpeedSampleRow]? {
        var sql = """
        SELECT ZPROVIDERID, ZMODELNAME, ZOUTPUTTOKENCOUNT, ZMETADATAJSON, ZCREATEDAT
        FROM ZMESSAGEMODEL
        WHERE ZROLE = 'assistant' AND ZCREATEDAT >= ? AND ZOUTPUTTOKENCOUNT > 0
          AND (ZSTREAMINGDURATIONMS IS NULL OR ZSTREAMINGDURATIONMS <= 0)
          AND (ZLATENCYMS IS NULL OR ZLATENCYMS <= 0)
        """
        if excludingIDs.count > 0 {
            let placeholders = Array(repeating: "?", count: excludingIDs.count).joined(separator: ",")
            sql += " AND ZID NOT IN (\(placeholders))"
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else {
            return nil
        }
        defer { sqlite3_finalize(statement) }

        var index: Int32 = 1
        sqlite3_bind_double(statement, index, since.timeIntervalSince1970)
        index += 1
        for identifier in excludingIDs.sorted() {
            sqlite3_bind_text(statement, index, identifier, -1, sqliteTransient)
            index += 1
        }

        var rows: [SpeedSampleRow] = []
        var stepResult = sqlite3_step(statement)
        while stepResult == SQLITE_ROW {
            let tokens = sqlite3_column_int64(statement, 2)
            let metadataJSON = sqlite3_column_text(statement, 3).map { String(cString: $0) }
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(statement, 4))
            // 只认旧版写进 metadata 的两个计时键，取值口径与
            // Message.speedDurationMs 的 legacy 兜底一致：streaming 优先。
            let streaming = Self.legacyTimingValue(metadataJSON, key: "streamingDurationMs")
            let latency = Self.legacyTimingValue(metadataJSON, key: "latencyMs")
            let durationMs: Double?
            if let s = streaming, s > 0 {
                durationMs = s
            } else if let l = latency, l > 0 {
                durationMs = l
            } else {
                durationMs = nil
            }

            if let durationMs, tokens > 0 {
                rows.append(SpeedSampleRow(
                    providerID: sqlite3_column_text(statement, 0).map { String(cString: $0) },
                    modelName: sqlite3_column_text(statement, 1).map { String(cString: $0) },
                    outputTokens: Int(tokens),
                    durationMs: durationMs,
                    createdAt: createdAt
                ))
            }
            stepResult = sqlite3_step(statement)
        }
        guard stepResult == SQLITE_DONE else { return nil }
        return rows
    }

    /// 从 metadata JSON 文本中读取旧版计时键（毫秒）。
    private static func legacyTimingValue(_ json: String?, key: String) -> Double? {
        guard let data = json?.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data),
              let raw = dict[key] else { return nil }
        return Double(raw)
    }

    /// SwiftData 回退路径：原生 SQL 不可用时使用，慢但口径一致。
    ///
    /// 回退路径直接带上 metadataJson（本来就是慢路径，避免两段式查询）。
    private func modelSpeedStatsViaCoreData(
        since: Date,
        excludingIDs: Set<String>
    ) -> [ModelSpeedStat] {
        locked {
            let context = ModelContext(container)
            let timestamp = since.timeIntervalSince1970
            var descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.role == "assistant" && $0.createdAt >= timestamp }
            )
            descriptor.propertiesToFetch = [
                \.id, \.providerId, \.modelName, \.outputTokenCount,
                \.streamingDurationMs, \.latencyMs, \.metadataJson, \.createdAt,
            ]

            guard let models = try? context.fetch(descriptor) else { return [] }

            var rows: [SpeedSampleRow] = []
            for model in models {
                if excludingIDs.contains(model.id) { continue }
                guard let tokens = model.outputTokenCount, tokens > 0 else { continue }

                // 时长选择与 Message.speedDurationMs 完全同口径（含 metadata 兜底）。
                let streaming = model.streamingDurationMs
                let latency = model.latencyMs
                let legacyStreaming = Self.legacyTimingValue(model.metadataJson, key: "streamingDurationMs")
                let legacyLatency = Self.legacyTimingValue(model.metadataJson, key: "latencyMs")

                let durationMs: Double?
                switch (streaming, latency) {
                case let (s?, _) where s > 0:
                    durationMs = s
                case let (_, l?) where l > 0:
                    durationMs = l
                case let (nil, nil):
                    if let s = legacyStreaming, s > 0 {
                        durationMs = s
                    } else if let l = legacyLatency, l > 0 {
                        durationMs = l
                    } else {
                        durationMs = nil
                    }
                default:
                    // 强类型列存在但非正数（<=0）：同样回退 metadata。
                    if let s = legacyStreaming, s > 0 {
                        durationMs = s
                    } else if let l = legacyLatency, l > 0 {
                        durationMs = l
                    } else {
                        durationMs = nil
                    }
                }

                guard let durationMs else { continue }
                rows.append(SpeedSampleRow(
                    providerID: model.providerId,
                    modelName: model.modelName,
                    outputTokens: tokens,
                    durationMs: durationMs,
                    createdAt: Date(timeIntervalSince1970: model.createdAt)
                ))
            }
            return Self.aggregateSpeedRows(rows)
        }
    }

    /// 桶聚合 + 可信度过滤：按 (providerID, modelName) 产出 token 加权平均。
    ///
    /// 可信度上限与 `Message.maxPlausibleGenerationTokensPerSecond` 一致：
    /// 反推速度超限说明时长没有覆盖生成区间（一次性下发），剔除该样本。
    private static func aggregateSpeedRows(_ rows: [SpeedSampleRow]) -> [ModelSpeedStat] {
        let plausibleCap = Message.maxPlausibleGenerationTokensPerSecond
        var buckets: [String: (providerID: String?, modelName: String?, totalTokens: Int, totalDurationMs: Double, count: Int, lastUsedAt: Date?)] = [:]

        for row in rows {
            let tokensPerSecond = Double(row.outputTokens) / (row.durationMs / 1000.0)
            guard tokensPerSecond <= plausibleCap else { continue }

            let key = "\(row.providerID ?? "")·\(row.modelName ?? "")"
            var bucket = buckets[key] ?? (row.providerID, row.modelName, 0, 0, 0, nil)
            bucket.totalTokens += row.outputTokens
            bucket.totalDurationMs += row.durationMs
            bucket.count += 1
            bucket.lastUsedAt = max(bucket.lastUsedAt ?? .distantPast, row.createdAt)
            buckets[key] = bucket
        }

        return buckets.values
            .compactMap { bucket -> ModelSpeedStat? in
                guard bucket.totalDurationMs > 0 else { return nil }
                return ModelSpeedStat(
                    providerID: bucket.providerID,
                    modelName: bucket.modelName,
                    averageTokensPerSecond: Double(bucket.totalTokens) / (bucket.totalDurationMs / 1000.0),
                    sampleCount: bucket.count,
                    lastUsedAt: bucket.lastUsedAt,
                    totalOutputTokens: bucket.totalTokens,
                    totalDurationMs: bucket.totalDurationMs
                )
            }
            .sorted { lhs, rhs in
                if lhs.sampleCount != rhs.sampleCount { return lhs.sampleCount > rhs.sampleCount }
                return lhs.id < rhs.id
            }
    }

    /// 单次聚合查询允许绑定的排除 id 个数（留足余量给 SQLite 的变量上限）。
    private static let maxExcludedIDsForSQL = 500

    /// 单次聚合查询允许绑定的会话 id 个数。
    ///
    /// 会话过滤与排除过滤共用同一批绑定变量，因此这个值要比排除上限更保守：
    /// 两者相加仍需留在 SQLite 的变量上限之内。
    private static let maxConversationIDsPerChunk = 200

    /// 把数组切成固定大小的块。
    private static func chunked(_ values: [String], into size: Int) -> [[String]] {
        guard size > 0 else { return [values] }
        var chunks: [[String]] = []
        var current: [String] = []
        current.reserveCapacity(size)
        for value in values {
            current.append(value)
            if current.count == size {
                chunks.append(current)
                current = []
                current.reserveCapacity(size)
            }
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// 一次性返回所有「在磁盘上至少有一条消息」的 conversationId 字符串集合。
    ///
    /// 用于批量判定空对话，避免对每个 conversation 单独 `messageCount`（N 次 SQLite
    /// 往返）。单次 fetch 后在内存去重。
    func conversationIDsHavingMessages() -> Set<String> {
        locked {
            let context = ModelContext(container)
            var descriptor = FetchDescriptor<MessageModel>()
            descriptor.propertiesToFetch = [\.conversationId]
            guard let models = try? context.fetch(descriptor) else { return [] }
            return Set(models.map(\.conversationId))
        }
    }

    /// Fetch a single message by ID
    func fetchMessage(id: UUID) -> Message? {
        locked {
            let context = ModelContext(container)
            return Self.fetchMessageLocked(id: id, in: context)
        }
    }

    // MARK: - Update

    /// Update message content
    func updateMessage(id: UUID, content: String) -> Bool {
        locked {
            let context = ModelContext(container)
            let idString = id.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.id == idString }
            )

            guard let model = try? context.fetch(descriptor).first else {
                return false
            }

            model.content = content
            return save(context, operation: "更新消息")
        }
    }

    /// Update the tool calls (incl. nested tool results) of a message.
    ///
    /// `MessageToolCall` (and its nested `MessageToolResult.imageAttachments`) is
    /// `Codable`, so encoding the rebuilt `toolCalls` array preserves tool-result
    /// images across restarts — `updateToolCallResult` previously only mutated
    /// the in-memory cache.
    func updateToolCalls(id: UUID, toolCalls: [MessageToolCall]) -> Bool {
        locked {
            let context = ModelContext(container)
            let idString = id.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.id == idString }
            )

            guard let model = try? context.fetch(descriptor).first else {
                return false
            }

            let data = try? JSONEncoder().encode(toolCalls)
            model.toolCallsJson = data.flatMap { String(data: $0, encoding: .utf8) }
            return save(context, operation: "更新 toolCalls")
        }
    }

    /// 在存储层内应用一次工具结果写回：一次 fetch + 一次窄解码 + 一次编码 + 一次 save。
    ///
    /// 供落盘队列调用。调用方不再先在主线程 `fetchMessage` 取整条消息、
    /// 再 `updateToolCalls` 二次物化并编码整个数组（issue #1229）。
    func applyToolCallResult(
        messageID: UUID,
        toolCallID: String,
        result: MessageToolResult,
        authorizationState: String?
    ) -> Bool {
        locked {
            let context = ModelContext(container)
            let idString = messageID.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.id == idString }
            )

            guard let model = try? context.fetch(descriptor).first else {
                return false
            }

            guard var toolCalls = model.toolCallsJson.flatMap({
                try? JSONDecoder().decode([MessageToolCall].self, from: Data($0.utf8))
            }), let index = toolCalls.firstIndex(where: { $0.id == toolCallID }) else {
                return false
            }

            toolCalls[index].result = result
            if let authorizationState {
                toolCalls[index].authorizationState = authorizationState
            }

            let data = try? JSONEncoder().encode(toolCalls)
            model.toolCallsJson = data.flatMap { String(data: $0, encoding: .utf8) }
            return save(context, operation: "更新工具结果")
        }
    }

    // MARK: - Delete

    /// Delete a message by ID
    func deleteMessage(id: UUID) -> Bool {
        locked {
            let context = ModelContext(container)
            let idString = id.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.id == idString }
            )

            guard let model = try? context.fetch(descriptor).first else {
                return false
            }

            context.delete(model)
            return save(context, operation: "删除消息")
        }
    }

    /// Delete all messages for a conversation
    func deleteAllMessages(conversationId: UUID) -> Bool {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString

            let descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.conversationId == conversationIdString }
            )

            do {
                let models = try context.fetch(descriptor)
                for model in models {
                    context.delete(model)
                }
                try context.save()
                return true
            } catch {
                Self.logger.error("\(Self.t)删除会话消息失败：\(error.localizedDescription)")
                return false
            }
        }
    }

    /// Delete the given messages of a conversation in a single `ModelContext` save.
    ///
    /// Rows are matched by explicit ID and conversation, never by timestamp, so a
    /// same-`createdAt` message that sits before the truncation target is kept.
    func deleteMessages(ids: [UUID], conversationId: UUID) -> Bool {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString

            for chunk in Self.chunked(ids.map(\.uuidString), into: Self.maxConversationIDsPerChunk) {
                let descriptor = FetchDescriptor<MessageModel>(
                    predicate: #Predicate<MessageModel> {
                        chunk.contains($0.id) && $0.conversationId == conversationIdString
                    }
                )

                do {
                    let models = try context.fetch(descriptor)
                    for model in models {
                        context.delete(model)
                    }
                } catch {
                    Self.logger.error("\(Self.t)查询待删除消息失败：\(error.localizedDescription)")
                    return false
                }
            }
            return save(context, operation: "删除消息")
        }
    }

    /// Order of a conversation's persisted messages: `createdAt`, then `id`.
    ///
    /// Only the ordering columns are read; message bodies are not decoded.
    /// Ties are ordered here rather than in SQL: the store does not reliably
    /// apply the secondary sort key, which would make a truncation boundary
    /// depend on insertion order.
    func fetchMessageTimeline(conversationId: UUID) -> [(id: UUID, createdAt: Date)] {
        locked {
            let context = ModelContext(container)
            let conversationIdString = conversationId.uuidString
            var descriptor = FetchDescriptor<MessageModel>(
                predicate: #Predicate<MessageModel> { $0.conversationId == conversationIdString },
                sortBy: [SortDescriptor(\.createdAt, order: .forward)]
            )
            descriptor.propertiesToFetch = [\.id, \.createdAt]

            let models = (try? context.fetch(descriptor)) ?? []
            return models
                .sorted { lhs, rhs in
                    if lhs.createdAt == rhs.createdAt { return lhs.id < rhs.id }
                    return lhs.createdAt < rhs.createdAt
                }
                .compactMap { model in
                    guard let id = UUID(uuidString: model.id) else { return nil }
                    return (id, Date(timeIntervalSince1970: model.createdAt))
                }
        }
    }

    // MARK: - Private

    /// Fetches a single message by ID on an already-acquired `context`.
    /// Callers must already hold `lock` (used by `fetchMessage` and `fetchMessagePage`).
    private static func fetchMessageLocked(id: UUID, in context: ModelContext) -> Message? {
        let idString = id.uuidString

        let descriptor = FetchDescriptor<MessageModel>(
            predicate: #Predicate<MessageModel> { $0.id == idString }
        )

        return try? context.fetch(descriptor).first?.toMessage()
    }

    private func save(_ context: ModelContext, operation: StaticString) -> Bool {
        do {
            try context.save()
            return true
        } catch {
            Self.logger.error("\(Self.t)\(operation)失败：\(error.localizedDescription)")
            return false
        }
    }

    private static func messageMetrics(_ messages: [Message]) -> (
        contentChars: Int,
        metadataChars: Int,
        reasoningChars: Int,
        toolCallArgumentChars: Int
    ) {
        var contentChars = 0
        var metadataChars = 0
        var reasoningChars = 0
        var toolCallArgumentChars = 0

        for message in messages {
            contentChars += message.content.count
            metadataChars += message.metadata.reduce(0) { $0 + $1.key.count + $1.value.count }
            reasoningChars += message.reasoningContent?.count ?? 0
            toolCallArgumentChars += message.toolCalls?.reduce(0) { $0 + $1.arguments.count } ?? 0
        }

        return (contentChars, metadataChars, reasoningChars, toolCallArgumentChars)
    }
}

// MARK: - Database Root URL

public extension MessageStore {
    /// Default database root URL (temporary directory)
    static var defaultDatabaseRootURL: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Lumi/MessageManager")
    }
}

// MARK: - Day Start Index

/// 把时间戳映射到它所属「本地自然日」的起点。
///
/// - Important: 逐行调用 `Calendar.startOfDay` 是日统计聚合的主要 CPU 开销
///   （5.6 万行 ≈ 60ms Release，Debug 更慢）。消息在表里并非按时间有序，
///   「上一行还在同一天」这种单槽缓存命中率极低，因此这里维护一份
///   **已出现日期的有序边界数组**并二分查找：`Calendar` 调用次数从「行数」
///   降到「天数」（生产库 29 天）。
///
/// - Important: 语义与逐行调用 `Calendar.current.startOfDay(for:)` **完全一致**——
///   夏令时、闰日、非公历历法都交给 `Calendar` 处理，这里只做缓存与查找。
private struct DayStartIndex {
    private let calendar: Calendar
    /// 已缓存日期的起点（秒级时间戳），保持升序。
    private var starts: [TimeInterval] = []
    /// 与 `starts` 一一对应的「该日结束」时刻（次日起点）。
    private var ends: [TimeInterval] = []

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// 返回时间戳所属自然日的起点（秒级时间戳）。
    mutating func dayStart(for timestamp: TimeInterval) -> TimeInterval {
        // 二分定位第一个 > timestamp 的下标；于是 low - 1 是最后一个 <= timestamp 的已缓存日期。
        var low = 0
        var high = starts.count
        while low < high {
            let mid = (low + high) / 2
            if starts[mid] <= timestamp {
                low = mid + 1
            } else {
                high = mid
            }
        }
        // 命中缓存：该日边界已算过，且时间戳确实落在这一日内。
        if low > 0, timestamp < ends[low - 1] {
            return starts[low - 1]
        }
        // 未命中：交给 Calendar 算出这一天的边界，再插到有序位置。
        // 插入点 low 满足「前面的日期都更早、后面的日期都更晚」，因此数组仍然有序。
        let dayStart = calendar.startOfDay(for: Date(timeIntervalSince1970: timestamp))
        let nextDay = calendar.date(byAdding: .day, value: 1, to: dayStart)
        let dayEnd = nextDay.flatMap { calendar.startOfDay(for: $0) }
            ?? dayStart.addingTimeInterval(86_400)
        starts.insert(dayStart.timeIntervalSince1970, at: low)
        ends.insert(dayEnd.timeIntervalSince1970, at: low)
        return dayStart.timeIntervalSince1970
    }
}
