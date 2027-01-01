import Foundation
import ProviderLifecycleHooks

/// 回合结束系统通知钩子：在 `turnFinished` 时按结束原因发送应用通知。
///
/// - `isActive` 在插件关闭后返回 `false`，钩子不再发送通知；
/// - `isRetrying` 查询会话当前是否有自动重试已调度或正在执行；
/// - `notifier` 为通知发送器（测试可注入 no-op），动态读取插件当前值。
@MainActor
final class TurnFinishedNotificationHook {
    private let isActive: @MainActor () -> Bool
    private let isRetrying: @MainActor (UUID) -> Bool
    private let notifier: @MainActor (String, String, UUID) -> Void

    init(
        isActive: @escaping @MainActor () -> Bool,
        isRetrying: @escaping @MainActor (UUID) -> Bool,
        notifier: @escaping @MainActor (String, String, UUID) -> Void
    ) {
        self.isActive = isActive
        self.isRetrying = isRetrying
        self.notifier = notifier
    }

    /// 处理回合结束事件；插件未激活时不发送通知。
    func apply(to context: TurnLifecycleContext) {
        guard isActive() else { return }
        // 挂起不是终态：回合还活着，只是停在等用户回答或工具授权。
        // 此刻宣称「回合结束」是误报，且恢复后同一回合还会再发一次
        // 真正的终态通知（#787）。
        guard context.endReason != .suspended else { return }
        // 可重试失败（如网络抖动）的 `.failed` 同样不是终态：重试插件
        // 已经接管并会重启回合，成功后还会再发一次 `.completed`。
        // 此刻通知会让「背靠背的每次网络失败」都弹一次系统通知；
        // 等重试链收敛（成功 / 预算耗尽回落到 `.failed`）再通知。
        guard !isRetrying(context.conversationID) else { return }
        let (title, body) = Self.presentation(for: context.endReason?.rawValue ?? "completed")
        notifier(title, body, context.conversationID)
    }

    // MARK: - Presentation

    /// 按结束原因生成通知标题与正文（纯函数，可测试）。
    ///
    /// `resolve` 默认走插件本地化资源；测试可注入替身断言文案确实经过本地化。
    nonisolated static func presentation(
        for reason: String,
        resolve: (String) -> String = { pluginLocalization.string($0) }
    ) -> (title: String, body: String) {
        switch reason {
        case "completed":
            return (resolve("Task Completed"), resolve("Agent turn finished"))
        case "failed":
            return (resolve("Task Failed"), resolve("Agent turn failed"))
        case "cancelled":
            return (resolve("Task Cancelled"), resolve("Agent turn cancelled"))
        default:
            return (resolve("Turn Finished"), resolve("Agent turn finished"))
        }
    }
}
