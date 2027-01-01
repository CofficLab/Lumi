import ProviderEditor
import KernelCore
import ProviderActivityBar
import ProviderChatSection
import ProviderDocsView
import ProviderContentView
import ProviderExternalFile
import ProviderRailView
import ProviderRootView
import ProviderStorage
import ProviderToolbar
import ProviderToolManager
import SwiftUI
import os
import LumiLoggingKit
struct DatabaseManagerPluginSupport {
    nonisolated static let verbose = false
    nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "DatabaseManagerPlugin")
}

/// DatabaseManager 的 KernelCore 入口，复用既有数据库连接、查询与 SQL 编辑体验。
@MainActor
public final class DatabaseManagerPlugin: SuperPlugin, SuperLog {
    public let id = "com.coffic.lumi.plugin.database-manager"
    public let order = 750
    public let dependencies = ["com.coffic.lumi.plugin.editor-host"]
    public let metadata = PluginMetadata(
        id: "com.coffic.lumi.plugin.database-manager",
        name: pluginLocalization.string("Database"),
        description: pluginLocalization.string("Database connections, SQL queries, schema inspection, and data editing."),
        category: .project,
        stage: .preview,
        policy: .disabledByDefault
    )

    public static let railTabID = "com.coffic.lumi.plugin.database-manager.sidebar"

    /// 默认禁用（`.disabledByDefault`）的插件会在启动目录装配时被实例化，
    /// 视图模型按需懒创建，避免未启用插件在启动路径构造 ViewModel。
    private var viewModelStorage: DatabaseViewModel?

    private var viewModel: DatabaseViewModel {
        if let viewModelStorage { return viewModelStorage }
        let created = DatabaseViewModel()
        viewModelStorage = created
        return created
    }

    /// 测试观察点：尚未真正启用插件时保持 nil，证明未提前构造重对象。
    var hasCreatedViewModelForTesting: Bool { viewModelStorage != nil }

    public init() {}

    public func onRegister(kernel: KernelCoreContainer) throws {
        if let docs = kernel.resolveProvider((any DocsViewProviding).self) {
            docs.addAbout(DocsEntry(id: id, name: metadata.name) { AboutView() })
            docs.addManual(DocsEntry(id: id, name: metadata.name) { DatabaseManagerManualView() })
        }
    }

    public func onBoot(kernel: KernelCoreContainer) throws {
        viewModel.embeddedEditorProvider = kernel.resolveProvider(EditorEmbeddedEditorProviding.self)
        try installEditorContributions(kernel: kernel)
        let contentView = kernel.resolveProvider((any ContentViewProviding).self)
        let chat = kernel.resolveProvider((any ChatSectionProviding).self)
        let railView = kernel.resolveProvider((any RailViewProviding).self)
        let rootView = kernel.resolveProvider((any RootViewProviding).self)
        let toolbar = kernel.resolveProvider((any ToolbarProviding).self)
        let pluginID = id
        let railWidthStore = kernel
            .resolveProvider((any StorageProviding).self)
            .map { storage in
                FileRailViewWidthStore(
                    fileURL: storage
                        .pluginDataDirectory(for: pluginID)
                        .appendingPathComponent("rail-view-width.plist", isDirectory: false)
                )
            }
        railView?.addTabs([
            RailTabItem(
                id: Self.railTabID,
                category: .project,
                title: metadata.name,
                systemImage: "cylinder.split.1x2",
                order: order
            ) {
                SidebarView(viewModel: self.viewModel)
            },
        ])
        kernel.resolveProvider((any ActivityBarProviding).self)?.addItems([
            ActivityBarItem(
                id: "\(id).entry",
                title: metadata.name,
                systemImage: "cylinder.split.1x2",
                order: order,
                ownerPluginID: id
            ) { state in
                if state == .activated {
                    toolbar?.setVisibleCategories([.global])
                    railView?.setVisibleTabID(Self.railTabID)
                    rootView?.setRailViewVisible(railView?.hasVisibleTabs ?? false)
                    railView?.activateWidthProfile(
                        ownerID: pluginID,
                        recommended: RailViewWidth(minWidth: 260, idealWidth: 320, maxWidth: 460),
                        store: railWidthStore
                    )
                    chat?.setVisible(false)
                    rootView?.setContentHeaderViewHidden(true)
                    contentView?.setContentView(
                        AnyView(DatabaseManagerV2Workspace(viewModel: self.viewModel))
                    )
                    toolbar?.addToolbarItems([
                        ToolbarItem(id: "\(self.id).title", title: self.metadata.name, placement: .center, category: .global, order: 0) {
                            Text(self.metadata.name).font(.headline)
                        },
                    ])
                } else {
                    toolbar?.setVisibleCategories(Set(ToolbarItemCategory.allCases))
                    railView?.setVisibleCategories(Set(RailViewCategory.allCases))
                    rootView?.setRailViewVisible(railView?.hasVisibleTabs ?? false)
                    railView?.deactivateWidthProfile(ownerID: pluginID)
                    chat?.setVisible(true)
                    rootView?.setContentHeaderViewHidden(false)
                    toolbar?.removeToolbarItems(ids: ["\(self.id).title"])
                }
            },
        ])
        kernel.resolveProvider((any ExternalFileOpening).self)?.registerHandler(pluginID: id) { url in
            self.openSQLiteDatabase(url)
        }
        let tools = kernel.resolveProvider((any ToolManagerProviding).self)
        tools?.add(DatabaseListConnectionsV2Tool(), pluginID: id)
        tools?.add(DatabaseDescribeSchemaV2Tool(), pluginID: id)
        tools?.add(DatabaseReadonlyQueryV2Tool(), pluginID: id)
        tools?.add(DatabaseSampleTableV2Tool(), pluginID: id)
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        try withdrawEditorContributions(kernel: kernel)
        let activityBar = kernel.resolveProvider((any ActivityBarProviding).self)
        let wasActive = activityBar?.activeItemID == "\(id).entry"
        activityBar?.removeItems(ids: ["\(id).entry"])
        if wasActive {
            kernel.resolveProvider((any RailViewProviding).self)?.deactivateWidthProfile(ownerID: id)
            kernel.resolveProvider((any RailViewProviding).self)?.setVisibleCategories(Set(RailViewCategory.allCases))
            kernel.resolveProvider((any ChatSectionProviding).self)?.setVisible(true)
            kernel.resolveProvider((any RootViewProviding).self)?.setContentHeaderViewHidden(false)
        }
        kernel.resolveProvider((any RailViewProviding).self)?.removeTabs(ids: [Self.railTabID])
        if wasActive {
            let railView = kernel.resolveProvider((any RailViewProviding).self)
            kernel.resolveProvider((any RootViewProviding).self)?.setRailViewVisible(railView?.hasVisibleTabs ?? false)
        }
        kernel.resolveProvider((any ContentViewProviding).self)?.setContentView(nil)
        kernel.resolveProvider((any ToolbarProviding).self)?.removeToolbarItems(ids: ["\(id).title"])
        kernel.resolveProvider((any ExternalFileOpening).self)?.unregisterHandlers(pluginID: id)
        let tools = kernel.resolveProvider((any ToolManagerProviding).self)
        tools?.remove(id: DatabaseListConnectionsV2Tool.toolName)
        tools?.remove(id: DatabaseDescribeSchemaV2Tool.toolName)
        tools?.remove(id: DatabaseReadonlyQueryV2Tool.toolName)
        tools?.remove(id: DatabaseSampleTableV2Tool.toolName)
        viewModelStorage?.embeddedEditorProvider = nil
    }

    public func onEnable(kernel: KernelCoreContainer) async throws {
        try installEditorContributions(kernel: kernel)
        viewModel.embeddedEditorProvider = kernel.resolveProvider(EditorEmbeddedEditorProviding.self)
    }

    public func onDisable(kernel: KernelCoreContainer) async throws {
        try withdrawEditorContributions(kernel: kernel)
        viewModelStorage?.embeddedEditorProvider = nil
    }

    public func onUnregister(kernel: KernelCoreContainer) throws {
        kernel.resolveProvider((any DocsViewProviding).self)?.removeEntries(id: id)
    }

    private func installEditorContributions(kernel: KernelCoreContainer) throws {
        guard let editor = kernel.resolveProvider(EditorProviding.self) else {
            throw KernelCoreError.providerNotRegistered(type: EditorProviding.self)
        }
        let bundle = EditorContributionBundle(
            pluginID: id,
            languages: [
                EditorLanguageContribution(
                    language: DatabaseSQLLanguageSupport.descriptor,
                    grammar: DatabaseSQLGrammarProvider()
                ),
            ]
        )
        try editor.extensions.installBundle(for: id, with: bundle.stamped(pluginID: id, generation: 1))
    }

    private func withdrawEditorContributions(kernel: KernelCoreContainer) throws {
        guard let editor = kernel.resolveProvider(EditorProviding.self) else { return }
        try editor.extensions.installBundle(for: id, with: nil)
    }

    private func openSQLiteDatabase(_ url: URL) -> Bool {
        guard ["sqlite", "sqlite3", "db"].contains(url.pathExtension.lowercased()) else { return false }
        let path = url.path
        let config = viewModel.configs.first(where: { $0.type == .sqlite && $0.database == path })
            ?? DatabaseConfig(name: url.deletingPathExtension().lastPathComponent, type: .sqlite, database: path)
        if !viewModel.configs.contains(where: { $0.id == config.id }) {
            try? viewModel.addConfig(config)
        }
        Task { await viewModel.connect(config: config) }
        return true
    }
}

@MainActor
private struct DatabaseManagerV2Workspace: View {
    @ObservedObject var viewModel: DatabaseViewModel

    var body: some View {
        DatabaseWorkspaceView(viewModel: viewModel)
            .frame(minWidth: 640)
    }
}
