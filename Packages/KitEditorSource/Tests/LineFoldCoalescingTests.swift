import AppKit
import EditorLanguageRuntime
import EditorTextView
import XCTest
@testable import EditorSource

@MainActor
final class LineFoldCoalescingTests: XCTestCase {
    func testRapidBurstEditsCoalesceIntoFewRebuildPasses() async {
        let provider = CountingFoldProvider()
        let controller = makeFoldController(
            text: """
            line0
              nested1
              nested2
            line3
            """,
            foldProvider: provider
        )
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let calculator = LineFoldCalculator(
            foldProvider: provider,
            controller: controller,
            textChangedStream: stream
        )

        let values = await calculator.valueStream
        let initial = Task { await values.first(where: { _ in true }) }
        continuation.yield(())
        _ = await initial.value

        provider.lineCallCount = 0
        for _ in 0..<25 {
            continuation.yield(())
        }
        try? await Task.sleep(nanoseconds: 450_000_000)
        continuation.finish()

        let totalLines = 4
        XCTAssertGreaterThan(provider.lineCallCount, 0, "防抖结束后必须完成至少一次折叠重算")
        XCTAssertLessThanOrEqual(
            provider.lineCallCount,
            totalLines * 3,
            "25 次连续编辑应合并为极少量折叠重算，旧实现会调用 \(25 * totalLines) 行次"
        )
    }

    func testSingleEditAfterBurstStillEmitsCompleteFoldStorage() async {
        let provider = CountingFoldProvider()
        let text = "line0\n  nested\nline2"
        let controller = makeFoldController(text: text, foldProvider: provider)
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let calculator = LineFoldCalculator(
            foldProvider: provider,
            controller: controller,
            textChangedStream: stream
        )

        let values = await calculator.valueStream
        for _ in 0..<10 {
            continuation.yield(())
        }
        let storage = await values.first(where: { _ in true })
        continuation.finish()

        XCTAssertNotNil(storage)
        if let storage {
            XCTAssertFalse(storage.folds(in: 0..<text.utf16.count).isEmpty)
        }
    }

    private func makeFoldController(text: String, foldProvider: LineFoldProvider) -> TextViewController {
        let theme = EditorTheme(
            text: .init(color: .textColor),
            insertionPoint: .textColor,
            invisibles: .init(color: .secondaryLabelColor),
            background: .textBackgroundColor,
            lineHighlight: .controlBackgroundColor,
            selection: .selectedTextBackgroundColor,
            keywords: .init(color: .systemBlue),
            commands: .init(color: .systemPurple),
            types: .init(color: .systemTeal),
            attributes: .init(color: .systemOrange),
            variables: .init(color: .labelColor),
            values: .init(color: .systemGreen),
            numbers: .init(color: .systemPink),
            strings: .init(color: .systemRed),
            characters: .init(color: .systemRed),
            comments: .init(color: .secondaryLabelColor)
        )
        let config = SourceEditorConfiguration(
            appearance: .init(
                theme: theme,
                themeIdentifier: "fold-coalesce-test",
                font: .monospacedSystemFont(ofSize: 12, weight: .regular),
                wrapLines: false
            )
        )
        return TextViewController(
            string: text,
            language: .plainText,
            configuration: config,
            cursorPositions: [],
            highlightProviders: [],
            foldProvider: foldProvider
        )
    }
}

@MainActor
private final class CountingFoldProvider: LineFoldProvider {
    var lineCallCount = 0

    func foldLevelAtLine(
        lineNumber: Int,
        lineRange: NSRange,
        previousDepth: Int,
        controller: TextViewController
    ) -> [LineFoldProviderLineInfo] {
        lineCallCount += 1
        guard lineNumber == 1 else { return [] }
        return [.startFold(rangeStart: lineRange.location, newDepth: 1)]
    }
}
