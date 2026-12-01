import Foundation
import KitAgentTool
import ProviderConversation
import ProviderMessage
import ProviderToolManager

/// 列出当前会话树里的子代理及其活动状态（#1328 Task 3）。
///
/// 委托卡片只呈现在 UI 时间线，模型看不到；本工具把 `SubagentRegistry`
/// 派生的成员渲染成一张紧凑表（名字、状态、耗时、可用方式、任务标签），
/// 让模型在再次委托或按名字引用之前先确认真实存在的子代理，而不是猜。
///
/// 只读无副作用：声明 `.parallelReadOnly`，子会话的只读工具过滤同样放行；
/// 也正因为无副作用，同一回合内与其他只读工具并发调用是安全的。
///
/// 失败一律 `throw ToolExecutionError`，由包装层标记 isError；树为空是
/// 合法的「成功但为空」，返回空结果文案。
public struct ListSubagentsTool: SuperAgentTool, @unchecked Sendable {
    public static let toolName = "list_subagents"

    private static let contactable = "contactable"
    private static let resumable = "resumable"

    public let name = Self.toolName

    public var executionCapability: ToolExecutionCapability { .parallelReadOnly }

    private let conversations: any ConversationManaging
    private let messages: any MessageManaging
    private let toolManager: any ToolManagerProviding

    /// 计算运行中耗时的时间源；测试注入固定时刻，生产取当前时间。
    private let now: @Sendable () -> Date

    @MainActor
    public init(
        conversations: any ConversationManaging,
        messages: any MessageManaging,
        toolManager: any ToolManagerProviding,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.conversations = conversations
        self.messages = messages
        self.toolManager = toolManager
        self.now = now
    }

    public func description(for language: LanguagePreference) -> String {
        """
        List the subagents in this conversation tree with their live status.

        Each child keeps the stable name it was given at delegation time (or \
        agent-1, agent-2, ... when omitted), and the conversation root is \
        addressable as "lead". Rows show the name, job status, elapsed time, \
        availability, and the task label. Availability is "contactable" while \
        the subagent's job is still active, and "resumable" once it has ended \
        (completed, failed, cancelled or timed out).

        Call this tool instead of guessing names from memory: before delegating \
        more work, before referring to a subagent by name, or whenever a \
        subagent's state matters. Only subagents of the current tree are \
        listed, and every status is read live on each call — do not reuse an \
        earlier result as if it were current.
        """
    }

    public func inputSchema(for language: LanguagePreference) -> [String: Any] {
        [
            "type": "object",
            "properties": [String: Any](),
            "required": [String](),
        ]
    }

    public func permissionRiskLevel(arguments: [String: ToolArgument]) -> CommandRiskLevel {
        .low
    }

    public func displayDescription(for arguments: [String: ToolArgument]) -> String {
        "List subagents"
    }

    /// 无会话上下文的入口：树以会话为锚点，缺上下文时直接失败。
    public func execute(arguments: [String: ToolArgument]) async throws -> String {
        throw ToolExecutionError.executionFailed(
            toolName: Self.toolName,
            reason: "list_subagents requires a conversation context."
        )
    }

    public func executeResult(
        context: ToolExecutionContext,
        arguments: [String: ToolArgument]
    ) async throws -> ToolCallResult {
        ToolCallResult(content: try await render(context: context))
    }

    // MARK: - Core

    @MainActor
    private func render(context: ToolExecutionContext) async throws -> String {
        let registry = SubagentRegistry(
            conversations: conversations,
            messages: messages,
            toolManager: toolManager
        )
        let members: [SubagentRegistry.Member]
        do {
            members = try await registry.members(inTreeOf: context.conversationID)
        } catch let error as SubagentRegistryError {
            let reason: String
            switch error {
            case .conversationNotFound(let id):
                reason = "The conversation \(id.uuidString) is no longer available, so the subagent tree cannot be resolved."
            case .hierarchyCycle:
                reason = "The conversation hierarchy contains a cycle, so the subagent tree cannot be resolved."
            case .unknownName:
                reason = "The subagent tree could not be listed: an internal name lookup failed unexpectedly."
            case .ambiguousName:
                reason = "The subagent tree could not be listed: the tree contains duplicate subagent names."
            }
            throw ToolExecutionError.executionFailed(toolName: Self.toolName, reason: reason)
        }

        guard !members.isEmpty else {
            return """
            No subagents in this conversation tree (root: \(SubagentNamePolicy.rootName)). Use run_subagent to delegate a task.
            """
        }

        let current = now()
        let rows = members.map { member in
            Row(
                name: member.name,
                status: member.status.rawValue,
                elapsed: Self.formatElapsed(Self.elapsed(of: member, now: current)),
                availability: member.status.isTerminal ? Self.resumable : Self.contactable,
                label: Self.singleLine(member.label)
            )
        }
        let noun = members.count == 1 ? "subagent" : "subagents"
        let header = "Subagent tree (\(members.count) \(noun), root: \(SubagentNamePolicy.rootName))"
        return header + "\n\n" + Self.table(rows: rows)
    }

    // MARK: - Formatting

    private struct Row {
        let name: String
        let status: String
        let elapsed: String
        let availability: String
        let label: String
    }

    /// 运行中算到当前时刻；终态优先 `completedAt`，缺失时退回 `updatedAt`；
    /// 尚未开始（`startedAt` 为 nil）从创建时间起算。
    private static func elapsed(of member: SubagentRegistry.Member, now: Date) -> TimeInterval {
        let start = member.startedAt ?? member.createdAt
        let end = member.status.isTerminal
            ? (member.completedAt ?? member.updatedAt)
            : now
        return max(0, end.timeIntervalSince(start))
    }

    /// 紧凑耗时：`45s` / `2m 14s` / `1h 05m`。
    static func formatElapsed(_ interval: TimeInterval) -> String {
        let seconds = max(0, Int(interval))
        if seconds < 60 {
            return "\(seconds)s"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            let remainder = seconds % 60
            return remainder == 0 ? "\(minutes)m" : "\(minutes)m \(String(format: "%02d", remainder))s"
        }
        let hours = minutes / 60
        let remainder = minutes % 60
        return remainder == 0 ? "\(hours)h" : "\(hours)h \(String(format: "%02d", remainder))m"
    }

    /// 标签压成单行，空标签回退与委托工具一致的默认文案。
    private static func singleLine(_ label: String) -> String {
        let line = label.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? "Subagent task" : line
    }

    /// 列对齐的紧凑表；任务标签在最后一列，不加右补白。
    private static func table(rows: [Row]) -> String {
        let nameWidth = max("name".count, rows.map(\.name.count).max() ?? 0)
        let statusWidth = max("status".count, rows.map(\.status.count).max() ?? 0)
        let elapsedWidth = max("elapsed".count, rows.map(\.elapsed.count).max() ?? 0)
        let availabilityWidth = max("availability".count, rows.map(\.availability.count).max() ?? 0)

        func pad(_ value: String, _ width: Int) -> String {
            value.padding(toLength: width, withPad: " ", startingAt: 0)
        }

        func line(_ name: String, _ status: String, _ elapsed: String, _ availability: String, _ label: String?) -> String {
            let base = pad(name, nameWidth) + "  "
                + pad(status, statusWidth) + "  "
                + pad(elapsed, elapsedWidth) + "  "
                + pad(availability, availabilityWidth)
            guard let label else { return base }
            return base + "  " + label
        }

        var lines = [line("name", "status", "elapsed", "availability", "task")]
        for row in rows {
            lines.append(
                line(row.name, row.status, row.elapsed, row.availability, row.label)
            )
        }
        return lines.joined(separator: "\n")
    }
}
