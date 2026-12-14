import Combine
import Foundation
import os
import LumiLoggingKit
import ProviderProject

/// 项目视图模型，持有插件视图状态并暴露 Intent 给视图。
///
/// 职责：
/// - 缓存项目状态（经由 `ProjectsProjectCapability` 收窄的项目能力）供视图观察
/// - 暴露 Intent 方法供视图调用
/// - 调用 Store 持久化数据
///
/// 注意：项目列表和当前项目的唯一运行时来源是内核 Provider；ViewModel 通过
/// 插件自有的能力协议读写它，不直接持有 `ProjectProviding` 具体类型，
/// ViewModel 不向外提供另一套项目状态，只保存 Provider 的视图快照。
@MainActor
public final class ProjectsViewModel: ObservableObject, SuperLog {
    public nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "plugin.projects.viewmodel")
    public nonisolated static let emoji = "📊"
    public static var verbose = false

    // MARK: - Published State

    @Published public private(set) var projects: [ProjectEntry]
    @Published public private(set) var currentProject: ProjectEntry? {
        didSet {
            if Self.verbose {
                Self.logger.info("\(Self.t)currentProject 变化: \(oldValue?.name ?? "nil") → \(self.currentProject?.name ?? "nil")")
            }
        }
    }

    /// 各项目历史打开文件，key 为标准化后的项目路径。
    ///
    /// 由 Store 的变更通知驱动刷新；设置页长期存活，只在 `.task` 里读一次
    /// 快照会一直显示旧状态。
    @Published public private(set) var openedFilesByPath: [String: ProjectOpenedFiles] = [:]
    /// 打开文件记录是否已完成首次加载。
    @Published public private(set) var isLoadingOpenedFiles = true

    /// 存储状态修订号。
    ///
    /// 项目目录是否仍在磁盘上属于易变信息（目录可能被删除、外置硬盘可能被拔出）。
    /// 探测结果按路径缓存在 `ProjectStorageDetector` 中，缓存失效时必须让视图
    /// 重新读取，于是用这个修订号驱动重绘。
    @Published public private(set) var storageRevision = 0
    private var storageRefreshGeneration = 0

    // MARK: - Dependencies

    public let store: ProjectsStore
    private let projectCapability: any ProjectsProjectCapability
    private var openedFilesObserver: AnyCancellable?

    /// 启动后首次同步时从 Store 读出的持久化 lastUsed，按路径缓存。
    /// 内存快照为空时用它兜底，避免把历史使用时间重置为启动时刻（#476）。
    private var persistedLastUsedByPath: [String: Date]?

    // MARK: - Init

    init(store: ProjectsStore, projectCapability: any ProjectsProjectCapability) {
        if Self.verbose {
            Self.logger.info("\(Self.t)初始化开始")
        }

        self.store = store
        self.projectCapability = projectCapability
        // 运行时状态从项目能力读取；Store 只由 ProjectsPlugin 在启动时
        // 用于恢复 Provider，并在 Provider 事件后保存快照。
        self.projects = []
        self.currentProject = nil

        if Self.verbose {
            Self.logger.info("\(Self.t)初始化完成, 项目数量: \(self.projects.count), 当前项目: \(self.currentProject?.name ?? "nil")")
        }
    }

    // MARK: - Intents

    /// 刷新项目存储状态缓存，并递增修订号驱动视图重绘。
    ///
    /// 项目目录是否还在磁盘上会随外部操作变化（目录被删除、外置硬盘被拔出、
    /// 网络卷重新挂载）。探测在后台线程执行，完成后再次递增修订号驱动重绘；
    /// 视图 body 中的 `kind(for:)` 仅读缓存，不做同步 I/O。
    public func refreshStorageState() {
        ProjectStorageDetector.invalidateAll()
        storageRevision &+= 1
        storageRefreshGeneration &+= 1
        let generation = storageRefreshGeneration
        let paths = projects.map(\.path)
        guard !paths.isEmpty else { return }
        Task { @MainActor [weak self] in
            await ProjectStorageDetector.refresh(paths: paths)
            guard let self, self.storageRefreshGeneration == generation else { return }
            self.storageRevision &+= 1
        }
    }

    /// 订阅 Store 的打开文件变更，并完成首次加载。
    ///
    /// 设置页复用同一个 ViewModel 长期存活，必须跟随 Store 的写入刷新，
    /// 否则打开/关闭文件后仍显示首次进入时的快照。
    func startObservingOpenedFiles() {
        guard openedFilesObserver == nil else { return }
        openedFilesObserver = store.$openedFilesRevision
            .dropFirst()
            .sink { [weak self] _ in
                self?.reloadOpenedFiles()
            }
        reloadOpenedFiles()
    }

    private func reloadOpenedFiles() {
        openedFilesByPath = store.loadOpenedFiles()
        isLoadingOpenedFiles = false
    }

    /// 从项目能力同步插件所需的项目快照。
    ///
    /// 该方法只读取能力，不向 Provider 写回项目状态。
    func syncFromProvider(persist: Bool = true) {
        let previousByPath = Dictionary(
            uniqueKeysWithValues: projects.map { ($0.path, $0) }
        )
        let previousCurrentPath = currentProject?.path
        var syncedProjects = projectCapability.projects.map { info in
            ProjectEntry(
                name: info.name,
                path: info.path,
                language: info.language,
                lastUsed: previousByPath[info.path]?.lastUsed ?? persistedLastUsed(for: info.path) ?? Date()
            )
        }

        var newCurrent: ProjectEntry?
        if let info = projectCapability.currentProject {
            newCurrent = ProjectEntry(
                name: info.name,
                path: info.path,
                language: info.language,
                lastUsed: previousByPath[info.path]?.lastUsed ?? persistedLastUsed(for: info.path) ?? Date()
            )
        }

        // 选中/打开项目时推进其 lastUsed：仅在当前项目路径变化时推进一次，
        // 无关的 Provider 事件不得反复刷新时间（#476）。
        if let current = newCurrent, current.path != previousCurrentPath {
            let now = Date()
            newCurrent = ProjectEntry(
                name: current.name,
                path: current.path,
                language: current.language,
                lastUsed: now
            )
            if let index = syncedProjects.firstIndex(where: { $0.path == current.path }) {
                let entry = syncedProjects[index]
                syncedProjects[index] = ProjectEntry(
                    name: entry.name,
                    path: entry.path,
                    language: entry.language,
                    lastUsed: now
                )
            }
        }

        projects = syncedProjects
        currentProject = newCurrent

        if persist {
            persistAsync(projects: projects, currentProject: currentProject)
        }
    }

    /// 读取某路径持久化的 lastUsed；首次访问时从 Store 加载并按路径缓存。
    private func persistedLastUsed(for path: String) -> Date? {
        if persistedLastUsedByPath == nil {
            persistedLastUsedByPath = Dictionary(
                store.loadProjects().map { ($0.path, $0.lastUsed) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        return persistedLastUsedByPath?[path]
    }

    /// 选中项目：请求项目能力打开项目。
    public func select(_ project: ProjectEntry) {
        if Self.verbose {
            Self.logger.info("\(Self.t)select: \(project.name) @ \(project.path)")
        }

        openProject(at: project.path)
    }

    /// 添加项目
    @discardableResult
    public func add(path: String, select shouldSelect: Bool = false) throws -> ProjectEntry {
        if Self.verbose {
            Self.logger.info("\(Self.t)add: \(path), select: \(shouldSelect)")
        }

        let project = try store.add(path: path, to: projects)
        let projectInfo = ProjectInfo(name: project.name, path: project.path, language: project.language)

        if shouldSelect {
            // 先把 store 探测到的语言随条目入列，再打开（#477）：
            // 直接按路径 openProject 会让 Provider 为该路径补一个无语言的
            // 新条目，UI 上语言被显示为 Unknown。
            var providerProjects = projectCapability.projects
            if !providerProjects.contains(where: { $0.path == projectInfo.path }) {
                providerProjects.insert(projectInfo, at: 0)
                projectCapability.synchronizeProjects(providerProjects)
            }
            openProject(at: project.path)
        } else {
            var providerProjects = projectCapability.projects
            if !providerProjects.contains(where: { $0.path == projectInfo.path }) {
                providerProjects.insert(projectInfo, at: 0)
                projectCapability.synchronizeProjects(providerProjects)
            }
            // select:false 契约（add_project「不切换当前项目」）：即使当前无项目，
            // 也只入列、不自动打开，保持「无项目」选中态（#475）。
        }

        return project
    }

    /// 移除项目
    public func remove(_ project: ProjectEntry) {
        if Self.verbose {
            Self.logger.info("\(Self.t)remove: \(project.name) @ \(project.path)")
        }

        let wasCurrentProject = projectCapability.currentProject?.path == project.path
        let remaining = projectCapability.projects.filter { $0.path != project.path }
        projectCapability.synchronizeProjects(remaining)

        if wasCurrentProject {
            if let first = remaining.first {
                openProject(at: first.path, reason: .projectRemoved)
            } else {
                Task { @MainActor [projectCapability] in
                    await projectCapability.closeProject(reason: .projectRemoved)
                }
            }
        }
    }

    // MARK: - Cleanup

    /// 目录已从磁盘上消失的项目（可从列表中清理）。
    ///
    /// 只读 `ProjectStorageDetector` 的缓存，不做同步 I/O。缓存由
    /// `refreshStorageState()` 在弹层打开、应用回到前台时刷新，探测完成后
    /// `storageRevision` 自增，视图重绘时才能看到最新判定。
    public var missingProjects: [ProjectEntry] {
        projects.filter { ProjectStorageDetector.kind(for: $0.path).isCleanable }
    }

    /// 从列表中移除所有失效项目，返回移除数量。
    ///
    /// 只清理列表记录，磁盘上不删除任何文件。当前项目被清理时切到剩余第一个，
    /// 没有剩余则关闭项目——与单条 `remove(_:)` 的语义保持一致。
    @discardableResult
    public func removeMissingProjects() -> Int {
        let missingPaths = Set(missingProjects.map(\.path))
        guard !missingPaths.isEmpty else { return 0 }

        if Self.verbose {
            Self.logger.info("\(Self.t)清理失效项目: \(missingPaths.count) 个")
        }

        let removingCurrentProject = projectCapability.currentProject
            .map { missingPaths.contains($0.path) } ?? false
        let remaining = projectCapability.projects.filter { !missingPaths.contains($0.path) }
        projectCapability.synchronizeProjects(remaining)

        if removingCurrentProject {
            if let first = remaining.first {
                openProject(at: first.path, reason: .projectRemoved)
            } else {
                Task { @MainActor [projectCapability] in
                    await projectCapability.closeProject(reason: .projectRemoved)
                }
            }
        }

        return missingPaths.count
    }

    /// 设置当前项目路径
    public func setCurrentProjectPath(_ path: String) {
        if Self.verbose {
            Self.logger.info("\(Self.t)setCurrentProjectPath: \(path)")
        }

        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)

        // 空/空白路径 → "无项目"态
        guard !trimmed.isEmpty else {
            Task { @MainActor [projectCapability] in
                await projectCapability.closeProject(reason: .settingsChange)
            }
            return
        }

        // 标准化路径
        let normalized = ProjectsStore.normalizedPath(trimmed)

        // 查找已存在的项目
        if let existing = projectCapability.projects.first(where: { $0.path == normalized }) ?? projectCapability.projects.first(where: { $0.path == trimmed }) {
            openProject(at: existing.path, reason: .settingsChange)
            return
        }

        // 项目不在列表中：构造条目并选中（探测一次语言，供插件按项目类型筛选工具）
        openProject(at: normalized, reason: .settingsChange)
    }

    /// 便捷方法：通过路径添加项目
    @discardableResult
    public func addProject(path: String, select shouldSelect: Bool = false) throws -> ProjectEntry {
        try add(path: path, select: shouldSelect)
    }

    /// 便捷方法：通过 URL 添加并选项目
    public func addProject(url: URL) {
        _ = try? add(path: url.path, select: true)
    }

    private func openProject(at path: String, reason: ProjectChangeReason = .userSelected) {
        Task { @MainActor [projectCapability] in
            do {
                try await projectCapability.openProject(at: path, reason: reason)
            } catch {
                Self.logger.error("\(Self.t)打开项目失败: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Persistence

    /// 将当前状态快照异步写入磁盘。
    ///
    /// 写入是全量快照，通过 Store 的串行写入链落盘：此前每次同步各自派发
    /// 无序的 `Task.detached`，调度颠倒写入顺序时旧快照会把新状态覆盖回去，
    /// 重启后恢复出错误的当前项目（见 issue #193）。
    private func persistAsync(projects: [ProjectEntry], currentProject: ProjectEntry?) {
        store.saveSnapshot(projects: projects, currentProject: currentProject)
    }
}
