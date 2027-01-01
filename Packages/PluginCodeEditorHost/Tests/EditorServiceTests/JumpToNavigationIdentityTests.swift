#if canImport(XCTest)
import AppKit
import EditorKernel
import EditorSource
import Foundation
import LanguageServerProtocol
import SwiftUI
import XCTest
@testable import EditorService

@MainActor
private final class StubNavigationLSPClient: LSPCoordinator {
    var definitionHandler: (@MainActor (_ line: Int, _ character: Int) async -> Location?)?
    var declarationHandler: (@MainActor (_ line: Int, _ character: Int) async -> Location?)?
    var typeDefinitionHandler: (@MainActor (_ line: Int, _ character: Int) async -> Location?)?
    var implementationHandler: (@MainActor (_ line: Int, _ character: Int) async -> Location?)?
    private(set) var calls: [String] = []

    override func requestDefinition(line: Int, character: Int) async -> Location? {
        calls.append("definition")
        guard let definitionHandler else { return nil }
        return await definitionHandler(line, character)
    }

    override func requestDeclaration(line: Int, character: Int) async -> Location? {
        calls.append("declaration")
        guard let declarationHandler else { return nil }
        return await declarationHandler(line, character)
    }

    override func requestTypeDefinition(line: Int, character: Int) async -> Location? {
        calls.append("typeDefinition")
        guard let typeDefinitionHandler else { return nil }
        return await typeDefinitionHandler(line, character)
    }

    override func requestImplementation(line: Int, character: Int) async -> Location? {
        calls.append("implementation")
        guard let implementationHandler else { return nil }
        return await implementationHandler(line, character)
    }
}

private final class URLBox {
    var url: URL?
    init(_ url: URL?) { self.url = url }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}

@MainActor
private func makeNavigationTextViewController(content: String) -> TextViewController {
    let black = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
    let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    let gray = NSColor(srgbRed: 0.9, green: 0.9, blue: 0.9, alpha: 1)
    let attr = EditorTheme.Attribute(color: black)
    let theme = EditorTheme(
        text: attr,
        insertionPoint: black,
        invisibles: attr,
        background: white,
        lineHighlight: gray,
        selection: gray,
        keywords: attr,
        commands: attr,
        types: attr,
        attributes: attr,
        variables: attr,
        values: attr,
        numbers: attr,
        strings: attr,
        characters: attr,
        comments: attr
    )
    let configuration = SourceEditorConfiguration(
        appearance: .init(
            theme: theme,
            font: .monospacedSystemFont(ofSize: 12, weight: .regular),
            wrapLines: true
        )
    )
    let controller = TextViewController(
        string: content,
        language: .plainText,
        configuration: configuration,
        cursorPositions: [],
        highlightProviders: []
    )
    controller.loadView()
    return controller
}

@MainActor
private func makeLSPLocation(url: URL, line: Int, character: Int) -> Location {
    Location(
        uri: url.absoluteString,
        range: LSPRange(
            start: Position(line: line, character: character),
            end: Position(line: line, character: character + 3)
        )
    )
}

@MainActor
final class JumpToNavigationIdentityTests: XCTestCase {
    func testQueryLinksDropsOlderRequestThatFinishesAfterNewerRequest() async {
        let content = "let targetValue = 1\nprint(targetValue)\n"
        let textView = makeNavigationTextViewController(content: content)
        let urlA = URL(fileURLWithPath: "/tmp/JumpQueryOldTarget.swift")
        let urlB = URL(fileURLWithPath: "/tmp/JumpQueryNewTarget.swift")
        let sourceURL = URL(fileURLWithPath: "/tmp/JumpQuerySource.swift")
        let locationA = makeLSPLocation(url: urlA, line: 4, character: 2)
        let locationB = makeLSPLocation(url: urlB, line: 8, character: 3)

        let entered = NavigationTestLatch()
        let gate = NavigationTestLatch()
        let callCounter = LockedCounter()

        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in
            let index = callCounter.next()
            if index == 1 {
                await entered.signalEntered()
                await gate.waitUntilReleased()
                return locationA
            }
            return locationB
        }

        let delegate = EditorJumpToDefinitionDelegate()
        delegate.lspClient = stub
        delegate.lspClientProvider = { stub }
        delegate.currentFileURLProvider = { sourceURL }

        let range = (content as NSString).range(of: "targetValue", options: .backwards)
        let slowOldTask = Task { @MainActor in
            await delegate.queryLinks(forRange: range, textView: textView)
        }
        await entered.waitUntilEntered()

        let newLinks = await delegate.queryLinks(forRange: range, textView: textView)
        XCTAssertEqual(newLinks?.count, 1)
        XCTAssertEqual(newLinks?.first?.url?.standardizedFileURL, urlB.standardizedFileURL)
        XCTAssertEqual(newLinks?.first?.targetRange.start.line, 9)
        XCTAssertEqual(newLinks?.first?.targetRange.start.column, 4)

        await gate.release()
        let oldLinks = await slowOldTask.value
        XCTAssertNil(oldLinks)
    }

    func testQueryLinksDropsResultAfterFileSwitchDuringAwait() async {
        let content = "let targetValue = 1\n"
        let textView = makeNavigationTextViewController(content: content)
        let sourceURL = URL(fileURLWithPath: "/tmp/IdentitySourceA.swift")
        let otherURL = URL(fileURLWithPath: "/tmp/IdentitySourceB.swift")
        let targetURL = URL(fileURLWithPath: "/tmp/IdentityTarget.swift")
        let urlBox = URLBox(sourceURL)

        let entered = NavigationTestLatch()
        let gate = NavigationTestLatch()
        let location = makeLSPLocation(url: targetURL, line: 2, character: 1)

        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in
            await entered.signalEntered()
            await gate.waitUntilReleased()
            return location
        }

        let delegate = EditorJumpToDefinitionDelegate()
        delegate.lspClient = stub
        delegate.lspClientProvider = { stub }
        delegate.currentFileURLProvider = { urlBox.url }

        let range = (content as NSString).range(of: "targetValue")
        let task = Task { @MainActor in
            await delegate.queryLinks(forRange: range, textView: textView)
        }
        await entered.waitUntilEntered()

        urlBox.url = otherURL
        await gate.release()

        let links = await task.value
        XCTAssertNil(links)
    }

    func testPerformGoToDefinitionDropsLateOldRequestAndKeepsNewerJump() async {
        let content = "func alpha() {}\nalpha()\n"
        let urlA = URL(fileURLWithPath: "/tmp/PerformOldTarget.swift")
        let urlB = URL(fileURLWithPath: "/tmp/PerformNewTarget.swift")
        let sourceURL = URL(fileURLWithPath: "/tmp/PerformSource.swift")
        let locationA = makeLSPLocation(url: urlA, line: 1, character: 0)
        let locationB = makeLSPLocation(url: urlB, line: 5, character: 4)

        let entered = NavigationTestLatch()
        let gate = NavigationTestLatch()
        let callCounter = LockedCounter()

        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in
            if callCounter.next() == 1 {
                await entered.signalEntered()
                await gate.waitUntilReleased()
                return locationA
            }
            return locationB
        }

        var jumped: [(URL?, CursorPosition)] = []
        let delegate = EditorJumpToDefinitionDelegate()
        delegate.lspClient = stub
        delegate.lspClientProvider = { stub }
        let storage = NSTextStorage(string: content)
        delegate.textStorage = storage
        delegate.currentFileURLProvider = { sourceURL }
        delegate.onLocationJump = { url, position in
            jumped.append((url, position))
            return true
        }

        let range = (content as NSString).range(of: "alpha", options: .backwards)
        let slowTask = Task { @MainActor in
            await delegate.performGoToDefinition(forRange: range)
        }
        await entered.waitUntilEntered()

        await delegate.performGoToDefinition(forRange: range)
        XCTAssertEqual(jumped.count, 1)
        XCTAssertEqual(jumped.first?.0?.standardizedFileURL, urlB.standardizedFileURL)
        XCTAssertEqual(jumped.first?.1.start.line, 6)
        XCTAssertEqual(jumped.first?.1.start.column, 5)

        await gate.release()
        await slowTask.value
        XCTAssertEqual(jumped.count, 1)
        XCTAssertEqual(jumped.first?.0?.standardizedFileURL, urlB.standardizedFileURL)
        withExtendedLifetime(storage) {}
    }

    func testGoToDeclarationTypeDefinitionImplementationRouteToMatchingLSPEndpoints() async {
        let content = "struct Foo {}\nlet foo = Foo()\nfoo\n"
        let sourceURL = URL(fileURLWithPath: "/tmp/RouteSource.swift")
        let defURL = URL(fileURLWithPath: "/tmp/RouteDef.swift")
        let declURL = URL(fileURLWithPath: "/tmp/RouteDecl.swift")
        let typeURL = URL(fileURLWithPath: "/tmp/RouteType.swift")
        let implURL = URL(fileURLWithPath: "/tmp/RouteImpl.swift")

        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in makeLSPLocation(url: defURL, line: 7, character: 8) }
        stub.declarationHandler = { _, _ in makeLSPLocation(url: declURL, line: 1, character: 2) }
        stub.typeDefinitionHandler = { _, _ in makeLSPLocation(url: typeURL, line: 3, character: 4) }
        stub.implementationHandler = { _, _ in makeLSPLocation(url: implURL, line: 5, character: 6) }

        let registry = EditorExtensionRegistry()
        registry.registerSuperEditorLSPClient(stub)
        let state = EditorState(editorExtensions: registry)
        state.completeFileLoadForTesting(url: sourceURL, text: content)
        state.navigateToCursorPositions([cursorPosition(atOffset: 4, in: content)])
        state.jumpDelegate?.semanticCapabilityProvider = { nil }

        var jumped: [(URL?, Int, Int)] = []
        state.jumpDelegate?.onLocationJump = { url, position in
            jumped.append((url, position.start.line, position.start.column))
            return true
        }

        XCTAssertTrue(state.lspClient === stub)

        await state.goToDefinitionAtCursor()
        await state.goToDeclarationAtCursor()
        await state.goToTypeDefinitionAtCursor()
        await state.goToImplementationAtCursor()

        XCTAssertEqual(stub.calls, ["definition", "declaration", "typeDefinition", "implementation"])
        XCTAssertEqual(jumped.map { $0.0?.standardizedFileURL }, [
            defURL.standardizedFileURL,
            declURL.standardizedFileURL,
            typeURL.standardizedFileURL,
            implURL.standardizedFileURL,
        ])
        XCTAssertEqual(jumped.map(\.1), [8, 2, 4, 6])
        XCTAssertEqual(jumped.map(\.2), [9, 3, 5, 7])
    }

    func testGoToDefinitionAtCursorDropsCancelledTaskResult() async {
        let content = "let targetValue = 1\ntargetValue\n"
        let sourceURL = URL(fileURLWithPath: "/tmp/CancelJumpSource.swift")
        let targetURL = URL(fileURLWithPath: "/tmp/CancelJumpTarget.swift")
        let location = makeLSPLocation(url: targetURL, line: 0, character: 4)

        let entered = NavigationTestLatch()
        let gate = NavigationTestLatch()
        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in
            await entered.signalEntered()
            await gate.waitUntilReleased()
            return location
        }

        let registry = EditorExtensionRegistry()
        registry.registerSuperEditorLSPClient(stub)
        let state = EditorState(editorExtensions: registry)
        state.completeFileLoadForTesting(url: sourceURL, text: content)
        state.navigateToCursorPositions([cursorPosition(atOffset: 20, in: content)])
        state.jumpDelegate?.semanticCapabilityProvider = { nil }

        var jumpedCount = 0
        state.jumpDelegate?.onLocationJump = { _, _ in
            jumpedCount += 1
            return true
        }

        let task = Task { @MainActor in
            await state.goToDefinitionAtCursor()
        }
        await entered.waitUntilEntered()
        task.cancel()
        await gate.release()
        await task.value
        try? await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertEqual(jumpedCount, 0)
        XCTAssertEqual(state.currentFileURL?.standardizedFileURL, sourceURL.standardizedFileURL)
    }

    func testDelegateOpenLinkAndLocalLinkAndNavigationShortcuts() async {
        let textView = makeNavigationTextViewController(content: "let alpha = 1\n")
        var opened: [(URL?, Int)] = []
        let delegate = EditorJumpToDefinitionDelegate()
        let localPosition = CursorPosition(line: 2, column: 1)
        delegate.onLocationJump = { url, position in
            opened.append((url, position.start.line))
            return true
        }

        let localLink = JumpToDefinitionLink(
            url: nil,
            targetRange: localPosition,
            typeName: "local",
            sourcePreview: "",
            documentation: nil,
            image: Image(systemName: "arrow.right"),
            imageColor: .blue
        )
        XCTAssertTrue(delegate.openLocalLink(link: localLink, textView: textView))
        XCTAssertEqual(opened.count, 1)
        XCTAssertNil(opened[0].0)
        XCTAssertEqual(opened[0].1, 2)

        let externalTarget = URL(fileURLWithPath: "/tmp/OpenLinkTarget.swift")
        let externalLink = JumpToDefinitionLink(
            url: externalTarget,
            targetRange: CursorPosition(line: 5, column: 3),
            typeName: "external",
            sourcePreview: "",
            documentation: nil,
            image: Image(systemName: "arrow.right"),
            imageColor: .blue
        )
        delegate.openLink(link: externalLink)
        let openedExternal = await waitUntilNavigationCondition { opened.count == 2 }
        XCTAssertTrue(openedExternal)
        XCTAssertEqual(opened.last?.0?.standardizedFileURL, externalTarget.standardizedFileURL)
        XCTAssertEqual(opened.last?.1, 5)

        let stateContent = "let alpha = 1\nlet beta = 2\nlet gamma = 3\n"
        let state = EditorState(editorExtensions: EditorExtensionRegistry())
        state.completeFileLoadForTesting(
            url: URL(fileURLWithPath: "/tmp/ShortcutState.swift"),
            text: stateContent
        )
        state.navigateToCursorPositions([cursorPosition(atOffset: 2, in: stateContent)])
        state.locationNavigationCoordinator.pollIntervalNanoseconds = 5_000_000
        state.locationNavigationCoordinator.settleDelayNanoseconds = 5_000_000

        XCTAssertFalse(delegate.handleNavigationShortcut(.goBack, textView: textView))
        XCTAssertFalse(state.handleEditorNavigationShortcut(.goBack))

        let targetOffset = (stateContent as NSString).range(of: "gamma").location
        let jumped = await state.jumpToLocationAsync(
            url: nil,
            position: cursorPosition(atOffset: targetOffset, in: stateContent)
        )
        XCTAssertTrue(jumped)
        XCTAssertTrue(state.locationHistory.canGoBack)

        let goBackHandled = state.jumpDelegate?.handleNavigationShortcut(.goBack, textView: textView) ?? false
        XCTAssertTrue(goBackHandled)
        let wentBack = await waitUntilNavigationCondition { caretOffsetInState(state) == 2 }
        XCTAssertTrue(wentBack)
        XCTAssertTrue(state.locationHistory.canGoForward)

        XCTAssertTrue(state.handleEditorNavigationShortcut(.goForward))
        let wentForward = await waitUntilNavigationCondition { caretOffsetInState(state) == targetOffset }
        XCTAssertTrue(wentForward)
    }

    func testContextMenuAndCommandExecutionFollowHistoryAndLSPState() async {
        let content = "func alpha() {}\nfunc beta() {}\nalpha()\n"
        let sourceURL = URL(fileURLWithPath: "/tmp/MenuSource.swift")
        let targetURL = URL(fileURLWithPath: "/tmp/MenuDefTarget.swift")
        let targetLocation = makeLSPLocation(url: targetURL, line: 3, character: 1)

        let stub = StubNavigationLSPClient()
        stub.definitionHandler = { _, _ in targetLocation }
        let registry = EditorExtensionRegistry()
        registry.registerSuperEditorLSPClient(stub)
        let service = EditorService(editorExtensionRegistry: registry)
        let state = service.state
        state.completeFileLoadForTesting(url: sourceURL, text: content)
        state.navigateToCursorPositions([cursorPosition(atOffset: 0, in: content)])
        state.locationNavigationCoordinator.pollIntervalNanoseconds = 5_000_000
        state.locationNavigationCoordinator.settleDelayNanoseconds = 5_000_000
        state.jumpDelegate?.semanticCapabilityProvider = { nil }

        var jumpedURLs: [URL] = []
        state.jumpDelegate?.onLocationJump = { url, _ in
            if let url { jumpedURLs.append(url.standardizedFileURL) }
            return true
        }

        let invocation = state.editorCommandInvocationContext(for: nil)
        func menuIDs() -> Set<String> {
            Set(state.editorContextMenuPresentationModel(for: invocation, matching: "", categories: nil).flattenedCommands.map(\.id))
        }

        let initialIDs = menuIDs()
        XCTAssertTrue(initialIDs.contains(EditorNavigationCommands.goToDefinition))
        XCTAssertTrue(initialIDs.contains(EditorNavigationCommands.goToDeclaration))
        XCTAssertTrue(initialIDs.contains(EditorNavigationCommands.goToTypeDefinition))
        XCTAssertTrue(initialIDs.contains(EditorNavigationCommands.goToImplementation))
        XCTAssertFalse(initialIDs.contains(EditorNavigationCommands.goBack))
        XCTAssertFalse(initialIDs.contains(EditorNavigationCommands.goForward))

        let targetOffset = (content as NSString).range(of: "beta").location
        let jumped = await state.jumpToLocationAsync(
            url: nil,
            position: cursorPosition(atOffset: targetOffset, in: content)
        )
        XCTAssertTrue(jumped)
        XCTAssertTrue(menuIDs().contains(EditorNavigationCommands.goBack))
        XCTAssertFalse(menuIDs().contains(EditorNavigationCommands.goForward))

        state.performEditorContextMenuCommand(
            id: EditorNavigationCommands.goBack,
            invocationContext: invocation
        )
        let backOK = await waitUntilNavigationCondition { caretOffsetInState(state) == 0 }
        XCTAssertTrue(backOK)
        XCTAssertTrue(menuIDs().contains(EditorNavigationCommands.goForward))

        state.performEditorCommand(id: EditorNavigationCommands.goForward)
        let forwardOK = await waitUntilNavigationCondition { caretOffsetInState(state) == targetOffset }
        XCTAssertTrue(forwardOK)

        state.performEditorCommand(id: EditorNavigationCommands.goToDefinition)
        let jumpedToDef = await waitUntilNavigationCondition {
            jumpedURLs.contains(targetURL.standardizedFileURL)
        }
        XCTAssertTrue(jumpedToDef)
        XCTAssertTrue(stub.calls.contains("definition"))
    }

    func testShortcutMetadataAndCatalogConflicts() {
        XCTAssertEqual(EditorCommandShortcut(key: "\u{F70F}", modifiers: []).displayText, "F12")
        XCTAssertEqual(EditorCommandShortcut(key: "\u{F70F}", modifiers: [.command]).displayText, "⌘F12")
        XCTAssertEqual(EditorCommandBindings.goBack.defaultKernelShortcut.displayText, "⌃-")
        XCTAssertEqual(EditorCommandBindings.goForward.defaultKernelShortcut.displayText, "⌃⇧-")

        let expectedIDs = [
            EditorNavigationCommands.goBack,
            EditorNavigationCommands.goForward,
            EditorNavigationCommands.goToDefinition,
            EditorNavigationCommands.goToDeclaration,
            EditorNavigationCommands.goToTypeDefinition,
            EditorNavigationCommands.goToImplementation,
        ]
        for id in expectedIDs {
            XCTAssertNotNil(EditorShortcutCatalog.command(id: id), "Missing catalog entry for \(id)")
        }
        XCTAssertNotNil(EditorShortcutCatalog.command(id: EditorNavigationCommands.goToDefinition)?.defaultShortcut)
        XCTAssertNil(EditorShortcutCatalog.command(id: EditorNavigationCommands.goToDeclaration)?.defaultShortcut)
        XCTAssertNil(EditorShortcutCatalog.command(id: EditorNavigationCommands.goToTypeDefinition)?.defaultShortcut)

        XCTAssertTrue(EditorShortcutCatalog.conflicts(
            for: EditorNavigationCommands.goBack,
            candidate: EditorCommandShortcut(key: "-", modifiers: [.control]),
            customBindings: [:]
        ).isEmpty)
        XCTAssertTrue(EditorShortcutCatalog.conflicts(
            for: EditorNavigationCommands.goForward,
            candidate: EditorCommandShortcut(key: "-", modifiers: [.shift, .control]),
            customBindings: [:]
        ).isEmpty)

        let otherConflicts = EditorShortcutCatalog.conflicts(
            for: "builtin.other-test-command",
            candidate: EditorCommandShortcut(key: "-", modifiers: [.control]),
            customBindings: [:]
        )
        XCTAssertTrue(otherConflicts.map(\.id).contains(EditorNavigationCommands.goBack))
    }
}
#endif
