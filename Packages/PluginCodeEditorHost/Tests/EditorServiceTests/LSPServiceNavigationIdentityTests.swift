#if canImport(XCTest)
import Foundation
import LanguageServerProtocol
import XCTest
@testable import EditorService

private enum FakeNavigationLSPError: Error {
    case shutdownRequested
    case unexpectedRequest
    case injectedFailure
}

private final class FakeNavigationLSPChannel: @unchecked Sendable, ServerConnection {
    struct Handlers {
        var notification: (@Sendable (ClientNotification) async throws -> Void)?
        var definition: (@Sendable (TextDocumentPositionParams) async throws -> DefinitionResponse)?
        var reference: (@Sendable (ReferenceParams) async throws -> [Location])?
        var declaration: (@Sendable (TextDocumentPositionParams) async throws -> DeclarationResponse)?
        var typeDefinition: (@Sendable (TextDocumentPositionParams) async throws -> TypeDefinitionResponse)?
        var implementation: (@Sendable (TextDocumentPositionParams) async throws -> ImplementationResponse)?
    }

    typealias NotificationHandler = @Sendable (ClientNotification) async throws -> Void

    private let lock = NSLock()
    private let streamContinuation: AsyncStream<ServerEvent>.Continuation
    let eventSequence: AsyncStream<ServerEvent>

    private var _handlers = Handlers()
    private var _requestMethods: [ClientRequest.Method] = []
    private var _didOpenURIs: [String] = []
    private var _didChangeURIs: [String] = []
    private var _didCloseURIs: [String] = []
    private var _didExit = false

    var handlers: Handlers {
        get { lock.withLock { _handlers } }
        set { lock.withLock { _handlers = newValue } }
    }

    init() {
        let stream = AsyncStream<ServerEvent>.makeStream(bufferingPolicy: .unbounded)
        self.eventSequence = stream.stream
        self.streamContinuation = stream.continuation
    }

    func finishEvents() {
        streamContinuation.finish()
    }

    var didOpenURIs: [String] {
        lock.withLock { _didOpenURIs }
    }

    var didChangeURIs: [String] {
        lock.withLock { _didChangeURIs }
    }

    var didCloseURIs: [String] {
        lock.withLock { _didCloseURIs }
    }

    var didExit: Bool {
        lock.withLock { _didExit }
    }

    func countRequests(_ method: ClientRequest.Method) -> Int {
        lock.withLock { _requestMethods.filter { $0 == method }.count }
    }

    func sendNotification(_ notif: ClientNotification) async throws {
        let notificationHandler: NotificationHandler? = lock.withLock {
            switch notif {
            case .textDocumentDidOpen(let params):
                _didOpenURIs.append(params.textDocument.uri)
            case .textDocumentDidChange(let params):
                _didChangeURIs.append(params.textDocument.uri)
            case .textDocumentDidClose(let params):
                _didCloseURIs.append(params.textDocument.uri)
            case .exit:
                _didExit = true
            default:
                break
            }
            return _handlers.notification
        }

        if let notificationHandler {
            try await notificationHandler(notif)
        }
    }

    func sendRequest<Response: Decodable & Sendable>(_ request: ClientRequest) async throws -> Response {
        lock.withLock { _requestMethods.append(request.method) }

        let currentHandlers = handlers
        switch request.method {
        case .shutdown:
            throw FakeNavigationLSPError.shutdownRequested
        case .textDocumentDefinition:
            guard case .definition(let params, _) = request else { throw FakeNavigationLSPError.unexpectedRequest }
            let value: DefinitionResponse
            if let handler = currentHandlers.definition {
                value = try await handler(params)
            } else {
                value = nil
            }
            return value as! Response
        case .textDocumentReferences:
            guard case .references(let params, _) = request else { throw FakeNavigationLSPError.unexpectedRequest }
            let value: ReferenceResponse
            if let handler = currentHandlers.reference {
                value = try await handler(params)
            } else {
                value = []
            }
            return value as! Response
        case .textDocumentDeclaration:
            guard case .declaration(let params, _) = request else { throw FakeNavigationLSPError.unexpectedRequest }
            let value: DeclarationResponse
            if let handler = currentHandlers.declaration {
                value = try await handler(params)
            } else {
                value = nil
            }
            return value as! Response
        case .textDocumentTypeDefinition:
            guard case .typeDefinition(let params, _) = request else { throw FakeNavigationLSPError.unexpectedRequest }
            let value: TypeDefinitionResponse
            if let handler = currentHandlers.typeDefinition {
                value = try await handler(params)
            } else {
                value = nil
            }
            return value as! Response
        case .textDocumentImplementation:
            guard case .implementation(let params, _) = request else { throw FakeNavigationLSPError.unexpectedRequest }
            let value: ImplementationResponse
            if let handler = currentHandlers.implementation {
                value = try await handler(params)
            } else {
                value = nil
            }
            return value as! Response
        default:
            throw FakeNavigationLSPError.unexpectedRequest
        }
    }
}

private final class LockedCallIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

@MainActor
private func makeFakeNavigationLanguageServer(
    languageId: String,
    channel: FakeNavigationLSPChannel,
    rootURL: URL
) -> LanguageServer {
    var capabilities = ServerCapabilities()
    capabilities.textDocumentSync = .optionB(.incremental)
    capabilities.declarationProvider = .optionA(true)
    capabilities.typeDefinitionProvider = .optionA(true)
    capabilities.implementationProvider = .optionA(true)

    let connection = ManagedLSPConnection(
        channel: channel,
        initializeParamsProvider: {
            InitializeParams(
                processId: nil,
                clientInfo: nil,
                locale: nil,
                rootPath: rootURL.path,
                rootUri: rootURL.absoluteString,
                initializationOptions: nil,
                capabilities: ClientCapabilities(
                    workspace: nil,
                    textDocument: nil,
                    window: nil,
                    general: nil,
                    experimental: nil
                ),
                trace: nil,
                workspaceFolders: nil
            )
        },
        workspaceFolders: [],
        workspaceFoldersProvider: nil,
        capabilities: capabilities
    )
    return LanguageServer(
        languageId: languageId,
        config: LSPConfig.ServerConfig(languageId: languageId, execPath: "/usr/bin/false"),
        server: connection,
        processHandle: nil,
        rootPath: rootURL
    )
}

@MainActor
private func makeLSPIdentityContext() -> (LSPService, String, URL) {
    let languageId = "test-lsp-nav-\(UUID().uuidString.prefix(8).lowercased())"
    LSPConfig.registerServerConfig(
        for: languageId,
        config: LSPConfig.ServerConfig(languageId: languageId, execPath: "/usr/bin/false")
    )
    let rootURL = URL(fileURLWithPath: "/tmp/LSPNavIdentityRoot-\(UUID().uuidString.prefix(8))", isDirectory: true)
    let service = LSPService()
    service.setProjectRootPath(rootURL.path)
    return (service, languageId, rootURL)
}

private let lspTestRange = LSPRange(start: Position(line: 0, character: 0), end: Position(line: 0, character: 1))

@MainActor
final class LSPServiceNavigationIdentityTests: XCTestCase {
    func testNavigationRequestsReturnResultsOnCurrentServer() async {
        let (service, languageId, rootURL) = makeLSPIdentityContext()
        let channel = FakeNavigationLSPChannel()
        let server = makeFakeNavigationLanguageServer(languageId: languageId, channel: channel, rootURL: rootURL)
        defer {
            service.stopAll()
            channel.finishEvents()
        }
        service.serverFactoryForTesting = { _, _, _, _, _ in server }

        let uri = URL(fileURLWithPath: "/tmp/LSPPositiveA.swift").absoluteString
        await service.openDocument(uri: uri, languageId: languageId, text: "let alpha = 1\n", version: 1)

        let target = Location(uri: uri, range: LSPRange(start: Position(line: 4, character: 2), end: Position(line: 4, character: 7)))
        channel.handlers.definition = { _ in .optionA(target) }
        channel.handlers.reference = { _ in [target] }
        channel.handlers.declaration = { _ in .optionA(target) }
        channel.handlers.typeDefinition = { _ in .optionA(target) }
        channel.handlers.implementation = { _ in .optionA(target) }

        let definition = await service.requestDefinition(uri: uri, line: 0, character: 4)
        XCTAssertEqual(definition, target)

        let references = await service.requestReferences(uri: uri, line: 0, character: 4)
        XCTAssertEqual(references, [target])

        let declaration = await service.requestDeclaration(uri: uri, line: 0, character: 4)
        XCTAssertEqual(service.parseLocationResponse(declaration), target)

        let typeDefinition = await service.requestTypeDefinition(uri: uri, line: 0, character: 4)
        XCTAssertEqual(service.parseLocationResponse(typeDefinition), target)

        let implementation = await service.requestImplementation(uri: uri, line: 0, character: 4)
        XCTAssertEqual(service.parseLocationResponse(implementation), target)
    }

    /// AGENTS.md：A→B→A 后 currentURI 与 server 都恢复成旧值，只有 documentOpenGeneration 不同，旧 definition 结果仍须丢弃。
    func testRequestDefinitionDropsLateResponseAfterReopeningSameURI() async {
        let (service, languageId, rootURL) = makeLSPIdentityContext()
        let channel = FakeNavigationLSPChannel()
        let server = makeFakeNavigationLanguageServer(languageId: languageId, channel: channel, rootURL: rootURL)
        defer {
            channel.handlers.definition = nil
            service.stopAll()
            channel.finishEvents()
        }
        service.serverFactoryForTesting = { _, _, _, _, _ in server }

        let uriA = URL(fileURLWithPath: "/tmp/LSPReopenA.swift").absoluteString
        let uriB = URL(fileURLWithPath: "/tmp/LSPReopenB.swift").absoluteString
        await service.openDocument(uri: uriA, languageId: languageId, text: "let alpha = 1\n", version: 1)
        XCTAssertEqual(service.currentURIForTesting, uriA)

        let staleTarget = Location(uri: uriB, range: LSPRange(start: Position(line: 9, character: 0), end: Position(line: 9, character: 5)))
        let entered = NavigationTestLatch()
        let gate = NavigationTestLatch()
        let handlerCallIndex = LockedCallIndex()

        channel.handlers.definition = { _ in
            if handlerCallIndex.next() == 1 {
                await entered.signalEntered()
                await gate.waitUntilReleased()
            }
            let response: DefinitionResponse = .optionA(staleTarget)
            return response
        }

        let slowRequest = Task { @MainActor in
            await service.requestDefinition(uri: uriA, line: 0, character: 4)
        }
        await entered.waitUntilEntered()

        await service.openDocument(uri: uriB, languageId: languageId, text: "let beta = 2\n", version: 1)
        await service.openDocument(uri: uriA, languageId: languageId, text: "let alpha = 10\n", version: 3)
        XCTAssertEqual(service.currentURIForTesting, uriA)
        XCTAssertTrue(service.serverForTesting === server)

        await gate.release()
        let staleResult = await slowRequest.value
        XCTAssertNil(staleResult)

        let freshResult = await service.requestDefinition(uri: uriA, line: 0, character: 4)
        XCTAssertEqual(freshResult, staleTarget)
    }

    func testAllNavigationRequestsDropLateResultsAfterStopAll() async {
        for kind in ["definition", "references", "declaration", "typeDefinition", "implementation"] {
            let (service, languageId, rootURL) = makeLSPIdentityContext()
            let channel = FakeNavigationLSPChannel()
            let server = makeFakeNavigationLanguageServer(languageId: languageId, channel: channel, rootURL: rootURL)
            service.serverFactoryForTesting = { _, _, _, _, _ in server }

            let uri = URL(fileURLWithPath: "/tmp/LSPStopAll-\(kind).swift").absoluteString
            await service.openDocument(uri: uri, languageId: languageId, text: "let alpha = 1\n", version: 1)

            let target = Location(uri: uri, range: LSPRange(start: Position(line: 4, character: 2), end: Position(line: 4, character: 7)))
            let entered = NavigationTestLatch()
            let gate = NavigationTestLatch()

            switch kind {
            case "definition":
                channel.handlers.definition = { _ in
                    await entered.signalEntered()
                    await gate.waitUntilReleased()
                    return .optionA(target)
                }
            case "references":
                channel.handlers.reference = { _ in
                    await entered.signalEntered()
                    await gate.waitUntilReleased()
                    return [target]
                }
            case "declaration":
                channel.handlers.declaration = { _ in
                    await entered.signalEntered()
                    await gate.waitUntilReleased()
                    return .optionA(target)
                }
            case "typeDefinition":
                channel.handlers.typeDefinition = { _ in
                    await entered.signalEntered()
                    await gate.waitUntilReleased()
                    return .optionA(target)
                }
            default:
                channel.handlers.implementation = { _ in
                    await entered.signalEntered()
                    await gate.waitUntilReleased()
                    return .optionA(target)
                }
            }

            let task = Task { @MainActor in
                switch kind {
                case "definition":
                    let location = await service.requestDefinition(uri: uri, line: 0, character: 4)
                    return location != nil
                case "references":
                    let locations = await service.requestReferences(uri: uri, line: 0, character: 4)
                    return !locations.isEmpty
                case "declaration":
                    let response = await service.requestDeclaration(uri: uri, line: 0, character: 4)
                    return service.parseLocationResponse(response) != nil
                case "typeDefinition":
                    let response = await service.requestTypeDefinition(uri: uri, line: 0, character: 4)
                    return service.parseLocationResponse(response) != nil
                default:
                    let response = await service.requestImplementation(uri: uri, line: 0, character: 4)
                    return service.parseLocationResponse(response) != nil
                }
            }

            await entered.waitUntilEntered()
            service.stopAll()
            await gate.release()
            let returnedValue = await task.value
            XCTAssertFalse(returnedValue, "Stale \(kind) result should be dropped after stopAll")
            XCTAssertNil(service.serverForTesting)
            XCTAssertNil(service.currentURIForTesting)
            channel.finishEvents()
        }
    }

    func testFlushChangeLateCompletionAfterSwitchToBDoesNotDropBPendingEdits() async {
        let (service, languageId, rootURL) = makeLSPIdentityContext()
        let channel = FakeNavigationLSPChannel()
        let server = makeFakeNavigationLanguageServer(languageId: languageId, channel: channel, rootURL: rootURL)
        defer {
            channel.handlers.notification = nil
            service.stopAll()
            channel.finishEvents()
        }
        service.serverFactoryForTesting = { _, _, _, _, _ in server }

        let uriA = URL(fileURLWithPath: "/tmp/LSPFlushA.swift").absoluteString
        let uriB = URL(fileURLWithPath: "/tmp/LSPFlushB.swift").absoluteString
        await service.openDocument(uri: uriA, languageId: languageId, text: "let alpha = 1\n", version: 1)

        let changeEntered = NavigationTestLatch()
        let changeGate = NavigationTestLatch()
        let changeCallIndex = LockedCallIndex()
        channel.handlers.notification = { notif in
            guard case .textDocumentDidChange(let params) = notif, params.textDocument.uri == uriA else { return }
            if changeCallIndex.next() == 1 {
                await changeEntered.signalEntered()
                await changeGate.waitUntilReleased()
            }
        }

        service.documentDidChange(uri: uriA, range: lspTestRange, text: "x", version: 2)
        let slowDefinition = Task { @MainActor in
            await service.requestDefinition(uri: uriA, line: 0, character: 4)
        }
        await changeEntered.waitUntilEntered()

        await service.openDocument(uri: uriB, languageId: languageId, text: "let beta = 2\n", version: 1)
        service.documentDidChange(uri: uriB, range: lspTestRange, text: "y", version: 2)
        XCTAssertEqual(service.pendingChangesCountForTesting, 1)

        await changeGate.release()
        let staleResult = await slowDefinition.value
        XCTAssertNil(staleResult)
        XCTAssertEqual(service.pendingChangesCountForTesting, 1, "B's pending edit must not be removed by A's late flush")
        XCTAssertEqual(channel.countRequests(.textDocumentDefinition), 0, "Stale requestDefinition must not send LSP request")
        XCTAssertEqual(service.currentURIForTesting, uriB)
    }

    /// AGENTS.md：A→B→A 后再次编辑 A，旧 A 的 didChange 迟到（无论成功或抛错）都不得清空新入队的 pendingChanges。
    func testFlushChangeLateCompletionAfterReopeningADoesNotDropNewEdits() async {
        for shouldThrow in [false, true] {
            let (service, languageId, rootURL) = makeLSPIdentityContext()
            let channel = FakeNavigationLSPChannel()
            let server = makeFakeNavigationLanguageServer(languageId: languageId, channel: channel, rootURL: rootURL)
            service.serverFactoryForTesting = { _, _, _, _, _ in server }

            let uriA = URL(fileURLWithPath: "/tmp/LSPFlushReopenA.swift").absoluteString
            let uriB = URL(fileURLWithPath: "/tmp/LSPFlushReopenB.swift").absoluteString
            await service.openDocument(uri: uriA, languageId: languageId, text: "let alpha = 1\n", version: 1)

            let changeEntered = NavigationTestLatch()
            let changeGate = NavigationTestLatch()
            let changeCallIndex = LockedCallIndex()
            channel.handlers.notification = { notif in
                guard case .textDocumentDidChange(let params) = notif, params.textDocument.uri == uriA else { return }
                if changeCallIndex.next() == 1 {
                    await changeEntered.signalEntered()
                    await changeGate.waitUntilReleased()
                    if shouldThrow {
                        throw FakeNavigationLSPError.injectedFailure
                    }
                }
            }

            service.documentDidChange(uri: uriA, range: lspTestRange, text: "old", version: 2)
            let slowDefinition = Task { @MainActor in
                await service.requestDefinition(uri: uriA, line: 0, character: 4)
            }
            await changeEntered.waitUntilEntered()

            await service.openDocument(uri: uriB, languageId: languageId, text: "let beta = 2\n", version: 1)
            await service.openDocument(uri: uriA, languageId: languageId, text: "let alpha = 10\n", version: 3)
            service.documentDidChange(uri: uriA, range: lspTestRange, text: "new", version: 4)
            XCTAssertEqual(service.pendingChangesCountForTesting, 1)

            await changeGate.release()
            let staleResult = await slowDefinition.value
            XCTAssertNil(staleResult, "stale flush after reopen A (shouldThrow=\(shouldThrow))")
            XCTAssertEqual(service.pendingChangesCountForTesting, 1, "New A edit must survive old A flush (shouldThrow=\(shouldThrow))")
            XCTAssertEqual(channel.countRequests(.textDocumentDefinition), 0)

            channel.handlers.notification = nil
            service.stopAll()
            channel.finishEvents()
        }
    }

    func testOpenDocumentSlowDidOpenFailureDoesNotClobberNewerDocument() async {
        for shouldThrow in [false, true] {
            let (service, _, rootURL) = makeLSPIdentityContext()
            let langA = "test-lsp-langA-\(UUID().uuidString.prefix(8))"
            let langB = "test-lsp-langB-\(UUID().uuidString.prefix(8))"
            LSPConfig.registerServerConfig(for: langA, config: .init(languageId: langA, execPath: "/usr/bin/false"))
            LSPConfig.registerServerConfig(for: langB, config: .init(languageId: langB, execPath: "/usr/bin/false"))

            let channelA = FakeNavigationLSPChannel()
            let channelB = FakeNavigationLSPChannel()
            let serverA = makeFakeNavigationLanguageServer(languageId: langA, channel: channelA, rootURL: rootURL)
            let serverB = makeFakeNavigationLanguageServer(languageId: langB, channel: channelB, rootURL: rootURL)

            service.serverFactoryForTesting = { languageId, _, _, _, _ in
                languageId == langA ? serverA : serverB
            }

            let openEntered = NavigationTestLatch()
            let openGate = NavigationTestLatch()
            channelA.handlers.notification = { notif in
                guard case .textDocumentDidOpen = notif else { return }
                await openEntered.signalEntered()
                await openGate.waitUntilReleased()
                if shouldThrow {
                    throw FakeNavigationLSPError.injectedFailure
                }
            }

            let uriA = URL(fileURLWithPath: "/tmp/LSPSlowOpenA.swift").absoluteString
            let uriB = URL(fileURLWithPath: "/tmp/LSPSlowOpenB.swift").absoluteString

            let slowA = Task { @MainActor in
                await service.openDocument(uri: uriA, languageId: langA, text: "let a = 1\n", version: 1)
            }
            await openEntered.waitUntilEntered()
            XCTAssertEqual(service.currentURIForTesting, uriA)

            await service.openDocument(uri: uriB, languageId: langB, text: "let b = 2\n", version: 1)
            XCTAssertEqual(service.currentURIForTesting, uriB)
            XCTAssertTrue(service.serverForTesting === serverB)

            await openGate.release()
            await slowA.value

            XCTAssertEqual(service.currentURIForTesting, uriB, "Late A didOpen completion must not clobber B (shouldThrow=\(shouldThrow))")
            XCTAssertTrue(service.serverForTesting === serverB)
            XCTAssertNil(service.inFlightOpenURIForTesting)
            XCTAssertTrue(channelB.didOpenURIs.contains(uriB))

            channelA.handlers.notification = nil
            service.stopAll()
            channelA.finishEvents()
            channelB.finishEvents()
        }
    }

    func testEnsureServerConcurrentDifferentLanguagesSerializeWithoutLivelock() async {
        let (service, _, rootURL) = makeLSPIdentityContext()
        let langA = "test-lsp-concA-\(UUID().uuidString.prefix(8))"
        let langB = "test-lsp-concB-\(UUID().uuidString.prefix(8))"
        LSPConfig.registerServerConfig(for: langA, config: .init(languageId: langA, execPath: "/usr/bin/false"))
        LSPConfig.registerServerConfig(for: langB, config: .init(languageId: langB, execPath: "/usr/bin/false"))

        let channelA = FakeNavigationLSPChannel()
        let channelB = FakeNavigationLSPChannel()
        let serverA = makeFakeNavigationLanguageServer(languageId: langA, channel: channelA, rootURL: rootURL)
        let serverB = makeFakeNavigationLanguageServer(languageId: langB, channel: channelB, rootURL: rootURL)

        let factoryEntered = NavigationTestLatch()
        let factoryGate = NavigationTestLatch()
        service.serverFactoryForTesting = { languageId, _, _, _, _ in
            if languageId == langA {
                await factoryEntered.signalEntered()
                await factoryGate.waitUntilReleased()
                return serverA
            }
            return serverB
        }

        let uriA = URL(fileURLWithPath: "/tmp/LSPLiveA.swift").absoluteString
        let uriB = URL(fileURLWithPath: "/tmp/LSPLiveB.swift").absoluteString

        let taskA = Task { @MainActor in
            await service.openDocument(uri: uriA, languageId: langA, text: "let a = 1\n", version: 1)
        }
        await factoryEntered.waitUntilEntered()

        let taskB = Task { @MainActor in
            await service.openDocument(uri: uriB, languageId: langB, text: "let b = 2\n", version: 1)
        }
        try? await Task.sleep(nanoseconds: 20_000_000)
        XCTAssertNil(service.currentURIForTesting)

        await factoryGate.release()
        await taskA.value
        await taskB.value

        XCTAssertEqual(service.currentURIForTesting, uriB)
        XCTAssertTrue(service.serverForTesting === serverB)
        XCTAssertTrue(channelA.didExit, "Superseded serverA should have been shut down by langB server startup")
        service.stopAll()
        channelA.finishEvents()
        channelB.finishEvents()
    }

    func testStopAllDuringServerFactoryShutsDownLateServerAndLeavesStateClean() async {
        let (service, languageId, rootURL) = makeLSPIdentityContext()
        let channelLate = FakeNavigationLSPChannel()
        let serverLate = makeFakeNavigationLanguageServer(languageId: languageId, channel: channelLate, rootURL: rootURL)

        let factoryEntered = NavigationTestLatch()
        let factoryGate = NavigationTestLatch()
        service.serverFactoryForTesting = { _, _, _, _, _ in
            await factoryEntered.signalEntered()
            await factoryGate.waitUntilReleased()
            return serverLate
        }

        let uriA = URL(fileURLWithPath: "/tmp/LSPLateFactory.swift").absoluteString
        let taskA = Task { @MainActor in
            await service.openDocument(uri: uriA, languageId: languageId, text: "let a = 1\n", version: 1)
        }
        await factoryEntered.waitUntilEntered()

        service.stopAll()
        await factoryGate.release()
        await taskA.value

        XCTAssertNil(service.serverForTesting)
        XCTAssertNil(service.currentURIForTesting)
        XCTAssertFalse(service.isInitializing)
        XCTAssertTrue(channelLate.didExit, "Late-created server must be shut down and receive exit notification")
        channelLate.finishEvents()
    }
}
#endif
