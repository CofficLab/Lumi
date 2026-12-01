import Foundation
import ProviderAgentLoop

/// 会话树内的 followup 投递协调器（#1328 Task 5）。
///
/// `send_subagent_message` 的 `followup` 模式要求「现在就叫醒目标」：
///
/// - 目标空闲且**未被自动回复抑制**（用户可见的父会话）：消息插入本身就是
///   唤醒信号，既有消息观察者会起回合；协调器必须保持沉默，否则两个回合
///   同时开跑。
/// - 目标空闲且被抑制（`run_subagent` 托管的隐藏子会话）：自动回复不会触发，
///   由协调器显式 `runTurn`。
/// - 目标正在跑回合：入队，等该会话出现**终态**事件（completed / failed /
///   cancelled）后再起回合。挂起（suspended）不是终态，必须继续等。
///
/// ## 恰好一次
///
/// 每个消息 ID 只允许启动一次回合：入队时按 ID 去重，出队时登记进
/// `deliveredMessageIDs`。重复的终态事件（显式停止与自然退出并发）因此不会
/// 重复投递。回合启动后若又收到 followup，则等新一轮终态再排空——由
/// `startingConversations` 挡住「上一回合尚未退栈」时的重复启动。
///
/// 回合启动失败不自动重排：消息仍在目标转录里，失败的回合若自动重试会
/// 无限循环；发送方可以再次 followup。
@MainActor
public final class SubagentInboxCoordinator {
    /// 等待投递的一条 followup。
    public struct PendingMessage: Equatable, Sendable {
        public let messageID: UUID
        public let conversationID: UUID

        public init(messageID: UUID, conversationID: UUID) {
            self.messageID = messageID
            self.conversationID = conversationID
        }
    }

    private let agentLoop: any AgentLoopProviding
    private var observer: (any AgentLoopObserverHandle)?

    /// 按目标会话分组的待投递消息（按到达顺序）。
    private var queues: [UUID: [PendingMessage]] = [:]

    /// 已启动过回合的消息 ID——保证「恰好一次」。
    private var deliveredMessageIDs: Set<UUID> = []

    /// 已排入启动、但 `runTurn` 尚未返回的会话。
    private var startingConversations: Set<UUID> = []

    private var isStopped = false

    public init(agentLoop: any AgentLoopProviding) {
        self.agentLoop = agentLoop
        self.observer = agentLoop.addAgentLoopObserver { [weak self] event in
            self?.handle(event)
        }
    }

    // MARK: - 排程

    /// 为一条已写入目标转录的消息登记 followup。
    ///
    /// 调用时机在消息插入之后：消息本体由发送工具负责，协调器只负责
    /// 「何时起回合」。
    public func scheduleFollowup(messageID: UUID, in conversationID: UUID) {
        guard !isStopped, !deliveredMessageIDs.contains(messageID) else { return }

        if agentLoop.isRunning(for: conversationID) {
            enqueue(PendingMessage(messageID: messageID, conversationID: conversationID))
            return
        }
        if agentLoop.isAutoReplySuppressed(for: conversationID) {
            enqueue(PendingMessage(messageID: messageID, conversationID: conversationID))
            drain(conversationID: conversationID)
            return
        }
        // 空闲且未抑制：消息插入已由既有观察者唤醒目标，不重复起回合。
    }

    /// 队列里还没投递的通知总数（测试与工具栏徽标用）。
    public var pendingCount: Int {
        queues.values.reduce(0) { $0 + $1.count }
    }

    /// 指定会话的待投递消息数。
    public func pendingCount(for conversationID: UUID) -> Int {
        queues[conversationID]?.count ?? 0
    }

    /// 撤回观察者并丢弃排队消息；之后 `scheduleFollowup` 不再生效。
    public func stop() {
        guard !isStopped else { return }
        isStopped = true
        observer?.cancel()
        observer = nil
        queues.removeAll()
    }

    // MARK: - 事件

    private func handle(_ event: AgentLoopEvent) {
        switch event {
        case .completed(let conversationID, _),
             .failed(let conversationID, _, _),
             .cancelled(let conversationID, _):
            drain(conversationID: conversationID)
        case .started, .toolCallsReceived, .llmResponseReceived, .suspended, .resumed:
            // 挂起不是终态：回合还活着，必须继续等。
            break
        }
    }

    private func enqueue(_ message: PendingMessage) {
        if queues[message.conversationID]?.contains(where: { $0.messageID == message.messageID }) == true {
            return
        }
        queues[message.conversationID, default: []].append(message)
    }

    // MARK: - 排空

    private func drain(conversationID: UUID) {
        guard !isStopped,
              !startingConversations.contains(conversationID),
              let pending = queues[conversationID], !pending.isEmpty,
              !agentLoop.isRunning(for: conversationID)
        else { return }

        queues[conversationID] = nil
        let fresh = pending.filter { !deliveredMessageIDs.contains($0.messageID) }
        guard !fresh.isEmpty else { return }
        for message in fresh {
            deliveredMessageIDs.insert(message.messageID)
        }
        startTurn(in: conversationID)
    }

    private func startTurn(in conversationID: UUID) {
        startingConversations.insert(conversationID)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _ = try await self.agentLoop.runTurn(in: conversationID)
            } catch {
                // 回合未能启动：消息仍在目标转录里，不自动重排。
            }
            self.startingConversations.remove(conversationID)
            self.drain(conversationID: conversationID)
        }
    }
}
