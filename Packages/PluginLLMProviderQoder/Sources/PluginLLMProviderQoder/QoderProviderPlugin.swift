import Foundation
import os
import SwiftUI
import KernelCore
import ProviderLLMManager
import ProviderChatSection
import ProviderConversation
import ProviderProject
import KitLLM
import LumiLoggingKit

/// Qoder（中国站）LLM 供应商装配插件。
///
/// 注册 `QoderProvider` 进 `LLMManaging`；当当前会话供应商为 Qoder 时，
/// 在聊天工具栏右侧显示 Qoder 胶囊按钮，点击弹出 PAT、CLI 与工具权限配置弹层（不进系统设置页）。
@MainActor
public final class QoderProviderPlugin: SuperPlugin, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.llm-provider.qoder", category: "Qoder")
    nonisolated public static let emoji = "🌀"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.llm-provider.qoder"
    public let order = 100
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.llm-provider.qoder",
        name: "Qoder 供应商",
        description: "复用 Qoder 中国站订阅额度作为 Lumi 聊天模型（PAT 鉴权，聊天工具栏配置入口）",
        category: .llm,
        stage: .preview,
        policy: .alwaysOn
    )

    private var toolbarItemID: String { "\(id).chat-toolbar" }
    private var provider: QoderProvider?
    private var toolbarState: QoderToolbarState?
    private var observerCancellations: [() -> Void] = []

    public init() {}

    public func onBoot(kernel: KernelCoreContainer) throws {
        guard let manager = kernel.resolveProvider((any LLMManaging).self) else {
            Self.logger.error("\(Self.t)Failed to resolve LLMManaging\(self.r("manager is nil"))")
            return
        }
        let provider = QoderProvider()
        provider.projectPathProvider = { [weak kernel] in
            guard let projects = kernel?.resolveProvider((any ProjectProviding).self) else { return nil }
            let raw = projects.workspaceRoot ?? projects.currentProject?.path
            guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return raw
        }
        try manager.register(provider)
        self.provider = provider

        registerToolbarEntry(kernel: kernel, manager: manager, provider: provider)

        // 已配置 PAT 时后台静默同步一次账号可见模型；失败保留静态基线模型池。
        if provider.hasApiKey(), provider.resolvedCLIPath() != nil {
            Task { [weak provider] in
                try? await provider?.refreshModels()
            }
        }
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        kernel.resolveProvider((any ChatSectionProviding).self)?.removeBarItem(id: toolbarItemID)
        observerCancellations.forEach { $0() }
        observerCancellations.removeAll()
        toolbarState = nil
        kernel.resolveProvider((any LLMManaging).self)?.unregister(id: QoderProvider.providerIDConstant)
        provider = nil
    }

    private func registerToolbarEntry(
        kernel: KernelCoreContainer,
        manager: any LLMManaging,
        provider: QoderProvider
    ) {
        let conversations = kernel.resolveProvider((any ConversationManaging).self)
        let state = QoderToolbarState(
            resolveProviderID: {
                let conversationPID = conversations.map { $0.providerID(for: $0.selectedConversationID) } ?? nil
                return QoderToolbarVisibility.effectiveProviderID(
                    conversationProviderID: conversationPID,
                    globalProviderID: manager.selectedProviderID
                )
            },
            checkHasPAT: { [weak provider] in provider?.hasApiKey() ?? false }
        )
        state.refresh()
        self.toolbarState = state

        if let conversations {
            let selectionHandle = conversations.addSelectedConversationObserver { [weak state] _ in
                state?.refresh()
            }
            observerCancellations.append { selectionHandle.cancel() }

            let conversationHandle = conversations.addConversationObserver { [weak state] event in
                switch event {
                case .selected, .providerChanged, .listChanged, .created, .updated:
                    state?.refresh()
                default:
                    break
                }
            }
            observerCancellations.append { conversationHandle.cancel() }
        }

        let managerHandle = manager.addObserver { [weak state] _ in
            state?.refresh()
        }
        observerCancellations.append { managerHandle.cancel() }

        if let chat = kernel.resolveProvider((any ChatSectionProviding).self) {
            chat.removeBarItem(id: toolbarItemID)
            chat.addBarItems([
                ChatSectionBarItem(
                    id: toolbarItemID,
                    order: order,
                    placement: .toolbarTrailing
                ) { [provider, state] in
                    QoderToolbarEntryView(state: state, provider: provider)
                },
            ])
        }
    }
}
