import Foundation
import ProviderAgentLoop
import ProviderLifecycleHooks
import Testing
@testable import PluginSubagent

/// #1328 Task 5：`SubagentInboxCoordinator` 的 followup 语义。
///
/// 契约：`followup` 在目标空闲/终态时立即起回合；目标正在跑回合时排队，
/// 等该回合到达终态后只启动一次；空闲且未被自动回复抑制的会话（用户可见的
/// 父会话）交给既有消息观察者唤醒，协调器不重复起回合；重复的终态事件与
/// 重复排队的同一条消息都只投递一次；`stop()` 撤回观察者并丢弃队列；挂起
/// 不是终态，不排空队列。
@MainActor
@Suite(.serialized)
struct SubagentInboxCoordinatorTests {

    @Test("空闲且被自动回复抑制的子会话收到 followup 立即起回合")
    func followupToIdleChildStartsTurn() async throws {
        let loop = ControlledAgentLoop()
        let child = UUID()
        loop.suppressed.insert(child)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        coordinator.scheduleFollowup(messageID: UUID(), in: child)

        try await loop.waitUntil { loop.runTurnCalls == [child] }
        #expect(coordinator.pendingCount == 0)
    }

    @Test("目标回合运行中时 followup 排队，回合结束才起新回合")
    func followupToRunningChildWaitsForTurnEnd() async throws {
        let loop = ControlledAgentLoop()
        let child = UUID()
        loop.suppressed.insert(child)
        loop.running.insert(child)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        coordinator.scheduleFollowup(messageID: UUID(), in: child)

        #expect(loop.runTurnCalls.isEmpty)
        #expect(coordinator.pendingCount(for: child) == 1)

        loop.running.remove(child)
        loop.emit(.completed(conversationID: child, turnID: UUID()))

        try await loop.waitUntil { loop.runTurnCalls == [child] }
        #expect(coordinator.pendingCount(for: child) == 0)
    }

    @Test("重复的终态事件与重复排队的同一条消息都只投递一次")
    func duplicateDeliveryGuard() async throws {
        let loop = ControlledAgentLoop()
        let child = UUID()
        loop.suppressed.insert(child)
        loop.running.insert(child)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        let messageID = UUID()
        coordinator.scheduleFollowup(messageID: messageID, in: child)
        coordinator.scheduleFollowup(messageID: messageID, in: child)
        #expect(coordinator.pendingCount(for: child) == 1)

        loop.running.remove(child)
        loop.emit(.completed(conversationID: child, turnID: UUID()))
        try await loop.waitUntil { loop.runTurnCalls == [child] }

        // 同一任务的第二次终态事件（显式停止与自然退出并发）不重复投递。
        loop.emit(.cancelled(conversationID: child, turnID: nil))
        loop.emit(.completed(conversationID: child, turnID: UUID()))
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(loop.runTurnCalls == [child])
    }

    @Test("忙碌的父会话在回合结束后排空 followup")
    func busyParentQueuesAndDrains() async throws {
        let loop = ControlledAgentLoop()
        let parent = UUID()
        loop.running.insert(parent)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        coordinator.scheduleFollowup(messageID: UUID(), in: parent)
        #expect(loop.runTurnCalls.isEmpty)
        #expect(coordinator.pendingCount(for: parent) == 1)

        loop.running.remove(parent)
        loop.emit(.completed(conversationID: parent, turnID: UUID()))

        try await loop.waitUntil { loop.runTurnCalls == [parent] }
    }

    @Test("空闲且未抑制的目标交给既有自动回复，不重复起回合")
    func idleNonSuppressedTargetDefersToAutoReply() async throws {
        let loop = ControlledAgentLoop()
        let parent = UUID()
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        coordinator.scheduleFollowup(messageID: UUID(), in: parent)

        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(loop.runTurnCalls.isEmpty)
        #expect(coordinator.pendingCount == 0)
    }

    @Test("被取消的回合结束后仍投递一次，之后不再重复")
    func cancelledTurnDrainsPendingOnce() async throws {
        let loop = ControlledAgentLoop()
        let child = UUID()
        loop.suppressed.insert(child)
        loop.running.insert(child)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)
        defer { coordinator.stop() }

        coordinator.scheduleFollowup(messageID: UUID(), in: child)
        loop.running.remove(child)
        loop.emit(.cancelled(conversationID: child, turnID: UUID()))

        try await loop.waitUntil { loop.runTurnCalls == [child] }
        loop.emit(.completed(conversationID: child, turnID: UUID()))
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(loop.runTurnCalls == [child])
    }

    @Test("stop 后撤回观察者并丢弃排队消息")
    func stopDropsQueueAndObserver() async throws {
        let loop = ControlledAgentLoop()
        let child = UUID()
        loop.suppressed.insert(child)
        loop.running.insert(child)
        let coordinator = SubagentInboxCoordinator(agentLoop: loop)

        coordinator.scheduleFollowup(messageID: UUID(), in: child)
        coordinator.stop()
        #expect(coordinator.pendingCount == 0)

        loop.running.remove(child)
        loop.emit(.completed(conversationID: child, turnID: UUID()))
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(loop.runTurnCalls.isEmpty)
    }
}

// MARK: - Helpers

/// 事件与运行状态全由测试驱动的 AgentLoop 假件。
@MainActor
private final class ControlledAgentLoop: AgentLoopProviding {
    var running: Set<UUID> = []
    var suppressed: Set<UUID> = []
    var runTurnCalls: [UUID] = []

    private var observers: [Int: (AgentLoopEvent) -> Void] = [:]
    private var nextObserverID = 0

    func addAgentLoopObserver(
        _ callback: @escaping (AgentLoopEvent) -> Void
    ) -> any AgentLoopObserverHandle {
        let id = nextObserverID
        nextObserverID += 1
        observers[id] = callback
        return ControlledObserverHandle { [weak self] in
            self?.observers[id] = nil
        }
    }

    func runTurn(in conversationID: UUID) async throws -> AgentLoopOutcome {
        runTurnCalls.append(conversationID)
        return .completed
    }

    func resumeTurn(
        in conversationID: UUID,
        request: AgentTurnResumeRequest
    ) async throws -> AgentLoopOutcome {
        .completed
    }

    func cancelTurn(in conversationID: UUID) {}

    func state(for conversationID: UUID) -> AgentLoopState {
        running.contains(conversationID) ? .running : .idle
    }

    func suspension(for conversationID: UUID) -> AgentLoopSuspension? { nil }

    func isRunning(for conversationID: UUID) -> Bool {
        running.contains(conversationID)
    }

    func currentTurnID(for conversationID: UUID) -> UUID? { nil }

    func isAutoReplySuppressed(for conversationID: UUID) -> Bool {
        suppressed.contains(conversationID)
    }

    func setAutoReplySuppressed(_ suppressed: Bool, for conversationID: UUID) {
        if suppressed {
            self.suppressed.insert(conversationID)
        } else {
            self.suppressed.remove(conversationID)
        }
    }

    func setLifecycleHooks(_ hooks: (any LifecycleHooksProviding)?) {}

    func emit(_ event: AgentLoopEvent) {
        for callback in observers.values {
            callback(event)
        }
    }

    func waitUntil(
        timeout: TimeInterval = 2,
        _ condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw WaitTimeoutError()
    }

    private struct WaitTimeoutError: Error {}
}

private final class ControlledObserverHandle: AgentLoopObserverHandle {
    private let onCancel: () -> Void

    init(_ onCancel: @escaping () -> Void) {
        self.onCancel = onCancel
    }

    func cancel() {
        onCancel()
    }
}
