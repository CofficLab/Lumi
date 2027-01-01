import AppKit
import SwiftUI
import XCTest
@testable import EditorSource

@preconcurrency
@MainActor
private final class ShortcutSpyJumpDelegate: JumpToDefinitionDelegate {
    var shortcuts: [JumpToNavigationShortcut] = []
    var handledShortcuts: Set<JumpToNavigationShortcut> = [.goBack, .goForward, .goToImplementation]
    var queriedRanges: [NSRange] = []
    var localLinks: [JumpToDefinitionLink] = []

    func queryLinks(forRange range: NSRange, textView: TextViewController) async -> [JumpToDefinitionLink]? {
        queriedRanges.append(range)
        let position = CursorPosition.resolvedCursorPosition(
            CursorPosition(range: NSRange(location: 0, length: 0)),
            in: textView.textView.string
        ) ?? CursorPosition(range: NSRange(location: 0, length: 0))
        return [
            JumpToDefinitionLink(
                url: nil,
                targetRange: position,
                typeName: "target",
                sourcePreview: "",
                documentation: nil,
                image: Image(systemName: "arrow.right"),
                imageColor: .blue
            ),
        ]
    }

    nonisolated func openLink(link: JumpToDefinitionLink) {}

    func openLocalLink(link: JumpToDefinitionLink, textView: TextViewController) -> Bool {
        localLinks.append(link)
        return true
    }

    func handleNavigationShortcut(_ shortcut: JumpToNavigationShortcut, textView: TextViewController) -> Bool {
        shortcuts.append(shortcut)
        return handledShortcuts.contains(shortcut)
    }
}

@MainActor
final class JumpToNavigationShortcutTests: XCTestCase {
    private var retainedSpy: ShortcutSpyJumpDelegate?

    private func makeControllerWithSpy(content: String = "func alpha() {}\nalpha()\n") -> (TextViewController, ShortcutSpyJumpDelegate) {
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
        let spy = ShortcutSpyJumpDelegate()
        retainedSpy = spy
        controller.jumpToDefinitionModel = JumpToDefinitionModel(
            controller: controller,
            treeSitterClient: nil,
            delegate: spy
        )
        controller.textView.selectionManager.setSelectedRanges([NSRange(location: 2, length: 0)])
        return (controller, spy)
    }

    private func keyEvent(keyCode: UInt16, chars: String, modifiers: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: chars,
            charactersIgnoringModifiers: chars,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func spinRunLoop() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    }

    func testF12QueriesWordUnderCaretAndOpensLocalLink() {
        let (controller, spy) = makeControllerWithSpy()
        let event = keyEvent(keyCode: 0x6F, chars: "\u{F70F}", modifiers: [])

        let result = controller.handleCommand(event: event, modifierFlags: [])
        XCTAssertNil(result)
        spinRunLoop()

        XCTAssertEqual(spy.shortcuts, [])
        XCTAssertEqual(spy.queriedRanges.count, 1)
        XCTAssertEqual(spy.localLinks.count, 1)
    }

    func testCommandF12DispatchesGoToImplementation() {
        let (controller, spy) = makeControllerWithSpy()
        let event = keyEvent(keyCode: 0x6F, chars: "\u{F70F}", modifiers: [.command])

        XCTAssertNil(controller.handleCommand(event: event, modifierFlags: [.command]))
        XCTAssertEqual(spy.shortcuts, [.goToImplementation])

        spy.handledShortcuts.remove(.goToImplementation)
        let unhandled = keyEvent(keyCode: 0x6F, chars: "\u{F70F}", modifiers: [.command])
        XCTAssertNotNil(controller.handleCommand(event: unhandled, modifierFlags: [.command]))
        XCTAssertEqual(spy.shortcuts, [.goToImplementation, .goToImplementation])
    }

    func testControlMinusDispatchesGoBackAndReturnsEventWhenNotHandled() {
        let (controller, spy) = makeControllerWithSpy()
        let event = keyEvent(keyCode: 0x1B, chars: "-", modifiers: [.control])

        XCTAssertNil(controller.handleCommand(event: event, modifierFlags: [.control]))
        XCTAssertEqual(spy.shortcuts, [.goBack])

        spy.handledShortcuts.remove(.goBack)
        let unhandled = keyEvent(keyCode: 0x1B, chars: "-", modifiers: [.control])
        XCTAssertNotNil(controller.handleCommand(event: unhandled, modifierFlags: [.control]))
    }

    func testControlShiftMinusAndUnderscoreDispatchGoForward() {
        let (controller, spy) = makeControllerWithSpy()

        let minusEvent = keyEvent(keyCode: 0x1B, chars: "_", modifiers: [.control, .shift])
        XCTAssertNil(controller.handleCommand(event: minusEvent, modifierFlags: [.control, .shift]))

        let underscoreEvent = keyEvent(keyCode: 0x1B, chars: "-", modifiers: [.control, .shift])
        XCTAssertNil(controller.handleCommand(event: underscoreEvent, modifierFlags: [.control, .shift]))

        XCTAssertEqual(spy.shortcuts, [.goForward, .goForward])
    }

    func testF12WithShiftModifierIsNotConsumedAsDefinitionJump() {
        let (controller, spy) = makeControllerWithSpy()
        let event = keyEvent(keyCode: 0x6F, chars: "\u{F70F}", modifiers: [.shift])

        let result = controller.handleCommand(event: event, modifierFlags: [.shift])
        XCTAssertNotNil(result)
        spinRunLoop()
        XCTAssertTrue(spy.queriedRanges.isEmpty)
    }
}
