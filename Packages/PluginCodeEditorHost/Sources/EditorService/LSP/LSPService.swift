import Foundation
import LumiLoggingKit
import SwiftUI
import LanguageClient
import LanguageServerProtocol
import os
import Combine

/// LSP 服务管理器
/// 基于 LanguageClient + LanguageServerProtocol + JSONRPC
/// 完全参考 CodeEdit 的 LSPService 架构
@MainActor
public final class LSPService: ObservableObject, SuperLog {
    
    /// 插件专用 Logger
    public nonisolated static let logger = Logger(subsystem: "com.coffic.lumi", category: "lsp.service")
    
    public static let shared = LSPService()
    public nonisolated static let emoji = "🔧"
    public nonisolated static let verbose: Bool = false
    
    // MARK: - Published State
    
    @Published public var currentDiagnostics: [Diagnostic] = []
    @Published public var isAvailable: Bool = false
    @Published public var activeLanguageId: String?
    @Published public var isInitializing: Bool = false
    
    // MARK: - Properties
    
    private var server: LanguageServer?
    private var currentURI: String?
    private var currentVersion: Int = 0
    private var projectRootPath: String?
    private var serverStartTask: Task<LanguageServer?, Never>?
    private var serverStartSignature: String?
    private var lifecycleGeneration: UInt64 = 0
    private var documentOpenGeneration: UInt64 = 0
    private var inFlightOpenURI: String?

    // 测试注入点：避免单测启动真实 LSP 进程。
    var ensureServerOverrideForTesting: (@MainActor (_ languageId: String, _ projectPath: String) async -> LanguageServer?)? = nil
    var diagnosticsFilterComputeForTesting: (@Sendable (
        _ diagnostics: [Diagnostic],
        _ readyBuildServerPath: String?
    ) async -> [Diagnostic])? = nil
    var serverFactoryForTesting: (@MainActor (
        _ languageId: String,
        _ config: LSPConfig.ServerConfig,
        _ projectPath: String,
        _ workspaceFolders: [LanguageServerProtocol.WorkspaceFolder]?,
        _ initializationOptions: LanguageServerProtocol.LSPAny?
    ) async throws -> LanguageServer)? = nil
    private var activeBuildServerPath: String?
    private var activeBuildServerKind: String?
    
    private var changeDebounceTask: Task<Void, Never>?
    private var pendingChanges: [LanguageServer.DocumentChange] = []
    private var latestDocumentSnapshot: String?
    private var diagnosticsStabilizationDeadline: Date?
    private var diagnosticsFilterSequence: UInt64 = 0
    private var diagnosticsFilterTask: Task<Void, Never>?
    
    public var onHover: ((String?) -> Void)?
    
    public init() {
        // 异步预热 LSP 配置缓存，不阻塞主线程
        // 首次 loadFile 时仍会通过 openDocument → checkAvailability(for:) 做精确检测
        Task {
            await LSPConfig.warmUpCacheInBackground()
        }
    }
    
    public private(set) var _editorExtensionRegistry: EditorExtensionRegistry?

    /// 注入编辑器扩展注册中心（由 Host 装配时调用）
    public func configureRegistry(_ registry: EditorExtensionRegistry) {
        _editorExtensionRegistry = registry
    }

    // MARK: - Debouncer (后台防抖)

    /// LSP 请求防抖器 — 避免快速连续触发导致主线程阻塞
    private let debouncer = LSPDebouncer()

    // MARK: - Availability
    
    /// 检查 LSP 可用性（使用缓存路径，不会 fork 进程）
    public func checkAvailability(for languageId: String? = nil) {
        if let languageId {
            let available = LSPConfig.serverConfig(for: languageId) != nil
            isAvailable = available
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.info("\(Self.t)LSP 可用性: \(languageId) = \(available ? "是" : "否")")
                }
            }
            return
        }

        // 不指定语言时，只做 O(1) 的缓存查找，不再遍历所有语言 fork 进程
        // 完整扫描由 init 中的 warmUpCacheInBackground() 异步完成
        let available = LSPConfig.registeredLanguageIds.contains {
            LSPConfig.serverConfig(for: $0) != nil
        }
        isAvailable = available
        if Self.verbose {
            if Self.verbose {
                            Self.logger.info("\(Self.t)LSP 可用性(任意语言) = \(available ? "是" : "否")")
            }
        }
    }
    
    // MARK: - Server Management
    
    public func startServer(for languageId: String, projectPath: String) async {
        _ = await ensureServer(for: languageId, projectPath: projectPath)
    }

    private func ensureServer(for languageId: String, projectPath: String) async -> LanguageServer? {
        if let ensureServerOverrideForTesting {
            return await ensureServerOverrideForTesting(languageId, projectPath)
        }
        let requestedBuildServerPath = Self.currentBuildServerPath(for: languageId, projectPath: projectPath)
        let requestedBuildServerKind = Self.currentBuildServerKind(for: languageId, projectPath: projectPath)
        if LSPServerLifecyclePolicy.canReuseExistingServer(
            hasServer: server != nil,
            activeLanguageId: activeLanguageId,
            requestedLanguageId: languageId,
            activeProjectPath: projectRootPath,
            requestedProjectPath: projectPath,
            activeBuildServerPath: activeBuildServerPath,
            requestedBuildServerPath: requestedBuildServerPath,
            activeBuildServerKind: activeBuildServerKind,
            requestedBuildServerKind: requestedBuildServerKind
        ) {
            return server
        }

        let signature = LSPServerLifecyclePolicy.startTaskSignature(
            languageId: languageId,
            projectPath: projectPath,
            buildServerPath: requestedBuildServerPath,
            buildServerKind: requestedBuildServerKind
        )

        let lifecycleAtEntry = lifecycleGeneration
        while let existingTask = serverStartTask {
            let matchesSignature = serverStartSignature == signature
            _ = await existingTask.value
            if serverStartTask == existingTask {
                serverStartTask = nil
                serverStartSignature = nil
            }
            guard lifecycleGeneration == lifecycleAtEntry, !Task.isCancelled else { return nil }
            if matchesSignature {
                return server
            }
        }

        let generation = lifecycleGeneration
        let task = Task<LanguageServer?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            return await self.startServerInternal(
                for: languageId,
                projectPath: projectPath,
                generation: generation
            )
        }
        serverStartTask = task
        serverStartSignature = signature
        let startedServer = await task.value
        if let currentTask = serverStartTask, currentTask == task {
            serverStartTask = nil
            serverStartSignature = nil
        }
        guard lifecycleGeneration == generation, !Task.isCancelled else {
            return nil
        }
        return startedServer
    }

    private func startServerInternal(
        for languageId: String,
        projectPath: String,
        generation: UInt64
    ) async -> LanguageServer? {
        // 不在此处调用 projectOpened — 由 EditorPanelService.refreshProjectContext() 统一负责。
        // 这里只检查 build context 是否已就绪（纯 O(1) 读取），避免重复触发 scheme 解析
        // 和 buildServer.json 生成。
        if let existing = server {
            if Self.verbose {
                Self.logger.info("\(Self.t)正在停止现有服务器")
            }
            try? await existing.shutdown()
            guard lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            server = nil
        }
        
        guard let config = LSPConfig.serverConfig(for: languageId)
            ?? Self.languageIntegrationCapability(for: languageId, projectPath: projectPath)?.serverConfig(
                for: languageId,
                projectPath: projectPath
            ) else {
            if Self.verbose {
                            Self.logger.warning("\(Self.t)未找到 \(languageId) 的服务器配置")
            }
            return nil
        }
        
        if Self.verbose {
            if Self.verbose {
                            Self.logger.info("\(Self.t)启动 \(languageId) 服务器，路径: \(config.execPath)")
            }
        }
        isInitializing = true
        activeLanguageId = languageId
        projectRootPath = projectPath
        
        let workspaceFolders = Self.makeWorkspaceFolders(for: languageId, projectPath: projectPath)
        let initializationOptions = Self.makeInitializationOptions(for: languageId, projectPath: projectPath)
        activeBuildServerPath = Self.buildServerPath(from: initializationOptions)
        activeBuildServerKind = Self.buildServerKind(from: initializationOptions)
        
        do {
            let newServer: LanguageServer
            if let serverFactoryForTesting {
                newServer = try await serverFactoryForTesting(
                    languageId,
                    config,
                    projectPath,
                    workspaceFolders,
                    initializationOptions
                )
            } else {
                newServer = try await LanguageServer.create(
                    languageId: languageId,
                    config: config,
                    workspacePath: projectPath,
                    workspaceFolders: workspaceFolders,
                    initializationOptions: initializationOptions
                )
            }
            newServer.onPublishDiagnostics = { [weak self, weak newServer] params in
                Task { @MainActor [weak self, weak newServer] in
                    guard let self, let newServer, self.server === newServer else { return }
                    self.handlePublishDiagnostics(params)
                }
            }
            newServer.onProgressUpdate = { [weak self] token, value in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.progressProvider.updateProgress(token: token, value: value)
                    self.objectWillChange.send()
                }
            }
            
            guard lifecycleGeneration == generation, !Task.isCancelled else {
                try? await newServer.shutdown()
                return nil
            }

            server = newServer
            isInitializing = false
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.info("\(Self.t)\(languageId) 服务器已初始化, workspaceFolders=\(workspaceFolders?.count ?? 0), hasInitOptions=\(initializationOptions != nil)")
                }
            }
            return newServer
        } catch {
            if Self.verbose {
                Self.logger.error("\(Self.t)启动服务器失败: \(error.localizedDescription)")
            }
            guard lifecycleGeneration == generation, !Task.isCancelled else { return nil }
            isInitializing = false
            activeLanguageId = nil
            return nil
        }
    }
    
    /// 为项目型语言服务生成 workspaceFolders
    public static func makeWorkspaceFolders(for languageId: String, projectPath: String) -> [LanguageServerProtocol.WorkspaceFolder]? {
        guard let capability = languageIntegrationCapability(for: languageId, projectPath: projectPath),
              let folders = capability.workspaceFolders(for: languageId, projectPath: projectPath),
              !folders.isEmpty else {
            return nil
        }
        return folders.map {
            LanguageServerProtocol.WorkspaceFolder(uri: $0.uri, name: $0.name)
        }
    }

    public static func makeInitializationOptions(for languageId: String, projectPath: String) -> LanguageServerProtocol.LSPAny? {
        guard let capability = languageIntegrationCapability(for: languageId, projectPath: projectPath),
              let options = capability.initializationOptions(for: languageId, projectPath: projectPath),
              !options.isEmpty else {
            return nil
        }
        return .hash(options.reduce(into: [String: LanguageServerProtocol.LSPAny]()) { result, entry in
            result[entry.key] = .string(String(describing: entry.value))
        })
    }

    static func currentBuildServerPath(for languageId: String, projectPath: String) -> String? {
        guard let capability = languageIntegrationCapability(for: languageId, projectPath: projectPath),
              let options = capability.initializationOptions(for: languageId, projectPath: projectPath) else {
            return nil
        }
        return LSPServerLifecyclePolicy.buildServerPath(from: options)
    }

    static func currentBuildServerKind(for languageId: String, projectPath: String) -> String? {
        guard let capability = languageIntegrationCapability(for: languageId, projectPath: projectPath),
              let options = capability.initializationOptions(for: languageId, projectPath: projectPath) else {
            return nil
        }
        return LSPServerLifecyclePolicy.buildServerKind(from: options)
    }

    static func buildServerPath(from initializationOptions: LanguageServerProtocol.LSPAny?) -> String? {
        guard case .hash(let values) = initializationOptions else { return nil }
        guard case .string(let buildServerPath)? = values["buildServerPath"] else { return nil }
        return LSPServerLifecyclePolicy.buildServerPath(from: ["buildServerPath": buildServerPath])
    }

    static func buildServerKind(from initializationOptions: LanguageServerProtocol.LSPAny?) -> String? {
        guard case .hash(let values) = initializationOptions else { return nil }
        guard case .string(let buildServerKind)? = values["buildServerKind"] else { return nil }
        return LSPServerLifecyclePolicy.buildServerKind(from: ["buildServerKind": buildServerKind])
    }
    
    // MARK: - Document Lifecycle
    
    public func setProjectRootPath(_ projectPath: String?) {
        projectRootPath = projectPath
        if Self.verbose {
            if Self.verbose {
                            Self.logger.info("\(Self.t)设置项目根目录: \(projectPath ?? "<nil>", privacy: .public)")
            }
        }
        if projectPath == nil {
            Self.projectContextCapability(for: nil)?.projectClosed()
        }
    }

    private static func projectContextCapability(for projectPath: String?) -> (any SuperEditorProjectContextCapability)? {
        LSPService.shared._editorExtensionRegistry?.projectContextCapability(for: projectPath)
    }

    private static func languageIntegrationCapability(
        for languageId: String,
        projectPath: String?
    ) -> (any SuperEditorLanguageIntegrationCapability)? {
        LSPService.shared._editorExtensionRegistry?.languageIntegrationCapability(
            for: languageId,
            projectPath: projectPath
        )
    }
    
    public func openDocument(uri: String, languageId: String, text: String, version: Int = 0) async {
        documentOpenGeneration &+= 1
        let openGeneration = documentOpenGeneration
        inFlightOpenURI = uri
        checkAvailability(for: languageId)
        if Self.verbose {
            Self.logger.info(
                "\(Self.t)openDocument: uri=\(uri, privacy: .public), languageId=\(languageId, privacy: .public), version=\(version)"
            )
        }

        guard let root = projectRootPath else {
            if documentOpenGeneration == openGeneration {
                inFlightOpenURI = nil
            }
            if Self.verbose {
                Self.logger.warning("\(Self.t)无项目根目录")
            }
            return
        }

        let startedServer = await ensureServer(for: languageId, projectPath: root)
        guard documentOpenGeneration == openGeneration, !Task.isCancelled, self.server === startedServer, let server = startedServer else {
            if documentOpenGeneration == openGeneration {
                inFlightOpenURI = nil
            }
            return
        }

        let previousURI = currentURI
        let canClosePreviousOnCurrentServer = previousURI != nil
            && previousURI != uri
            && activeLanguageId == languageId

        if let previousURI, previousURI != uri {
            if canClosePreviousOnCurrentServer {
                await closeDocumentOnServer(uri: previousURI, server: server)
                guard documentOpenGeneration == openGeneration, !Task.isCancelled, self.server === server else {
                    if documentOpenGeneration == openGeneration, inFlightOpenURI == uri {
                        inFlightOpenURI = nil
                    }
                    return
                }
            }
            clearLocalDocumentState(matching: previousURI)
        }

        guard documentOpenGeneration == openGeneration, !Task.isCancelled, self.server === server else {
            if documentOpenGeneration == openGeneration, inFlightOpenURI == uri {
                inFlightOpenURI = nil
            }
            return
        }

        inFlightOpenURI = nil
        currentURI = uri
        currentVersion = version
        latestDocumentSnapshot = text
        pendingChanges.removeAll()
        invalidateDiagnosticsFilter()
        currentDiagnostics = []

        do {
            try await server.openDocument(uri: uri, languageId: languageId, text: text, version: version)
        } catch {
            guard documentOpenGeneration == openGeneration, self.server === server, currentURI == uri else { return }
            if Self.verbose {
                Self.logger.error("\(Self.t)打开文档失败: \(error)")
            }
        }
    }

    public func closeDocument(uri: String) {
        if currentURI == uri || inFlightOpenURI == uri {
            documentOpenGeneration &+= 1
            inFlightOpenURI = nil
        }
        let server = server
        clearLocalDocumentState(matching: uri)
        guard let server else { return }
        Task {
            do {
                try await server.closeDocument(uri: uri)
            } catch {
                if Self.verbose {
                    Self.logger.error("\(Self.t)关闭文档失败: \(error)")
                }
            }
        }
    }

    private func closeDocumentOnServer(uri: String, server: LanguageServer) async {
        do {
            try await server.closeDocument(uri: uri)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)关闭旧文档失败: \(error)")
            }
        }
    }
    
    public func updateDocumentSnapshot(uri: String, text: String) {
        guard uri == currentURI else { return }
        latestDocumentSnapshot = text
    }
    
    public func documentDidChange(uri: String, range: LSPRange, text: String, version: Int) {
        guard uri == currentURI else { return }
        currentVersion = version
        pendingChanges.append(.init(range: range, text: text))

        changeDebounceTask?.cancel()
        changeDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 秒
            guard !Task.isCancelled else { return }
            await self?.flushChange(uri: uri)
        }
    }
    
    private func flushChange(uri: String) async {
        guard let server, uri == currentURI, !pendingChanges.isEmpty else { return }
        let openGeneration = documentOpenGeneration
        let changes = pendingChanges
        let snapshot = latestDocumentSnapshot
        let version = currentVersion
        do {
            try await server.documentDidChange(uri: uri, changes: changes, fullText: snapshot, version: version)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return }
            // 只移除已发送的条目：await 期间可能又有新编辑入队，removeAll 会把它们静默丢掉
            if pendingChanges.count >= changes.count {
                pendingChanges.removeFirst(changes.count)
            } else {
                pendingChanges.removeAll()
            }
        } catch {
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration else { return }
            if Self.verbose {
                            Self.logger.error("\(Self.t)发送变更失败: \(error)")
            }
        }
    }

    private func flushPendingChangesIfNeeded(uri: String, operation: String) async {
        guard uri == currentURI, !pendingChanges.isEmpty else { return }
        changeDebounceTask?.cancel()
        changeDebounceTask = nil
        if Self.verbose {
            if Self.verbose {
                            Self.logger.debug("\(Self.t)\(operation) 前同步待发送变更: \(self.pendingChanges.count) 条")
            }
        }
        await flushChange(uri: uri)
    }
    
    public func replaceDocument(uri: String, text: String, version: Int) {
        guard uri == currentURI else { return }
        currentVersion = version
        latestDocumentSnapshot = text
        pendingChanges.removeAll()
        changeDebounceTask?.cancel()
        changeDebounceTask = nil
        guard let server else { return }
        Task {
            do {
                try await server.documentDidChange(uri: uri, text: text, version: version)
            } catch {
                if Self.verbose {
                                    Self.logger.error("\(Self.t)替换文档失败: \(error)")
                }
            }
        }
    }

    public func documentDidSave(uri: String, text: String? = nil) {
        guard uri == currentURI else { return }
        diagnosticsStabilizationDeadline = Date().addingTimeInterval(1.2)
        if let text {
            latestDocumentSnapshot = text
        }
        guard let server else { return }
        Task {
            do {
                try await server.documentDidSave(uri: uri, text: text)
            } catch {
                if Self.verbose {
                                    Self.logger.error("\(Self.t)发送 didSave 失败: \(error)")
                }
            }
        }
    }
    
    // MARK: - LSP Features
    
    public func requestCompletion(uri: String, line: Int, character: Int) async -> [CompletionItem] {
        guard let server else { return [] }
        if uri == currentURI, !self.pendingChanges.isEmpty {
            self.changeDebounceTask?.cancel()
            self.changeDebounceTask = nil
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.debug("\(Self.t)补全前同步待发送变更: \(self.pendingChanges.count) 条")
                }
            }
            await self.flushChange(uri: uri)
        }
        do {
            let response: CompletionResponse = try await server.completion(uri: uri, line: line, character: character)
            return parseCompletionItems(response)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)补全请求失败: \(error)")
            }
            if await recoverServerIfNeeded(after: error) {
                guard let recoveredServer = self.server else { return [] }
                do {
                    let response: CompletionResponse = try await recoveredServer.completion(uri: uri, line: line, character: character)
                    if Self.verbose {
                        if Self.verbose {
                                                    Self.logger.info("\(Self.t)补全请求重试成功")
                        }
                    }
                    return parseCompletionItems(response)
                } catch {
                    if Self.verbose {
                                            Self.logger.error("\(Self.t)补全请求重试失败: \(error)")
                    }
                }
            }
            return []
        }
    }
    
    public func requestHover(uri: String, line: Int, character: Int) async -> String? {
        guard let server else { return nil }
        do {
            let hover = try await server.hover(uri: uri, line: line, character: character)
            let content = parseHoverContent(hover)
            await MainActor.run { onHover?(content) }
            return content
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)悬停请求失败: \(error)")
            }
            return nil
        }
    }

    /// 请求悬停提示（返回原始 Hover 对象，供调用方自行解析 Markdown）
    public func requestHoverRaw(uri: String, line: Int, character: Int) async -> Hover? {
        guard let server else { return nil }
        do {
            return try await server.hover(uri: uri, line: line, character: character)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)原始悬停请求失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestDefinition(uri: String, line: Int, character: Int) async -> Location? {
        guard let server else { return nil }
        let openGeneration = documentOpenGeneration
        await flushPendingChangesIfNeeded(uri: uri, operation: "definition")
        guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
        if Self.verbose {
            if Self.verbose {
                            Self.logger.info(
                                "\(Self.t)definition 请求: uri=\(uri, privacy: .public), line=\(line), character=\(character), pendingChanges=\(self.pendingChanges.count), currentURI=\(self.currentURI ?? "<nil>", privacy: .public), currentVersion=\(self.currentVersion), projectRoot=\(self.projectRootPath ?? "<nil>", privacy: .public), serverRoot=\(server.rootPath.path, privacy: .public)"
                            )
            }
        }
        do {
            let response: DefinitionResponse = try await server.definition(uri: uri, line: line, character: character)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.info(
                                        "\(Self.t)definition 原始响应: \(self.describeDefinitionResponse(response), privacy: .public)"
                                    )
                }
            }
            let parsed = parseDefinitionLocation(response)
            if Self.verbose {
                if let parsed {
                    if Self.verbose {
                                            Self.logger.info(
                                                "\(Self.t)definition 解析结果: uri=\(parsed.uri, privacy: .public), startLine=\(parsed.range.start.line), startCharacter=\(parsed.range.start.character), endLine=\(parsed.range.end.line), endCharacter=\(parsed.range.end.character)"
                                            )
                    }
                } else {
                    if Self.verbose {
                                            Self.logger.warning("\(Self.t)definition 解析结果为空")
                    }
                }
            }
            return parsed
        } catch {
            guard self.server === server, uri == currentURI else { return nil }
            if Self.verbose {
                            Self.logger.error("\(Self.t)定义跳转失败: \(error)")
            }
            return nil
        }
    }

    public func requestReferences(uri: String, line: Int, character: Int) async -> [Location] {
        guard let server else { return [] }
        let openGeneration = documentOpenGeneration
        await flushPendingChangesIfNeeded(uri: uri, operation: "references")
        guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return [] }
        do {
            let locations = try await server.references(uri: uri, line: line, character: character)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return [] }
            return locations
        } catch {
            guard self.server === server, uri == currentURI else { return [] }
            if Self.verbose {
                            Self.logger.error("\(Self.t)引用查找失败: \(error)")
            }
            return []
        }
    }

    public func requestDocumentSymbols(uri: String) async -> [DocumentSymbol] {
        guard let server else { return [] }
        do {
            return try await server.documentSymbols(uri: uri)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)文档符号请求失败: \(error)")
            }
            return []
        }
    }

    public func requestRename(uri: String, line: Int, character: Int, newName: String) async -> WorkspaceEdit? {
        guard let server else { return nil }
        await flushPendingChangesIfNeeded(uri: uri, operation: "rename")
        do {
            return try await server.rename(uri: uri, line: line, character: character, newName: newName)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)重命名失败: \(error)")
            }
            return nil
        }
    }

    public func requestFormatting(uri: String, tabSize: Int, insertSpaces: Bool) async -> [TextEdit]? {
        guard let server else { return nil }
        do {
            return try await server.formatting(uri: uri, tabSize: tabSize, insertSpaces: insertSpaces)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)格式化失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestSignatureHelp(uri: String, line: Int, character: Int) async -> SignatureHelp? {
        guard let server else { return nil }
        guard server.capabilities.signatureHelpProvider != nil else { return nil }
        do {
            return try await server.signatureHelp(uri: uri, line: line, character: character)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)签名帮助失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestInlayHint(uri: String, startLine: Int, startCharacter: Int, endLine: Int, endCharacter: Int) async -> [InlayHint]? {
        guard let server else { return nil }
        guard server.capabilities.inlayHintProvider != nil else { return nil }
        do {
            return try await server.inlayHint(uri: uri, startLine: startLine, startCharacter: startCharacter, endLine: endLine, endCharacter: endCharacter)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)内联提示失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestDocumentHighlight(uri: String, line: Int, character: Int) async -> [DocumentHighlight] {
        guard let server else { return [] }
        guard server.capabilities.documentHighlightProvider != nil else { return [] }
        do {
            return try await server.documentHighlight(uri: uri, line: line, character: character)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)文档高亮失败: \(error)")
            }
            return []
        }
    }
    
    public func requestCodeAction(uri: String, range: LSPRange, diagnostics: [Diagnostic], triggerKinds: [CodeActionKind]? = nil) async -> [CodeAction] {
        guard let server else { return [] }
        guard server.capabilities.codeActionProvider != nil else { return [] }
        do {
            let context = CodeActionContext(
                diagnostics: diagnostics,
                only: triggerKinds,
                triggerKind: .invoked
            )
            return try await server.codeAction(uri: uri, range: range, context: context)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)代码操作失败: \(error)")
            }
            return []
        }
    }

    /// 服务器声明 `codeActionProvider.resolveProvider` 时用于补全 `edit` / `command`
    public var codeActionResolveSupported: Bool {
        guard let server else { return false }
        switch server.capabilities.codeActionProvider {
        case .optionB(let options):
            return options.resolveProvider == true
        default:
            return false
        }
    }

    public func resolveCodeAction(_ action: CodeAction) async -> CodeAction? {
        guard codeActionResolveSupported else { return nil }
        guard let server else { return nil }
        do {
            return try await server.codeActionResolve(action)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)代码操作解析失败: \(error.localizedDescription)")
            }
            return nil
        }
    }

    /// 当前语言服务器是否支持 inlay hint
    public var supportsInlayHints: Bool {
        guard let server else { return false }
        return server.capabilities.inlayHintProvider != nil
    }
    
    public func requestSemanticTokens(uri: String) async -> SemanticTokens? {
        guard let server else { return nil }
        do {
            return try await server.semanticTokens(uri: uri)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)语义令牌失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestSemanticTokensDelta(uri: String, previousResultId: String) async -> SemanticTokensDeltaResponse? {
        guard let server else { return nil }
        do {
            return try await server.semanticTokensDelta(uri: uri, previousResultId: previousResultId)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)语义令牌增量失败: \(error)")
            }
            return nil
        }
    }
    
    public func requestDeclaration(uri: String, line: Int, character: Int) async -> DeclarationResponse {
        guard let server else { return nil }
        guard server.capabilities.declarationProvider != nil else { return nil }
        let openGeneration = documentOpenGeneration
        await flushPendingChangesIfNeeded(uri: uri, operation: "declaration")
        guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
        do {
            let response = try await server.declaration(uri: uri, line: line, character: character)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
            return response
        } catch {
            guard self.server === server, uri == currentURI else { return nil }
            if Self.verbose {
                            Self.logger.error("\(Self.t)声明跳转失败: \(error)")
            }
            return nil
        }
    }

    public func requestTypeDefinition(uri: String, line: Int, character: Int) async -> TypeDefinitionResponse {
        guard let server else { return nil }
        guard server.capabilities.typeDefinitionProvider != nil else { return nil }
        let openGeneration = documentOpenGeneration
        await flushPendingChangesIfNeeded(uri: uri, operation: "typeDefinition")
        guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
        do {
            let response = try await server.typeDefinition(uri: uri, line: line, character: character)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
            return response
        } catch {
            guard self.server === server, uri == currentURI else { return nil }
            if Self.verbose {
                            Self.logger.error("\(Self.t)类型定义跳转失败: \(error)")
            }
            return nil
        }
    }

    public func requestImplementation(uri: String, line: Int, character: Int) async -> ImplementationResponse {
        guard let server else { return nil }
        guard server.capabilities.implementationProvider != nil else { return nil }
        let openGeneration = documentOpenGeneration
        await flushPendingChangesIfNeeded(uri: uri, operation: "implementation")
        guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
        do {
            let response = try await server.implementation(uri: uri, line: line, character: character)
            guard self.server === server, uri == currentURI, documentOpenGeneration == openGeneration, !Task.isCancelled else { return nil }
            return response
        } catch {
            guard self.server === server, uri == currentURI else { return nil }
            if Self.verbose {
                            Self.logger.error("\(Self.t)实现查找失败: \(error)")
            }
            return nil
        }
    }
    
    public var currentSemanticTokenMap: SemanticTokenMap? {
        server?.semanticTokenMap
    }

    public var completionTriggerCharacters: Set<String> {
        server?.completionTriggerCharacters ?? []
    }
    
    // MARK: - New LSP Features
    
    // MARK: Folding Range
    
    public func requestFoldingRange(uri: String) async -> [FoldingRange] {
        guard let server else { return [] }
        guard server.capabilities.foldingRangeProvider != nil else { return [] }
        do {
            let response = try await server.foldingRange(uri: uri)
            return response ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)折叠范围失败: \(error)")
            }
            return []
        }
    }
    
    // MARK: Selection Range
    
    public func requestSelectionRange(uri: String, line: Int, character: Int) async -> [SelectionRange] {
        guard let server else { return [] }
        do {
            return try await server.selectionRange(uri: uri, line: line, character: character) ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)选择范围失败: \(error)")
            }
            return []
        }
    }
    
    // MARK: Document Link
    
    public func requestDocumentLinks(uri: String) async -> [DocumentLink] {
        guard let server else { return [] }
        guard server.capabilities.documentLinkProvider != nil else { return [] }
        do {
            return try await server.documentLink(uri: uri) ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)文档链接失败: \(error)")
            }
            return []
        }
    }
    
    public func resolveDocumentLinkLSP(_ link: DocumentLink) async -> DocumentLink? {
        guard let server else { return nil }
        do {
            return try await server.resolveDocumentLink(link)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)解析文档链接失败: \(error)")
            }
            return nil
        }
    }
    
    // MARK: Document Color
    
    public func requestDocumentColors(uri: String) async -> [ColorInformation] {
        guard let server else { return [] }
        guard server.capabilities.colorProvider != nil else { return [] }
        do {
            return try await server.documentColor(uri: uri)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)文档颜色请求失败: \(error)")
            }
            return []
        }
    }
    
    public func requestColorPresentation(uri: String, red: Double, green: Double, blue: Double, alpha: Double, range: LSPRange) async -> [ColorPresentation] {
        guard let server else { return [] }
        let color = Color(red: Float(red), green: Float(green), blue: Float(blue), alpha: Float(alpha))
        do {
            return try await server.colorPresentation(uri: uri, color: color, range: range)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)颜色展示请求失败: \(error)")
            }
            return []
        }
    }
    
    // MARK: Call Hierarchy
    
    @discardableResult
    public func requestCallHierarchyPrepare(uri: String, line: Int, character: Int) async -> [CallHierarchyItem] {
        guard let server else { return [] }
        guard server.capabilities.callHierarchyProvider != nil else { return [] }
        do {
            return try await server.callHierarchyPrepare(uri: uri, line: line, character: character) ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)调用层级准备失败: \(error)")
            }
            return []
        }
    }
    
    public func requestCallHierarchyIncomingCalls(item: CallHierarchyItem) async -> [CallHierarchyIncomingCall] {
        guard let server else { return [] }
        do {
            return (try await server.callHierarchyIncomingCalls(item: item)) ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)调用层级(入向)失败: \(error)")
            }
            return []
        }
    }
    
    public func requestCallHierarchyOutgoingCalls(item: CallHierarchyItem) async -> [CallHierarchyOutgoingCall] {
        guard let server else { return [] }
        do {
            return (try await server.callHierarchyOutgoingCalls(item: item)) ?? []
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)调用层级(出向)失败: \(error)")
            }
            return []
        }
    }
    
    // MARK: Workspace Symbol
    
    public func requestWorkspaceSymbols(query: String) async -> WorkspaceSymbolResponse {
        guard let server else { return nil }
        do {
            return try await server.workspaceSymbol(query: query)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)工作区符号查找失败: \(error)")
            }
            return nil
        }
    }
    
    // MARK: Will Save / Will Save Wait Until
    
    // Note: willSave and willSaveWaitUntil are available via ServerConnection
    // but not exposed via InitializingServer convenience methods
    public var supportsWillSave: Bool {
        guard let server else { return false }
        switch server.capabilities.textDocumentSync {
        case .optionA(let options):
            return options.willSave == true
        default:
            return false
        }
    }
    
    public var supportsWillSaveWaitUntil: Bool {
        guard let server else { return false }
        switch server.capabilities.textDocumentSync {
        case .optionA(let options):
            return options.willSaveWaitUntil == true
        default:
            return false
        }
    }
    
    // MARK: Execute Command
    
    public func executeCommand(command: String, arguments: [LanguageServerProtocol.LSPAny]? = nil) async -> LanguageServerProtocol.LSPAny? {
        guard let server else { return nil }
        if let commands = server.capabilities.executeCommandProvider?.commands,
           !commands.contains(command) {
            if Self.verbose {
                            Self.logger.warning("\(Self.t)命令 \(command) 不在服务器能力列表中，但仍尝试执行")
            }
        }
        do {
            return try await server.executeCommand(command: command, arguments: arguments)
        } catch {
            if Self.verbose {
                            Self.logger.error("\(Self.t)执行命令失败: \(error)")
            }
            return nil
        }
    }
    
    // MARK: - Progress Notifications
    
    public let progressProvider = LSPProgressProvider()

    /// Re-evaluates initialization options and reopens the active document when build context changes.
    public func refreshOpenDocumentForUpdatedProjectContext() async {
        guard let languageId = activeLanguageId,
              let root = projectRootPath,
              let uri = currentURI,
              let text = latestDocumentSnapshot else {
            return
        }

        let requestedBuildServerPath = Self.currentBuildServerPath(for: languageId, projectPath: root)
        let requestedBuildServerKind = Self.currentBuildServerKind(for: languageId, projectPath: root)
        if requestedBuildServerPath != activeBuildServerPath
            || requestedBuildServerKind != activeBuildServerKind,
           server != nil {
            lifecycleGeneration &+= 1
            let refreshGeneration = lifecycleGeneration
            try? await server?.shutdown()
            guard lifecycleGeneration == refreshGeneration, !Task.isCancelled else { return }
            server = nil
            activeBuildServerPath = nil
            activeBuildServerKind = nil
        }

        let refreshGeneration = lifecycleGeneration
        _ = await ensureServer(for: languageId, projectPath: root)
        guard lifecycleGeneration == refreshGeneration, !Task.isCancelled, let server else { return }

        invalidateDiagnosticsFilter()
        currentDiagnostics = []
        pendingChanges.removeAll()
        diagnosticsStabilizationDeadline = nil

        do {
            try? await server.closeDocument(uri: uri)
            guard lifecycleGeneration == refreshGeneration, !Task.isCancelled else { return }
            try await server.openDocument(
                uri: uri,
                languageId: languageId,
                text: text,
                version: currentVersion
            )
        } catch {
            if Self.verbose {
                Self.logger.error("\(Self.t)刷新文档上下文失败: \(error)")
            }
        }
    }

    // MARK: - Recovery

    private func recoverServerIfNeeded(after error: Error) async -> Bool {
        guard isTransportClosedError(error) else {
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.debug("\(Self.t)跳过自动恢复：错误非断链类型 -> \(String(describing: error))")
                }
            }
            return false
        }
        guard let languageId = activeLanguageId else {
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.warning("\(Self.t)跳过自动恢复：activeLanguageId 为空")
                }
            }
            return false
        }
        guard let projectRootPath else {
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.warning("\(Self.t)跳过自动恢复：projectRootPath 为空")
                }
            }
            return false
        }
        if Self.verbose {
            if Self.verbose {
                            Self.logger.warning("\(Self.t)检测到 LSP 通道断开，尝试自动恢复: language=\(languageId), root=\(projectRootPath)")
            }
        }

        let recoveryGeneration = lifecycleGeneration
        _ = await ensureServer(for: languageId, projectPath: projectRootPath)
        guard lifecycleGeneration == recoveryGeneration, !Task.isCancelled, let restartedServer = server else {
            if Self.verbose {
                            Self.logger.error("\(Self.t)LSP 自动恢复失败：重启后服务器为空")
            }
            return false
        }

        guard let currentURI, let latestDocumentSnapshot else {
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.info("\(Self.t)LSP 自动恢复完成（无活跃文档）")
                }
            }
            return true
        }

        let uriAtRecovery = currentURI
        do {
            try await restartedServer.openDocument(
                uri: uriAtRecovery,
                languageId: languageId,
                text: latestDocumentSnapshot,
                version: currentVersion
            )
            guard lifecycleGeneration == recoveryGeneration,
                  self.server === restartedServer,
                  currentURI == uriAtRecovery,
                  !Task.isCancelled else { return false }
            pendingChanges.removeAll()
            if Self.verbose {
                if Self.verbose {
                                    Self.logger.info("\(Self.t)LSP 自动恢复完成并重新打开文档")
                }
            }
            return true
        } catch {
            guard lifecycleGeneration == recoveryGeneration, self.server === restartedServer else { return false }
            if Self.verbose {
                            Self.logger.error("\(Self.t)LSP 自动恢复后打开文档失败: \(error)")
            }
            return false
        }
    }

    private func isTransportClosedError(_ error: Error) -> Bool {
        let description = String(describing: error).lowercased()
        return description.contains("datastreamclosed") ||
            description.contains("protocoltransporterror") ||
            description.contains("streamclosed")
    }
    
    // MARK: - Cleanup
    
    public func stopAll() {
        lifecycleGeneration &+= 1
        documentOpenGeneration &+= 1
        inFlightOpenURI = nil
        changeDebounceTask?.cancel()
        changeDebounceTask = nil
        serverStartTask?.cancel()
        serverStartTask = nil
        serverStartSignature = nil

        if let server {
            Task { try? await server.shutdown() }
        }
        server = nil
        currentURI = nil
        currentVersion = 0
        invalidateDiagnosticsFilter()
        currentDiagnostics = []
        activeLanguageId = nil
        isAvailable = false
        isInitializing = false
        projectRootPath = nil
        activeBuildServerPath = nil
        activeBuildServerKind = nil
        latestDocumentSnapshot = nil
        pendingChanges.removeAll()
        diagnosticsStabilizationDeadline = nil
        progressProvider.clear()
    }

    private func clearLocalDocumentState(matching uri: String) {
        guard currentURI == uri else { return }
        changeDebounceTask?.cancel()
        changeDebounceTask = nil
        currentURI = nil
        currentVersion = 0
        invalidateDiagnosticsFilter()
        currentDiagnostics = []
        latestDocumentSnapshot = nil
        pendingChanges.removeAll()
        diagnosticsStabilizationDeadline = nil
        progressProvider.clear()
    }
    
    // MARK: - Parsing
    
    /// CompletionResponse = TwoTypeOption<[CompletionItem], CompletionList>?
    private func parseCompletionItems(_ response: CompletionResponse) -> [CompletionItem] {
        guard let response else { return [] }
        switch response {
        case .optionA(let array):
            return array
        case .optionB(let list):
            return list.items
        }
    }
    
    /// HoverResponse = Hover?
    /// Hover.contents = ThreeTypeOption<MarkedString, [MarkedString], MarkupContent>
    /// MarkedString = TwoTypeOption<String, LanguageStringPair>
    private func parseHoverContent(_ hover: Hover?) -> String? {
        guard let hover else { return nil }
        
        switch hover.contents {
        case .optionC(let markup):
            return markup.value
        case .optionA(let marked):
            switch marked {
            case .optionA(let str):
                return str
            case .optionB(let lsp):
                return "```\n\(lsp.value)\n```"
            }
        case .optionB(let array):
            return array.compactMap { m -> String? in
                switch m {
                case .optionA(let str): return str
                case .optionB(let lsp): return "```\n\(lsp.value)\n```"
                }
            }.joined(separator: "\n---\n")
        }
    }
    
    /// DefinitionResponse = ThreeTypeOption<Location, [Location], [LocationLink]>?
    private func parseDefinitionLocation(_ response: DefinitionResponse) -> Location? {
        guard let response else { return nil }
        switch response {
        case .optionA(let location):
            return location
        case .optionB(let locations):
            return locations.first
        case .optionC(let links):
            guard let link = links.first else { return nil }
            return Location(uri: link.targetUri, range: link.targetSelectionRange)
        }
    }

    private func describeDefinitionResponse(_ response: DefinitionResponse) -> String {
        guard let response else { return "nil" }
        switch response {
        case .optionA(let location):
            return "singleLocation(uri=\(location.uri), start=\(location.range.start.line):\(location.range.start.character), end=\(location.range.end.line):\(location.range.end.character))"
        case .optionB(let locations):
            let preview = locations.prefix(3).map {
                "\($0.uri)@\($0.range.start.line):\($0.range.start.character)"
            }.joined(separator: ", ")
            return "multiLocation(count=\(locations.count), preview=[\(preview)])"
        case .optionC(let links):
            let preview = links.prefix(3).map {
                "\($0.targetUri)@\($0.targetSelectionRange.start.line):\($0.targetSelectionRange.start.character)"
            }.joined(separator: ", ")
            return "locationLink(count=\(links.count), preview=[\(preview)])"
        }
    }

    /// DeclarationResponse / TypeDefinitionResponse / ImplementationResponse
    /// 三者均为 ThreeTypeOption<Location, [Location], [LocationLink]>? 结构
    public nonisolated func parseLocationResponse(_ response: ThreeTypeOption<Location, [Location], [LocationLink]>?) -> Location? {
        guard let response else { return nil }
        switch response {
        case .optionA(let location):
            return location
        case .optionB(let locations):
            return locations.first
        case .optionC(let links):
            guard let link = links.first else { return nil }
            return Location(uri: link.targetUri, range: link.targetSelectionRange)
        }
    }
    
    private func readyBuildServerPathForDiagnostics() -> String? {
        guard let root = projectRootPath,
              let languageId = activeLanguageId,
              let buildServerPath = Self.currentBuildServerPath(for: languageId, projectPath: root) else {
            return nil
        }
        let compileDatabasePath = (buildServerPath as NSString)
            .deletingLastPathComponent
            .appending("/.compile")
        return FileManager.default.fileExists(atPath: compileDatabasePath) ? buildServerPath : nil
    }

    private func invalidateDiagnosticsFilter() {
        diagnosticsFilterSequence &+= 1
        diagnosticsFilterTask?.cancel()
        diagnosticsFilterTask = nil
    }

    func handlePublishDiagnostics(_ params: PublishDiagnosticsParams) {
        guard let currentURI else { return }
        guard params.uri == currentURI else { return }
        if let deadline = diagnosticsStabilizationDeadline,
           Date() < deadline,
           params.diagnostics.isEmpty,
           currentDiagnostics.isEmpty == false {
            return
        }
        diagnosticsStabilizationDeadline = nil
        let readyBuildServerPath = readyBuildServerPathForDiagnostics()
        let uri = currentURI
        let openGeneration = documentOpenGeneration
        let diagnostics = params.diagnostics
        let computeOverride = diagnosticsFilterComputeForTesting

        invalidateDiagnosticsFilter()
        let sequence = diagnosticsFilterSequence
        let computeTask = Task.detached(priority: .userInitiated) {
            if let computeOverride {
                return await computeOverride(diagnostics, readyBuildServerPath)
            }
            return LSPDiagnosticBuildContextPolicy.filteredDiagnostics(
                diagnostics,
                readyBuildServerPath: readyBuildServerPath
            )
        }
        diagnosticsFilterTask = Task { @MainActor [weak self] in
            let filtered = await computeTask.value
            guard let self, !Task.isCancelled else { return }
            guard self.diagnosticsFilterSequence == sequence,
                  self.currentURI == uri,
                  self.documentOpenGeneration == openGeneration else { return }
            self.currentDiagnostics = filtered
        }
    }
}

extension LSPService {
    var currentURIForTesting: String? { currentURI }

    func setDocumentContextForTesting(uri: String?, generation: UInt64) {
        invalidateDiagnosticsFilter()
        currentURI = uri
        documentOpenGeneration = generation
        currentDiagnostics = []
    }

    func waitForDiagnosticsFilterForTesting() async {
        await diagnosticsFilterTask?.value
    }
    var serverForTesting: LanguageServer? { server }
    var inFlightOpenURIForTesting: String? { inFlightOpenURI }
    var pendingChangesCountForTesting: Int { pendingChanges.count }
}
