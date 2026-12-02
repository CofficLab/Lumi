import os
import Foundation
import KernelCore
import KitLLM
import LumiLoggingKit
import ProviderConversation
import ProviderLifecycleHooks
import ProviderLLMManager
import ProviderMessage
import ProviderSettingView
import ProviderStorage
import ProviderProject
import ProviderToolManager
import SwiftUI

/// 记忆插件：把重要信息持久化到记忆系统，供 Agent 在后续对话中调用。
///
/// 复刻自旧版 `Plugins/MemoryPlugin`：
/// - 存储目录遵循 Storage 约定：`<数据根目录>/Memory`；
/// - 注册 4 个 Agent 工具：save_memory / recall_memory / list_memories / delete_memory；
/// - 记忆文件为 Markdown（frontmatter 元数据 + 正文），按 global/projects 分目录。
/// - 在设置视图中注册「记忆」入口，左侧列表 + 右侧详情形式。
@MainActor
public final class MemoryPlugin: SuperPlugin, PluginDataMigrating, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.memory", category: "Memory")

    /// 保持旧版插件 ID。
    public let id = "com.coffic.lumi.plugin.memory"
    public let legacyDataDirectoryNames = ["Memory"]
    public let order = 89
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.memory",
        name: "Memory",
        description: "",
        category: .chat,
        stage: .stable,
        policy: .alwaysOn
    )

    private var storage: MemoryFileStorage?
    private var extractionScheduler: MemoryExtractionScheduler?
    private var lifecycleHooks: MemoryLifecycleHooks?
    private var willSendHookHandle: (any LifecycleHookHandle)?

    public init() {}

    /// 跳过指定会话下一次完成回合的自动抽取（#1321，对齐 ZCode 的
    /// `memoryExtraction: "skip"`）。显式记忆工具不受影响。
    public func skipNextAutomaticExtraction(for conversationID: UUID) {
        extractionScheduler?.skipNextExtraction(conversationID: conversationID)
    }

    public func onBoot(kernel: KernelCoreContainer) throws {
        guard let storageProvider = kernel.resolveProvider((any StorageProviding).self),
              let toolManager = kernel.resolveProvider((any ToolManagerProviding).self) else {
            Self.logger.error("\(Self.t)Failed to resolve StorageProviding, ToolManagerProviding from kernel")
            return
        }
        let memoryRoot = storageProvider.pluginDataDirectory(for: id)
        let storage = MemoryFileStorage(rootURL: memoryRoot)
        self.storage = storage

        let projectCapability = MemoryProjectCapabilityAdapter(
            project: kernel.resolveProvider((any ProjectProviding).self)
        )
        toolManager.add(SaveMemoryTool(storage: storage, projectCapability: projectCapability), pluginID: id)
        toolManager.add(RecallMemoryTool(storage: storage, projectCapability: projectCapability), pluginID: id)
        toolManager.add(ListMemoriesTool(storage: storage, projectCapability: projectCapability), pluginID: id)
        toolManager.add(DeleteMemoryTool(storage: storage, projectCapability: projectCapability), pluginID: id)

        registerAutomaticExtraction(kernel: kernel, storage: storage)

        // 注册设置入口
        if let settingView = kernel.resolveProvider((any SettingViewProviding).self) {
            settingView.addEntries([
                SettingEntryItem(
                    id: "\(id).settings",
                    title: pluginLocalization.string("Memories"),
                    systemImage: "brain",
                    order: 150
                ) {
                    MemorySettingsView(storage: storage)
                },
            ])
        }
    }

    /// 接线自动抽取与常驻索引（#1321）。
    ///
    /// 依赖缺失时只记录日志：四个显式工具与设置页仍可用，自动抽取是增强项。
    private func registerAutomaticExtraction(kernel: KernelCoreContainer, storage: MemoryFileStorage) {
        guard let hooks = kernel.resolveProvider((any LifecycleHooksProviding).self),
              let messages = kernel.resolveProvider((any MessageManaging).self),
              let conversations = kernel.resolveProvider((any ConversationManaging).self),
              let llm = kernel.resolveProvider((any LLMManaging).self) else {
            Self.logger.error("\(Self.t)缺少 LifecycleHooks / Message / Conversation / LLM Provider，自动记忆抽取未启用")
            return
        }

        let resident = MemoryResidentContext(
            storage: storage,
            snapshot: { await messages.messagesSnapshot(in: $0) },
            projectPath: { await conversations.fetchConversation(id: $0)?.projectPath }
        )
        let scheduler = MemoryExtractionScheduler(
            storage: storage,
            snapshot: { await messages.messagesSnapshot(in: $0) },
            resolveRoute: { conversationID in
                await Self.extractionRoute(conversationID: conversationID, conversations: conversations, llm: llm)
            },
            complete: { try await llm.complete($0) },
            didMutate: { resident.invalidate() }
        )
        let bridge = MemoryLifecycleHooks(scheduler: scheduler, resident: resident)

        extractionScheduler = scheduler
        lifecycleHooks = bridge
        hooks.addTurnStartedHook { [weak bridge] context in
            bridge?.turnStarted(context)
        }
        hooks.addTurnFinishedHook { [weak bridge] context in
            bridge?.turnFinished(context)
        }
        willSendHookHandle = hooks.addWillSendToLLMHook { [weak bridge] context in
            guard let bridge else { return context }
            return await bridge.willSendToLLM(context)
        }
    }

    /// 解析抽取路由：会话供应商声明的轻量模型优先，回退会话主模型；
    /// 都解析不到时不抽取（不跨供应商传数据，#1157）。
    private static func extractionRoute(
        conversationID: UUID,
        conversations: any ConversationManaging,
        llm: any LLMManaging
    ) async -> MemoryExtractionScheduler.Route? {
        let conversation = await conversations.fetchConversation(id: conversationID)
        let conversationModelID = conversation?.modelID.flatMap(LLMModelID.init(rawValue:))
        let mainRoute = conversationModelID.flatMap(llm.modelRoute(for:))
        let providerID = mainRoute?.providerID ?? conversation?.providerID ?? llm.selectedProviderID
        let utility = providerID.flatMap(llm.utilityModelRoute(for:))
        let route = MemoryExtractionRoute.resolve(
            utility: utility.map {
                MemoryExtractionRoute(providerID: $0.providerID, modelID: $0.modelID.modelID, modelName: $0.modelName)
            },
            main: mainRoute.map {
                MemoryExtractionRoute(providerID: $0.providerID, modelID: $0.modelID.modelID, modelName: $0.modelName)
            }
        )
        guard let route else { return nil }
        return MemoryExtractionScheduler.Route(
            providerID: route.providerID,
            modelID: route.modelID,
            modelName: route.modelName,
            projectPath: conversation?.projectPath
        )
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        willSendHookHandle?.cancel()
        willSendHookHandle = nil
        lifecycleHooks = nil
        extractionScheduler = nil

        guard let toolManager = kernel.resolveProvider((any ToolManagerProviding).self) else {
            Self.logger.error("\(Self.t)Failed to resolve ToolManagerProviding from kernel")
            return
        }
        toolManager.remove(id: "save_memory")
        toolManager.remove(id: "recall_memory")
        toolManager.remove(id: "list_memories")
        toolManager.remove(id: "delete_memory")

        // 撤回设置入口
        kernel.resolveProvider((any SettingViewProviding).self)?
            .removeEntries(ids: ["\(id).settings"])

        storage = nil
    }
}
