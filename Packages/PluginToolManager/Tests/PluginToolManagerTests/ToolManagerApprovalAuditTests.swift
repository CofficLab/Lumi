import Foundation
import KitAgentTool
import ProviderToolManager
import Testing
@testable import PluginToolManager

/// PluginToolManager 的 ToolManager 在 executeAuthorized / rejectAuthorized
/// 时应把用户的批准/拒绝决定写入审批审计存储。
@MainActor
struct ToolManagerApprovalAuditTests {


    private func makeToolCall(name: String) -> ToolCall {
        ToolCall(id: "call-\(UUID().uuidString)", name: name, arguments: "{}")
    }

    private func makeManager() throws -> (ToolManager, ApprovalAuditStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ToolManagerApprovalAuditTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = ApprovalAuditStore(databaseRootURL: dir)
        let manager = ToolManager()
        manager.approvalAuditStore = store
        return (manager, store, dir)
    }

    @Test("executeAuthorized 记录 approved 决定")
    func executeAuthorizedRecordsApproval() async throws {
        let (manager, store, dir) = try makeManager()
        defer { try? FileManager.default.removeItem(at: dir) }

        let conversationID = UUID()
        _ = await manager.executeAuthorized(
            makeToolCall(name: "unregistered_tool"),
            conversationID: conversationID,
            turnID: nil
        )

        let decisions = store.recentDecisions()
        #expect(decisions.count == 1)
        #expect(decisions.first?.decision == .approved)
        #expect(decisions.first?.toolName == "unregistered_tool")
        #expect(decisions.first?.conversationID == conversationID)
        // 未注册工具回落到高风险。
        #expect(decisions.first?.riskLevel == CommandRiskLevel.high.rawValue)
    }

    @Test("rejectAuthorized 记录 denied 决定")
    func rejectAuthorizedRecordsDenial() async throws {
        let (manager, store, dir) = try makeManager()
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = await manager.rejectAuthorized(
            makeToolCall(name: "unregistered_tool"),
            conversationID: UUID(),
            turnID: nil
        )

        let decisions = store.recentDecisions()
        #expect(decisions.count == 1)
        #expect(decisions.first?.decision == .denied)
    }

    @Test("未配置审计存储时不崩溃且不记录")
    func missingStoreIsNoop() async {
        let manager = ToolManager()
        _ = await manager.executeAuthorized(
            makeToolCall(name: "unregistered_tool"),
            conversationID: UUID(),
            turnID: nil
        )
        // 到达这里即说明未抛错；无存储可断言。
    }
}
