import Foundation
import KitAgentTool
import Testing
@testable import ProviderToolManager

/// ApprovalAuditStore round-trip, hook coverage, and retention trimming.
@MainActor
struct ApprovalAuditStoreTests {

    /// 每个测试使用独立临时目录，避免跨测试数据库冲突。
    private func makeStore() throws -> (ApprovalAuditStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApprovalAuditStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return (ApprovalAuditStore(databaseRootURL: dir), dir)
    }

    @Test("record 后 recentDecisions 按新到旧返回")
    func recordAndReadBack() throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let conversationID = UUID()
        let older = Date(timeIntervalSinceNow: -60)
        store.record(
            toolCallID: "call-1",
            toolName: "run_command",
            conversationID: conversationID,
            turnID: UUID(),
            decision: .approved,
            riskLevel: "high",
            timestamp: older
        )
        store.record(
            toolCallID: "call-2",
            toolName: "write_file",
            conversationID: conversationID,
            turnID: nil,
            decision: .denied,
            riskLevel: "medium",
            timestamp: Date()
        )

        let decisions = store.recentDecisions()
        #expect(decisions.count == 2)
        #expect(decisions.first?.toolName == "write_file")
        #expect(decisions.first?.decision == .denied)
        #expect(decisions.last?.toolName == "run_command")
        #expect(decisions.last?.decision == .approved)
        #expect(decisions.first?.conversationID == conversationID)
        #expect(decisions.first?.riskLevel == "medium")
    }

    @Test("executeAuthorized 记录 approved 决定")
    func executeAuthorizedRecordsApproval() async throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manager = DefaultToolManagerProviding()
        manager.add(MockTool(name: "read"), pluginID: "p")
        manager.approvalAuditStore = store

        let conversationID = UUID()
        _ = await manager.executeAuthorized(
            makeToolCall(name: "read"),
            conversationID: conversationID,
            turnID: nil
        )

        let decisions = store.recentDecisions()
        #expect(decisions.count == 1)
        #expect(decisions.first?.decision == .approved)
        #expect(decisions.first?.toolName == "read")
        #expect(decisions.first?.conversationID == conversationID)
    }

    @Test("rejectAuthorized 记录 denied 决定")
    func rejectAuthorizedRecordsDenial() async throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let manager = DefaultToolManagerProviding()
        manager.approvalAuditStore = store

        _ = await manager.rejectAuthorized(
            makeToolCall(name: "read"),
            conversationID: UUID(),
            turnID: nil
        )

        let decisions = store.recentDecisions()
        #expect(decisions.count == 1)
        #expect(decisions.first?.decision == .denied)
    }

    @Test("超过保留上限后裁剪最旧记录")
    func retentionTrimsOldest() throws {
        let (store, dir) = try makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }

        let limit = ApprovalAuditStore.retentionLimit
        for index in 0..<(limit + 10) {
            store.record(
                toolCallID: "call-\(index)",
                toolName: "run_command",
                conversationID: UUID(),
                turnID: nil,
                decision: .approved,
                riskLevel: "high",
                timestamp: Date(timeIntervalSince1970: TimeInterval(index))
            )
        }

        let decisions = store.recentDecisions(limit: limit + 50)
        #expect(decisions.count == limit)
        // 最旧的 10 条被裁剪：剩余记录里最早的 timestamp 对应 index 10。
        #expect(decisions.min(by: { $0.timestamp < $1.timestamp })?.timestamp
            == Date(timeIntervalSince1970: TimeInterval(10)))
        #expect(store.recentDecisions(limit: 1).first != nil)
    }
}
