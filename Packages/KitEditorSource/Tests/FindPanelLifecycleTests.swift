import AppKit
import EditorLanguageRuntime
import EditorTextView
import XCTest
@testable import EditorSource

@MainActor
final class FindPanelLifecycleTests: XCTestCase {
    func testTextDidChangeSkipsScanWhenFindPanelHidden() {
        let target = makeFindTarget(text: "alpha beta alpha")
        let viewModel = FindPanelViewModel(target: target)
        viewModel.findText = "alpha"
        viewModel.isShowingFindPanel = false

        NotificationCenter.default.post(name: TextView.textDidChangeNotification, object: target.textView)
        XCTAssertTrue(viewModel.findMatches.isEmpty, "查找面板隐藏时文档变化不得触发全文查找")

        viewModel.findMethod = .matchesWord
        XCTAssertTrue(viewModel.findMatches.isEmpty, "查找面板隐藏时切换匹配方式不应主动扫描")

        viewModel.isShowingFindPanel = true
        NotificationCenter.default.post(name: TextView.textDidChangeNotification, object: target.textView)
        XCTAssertEqual(viewModel.findMatches.count, 2)

        // 关闭后再次收到文档通知也不再重算。
        viewModel.isShowingFindPanel = false
        viewModel.findMatches = []
        NotificationCenter.default.post(name: TextView.textDidChangeNotification, object: target.textView)
        XCTAssertTrue(viewModel.findMatches.isEmpty)
    }

    func testRegexCacheReusedForSameKeyAndInvalidatedOnOptionChange() {
        let target = makeFindTarget(text: "alpha Alpha")
        let viewModel = FindPanelViewModel(target: target)
        viewModel.isShowingFindPanel = true
        viewModel.findText = "alpha"

        viewModel.find()
        XCTAssertEqual(viewModel.findMatches.count, 2)
        let firstRegex = viewModel.cachedRegex
        XCTAssertNotNil(firstRegex)

        viewModel.find()
        XCTAssertTrue(firstRegex === viewModel.cachedRegex, "相同查询条件应复用已编译正则")

        viewModel.matchCase = true
        viewModel.find()
        XCTAssertFalse(firstRegex === viewModel.cachedRegex)
        XCTAssertEqual(viewModel.findMatches.count, 1)

        // 非法正则返回 nil 也不能污染缓存：改回合法正则后应正常命中。
        viewModel.findMethod = .regularExpression
        viewModel.findText = "("
        viewModel.find()
        XCTAssertTrue(viewModel.findMatches.isEmpty)
        XCTAssertNil(viewModel.cachedRegex)

        viewModel.findText = "alpha"
        viewModel.find()
        XCTAssertEqual(viewModel.findMatches.count, 1)
        XCTAssertNotNil(viewModel.cachedRegex)
    }

    private func makeFindTarget(text: String) -> TextViewController {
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
                themeIdentifier: "find-test",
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
            foldProvider: LineIndentationFoldProvider()
        )
    }
}
