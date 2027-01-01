import Foundation
import EditorKernel
import LumiLoggingKit
import AppKit
@preconcurrency import EditorSource
import EditorTextView
import EditorLanguageRuntime
import LanguageServerProtocol
import Combine
import os

/// 编辑器 LSP 协调器
/// 负责将 LSP 服务与 EditorSource 集成
@MainActor
public class LSPCoordinator: ObservableObject, SuperLog, SuperEditorLSPClient {
    public nonisolated static let emoji = "😊"
    public nonisolated static let verbose: Bool = false
    
    private let logger = Logger(subsystem: "com.coffic.lumi", category: "lsp.coordinator")
    private let lspService: LSPService
    private let documentSymbolsPreflight: @MainActor (_ uri: String) -> EditorLanguageFeatureError?
    private let requestDocumentSymbolsOperation: @Sendable (_ uri: String) async -> [DocumentSymbol]
    private let requestDefinitionOperation: @Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?
    private let openDocumentOperation: @Sendable (_ uri: String, _ languageId: String, _ text: String, _ version: Int) async -> Void
    private let requestDeclarationOperation: @Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?
    private let requestTypeDefinitionOperation: @Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?
    private let requestImplementationOperation: @Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?
    private let closeDocumentOperation: @MainActor (_ uri: String) -> Void
    
    /// LSP 请求防抖器 — 避免快速连续请求导致主线程阻塞
    private let debouncer = LSPDebouncer()
    /// 文件会话代际。文件切换/关闭时递增，旧的延迟请求不应再落回当前会话。
    private let fileSessionGeneration = RequestGeneration()

    /// 当前文件 URI
    public var fileURI: String?
    /// 语言标识
    public var languageId: String = "swift"
    /// 文档版本计数器
    private var version = 0
    /// 当前文档打开任务；定义跳转等请求需等待其完成，避免 LSP 尚未就绪。
    private var activeOpenTask: Task<Void, Never>?

    private struct DocumentRequestContext {
        let uri: String
        let sessionGeneration: UInt64
    }

    private struct CursorRequestContext {
        let uri: String
        let sessionGeneration: UInt64
        let line: Int
        let character: Int
    }

    private struct RangeRequestContext {
        let uri: String
        let sessionGeneration: UInt64
        let range: LSPRange
    }

    public init(
        lspService: LSPService = .shared,
        documentSymbolsPreflight: (@MainActor (_ uri: String) -> EditorLanguageFeatureError?)? = nil,
        requestDocumentSymbolsOperation: (@Sendable (_ uri: String) async -> [DocumentSymbol])? = nil,
        requestDefinitionOperation: (@Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?)? = nil,
        openDocumentOperation: (@Sendable (_ uri: String, _ languageId: String, _ text: String, _ version: Int) async -> Void)? = nil,
        requestDeclarationOperation: (@Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?)? = nil,
        requestTypeDefinitionOperation: (@Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?)? = nil,
        requestImplementationOperation: (@Sendable (_ uri: String, _ line: Int, _ character: Int) async -> Location?)? = nil,
        closeDocumentOperation: (@MainActor (_ uri: String) -> Void)? = nil
    ) {
        self.lspService = lspService
        self.documentSymbolsPreflight = documentSymbolsPreflight ?? { uri in
            lspService._editorExtensionRegistry?
                .semanticCapability(for: uri)?
                .preflightError(
                    uri: uri,
                    operation: "Document Symbols",
                    symbolName: nil,
                    strength: .soft
                )
        }
        self.requestDocumentSymbolsOperation = requestDocumentSymbolsOperation ?? { [lspService] uri in
            await lspService.requestDocumentSymbols(uri: uri)
        }
        self.requestDefinitionOperation = requestDefinitionOperation ?? { [lspService] uri, line, character in
            await lspService.requestDefinition(uri: uri, line: line, character: character)
        }
        self.openDocumentOperation = openDocumentOperation ?? { [lspService] uri, languageId, text, version in
            await lspService.openDocument(uri: uri, languageId: languageId, text: text, version: version)
        }
        self.requestDeclarationOperation = requestDeclarationOperation ?? { [lspService] uri, line, character in
            let response = await lspService.requestDeclaration(uri: uri, line: line, character: character)
            return lspService.parseLocationResponse(response)
        }
        self.requestTypeDefinitionOperation = requestTypeDefinitionOperation ?? { [lspService] uri, line, character in
            let response = await lspService.requestTypeDefinition(uri: uri, line: line, character: character)
            return lspService.parseLocationResponse(response)
        }
        self.requestImplementationOperation = requestImplementationOperation ?? { [lspService] uri, line, character in
            let response = await lspService.requestImplementation(uri: uri, line: line, character: character)
            return lspService.parseLocationResponse(response)
        }
        self.closeDocumentOperation = closeDocumentOperation ?? { [lspService] uri in
            lspService.closeDocument(uri: uri)
        }
    }
    
    // MARK: - Lifecycle
    
    public func setProjectRootPath(_ path: String?) {
        lspService.setProjectRootPath(path)
    }
    
    public func refreshOpenDocumentForUpdatedProjectContext() async {
        await lspService.refreshOpenDocumentForUpdatedProjectContext()
    }

    /// 打开文件时调用
    public func openFile(uri: String, languageId: String, content: String, version: Int = 0) async {
        let generation = fileSessionGeneration.next()
        activeOpenTask?.cancel()
        await debouncer.cancelAll()
        guard fileSessionGeneration.isCurrent(generation), !Task.isCancelled else { return }
        self.fileURI = uri
        self.languageId = languageId
        self.version = version

        let openDocumentOperation = self.openDocumentOperation
        let openTask = Task {
            await openDocumentOperation(uri, languageId, content, version)
        }
        activeOpenTask = openTask
        await openTask.value
    }

    /// 关闭文件时调用
    public func closeFile() {
        let uri = fileURI
        fileSessionGeneration.invalidate()
        activeOpenTask?.cancel()
        activeOpenTask = nil
        fileURI = nil
        version = 0
        Task {
            await self.debouncer.cancelAll()
        }
        if let uri {
            closeDocumentOperation(uri)
            logger.info("\(Self.t)LSP: 已关闭文件")
        }
    }
    
    /// 文档内容变更
    public func updateDocumentSnapshot(_ content: String) {
        guard let uri = fileURI else { return }
        lspService.updateDocumentSnapshot(uri: uri, text: content)
    }

    private func documentRequestContext(uri: String) -> DocumentRequestContext {
        DocumentRequestContext(
            uri: uri,
            sessionGeneration: fileSessionGeneration.generation
        )
    }

    private func cursorRequestContext(uri: String, line: Int, character: Int) -> CursorRequestContext {
        CursorRequestContext(
            uri: uri,
            sessionGeneration: fileSessionGeneration.generation,
            line: line,
            character: character
        )
    }

    private func rangeRequestContext(uri: String, range: LSPRange) -> RangeRequestContext {
        RangeRequestContext(
            uri: uri,
            sessionGeneration: fileSessionGeneration.generation,
            range: range
        )
    }

    private func isCurrent(_ context: DocumentRequestContext) -> Bool {
        fileSessionGeneration.isCurrent(context.sessionGeneration) && fileURI == context.uri
    }

    private func isCurrent(_ context: CursorRequestContext, line: Int? = nil, character: Int? = nil) -> Bool {
        isCurrent(DocumentRequestContext(uri: context.uri, sessionGeneration: context.sessionGeneration)) &&
        (line == nil || context.line == line) &&
        (character == nil || context.character == character)
    }

    private func isCurrent(_ context: RangeRequestContext, range: LSPRange? = nil) -> Bool {
        isCurrent(DocumentRequestContext(uri: context.uri, sessionGeneration: context.sessionGeneration)) &&
        (range == nil || context.range == range)
    }
    
    /// 文档内容增量变更
    public func contentDidChange(range: LSPRange, text: String, version: Int) {
        guard let uri = fileURI else { return }
        self.version = version
        lspService.documentDidChange(uri: uri, range: range, text: text, version: version)
    }
    
    /// 文档内容被整段替换（外部修改等）
    public func replaceDocument(_ content: String, version: Int) {
        guard let uri = fileURI else { return }
        self.version = version
        lspService.replaceDocument(uri: uri, text: content, version: version)
    }
    
    // MARK: - LSP Features
    
    /// 请求代码补全（防抖版 — 50ms延迟，新请求取消旧请求）
    public func requestCompletionDebounced(line: Int, character: Int) async -> [CompletionItem] {
        guard let uri = fileURI else { return [] }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let key = "completion_\(uri)_\(line)_\(character)"
        let result: [CompletionItem] = await debouncer.debounce(key: key, delay: 50_000_000) { [weak self] in
            guard let self else { return [] as [CompletionItem] }
            return await self.lspService.requestCompletion(uri: uri, line: line, character: character)
        } ?? []
        guard isCurrent(context, line: line, character: character) else { return [] }
        return result
    }

    /// 请求代码补全（直接版）
    public func requestCompletion(line: Int, character: Int) async -> [CompletionItem] {
        guard let uri = fileURI else { return [] }
        return await lspService.requestCompletion(uri: uri, line: line, character: character)
    }
    
    /// 请求悬停提示（防抖版 — 200ms延迟，鼠标需静止才请求）
    public func requestHoverRawDebounced(line: Int, character: Int) async -> Hover? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let key = "hover_\(uri)_\(line)_\(character)"
        let result: Hover? = await debouncer.debounce(key: key, delay: 200_000_000) { [weak self] in
            guard let self else { return nil }
            return await self.lspService.requestHoverRaw(uri: uri, line: line, character: character)
        }
        guard isCurrent(context, line: line, character: character) else { return nil }
        return result
    }

    /// 请求悬停提示（返回纯文本，已废弃）
    public func requestHover(line: Int, character: Int) async -> String? {
        guard let uri = fileURI else { return nil }
        return await lspService.requestHover(uri: uri, line: line, character: character)
    }

    /// 请求悬停提示（返回原始 Hover 对象，支持 Markdown 解析）
    public func requestHoverRaw(line: Int, character: Int) async -> Hover? {
        guard let uri = fileURI else { return nil }
        return await lspService.requestHoverRaw(uri: uri, line: line, character: character)
    }
    
    /// 请求文档高亮（节流版 — 250ms最小间隔）
    public func requestDocumentHighlightThrottled(line: Int, character: Int) async -> [DocumentHighlight] {
        guard let uri = fileURI else { return [] }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let key = "highlight_\(uri)"
        let result: [DocumentHighlight] = await debouncer.throttle(key: key, interval: 250_000_000) { [weak self] in
            guard let self else { return [] as [DocumentHighlight] }
            return await self.lspService.requestDocumentHighlight(uri: uri, line: line, character: character)
        } ?? []
        guard isCurrent(context, line: line, character: character) else { return [] }
        return result
    }

    /// 请求定义位置
    public func requestDefinition(line: Int, character: Int) async -> Location? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let openTask = activeOpenTask
        await openTask?.value
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        let result = await requestDefinitionOperation(uri, line, character)
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        return result
    }

    /// 请求引用
    public func requestReferences(line: Int, character: Int) async -> [Location] {
        guard let uri = fileURI else { return [] }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let openTask = activeOpenTask
        await openTask?.value
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return [] }
        let result = await lspService.requestReferences(uri: uri, line: line, character: character)
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return [] }
        return result
    }

    /// 请求文档符号
    public func requestDocumentSymbols() async -> [DocumentSymbol] {
        guard let uri = fileURI else { return [] }
        if documentSymbolsPreflight(uri) != nil {
            return []
        }
        let context = documentRequestContext(uri: uri)
        let result = await requestDocumentSymbolsOperation(uri)
        guard isCurrent(context) else { return [] }
        return result
    }

    /// 请求重命名
    public func requestRename(line: Int, character: Int, newName: String) async -> WorkspaceEdit? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let result = await lspService.requestRename(uri: uri, line: line, character: character, newName: newName)
        guard isCurrent(context, line: line, character: character) else { return nil }
        return result
    }

    /// 请求格式化
    public func requestFormatting(tabSize: Int, insertSpaces: Bool) async -> [TextEdit]? {
        guard let uri = fileURI else { return nil }
        let context = documentRequestContext(uri: uri)
        let result = await lspService.requestFormatting(uri: uri, tabSize: tabSize, insertSpaces: insertSpaces)
        guard isCurrent(context) else { return nil }
        return result
    }
    
    /// 请求签名帮助
    public func requestSignatureHelp(line: Int, character: Int) async -> SignatureHelp? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let result = await lspService.requestSignatureHelp(uri: uri, line: line, character: character)
        guard isCurrent(context, line: line, character: character) else { return nil }
        return result
    }
    
    /// 请求内联提示
    public func requestInlayHint(startLine: Int, startCharacter: Int, endLine: Int, endCharacter: Int) async -> [InlayHint]? {
        guard let uri = fileURI else { return nil }
        let context = documentRequestContext(uri: uri)
        let result = await lspService.requestInlayHint(uri: uri, startLine: startLine, startCharacter: startCharacter, endLine: endLine, endCharacter: endCharacter)
        guard isCurrent(context) else { return nil }
        return result
    }
    
    /// 请求文档高亮
    public func requestDocumentHighlight(line: Int, character: Int) async -> [DocumentHighlight] {
        guard let uri = fileURI else { return [] }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let result = await lspService.requestDocumentHighlight(uri: uri, line: line, character: character)
        guard isCurrent(context, line: line, character: character) else { return [] }
        return result
    }
    
    /// 请求代码动作
    public func requestCodeAction(range: LSPRange, diagnostics: [Diagnostic], triggerKinds: [CodeActionKind]? = nil) async -> [CodeAction] {
        guard let uri = fileURI else { return [] }
        let context = rangeRequestContext(uri: uri, range: range)
        let result = await lspService.requestCodeAction(uri: uri, range: range, diagnostics: diagnostics, triggerKinds: triggerKinds)
        guard isCurrent(context, range: range) else { return [] }
        return result
    }

    /// 请求声明位置
    public func requestDeclaration(line: Int, character: Int) async -> Location? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let openTask = activeOpenTask
        await openTask?.value
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        let result = await requestDeclarationOperation(uri, line, character)
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        return result
    }

    /// 请求类型定义位置
    public func requestTypeDefinition(line: Int, character: Int) async -> Location? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let openTask = activeOpenTask
        await openTask?.value
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        let result = await requestTypeDefinitionOperation(uri, line, character)
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        return result
    }

    /// 请求实现位置
    public func requestImplementation(line: Int, character: Int) async -> Location? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let openTask = activeOpenTask
        await openTask?.value
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        let result = await requestImplementationOperation(uri, line, character)
        guard isCurrent(context, line: line, character: character), !Task.isCancelled else { return nil }
        return result
    }

    public func completionTriggerCharacters() -> Set<String> {
        lspService.completionTriggerCharacters
    }

    // MARK: - SuperEditorLSPClient 能力查询

    public var hasActiveWork: Bool { lspService.progressProvider.hasActiveWork }

    public var supportsInlayHints: Bool { lspService.supportsInlayHints }
    public var supportsWillSave: Bool { lspService.supportsWillSave }
    public var supportsWillSaveWaitUntil: Bool { lspService.supportsWillSaveWaitUntil }
    public var codeActionResolveSupported: Bool { lspService.codeActionResolveSupported }
    public var isAvailable: Bool { lspService.isAvailable }
    
    /// 请求代码动作（防抖版 — 300ms延迟，与诊断同步）
    public func requestCodeActionDebounced(range: LSPRange, diagnostics: [Diagnostic], triggerKinds: [CodeActionKind]? = nil) async -> [CodeAction] {
        guard let uri = fileURI else { return [] }
        let context = rangeRequestContext(uri: uri, range: range)
        let key = "codeaction_\(uri)_\(range.start.line)_\(range.start.character)"
        let result: [CodeAction] = await debouncer.debounce(key: key, delay: 300_000_000) { [weak self] in
            guard let self else { return [] as [CodeAction] }
            return await self.lspService.requestCodeAction(uri: uri, range: range, diagnostics: diagnostics, triggerKinds: triggerKinds)
        } ?? []
        guard isCurrent(context, range: range) else { return [] }
        return result
    }

    /// 请求签名帮助（防抖版 — 150ms延迟）
    public func requestSignatureHelpDebounced(line: Int, character: Int) async -> SignatureHelp? {
        guard let uri = fileURI else { return nil }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let key = "signature_\(uri)_\(line)_\(character)"
        let result: SignatureHelp? = await debouncer.debounce(key: key, delay: 150_000_000) { [weak self] in
            guard let self else { return nil }
            return await self.lspService.requestSignatureHelp(uri: uri, line: line, character: character)
        }
        guard isCurrent(context, line: line, character: character) else { return nil }
        return result
    }

    /// 请求内联提示（节流版 — 500ms间隔）
    public func requestInlayHintThrottled(startLine: Int, startCharacter: Int, endLine: Int, endCharacter: Int) async -> [InlayHint]? {
        guard let uri = fileURI else { return nil }
        let context = documentRequestContext(uri: uri)
        let key = "inlayhint_\(uri)"
        let result: [InlayHint]? = await debouncer.throttle(key: key, interval: 500_000_000) { [weak self] in
            guard let self else { return nil }
            return await self.lspService.requestInlayHint(uri: uri, startLine: startLine, startCharacter: startCharacter, endLine: endLine, endCharacter: endCharacter)
        }
        guard isCurrent(context) else { return nil }
        return result
    }

    /// 请求折叠范围（防抖版 — 1s延迟，打开文件时请求）
    public func requestFoldingRangeDebounced() async -> [FoldingRange] {
        guard let uri = fileURI else { return [] }
        let context = documentRequestContext(uri: uri)
        let key = "folding_\(uri)"
        let result: [FoldingRange] = await debouncer.debounce(key: key, delay: 1_000_000_000) { [weak self] in
            guard let self else { return [] as [FoldingRange] }
            return await self.lspService.requestFoldingRange(uri: uri)
        } ?? []
        guard isCurrent(context) else { return [] }
        return result
    }
    
    // MARK: - New LSP Features
    
    /// 请求折叠范围
    public func requestFoldingRange() async -> [FoldingRange] {
        guard let uri = fileURI else { return [] }
        let context = documentRequestContext(uri: uri)
        let result = await lspService.requestFoldingRange(uri: uri)
        guard isCurrent(context) else { return [] }
        return result
    }
    
    /// 请求选择范围
    public func requestSelectionRange(line: Int, character: Int) async -> [SelectionRange] {
        guard let uri = fileURI else { return [] }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        let result = await lspService.requestSelectionRange(uri: uri, line: line, character: character)
        guard isCurrent(context, line: line, character: character) else { return [] }
        return result
    }
    
    /// 请求文档链接
    public func requestDocumentLinks() async -> [DocumentLink] {
        guard let uri = fileURI else { return [] }
        let context = documentRequestContext(uri: uri)
        let result = await lspService.requestDocumentLinks(uri: uri)
        guard isCurrent(context) else { return [] }
        return result
    }
    
    /// 请求文档颜色
    public func requestDocumentColors() async -> [ColorInformation] {
        guard let uri = fileURI else { return [] }
        let context = documentRequestContext(uri: uri)
        let result = await lspService.requestDocumentColors(uri: uri)
        guard isCurrent(context) else { return [] }
        return result
    }
    
    /// 请求调用层级
    public func requestCallHierarchy(line: Int, character: Int) async {
        guard let uri = fileURI else { return }
        let context = cursorRequestContext(uri: uri, line: line, character: character)
        await lspService.requestCallHierarchyPrepare(uri: uri, line: line, character: character)
        guard isCurrent(context, line: line, character: character) else { return }
    }
    
    /// 请求工作区符号
    public func requestWorkspaceSymbols(query: String) async -> WorkspaceSymbolResponse {
        return await lspService.requestWorkspaceSymbols(query: query)
    }
    
    /// 执行 LSP 自定义命令
    public func executeCommand(command: String, arguments: [LanguageServerProtocol.LSPAny]? = nil) async -> LanguageServerProtocol.LSPAny? {
        return await lspService.executeCommand(command: command, arguments: arguments)
    }

    /// 通知 LSP 服务文档已保存
    public func documentDidSave(uri: String, text: String? = nil) {
        lspService.documentDidSave(uri: uri, text: text)
    }

    /// 解析代码动作
    public func resolveCodeAction(_ action: CodeAction) async -> CodeAction? {
        await lspService.resolveCodeAction(action)
    }
}

// MARK: - Diagnostics Manager

/// LSP 诊断管理器
/// 使用 LanguageServerProtocol 的 Diagnostic 类型
@MainActor
public final class DiagnosticsManager: ObservableObject {
    
    private let lspService: LSPService
    
    /// 当前诊断列表（使用 LSP 标准类型）
    @Published public private(set) var diagnostics: [Diagnostic] = []
    /// 错误计数
    @Published public private(set) var errorCount: Int = 0
    /// 警告计数
    @Published public private(set) var warningCount: Int = 0
    
    private var cancellables = Set<AnyCancellable>()
    
    public init(lspService: LSPService = .shared) {
        self.lspService = lspService
        lspService.$currentDiagnostics
            .sink { [weak self] newDiagnostics in
                self?.diagnostics = newDiagnostics
                self?.updateCounts()
            }
            .store(in: &cancellables)
    }
    
    private func updateCounts() {
        // 单次遍历替代两次 filter
        var errors = 0, warnings = 0
        for diag in diagnostics {
            if diag.severity == .error { errors += 1 }
            else if diag.severity == .warning { warnings += 1 }
        }
        errorCount = errors
        warningCount = warnings
    }
    
    /// 获取指定行的诊断
    public func diagnosticsForLine(_ line: Int) -> [Diagnostic] {
        diagnostics.filter { diag in
            diag.range.start.line <= line && diag.range.end.line >= line
        }
    }
    
    /// 检查指定位置是否有错误
    public func hasErrorAt(line: Int, character: Int) -> Bool {
        diagnostics.contains { diag in
            diag.severity == .error &&
            diag.range.start.line <= line &&
            diag.range.end.line >= line &&
            (diag.range.start.line != line || diag.range.start.character <= character) &&
            (diag.range.end.line != line || diag.range.end.character >= character)
        }
    }
}

// MARK: - Code Completion Provider

/// LSP 代码补全提供者
@MainActor
public final class CompletionProvider: ObservableObject {
    
    private let lspService: LSPService
    
    @Published var completionItems: [CompletionItem] = []
    @Published var isLoading: Bool = false

    public init(lspService: LSPService = .shared) {
        self.lspService = lspService
    }
    
    /// 补全类型映射
    public static func completionKindString(_ kind: CompletionItemKind?) -> String {
        switch kind {
        case .text: return "Text"
        case .method: return "Method"
        case .function: return "Function"
        case .constructor: return "Constructor"
        case .field: return "Field"
        case .variable: return "Variable"
        case .class: return "Class"
        case .interface: return "Interface"
        case .module: return "Module"
        case .property: return "Property"
        case .unit: return "Unit"
        case .value: return "Value"
        case .enum: return "Enum"
        case .keyword: return "Keyword"
        case .snippet: return "Snippet"
        case .color: return "Color"
        case .file: return "File"
        case .reference: return "Reference"
        case .folder: return "Folder"
        case .enumMember: return "EnumMember"
        case .constant: return "Constant"
        case .struct: return "Struct"
        case .event: return "Event"
        case .operator: return "Operator"
        case .typeParameter: return "TypeParameter"
        default: return "Unknown"
        }
    }
    
    /// 补全图标
    public static func completionIcon(_ kind: CompletionItemKind?) -> String {
        switch kind {
        case .method, .constructor: return "square.and.arrow.up"
        case .function: return "function"
        case .field, .property: return "textformat"
        case .variable: return "variable"
        case .class: return "square.3.layers.3d"
        case .interface: return "square.on.square"
        case .module: return "cube.box"
        case .enum: return "circle.grid.2x2"
        case .keyword: return "rectangle.3.group"
        case .snippet: return "puzzlepiece.extension"
        case .file: return "doc"
        case .struct: return "rectangle.stack"
        default: return "text.bubble"
        }
    }
}

// MARK: - Semantic Tokens

public struct SemanticTokenMap: Sendable {
    fileprivate let tokenTypeMap: [CaptureName?]
    fileprivate let modifierMap: [CaptureModifier?]
    
    public init(semanticCapability: TwoTypeOption<SemanticTokensOptions, SemanticTokensRegistrationOptions>?) {
        guard let semanticCapability else {
            tokenTypeMap = []
            modifierMap = []
            return
        }
        
        let legend: SemanticTokensLegend
        switch semanticCapability {
        case .optionA(let options):
            legend = options.legend
        case .optionB(let options):
            legend = options.legend
        }
        
        tokenTypeMap = legend.tokenTypes.map { Self.captureName(forSemanticTokenType: $0) }
        modifierMap = legend.tokenModifiers.map { CaptureModifier.fromString($0) }
    }

    public static func captureName(forSemanticTokenType tokenType: String) -> CaptureName? {
        switch tokenType {
        case "namespace":
            return .type
        case "type", "class", "enum", "interface", "struct", "typeParameter":
            return .type
        case "parameter":
            return .parameter
        case "variable":
            return .variable
        case "property", "enumMember", "event":
            return .property
        case "function":
            return .function
        case "method":
            return .method
        case "macro":
            return .function
        case "keyword", "modifier", "operator":
            return .keyword
        case "comment":
            return .comment
        case "string", "regexp":
            return .string
        case "number":
            return .number
        default:
            return CaptureName.fromString(tokenType)
        }
    }
    
    /// 使用 LineOffsetTable 优化的快速解码（O(n) + O(m)，替代 O(n×m)）
    public func decodeWithTable(tokens: [SemanticToken], table: LineOffsetTable) -> [HighlightRange] {
        tokens.compactMap { token in
            let line = Int(token.line)
            let char = Int(token.char)
            let length = Int(token.length)
            guard let start = table.utf16Offset(line: line, character: char) else { return nil }
            let end = start + length
            guard end <= table.totalUTF16Length else { return nil }

            let typeIndex = Int(token.type)
            let capture = tokenTypeMap.indices.contains(typeIndex) ? tokenTypeMap[typeIndex] : nil
            let modifiers = decodeModifier(token.modifiers)

            return HighlightRange(range: NSRange(location: start, length: length), capture: capture, modifiers: modifiers)
        }
    }

    public func decode(tokens: [SemanticToken], content: String) -> [HighlightRange] {
        tokens.compactMap { token in
            guard let range = Self.nsRange(
                line: Int(token.line),
                character: Int(token.char),
                length: Int(token.length),
                in: content
            ) else {
                return nil
            }
            
            let typeIndex = Int(token.type)
            let capture = tokenTypeMap.indices.contains(typeIndex) ? tokenTypeMap[typeIndex] : nil
            let modifiers = decodeModifier(token.modifiers)
            
            return HighlightRange(range: range, capture: capture, modifiers: modifiers)
        }
    }
    
    /// 在后台线程解码语义 Token（P1.6 优化）
    /// 纯计算操作，不阻塞主线程
    /// 使用 DispatchQueue.global 执行解码，避免 Sendable 兼容性问题
    public func decodeInBackground(tokens: [SemanticToken], content: String) async -> [HighlightRange] {
        let tokenTypeMap = self.tokenTypeMap
        let modifierMap = self.modifierMap
        
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = tokens.compactMap { token -> HighlightRange? in
                    guard let range = SemanticTokenMap.nsRange(
                        line: Int(token.line),
                        character: Int(token.char),
                        length: Int(token.length),
                        in: content
                    ) else {
                        return nil
                    }
                    
                    let typeIndex = Int(token.type)
                    let capture = tokenTypeMap.indices.contains(typeIndex) ? tokenTypeMap[typeIndex] : nil
                    var modifiers: CaptureModifierSet = []
                    var raw = token.modifiers
                    while raw > 0 {
                        let idx = raw.trailingZeroBitCount
                        raw &= ~(1 << idx)
                        if modifierMap.indices.contains(idx), let modifier = modifierMap[idx] {
                            modifiers.insert(modifier)
                        }
                    }
                    
                    return HighlightRange(range: range, capture: capture, modifiers: modifiers)
                }
                continuation.resume(returning: result)
            }
        }
    }
    
    /// 同步解码语义 Token（在已隔离的后台上下文中使用）
    public func decodeSync(tokens: [SemanticToken], content: String) -> [HighlightRange] {
        tokens.compactMap { token -> HighlightRange? in
            guard let range = Self.nsRange(
                line: Int(token.line),
                character: Int(token.char),
                length: Int(token.length),
                in: content
            ) else {
                return nil
            }
            
            let typeIndex = Int(token.type)
            let capture = tokenTypeMap.indices.contains(typeIndex) ? tokenTypeMap[typeIndex] : nil
            var modifiers: CaptureModifierSet = []
            var raw = token.modifiers
            while raw > 0 {
                let idx = raw.trailingZeroBitCount
                raw &= ~(1 << idx)
                if modifierMap.indices.contains(idx), let modifier = modifierMap[idx] {
                    modifiers.insert(modifier)
                }
            }
            
            return HighlightRange(range: range, capture: capture, modifiers: modifiers)
        }
    }
    
    private func decodeModifier(_ raw: UInt32) -> CaptureModifierSet {
        var result: CaptureModifierSet = []
        var raw = raw
        while raw > 0 {
            let idx = raw.trailingZeroBitCount
            raw &= ~(1 << idx)
            guard let modifier = modifierMap.indices.contains(idx) ? modifierMap[idx] : nil else { continue }
            result.insert(modifier)
        }
        return result
    }
    
    public static func nsRange(line: Int, character: Int, length: Int, in content: String) -> NSRange? {
        guard line >= 0, character >= 0, length >= 0 else { return nil }
        guard let start = utf16Offset(line: line, character: character, in: content) else { return nil }
        let end = start + length
        guard end <= content.utf16.count else { return nil }
        return NSRange(location: start, length: length)
    }
    
    private static func utf16Offset(line: Int, character: Int, in content: String) -> Int? {
        var currentLine = 0
        var offset = 0
        var lineStartOffset = 0
        
        for scalar in content.unicodeScalars {
            if currentLine == line {
                break
            }
            offset += scalar.utf16.count
            if scalar == "\n" {
                currentLine += 1
                lineStartOffset = offset
            }
        }
        
        guard currentLine == line else { return nil }
        return min(lineStartOffset + character, content.utf16.count)
    }
}

private struct SemanticTokenRange {
    public let line: UInt32
    public let char: UInt32
    public let length: UInt32
}

public enum SemanticTokenDeltaGuard {
    public static func validatedEditRange(
        start: UInt,
        deleteCount: UInt,
        tokenCount: Int
    ) -> Range<Int>? {
        guard let startIndex = Int(exactly: start),
              let deleteLength = Int(exactly: deleteCount),
              startIndex >= 0,
              deleteLength >= 0,
              startIndex <= tokenCount,
              startIndex <= tokenCount - deleteLength else {
            return nil
        }
        return startIndex..<(startIndex + deleteLength)
    }

    public static func validatedInsertIndex(
        start: UInt,
        tokenCount: Int
    ) -> Int? {
        guard let startIndex = Int(exactly: start),
              startIndex >= 0,
              startIndex <= tokenCount else {
            return nil
        }
        return startIndex
    }
}

private final class SemanticTokenStorage {
    private struct CurrentState {
        let resultId: String?
        let tokenData: [UInt32]
        let tokens: [SemanticToken]
    }
    
    private var state: CurrentState?
    
    public var lastResultId: String? { state?.resultId }
    public var hasReceivedData: Bool { state != nil }
    public var tokens: [SemanticToken] { state?.tokens ?? [] }
    
    public func setData(_ data: borrowing SemanticTokens) {
        state = CurrentState(resultId: data.resultId, tokenData: data.data, tokens: data.decode())
    }
    
    public func applyDelta(_ deltas: SemanticTokensDelta) -> [SemanticTokenRange] {
        guard var tokenData = state?.tokenData else { return [] }
        var invalidatedSet: [SemanticTokenRange] = []
        
        for edit in deltas.edits.sorted(by: { $0.start > $1.start }) {
            guard let deleteRange = SemanticTokenDeltaGuard.validatedEditRange(
                start: edit.start,
                deleteCount: edit.deleteCount,
                tokenCount: tokenData.count
            ), let insertIndex = SemanticTokenDeltaGuard.validatedInsertIndex(
                start: edit.start,
                tokenCount: tokenData.count
            ) else {
                return []
            }
            invalidatedSet.append(
                contentsOf: invalidatedRanges(start: edit.start, length: edit.deleteCount, data: tokenData[...])
            )
            
            if edit.deleteCount > 0 {
                tokenData.replaceSubrange(deleteRange, with: edit.data ?? [])
            } else {
                tokenData.insert(contentsOf: edit.data ?? [], at: insertIndex)
            }
            
            if let inserted = edit.data, !inserted.isEmpty {
                invalidatedSet.append(
                    contentsOf: invalidatedRanges(start: edit.start, length: UInt(inserted.count), data: tokenData[...])
                )
            }
        }
        
        let decodedTokens = SemanticTokens(data: tokenData).decode()
        state = CurrentState(resultId: deltas.resultId, tokenData: tokenData, tokens: decodedTokens)
        return invalidatedSet
    }
    
    private func invalidatedRanges(start: UInt, length: UInt, data: ArraySlice<UInt32>) -> [SemanticTokenRange] {
        guard length > 0, !data.isEmpty else { return [] }
        
        var ranges: [SemanticTokenRange] = []
        var idx = Int(start - (start % 5))
        let end = Int(start + length)
        
        while idx + 2 < data.count && idx < end {
            ranges.append(
                SemanticTokenRange(
                    line: data[idx],
                    char: data[idx + 1],
                    length: data[idx + 2]
                )
            )
            idx += 5
        }
        return ranges
    }
}

@MainActor
public final class SemanticTokenHighlightProvider: HighlightProviding, SuperEditorSemanticTokenProvider {
    private let lspService: LSPService
    private let uriProvider: () -> String?
    private let requestGeneration = RequestGeneration()
    private var textView: TextView?
    private var highlights: [HighlightRange] = []
    private var storage = SemanticTokenStorage()
    private var isRefreshing = false
    private var needsRefreshAgain = false
    private var pendingEditCallback: ((Result<IndexSet, Error>) -> Void)?
    private var pendingFallbackRange: NSRange?
    private var viewportRefreshTask: Task<Void, Never>?
    /// applyEdit 防抖任务：快速连续按键时延迟 refresh，避免每次按键都触发 LSP 请求
    private var editDebounceTask: Task<Void, Never>?
    private var scrollBoundsObserver: NSObjectProtocol?
    private var scrollFrameObserver: NSObjectProtocol?
    private var lastViewportRefreshLineRange: Range<Int>?
    private var isEnabled = true
    
    public init(
        lspService: LSPService = .shared,
        uriProvider: @escaping () -> String?
    ) {
        self.lspService = lspService
        self.uriProvider = uriProvider
    }
    
    public func setUp(textView: TextView, codeLanguage: EditorLanguageContext) {
        requestGeneration.invalidate()
        self.textView = textView
        installViewportObservers(for: textView)
        if isEnabled {
            refreshSemanticTokens()
        } else {
            clearSemanticTokens()
        }
    }

    public func setEnabled(_ enabled: Bool) {
        guard isEnabled != enabled else { return }
        isEnabled = enabled
        if enabled {
            refreshSemanticTokens()
        } else {
            clearSemanticTokens()
        }
    }
    
    public func scheduleViewportRefresh() {
        guard isEnabled else { return }
        viewportRefreshTask?.cancel()
        viewportRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.refreshSemanticTokens()
            }
        }
    }

    private func scheduleViewportRefreshIfNeeded(for textView: TextView) {
        guard isEnabled else { return }
        guard let lineRange = visibleLineRange(in: textView) else {
            scheduleViewportRefresh()
            return
        }

        guard let previous = lastViewportRefreshLineRange else {
            lastViewportRefreshLineRange = lineRange
            scheduleViewportRefresh()
            return
        }

        let startDelta = abs(lineRange.lowerBound - previous.lowerBound)
        let endDelta = abs(lineRange.upperBound - previous.upperBound)
        guard startDelta >= 5 || endDelta >= 5 else { return }
        lastViewportRefreshLineRange = lineRange
        scheduleViewportRefresh()
    }

    private func visibleLineRange(in textView: TextView) -> Range<Int>? {
        guard let visibleTextRange = textView.visibleTextRange,
              let layoutManager = textView.layoutManager else {
            return nil
        }
        let totalLines = layoutManager.lineCount
        let startLine = layoutManager.textLineForOffset(visibleTextRange.location)?.index ?? 0
        let endOffset = max(visibleTextRange.location, visibleTextRange.max - 1)
        let endLine = layoutManager.textLineForOffset(endOffset)?.index ?? startLine
        return startLine..<min(totalLines, endLine + 1)
    }
    
    public func applyEdit(
        textView: TextView,
        range: NSRange,
        delta: Int,
        completion: @escaping @MainActor (Result<IndexSet, Error>) -> Void
    ) {
        guard isEnabled else {
            completion(.success(IndexSet(integersIn: textView.documentRange)))
            return
        }
        if let previous = pendingEditCallback {
            previous(.success(IndexSet()))
        }
        pendingEditCallback = completion
        pendingFallbackRange = expandedInvalidationRange(
            from: range,
            delta: delta,
            documentLength: textView.documentRange.length
        )
        // ✅ 防抖：先立即用 fallback range 回调编辑器（保证文本不丢），
        // 然后延迟 80ms 再请求 LSP refresh。连续快速按键时只触发最后一次。
        editDebounceTask?.cancel()
        editDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            self?.refreshSemanticTokens()
        }
    }
    
    public func queryHighlightsFor(
        textView: TextView,
        range: NSRange,
        completion: @escaping @MainActor (Result<[HighlightRange], Error>) -> Void
    ) {
        guard isEnabled else {
            completion(.success([]))
            return
        }
        let query = range
        let result = highlights.compactMap { item -> HighlightRange? in
            let intersection = NSIntersectionRange(item.range, query)
            guard intersection.length > 0 else { return nil }
            return HighlightRange(range: intersection, capture: item.capture, modifiers: item.modifiers)
        }
        completion(.success(result))
    }
    
    private func refreshSemanticTokens() {
        guard isEnabled else { return }
        guard !isRefreshing else {
            needsRefreshAgain = true
            return
        }
        guard let uri = uriProvider(), let textView else { return }
        isRefreshing = true
        let generation = requestGeneration.next()
        
        Task { [weak self] in
            guard let self else { return }
            defer {
                Task { @MainActor in
                    self.isRefreshing = false
                    if self.needsRefreshAgain {
                        self.needsRefreshAgain = false
                        self.refreshSemanticTokens()
                    }
                }
            }
            
            guard let map = await MainActor.run(body: { self.lspService.currentSemanticTokenMap }) else {
                return
            }
            
            let invalidatedRanges: [NSRange]
            let refreshedStorage: SemanticTokenStorage
            
            if let previousResultId = storage.lastResultId,
               let deltaResponse = await lspService.requestSemanticTokensDelta(uri: uri, previousResultId: previousResultId) {
                guard requestGeneration.isCurrent(generation) else { return }
                switch deltaResponse {
                case .optionA(let full):
                    var nextStorage = storage
                    nextStorage.setData(full)
                    refreshedStorage = nextStorage
                    invalidatedRanges = [textView.documentRange]
                case .optionB(let delta):
                    var nextStorage = storage
                    let changed = nextStorage.applyDelta(delta)
                    refreshedStorage = nextStorage
                    // 使用 LineOffsetTable 快速计算 invalidated ranges
                    let deltaTable = LineOffsetTable(content: textView.string)
                    invalidatedRanges = changed.compactMap { token in
                        guard let start = deltaTable.utf16Offset(line: Int(token.line), character: Int(token.char)) else { return nil }
                        let length = Int(token.length)
                        guard start + length <= deltaTable.totalUTF16Length else { return nil }
                        return NSRange(location: start, length: length)
                    }
                case .none:
                    if let full = await lspService.requestSemanticTokens(uri: uri) {
                        guard requestGeneration.isCurrent(generation) else { return }
                        var nextStorage = storage
                        nextStorage.setData(full)
                        refreshedStorage = nextStorage
                        invalidatedRanges = [textView.documentRange]
                    } else {
                        guard requestGeneration.isCurrent(generation) else { return }
                        refreshedStorage = storage
                        invalidatedRanges = []
                    }
                }
            } else if let full = await lspService.requestSemanticTokens(uri: uri) {
                guard requestGeneration.isCurrent(generation) else { return }
                var nextStorage = storage
                nextStorage.setData(full)
                refreshedStorage = nextStorage
                invalidatedRanges = [textView.documentRange]
            } else {
                return
            }
            
            // Token 解码优化：使用 LineOffsetTable 将 O(n×m) 降至 O(n)+m
            let localTokens = refreshedStorage.tokens
            let localContent = textView.string
            let table = LineOffsetTable(content: localContent)
            let decoded = map.decodeWithTable(tokens: localTokens, table: table)
            await MainActor.run {
                guard self.requestGeneration.isCurrent(generation) else { return }
                self.storage = refreshedStorage
                self.highlights = decoded
                self.completePendingEdit(using: invalidatedRanges, documentRange: textView.documentRange)
            }
        }
    }
    
    private func expandedInvalidationRange(from range: NSRange, delta: Int, documentLength: Int) -> NSRange {
        let padding = 128
        let start = max(0, range.location - padding)
        let length = max(0, range.length + max(0, delta) + padding * 2)
        let end = min(documentLength, start + length)
        return NSRange(location: start, length: max(0, end - start))
    }
    
    private func completePendingEdit(using ranges: [NSRange], documentRange: NSRange) {
        guard let callback = pendingEditCallback else { return }
        pendingEditCallback = nil
        
        if !ranges.isEmpty {
            callback(.success(IndexSet(ranges: ranges)))
            pendingFallbackRange = nil
            return
        }
        
        if let fallback = pendingFallbackRange, fallback.length > 0 {
            callback(.success(IndexSet(integersIn: fallback)))
            pendingFallbackRange = nil
            return
        }
        
        callback(.success(IndexSet(integersIn: documentRange)))
    }

    private func clearSemanticTokens() {
        requestGeneration.invalidate()
        viewportRefreshTask?.cancel()
        editDebounceTask?.cancel()
        isRefreshing = false
        needsRefreshAgain = false
        pendingFallbackRange = nil
        lastViewportRefreshLineRange = nil
        if let callback = pendingEditCallback {
            pendingEditCallback = nil
            callback(.success(IndexSet()))
        }
        storage = SemanticTokenStorage()
        highlights = []
    }
    
    private func installViewportObservers(for textView: TextView) {
        scrollBoundsObserver.map(NotificationCenter.default.removeObserver)
        scrollFrameObserver.map(NotificationCenter.default.removeObserver)
        scrollBoundsObserver = nil
        scrollFrameObserver = nil
        
        guard let scrollView = textView.enclosingScrollView else { return }
        let clipView = scrollView.contentView
        
        scrollBoundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: clipView,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleViewportRefreshIfNeeded(for: textView)
        }
        
        scrollFrameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: clipView,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleViewportRefreshIfNeeded(for: textView)
        }
    }
    
    private func removeViewportObservers() {
        if let observer = scrollBoundsObserver {
            NotificationCenter.default.removeObserver(observer)
            scrollBoundsObserver = nil
        }
        if let observer = scrollFrameObserver {
            NotificationCenter.default.removeObserver(observer)
            scrollFrameObserver = nil
        }
        lastViewportRefreshLineRange = nil
    }
    
    deinit {
        requestGeneration.invalidate()
        viewportRefreshTask?.cancel()
        editDebounceTask?.cancel()
    }
}
