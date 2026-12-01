import Foundation
import ProviderConversation
import ProviderMessage
import ProviderToolManager

/// 树内寻址失败的原因（#1328 Task 2）。
public enum SubagentRegistryError: Error, Equatable {
    /// 上溯链路上某个会话不存在（已被删除）。
    case conversationNotFound(UUID)
    /// `parentConversationID` 链出现环（脏数据兜底）。
    case hierarchyCycle(UUID)
    /// 名字在当前树内没有可寻址成员。
    case unknownName(String)
    /// 名字在当前树内对应多个成员（脏数据兜底）。
    case ambiguousName(String)
}

/// 子代理树的派生注册表（#1328 Task 2）。
///
/// 不保存任何状态：每次调用都从已持久化的 `run_subagent` ToolJob 与
/// 根会话里的卡片载荷现场派生，重启后由同一份数据重建。可寻址成员必须
/// 同时满足：载荷带名字、载荷与 Job 按 `jobID` 配对、Job 属于根会话、
/// 子会话仍存在且挂在根下。别的树的成员、已删除的子会话、缺名旧卡片、
/// 悬空载荷都不是成员；解析名字只做定位，不授予任何权限。
@MainActor
public final class SubagentRegistry {

    /// 树内可寻址的子代理成员。
    public struct Member: Equatable, Sendable {
        public let name: String
        /// 隐藏子会话 ID。
        public let conversationID: UUID
        /// 所在树的根会话 ID。
        public let parentConversationID: UUID
        /// 根会话里创建该委托的 `run_subagent` Job ID。
        public let jobID: String
        /// 委托的短标签（载荷里的 `label`）。
        public let label: String
        public let status: ToolJobStatus
        public let createdAt: Date
        /// Job 开始/结束时刻：`list_subagents` 据此报告耗时（#1328 Task 3）。
        public let startedAt: Date?
        public let completedAt: Date?
        public let updatedAt: Date
    }

    /// 解析结果：根会话（`lead`）或某个子代理成员。
    public enum Address: Equatable, Sendable {
        case lead(conversationID: UUID)
        case member(Member)

        public var conversationID: UUID {
            switch self {
            case .lead(let conversationID):
                return conversationID
            case .member(let member):
                return member.conversationID
            }
        }
    }

    private let conversations: any ConversationManaging
    private let messages: any MessageManaging
    private let toolManager: any ToolManagerProviding

    public init(
        conversations: any ConversationManaging,
        messages: any MessageManaging,
        toolManager: any ToolManagerProviding
    ) {
        self.conversations = conversations
        self.messages = messages
        self.toolManager = toolManager
    }

    /// 沿 `parentConversationID` 上溯到根会话。
    public func treeRoot(for conversationID: UUID) async throws -> UUID {
        var current = conversationID
        var visited: Set<UUID> = []
        while true {
            guard visited.insert(current).inserted else {
                throw SubagentRegistryError.hierarchyCycle(current)
            }
            guard let conversation = await conversations.fetchConversation(id: current) else {
                throw SubagentRegistryError.conversationNotFound(current)
            }
            guard let parentID = conversation.parentConversationID else {
                return current
            }
            current = parentID
        }
    }

    /// 调用者所在树内的全部可寻址成员，按创建时间、名字稳定排序。
    public func members(inTreeOf conversationID: UUID) async throws -> [Member] {
        try await members(root: treeRoot(for: conversationID))
    }

    /// 按名字解析树内地址；`lead` 恒指向根会话。
    public func resolve(name: String, inTreeOf conversationID: UUID) async throws -> Address {
        let root = try await treeRoot(for: conversationID)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == SubagentNamePolicy.rootName {
            return .lead(conversationID: root)
        }
        let matches = try await members(root: root).filter { $0.name == trimmed }
        switch matches.count {
        case 0:
            throw SubagentRegistryError.unknownName(trimmed)
        case 1:
            return .member(matches[0])
        default:
            throw SubagentRegistryError.ambiguousName(trimmed)
        }
    }

    // MARK: - Derivation

    private func members(root: UUID) async throws -> [Member] {
        var jobsByID: [String: ToolJob] = [:]
        for job in toolManager.jobs(forConversationID: root)
        where job.toolCall.name == RunSubagentTool.toolName {
            jobsByID[job.id] = job
        }

        var seenJobIDs: Set<String> = []
        var members: [Member] = []
        for payload in SubagentTimeline.payloads(in: messages.messages(for: root)) {
            guard let name = payload.name,
                  payload.parentConversationID == root,
                  let job = jobsByID[payload.jobID],
                  seenJobIDs.insert(payload.jobID).inserted
            else { continue }
            guard let child = await conversations.fetchConversation(id: payload.childConversationID),
                  child.parentConversationID == root
            else { continue }
            members.append(
                Member(
                    name: name,
                    conversationID: payload.childConversationID,
                    parentConversationID: root,
                    jobID: job.id,
                    label: payload.label,
                    status: job.status,
                    createdAt: job.createdAt,
                    startedAt: job.startedAt,
                    completedAt: job.completedAt,
                    updatedAt: job.updatedAt
                )
            )
        }
        return members.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.name < rhs.name
        }
    }
}
