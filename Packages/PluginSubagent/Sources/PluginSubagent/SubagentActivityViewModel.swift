import Combine
import Foundation
import ProviderConversation
import ProviderMessage
import ProviderToolManager

/// 观察当前会话中 `run_subagent` Job 的运行状态，驱动 ChatToolbar 徽标与弹层。
///
/// 数据流与 ToolActivity 的 ViewModel 同构：订阅 ToolManagerProviding 的
/// Job 事件流与会话切换，只保留本插件工具的 Job。事件回调写回 `jobs`
/// 前比对当前选中会话与工具名，旧会话晚到事件、其他工具的事件都不会污染状态。
///
/// ## 分组与派生信息（#1328 Task 7）
///
/// - 注意力分组：等待用户回答、失败/超时的任务单列一组（等待用户排最前），
///   工具栏胶囊据此变色、弹层据此置顶（Task 8）。
/// - 子会话派生信息：委托卡片的载荷（父会话消息）提供名字与子会话；
///   当前工具、已完成工具数与待投递消息数分别来自子会话的 Job 列表与
///   投递协调器。载荷在每次刷新与 Job 事件时重建，不额外持有持久化状态。
@MainActor
final class SubagentActivityViewModel: ObservableObject {
    @Published private(set) var jobs: [ToolJob] = []
    /// 运行中任务的「当前时间」。
    ///
    /// 任务进入 `.running` 后可能长时间没有 output/progress 事件，界面没有
    /// 其它重绘来源，耗时就会停在旧值。定时器推进这个值，弹层才能持续刷新。
    @Published private(set) var now: Date

    private let conversations: any ConversationManaging
    private let toolManager: any ToolManagerProviding
    /// 委托卡片消息来源：缺席时名字与子会话派生信息显示为空。
    private let messages: (any MessageManaging)?
    /// 待投递消息来源：缺席时待投递数恒为 0。
    private let inbox: SubagentInboxCoordinator?
    private let dateProvider: () -> Date
    /// jobID → 委托卡片载荷（名字与子会话）。
    private var payloadsByJobID: [String: SubagentTimeline.Payload] = [:]
    private var tickTask: Task<Void, Never>?
    private var selectedConversationObserver: (any SelectedConversationObserverHandle)?
    private var jobObserver: (any ToolJobObserverHandle)?

    init(
        conversations: any ConversationManaging,
        toolManager: any ToolManagerProviding,
        messages: (any MessageManaging)? = nil,
        inbox: SubagentInboxCoordinator? = nil,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.conversations = conversations
        self.toolManager = toolManager
        self.messages = messages
        self.inbox = inbox
        self.dateProvider = dateProvider
        self.now = dateProvider()

        selectedConversationObserver = conversations.addSelectedConversationObserver { [weak self] _ in
            self?.refresh()
        }
        jobObserver = toolManager.addToolJobObserver { [weak self] event in
            self?.handle(event)
        }
        refresh()
    }

    func cancel() {
        selectedConversationObserver?.cancel()
        selectedConversationObserver = nil
        jobObserver?.cancel()
        jobObserver = nil
        tickTask?.cancel()
        tickTask = nil
    }

    /// 是否有运行中的任务在驱动计时刷新。
    var isTicking: Bool { tickTask != nil }

    var selectedConversationID: UUID? {
        conversations.selectedConversationID
    }

    /// 运行中（未达终态）的子代理委托，按创建时间排序。
    var activeSubagents: [ToolJob] {
        jobs.filter { !$0.status.isTerminal }
    }

    var activeCount: Int { activeSubagents.count }

    /// 已结束的子代理委托，最近结束的在前。
    var finishedSubagents: [ToolJob] {
        jobs
            .filter(\.status.isTerminal)
            .sorted {
                if $0.completedAt != $1.completedAt {
                    return ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt)
                }
                return $0.id > $1.id
            }
    }

    func refresh() {
        let conversationID = conversations.selectedConversationID
        if let conversationID {
            jobs = toolManager.jobs(forConversationID: conversationID).filter {
                $0.toolCall.name == RunSubagentTool.toolName
            }
        } else {
            jobs = []
        }
        rebuildPayloads(conversationID: conversationID)
        syncTicking()
    }

    // MARK: - 注意力分组（#1328 Task 7）

    /// 需要用户介入：等待回答、失败或超时（含「完成但结果报错」）。
    func needsAttention(_ job: ToolJob) -> Bool {
        if job.status == .waitingForUser { return true }
        return isFailed(job)
    }

    /// 需要用户介入的任务：等待用户的排最前，其余按创建时间。
    var attentionSubagents: [ToolJob] {
        jobs.filter(needsAttention).sorted { lhs, rhs in
            let lhsRank = lhs.status == .waitingForUser ? 0 : 1
            let rhsRank = rhs.status == .waitingForUser ? 0 : 1
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }

    var attentionCount: Int { attentionSubagents.count }

    /// 运行中、且不需要用户介入的任务。
    var runningSubagents: [ToolJob] {
        jobs.filter { !$0.status.isTerminal && !needsAttention($0) }
    }

    /// 已结束且不需要用户介入的任务，最近结束的在前。
    var recentlyFinishedSubagents: [ToolJob] {
        finishedSubagents.filter { !needsAttention($0) }
    }

    // MARK: - 子会话派生信息（#1328 Task 7）

    /// 树内名字：来自委托卡片载荷；旧卡片或载荷缺席时为 nil。
    func name(for job: ToolJob) -> String? {
        payload(for: job)?.name
    }

    /// 子会话 ID：来自委托卡片载荷。
    func childConversationID(for job: ToolJob) -> UUID? {
        payload(for: job)?.childConversationID
    }

    /// 子会话当前正在执行的工具：最近一条未终态的 Job。
    func currentTool(for job: ToolJob) -> String? {
        guard let childID = childConversationID(for: job) else { return nil }
        return toolManager.jobs(forConversationID: childID)
            .last(where: { !$0.status.isTerminal })?
            .toolCall.name
    }

    /// 子会话已完成的工具调用数。
    func completedToolCount(for job: ToolJob) -> Int {
        guard let childID = childConversationID(for: job) else { return 0 }
        return toolManager.jobs(forConversationID: childID).filter { $0.status.isTerminal }.count
    }

    /// 子会话待投递的同伴消息数（来自投递协调器；协调器缺席时为 0）。
    func pendingMessageCount(for job: ToolJob) -> Int {
        guard let childID = childConversationID(for: job) else { return 0 }
        return inbox?.pendingCount(for: childID) ?? 0
    }

    private func payload(for job: ToolJob) -> SubagentTimeline.Payload? {
        payloadsByJobID[job.id]
    }

    /// 从父会话的委托卡片消息重建「jobID → 载荷」映射。
    private func rebuildPayloads(conversationID: UUID?) {
        guard let conversationID, let messages else {
            payloadsByJobID = [:]
            return
        }
        var payloads: [String: SubagentTimeline.Payload] = [:]
        for message in messages.messages(for: conversationID) {
            guard let payload = SubagentTimeline.decodePayload(from: message.metadata) else { continue }
            payloads[payload.jobID] = payload
        }
        payloadsByJobID = payloads
    }

    /// 推进一次「当前时间」。定时器每秒调用；测试注入固定时钟后也可直接调用。
    func tick() {
        now = dateProvider()
    }

    /// 耗时显示用的时间区间。
    ///
    /// 运行中的任务以 `now` 为终点，静默期也能随时间增长；终态任务固定使用
    /// `completedAt`（缺失时退回最后一次事件时间），不再随时间变化。
    func elapsedDuration(for job: ToolJob) -> TimeInterval? {
        guard let startedAt = job.startedAt else { return nil }
        let end = job.completedAt ?? (job.status.isTerminal ? job.updatedAt : now)
        return max(0, end.timeIntervalSince(startedAt))
    }

    func formatDuration(_ value: TimeInterval) -> String {
        if value < 1 { return "<1s" }
        if value < 60 { return String(format: "%.1fs", value) }
        return String(format: "%.1fm", value / 60)
    }

    /// 委托标签：模型在 `description` 参数里给的短标签。
    func label(for job: ToolJob) -> String {
        guard let data = job.toolCall.arguments.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let description = object["description"] as? String,
              !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return pluginLocalization.string("Subagent task")
        }
        return description
    }

    /// 工具栏行标题：树内名字优先，旧卡片与载荷缺席时回退到任务标签。
    func rowTitle(for job: ToolJob) -> String {
        name(for: job) ?? label(for: job)
    }

    /// 胶囊色调（#1328 Task 8）：失败红 > 等待用户橙 > 运行中高亮 > 空闲。
    enum IndicatorTone: Equatable, Sendable {
        case idle
        case running
        case waiting
        case failure
    }

    var indicatorTone: IndicatorTone {
        if jobs.contains(where: isFailed) { return .failure }
        if jobs.contains(where: { $0.status == .waitingForUser }) { return .waiting }
        if !activeSubagents.isEmpty { return .running }
        return .idle
    }

    func statusTitle(for job: ToolJob) -> String {
        statusTitle(for: job.status)
    }

    func statusTitle(for status: ToolJobStatus) -> String {
        switch status {
        case .queued:
            return pluginLocalization.string("Queued")
        case .running:
            return pluginLocalization.string("Running")
        case .waitingForUser:
            return pluginLocalization.string("Waiting for you")
        case .cancelling:
            return pluginLocalization.string("Stopping")
        case .completed:
            return pluginLocalization.string("Completed")
        case .failed:
            return pluginLocalization.string("Failed")
        case .cancelled:
            return pluginLocalization.string("Cancelled")
        case .timedOut:
            return pluginLocalization.string("Timed out")
        }
    }

    /// 任务是否已结束（含执行抛异常与结构化错误结果两种失败形态）。
    func isFailed(_ job: ToolJob) -> Bool {
        switch job.status {
        case .failed, .timedOut:
            return true
        case .completed:
            return job.toolCall.result?.isError == true
        default:
            return false
        }
    }

    /// 只有存在运行中的任务时才启动计时，全部进入终态后立即停止。
    private func syncTicking() {
        if activeSubagents.isEmpty {
            tickTask?.cancel()
            tickTask = nil
        } else if tickTask == nil {
            tickTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.tick()
                }
            }
        }
    }

    private func handle(_ event: ToolJobEvent) {
        // 启动恢复是批量快照，直接重读当前会话的完整列表。
        if case .restored = event {
            refresh()
            return
        }

        let snapshot: ToolJob
        switch event {
        case .created(let job), .started(let job), .waitingForUser(let job):
            snapshot = job
        case .output(_, _, _, let job), .progress(_, _, let job):
            snapshot = job
        case .completed(_, _, let job), .failed(_, _, let job),
             .cancelled(_, _, let job), .timedOut(_, _, let job):
            snapshot = job
        case .restored:
            return
        }

        guard snapshot.conversationID == conversations.selectedConversationID,
              snapshot.toolCall.name == RunSubagentTool.toolName
        else { return }

        if let index = jobs.firstIndex(where: { $0.id == snapshot.id }) {
            jobs[index] = snapshot
        } else {
            jobs.append(snapshot)
        }
        jobs.sort {
            if $0.createdAt != $1.createdAt {
                return $0.createdAt < $1.createdAt
            }
            return $0.id < $1.id
        }
        rebuildPayloads(conversationID: snapshot.conversationID)
        syncTicking()
    }
}
