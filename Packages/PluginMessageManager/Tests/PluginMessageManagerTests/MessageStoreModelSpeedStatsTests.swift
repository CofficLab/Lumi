import Foundation
import ProviderMessage
import Testing
@testable import PluginMessageManager

/// 模型速度聚合（模型选择器口径）必须与逐条读取的参考实现一致，
/// 且 pending 缓冲去重不重复统计。
@Suite("MessageStore 模型速度聚合")
struct MessageStoreModelSpeedStatsTests {
    private func makeStore() throws -> (store: MessageStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MessageStoreSpeed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (try MessageStore(databaseRootURL: directory), directory)
    }

    private func speedMessage(
        conversationID: UUID,
        providerID: String?,
        modelName: String?,
        outputTokenCount: Int?,
        streamingDurationMs: Double?,
        latencyMs: Double? = nil,
        role: MessageRole = .assistant,
        createdAt: Date = Date()
    ) -> Message {
        Message(
            conversationID: conversationID,
            role: role,
            content: "m",
            createdAt: createdAt,
            metadata: [:],
            providerID: providerID,
            modelName: modelName,
            outputTokenCount: outputTokenCount,
            latencyMs: latencyMs,
            streamingDurationMs: streamingDurationMs
        )
    }

    /// 聚合口径必须与「逐条读出再在 Swift 侧聚合」完全一致。
    ///
    /// 覆盖：多模型分桶、streaming 优先 / latency 回退、不可信样本剔除、
    /// 非 assistant 消息忽略、缺 token 样本忽略、时间窗口过滤。
    @Test("速度聚合口径必须与逐条读取一致")
    func speedAggregationMatchesRowByRowReference() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        let conversationA = UUID()
        let conversationB = UUID()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let recent = today.addingTimeInterval(-3600)
        let old = calendar.date(byAdding: .day, value: -40, to: today)!

        var messages: [Message] = []
        // gpt：两条跨会话样本（Σtokens=300 / Σduration=2.5s → 120 tps）。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "openai", modelName: "gpt",
            outputTokenCount: 200, streamingDurationMs: 2000, createdAt: recent
        ))
        messages.append(speedMessage(
            conversationID: conversationB, providerID: "openai", modelName: "gpt",
            outputTokenCount: 100, streamingDurationMs: 500, createdAt: recent
        ))
        // claude：latency 回退（无 streaming）。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "anthropic", modelName: "claude",
            outputTokenCount: 50, streamingDurationMs: nil, latencyMs: 1000, createdAt: recent
        ))
        // 不可信样本：5000 tokens / 10ms = 500000 tps，一次性下发。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "openai", modelName: "gpt",
            outputTokenCount: 5000, streamingDurationMs: 10, createdAt: recent
        ))
        // 非 assistant 消息：带完整速度字段也不计入。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "openai", modelName: "gpt",
            outputTokenCount: 100, streamingDurationMs: 1000, role: .user, createdAt: recent
        ))
        // 缺 token：不计入。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "openai", modelName: "gpt",
            outputTokenCount: nil, streamingDurationMs: 1000, createdAt: recent
        ))
        // 窗口外（40 天前）：since 过滤后不计入。
        messages.append(speedMessage(
            conversationID: conversationA, providerID: "openai", modelName: "gpt",
            outputTokenCount: 100, streamingDurationMs: 1000, createdAt: old
        ))

        for message in messages {
            try store.insertMessage(message)
        }

        // 参考口径：逐条读出后用 ModelSpeedStat.stats 聚合（与协议内存实现同源）。
        let diskMessages = store.fetchMessages(conversationId: conversationA)
            + store.fetchMessages(conversationId: conversationB)
        let since = calendar.date(byAdding: .day, value: -30, to: today)!
        let expected = ModelSpeedStat.stats(from: diskMessages, since: since)

        let actual = store.modelSpeedStats(since: since, excludingIDs: [])

        // 断言逐桶相等（顺序对 sampleCount+id 已稳定排序）。
        #expect(actual.count == expected.count)
        #expect(actual == expected)

        let gpt = actual.first { $0.providerID == "openai" && $0.modelName == "gpt" }
        #expect(gpt?.averageTokensPerSecond == 120)
        #expect(gpt?.sampleCount == 2)
        #expect(gpt?.totalOutputTokens == 300)
        #expect(gpt?.totalDurationMs == 2500)

        let claude = actual.first { $0.modelName == "claude" }
        #expect(claude?.averageTokensPerSecond == 50)
        #expect(claude?.sampleCount == 1)
    }

    /// 旧版把计时写进 metadata JSON（#1029）：强类型时长缺失时必须兜底，
    /// 否则升级后历史响应的样本被整体丢弃。
    @Test("旧版 metadata 计时兜底")
    func legacyMetadataTimingFallback() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        let conversation = UUID()
        let legacy = Message(
            conversationID: conversation,
            role: .assistant,
            content: "legacy",
            createdAt: Date(),
            metadata: ["streamingDurationMs": "2000"],
            providerID: "openai",
            modelName: "gpt-legacy",
            outputTokenCount: 100
        )
        try store.insertMessage(legacy)

        let stats = store.modelSpeedStats(since: .distantPast, excludingIDs: [])
        let bucket = stats.first { $0.modelName == "gpt-legacy" }
        #expect(bucket?.averageTokensPerSecond == 50)
        #expect(bucket?.sampleCount == 1)
    }

    /// 磁盘侧必须按 id 排除调用方给出的消息（pending 去重的磁盘侧半边）。
    @Test("排除 id 的消息不计入磁盘侧统计")
    func excludingIDsAreSkipped() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        let conversation = UUID()
        let first = speedMessage(
            conversationID: conversation, providerID: "openai", modelName: "gpt",
            outputTokenCount: 100, streamingDurationMs: 1000
        )
        let second = speedMessage(
            conversationID: conversation, providerID: "openai", modelName: "gpt",
            outputTokenCount: 100, streamingDurationMs: 1000
        )
        try store.insertMessage(first)
        try store.insertMessage(second)

        let stats = store.modelSpeedStats(since: .distantPast, excludingIDs: [first.id.uuidString])
        let gpt = stats.first { $0.modelName == "gpt" }
        #expect(gpt?.sampleCount == 1)
        #expect(gpt?.totalOutputTokens == 100)
    }

    /// 空库返回空数组（快路径与回退路径都必须如此）。
    @Test("空库返回空统计")
    func emptyStoreReturnsEmpty() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(store.modelSpeedStats(since: .distantPast, excludingIDs: []).isEmpty)
    }
}

/// MessageManager 层：磁盘 + pending 合并后每条消息恰好计一次。
@Suite("MessageManager 模型速度统计")
@MainActor
struct MessageManagerModelSpeedStatsTests {
    @Test("写入的消息进入统计且不重复")
    func insertedMessagesCountExactlyOnce() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MessageManagerSpeed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = try MessageStore(databaseRootURL: directory)
        let manager = MessageManager(
            store: store,
            dataDirectory: directory,
            conversations: nil
        )
        let conversation = UUID()

        // insert 后消息先进入 pending buffer（write-behind 异步落盘）；
        // 立即统计时消息可能仍在 pending、可能已落盘，两侧任意组合都必须恰好计一次。
        manager.insertMessage(Message(
            conversationID: conversation,
            role: .assistant,
            content: "a",
            createdAt: Date(),
            metadata: [:],
            providerID: "openai",
            modelName: "gpt",
            outputTokenCount: 100,
            streamingDurationMs: 1000
        ), to: conversation)
        manager.insertMessage(Message(
            conversationID: conversation,
            role: .assistant,
            content: "b",
            createdAt: Date(),
            metadata: [:],
            providerID: "anthropic",
            modelName: "claude",
            outputTokenCount: 100,
            streamingDurationMs: 2000
        ), to: conversation)

        // 排空 write-behind：与生产 shutdown 同形态，保证两侧一致后统计。
        manager.flushPendingWrites()

        let stats = await manager.modelSpeedStats(since: .distantPast)
        let gpt = stats.first { $0.modelName == "gpt" }
        #expect(gpt?.averageTokensPerSecond == 100)
        #expect(gpt?.sampleCount == 1)

        let claude = stats.first { $0.modelName == "claude" }
        #expect(claude?.averageTokensPerSecond == 50)
        #expect(claude?.sampleCount == 1)

        // 统计是纯读路径：重复调用结果稳定。
        let again = await manager.modelSpeedStats(since: .distantPast)
        #expect(again == stats)
    }
}
