import Foundation
import KernelCore
import KitAgentTool
import os
import ProviderConversation
import ProviderProject
import ProviderSettingView
import ProviderStorage
import ProviderToolManager
import ProviderAgentLoop
import ProviderLifecycleHooks
import ProviderMessage
import ProviderMessageRendering
import LumiLoggingKit
import SwiftUI

/// 工具管理插件。
@MainActor
public final class PluginToolManager: SuperPlugin, AsyncSuperPlugin, PluginDataMigrating, SuperLog {
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi.plugin.tool-manager", category: "Plugin")
    public nonisolated static let emoji = "🔧"
    nonisolated static let verbose = false

    public let id = "com.coffic.lumi.plugin.tool-manager"
    public let legacyDataDirectoryNames = ["ToolManager"]
    public let order = 6
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.tool-manager",
        name: "Plugin Tool Manager",
        description: "",
        category: .core,
        stage: .stable,
        policy: .alwaysOn
    )

    /// 本插件装配的 ToolManager 实现（设置视图读取）。
    private var service: ToolManager?
    private var agentLoopToolCallsObserver: ToolCallsObserver?

    /// 后台任务登记表：跨回合存活的进程由它管理，不走 ToolJob 事件通道。
    private var backgroundTaskRegistry: BackgroundTaskRegistry?

    /// 后台任务完成通知的投递协调器。
    private var backgroundTaskNotificationCoordinator: BackgroundTaskNotificationCoordinator?

    /// 登记表完成事件的观察者 ID（注销用）。
    private var backgroundTaskObserverID: UUID?

    /// 设置页入口 id（onShutdown 时撤回）。
    private let settingsEntryID = "com.coffic.lumi.plugin.tool-manager.tools"

    public init() {}

    public func onBoot(kernel: KernelCoreContainer) throws {
        let service = ToolManager()
        self.service = service

        // 1. 初始化插件自己的调用记录存储。
        if let storage = kernel.resolveProvider((any StorageProviding).self) {
            let databaseRootURL = storage.pluginDataDirectory(for: id)
            let store = ProviderToolManager.ToolCallRecordStore(databaseRootURL: databaseRootURL)
            service.recordStore = store
            if Self.verbose {
                Self.logger.info("\(Self.t)created record store at \(databaseRootURL.path)")
            }

            let jobStore = ProviderToolManager.ToolJobRecordStore(databaseRootURL: databaseRootURL)
            service.jobRecordStore = jobStore
            if Self.verbose {
                let jobStoreURL = jobStore.directory.appendingPathComponent("tool_jobs.sqlite")
                Self.logger.info("\(Self.t)created job store at \(jobStoreURL.path)")
            }

            // 后台任务的输出文件与状态都落在插件自己的数据目录里。
            let registry = BackgroundTaskRegistry(rootDirectory: databaseRootURL)
            service.backgroundTaskRegistry = registry
            self.backgroundTaskRegistry = registry
            // 登记表同时作为内核 Provider 暴露：兄弟插件（如 PluginSubagent
            // 的后台子代理）经内核解析复用同一套登记/通知机制。
            try kernel.registerProvider(BackgroundTaskRegistry.self, registry)
            if Self.verbose {
                Self.logger.info("\(Self.t)created background task registry at \(databaseRootURL.path)")
            }
        }

        // 2. 注册内置工具。
        let project = kernel.resolveProvider((any ProjectProviding).self)
        service.registerBuiltinTools(workspaceRootProvider: { [weak project] in
            project?.workspaceRoot
        })

        // 3. 替换默认 ToolManagerProviding 实现。
        kernel.unregisterProvider((any ToolManagerProviding).self)
        try kernel.registerProvider((any ToolManagerProviding).self, service)

        // 3.5 注册后台任务卡片渲染器。order 由插件 order 派生，确保通知消息
        // 不被通用渲染器接管。
        if let rendering = kernel.resolveProvider((any MessageRenderingProviding).self) {
            rendering.register(
                BackgroundTaskCardRenderer.item(
                    order: order + 300,
                    registryProvider: { [weak self] in
                        self?.backgroundTaskRegistry
                    }
                )
            )
        } else {
            Self.logger.warning(
                "\(Self.t)MessageRenderingProviding not resolved, background task card renderer skipped"
            )
        }

        // 4. 设置界面注入「Tools」入口。
        if let settings = kernel.resolveProvider((any SettingViewProviding).self) {
            settings.addEntries([
                SettingEntryItem(
                    id: settingsEntryID,
                    title: pluginLocalization.string("Tools"),
                    systemImage: "wrench.and.screwdriver",
                    order: 6
                ) { [weak service] in
                    if let service {
                        let capability = ToolManagerCapabilityAdapter(
                            manager: service,
                            store: service.recordStore
                        )
                        let viewModel = ToolManagerViewModel(capability: capability)
                        ToolManagerSettingsView(viewModel: viewModel)
                    } else {
                        EmptyView()
                    }
                },
            ])
        } else {
            Self.logger.warning("\(Self.t)SettingViewProviding not resolved, settings entry skipped")
        }

        if Self.verbose {
            Self.logger.info("\(Self.t)registered ToolManagerService with \(service.allTools().count) builtin tools")
        }
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        agentLoopToolCallsObserver?.cancel()
        agentLoopToolCallsObserver = nil
        if let settings = kernel.resolveProvider((any SettingViewProviding).self) {
            settings.removeEntries(ids: [settingsEntryID])
        }
        kernel.resolveProvider((any MessageRenderingProviding).self)?
            .unregister(id: BackgroundTaskNotification.rendererID)
        // 应用退出时终止仍在运行的后台任务，避免留下孤儿进程。
        if let registry = backgroundTaskRegistry {
            Task { [weak self] in
                if let observerID = await self?.backgroundTaskObserverID {
                    await registry.removeObserver(observerID)
                }
                let stopped = await registry.stopAll()
                if stopped > 0 {
                    Self.logger.info("\(Self.t)stopped \(stopped) background task(s) on shutdown")
                }
                self?.backgroundTaskRegistry = nil
                self?.backgroundTaskNotificationCoordinator = nil
            }
        }
        backgroundTaskNotificationCoordinator = nil
        // 退出前把 ToolJob 的有序持久化链落盘：终态快照若不等待就释放，
        // 快速重启会把已成功的 Job 恢复成 failed，丢掉结果（#1164）。
        service?.toolExecutionManager.drainPersistenceOnShutdown()
        // 退出前同步冲刷调用记录缓冲：不足一批的记录只存在缓冲里，不落库
        // 会在退出后永久丢失（#1163）。store actor 不占主线程，阻塞等待安全。
        if let recordStore = service?.recordStore {
            let semaphore = DispatchSemaphore(value: 0)
            Task.detached {
                await recordStore.stopFlushTask()
                semaphore.signal()
            }
            semaphore.wait()
        }
        service = nil
        // 内核会按插件归属自动撤回 onBoot 注册的 Provider。
    }

    /// 异步关闭：后台任务停止、Job 持久化合并队列排空、调用记录缓冲冲刷全部用 `await`
    /// 完成，不用信号量阻塞 MainActor（`AsyncSuperPlugin` 由内核优先调用，并自带超时保护）。
    public func onShutdownAsync(kernel: KernelCoreContainer) async throws {
        agentLoopToolCallsObserver?.cancel()
        agentLoopToolCallsObserver = nil
        if let settings = kernel.resolveProvider((any SettingViewProviding).self) {
            settings.removeEntries(ids: [settingsEntryID])
        }
        kernel.resolveProvider((any MessageRenderingProviding).self)?
            .unregister(id: BackgroundTaskNotification.rendererID)

        backgroundTaskNotificationCoordinator = nil
        if let registry = backgroundTaskRegistry {
            if let observerID = backgroundTaskObserverID {
                await registry.removeObserver(observerID)
            }
            let stopped = await registry.stopAll()
            if stopped > 0 {
                Self.logger.info("\(Self.t)stopped \(stopped) background task(s) on shutdown")
            }
        }
        backgroundTaskObserverID = nil
        backgroundTaskRegistry = nil

        if let executionManager = service?.toolExecutionManager {
            await executionManager.drainPersistenceAsync()
        }
        if let recordStore = service?.recordStore {
            await recordStore.stopFlushTask()
        }
        service = nil
        // 内核会按插件归属自动撤回 onBoot 注册的 Provider。
    }

    /// ToolManager 是工具调用事件的消费者；AgentLoop 只负责发布 LLM 结果。
    public func onReady(kernel: KernelCoreContainer) throws {
        guard let agentLoop = kernel.resolveProvider((any AgentLoopProviding).self),
              let conversationManager = kernel.resolveProvider((any ConversationManaging).self),
              let messages = kernel.resolveProvider((any MessageManaging).self),
              let service else {
            Self.logger.error("\(Self.emoji)无法建立 AgentLoop → ToolManager 事件订阅")
            return
        }
        service.conversationManager = conversationManager

        agentLoopToolCallsObserver = ToolCallsObserver(
            agentLoop: agentLoop,
            conversations: conversationManager,
            service: service
        )

        // 后台任务完成通知：登记表产生完成事件 → 协调器投递通知 → 模型被唤醒。
        if let registry = backgroundTaskRegistry {
            let coordinator = BackgroundTaskNotificationCoordinator(
                agentLoop: agentLoop,
                messages: messages,
                registry: registry
            )
            backgroundTaskNotificationCoordinator = coordinator

            // 登记表的完成事件 → 协调器。观察者注册是 actor 隔离的，
            // 因此放到 Task 里完成；协调器是强引用，不会随 Task 结束丢失。
            Task { @MainActor [weak self] in
                let observerID = await registry.addObserver { event in
                    guard case .finished(let record) = event else { return }
                    Task { @MainActor in
                        coordinator.handle(record)
                    }
                }
                self?.backgroundTaskObserverID = observerID
            }

            // 回合结束 → 排空排队中的通知（忙路径）。
            if let hooks = kernel.resolveProvider((any LifecycleHooksProviding).self) {
                hooks.addTurnFinishedHook { context in
                    guard context.endReason == .completed else { return }
                    coordinator.handleTurnFinished(conversationID: context.conversationID)
                }
            } else {
                Self.logger.warning(
                    "\(Self.t)LifecycleHooksProviding not resolved, busy-path background notifications will not drain"
                )
            }
        }
    }
}
