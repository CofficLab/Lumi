import XCTest
@testable import EditorSource

final class CursorPositionResolvingTests: XCTestCase {
    private let sample = "alpha\n  betaValue = gamma\n最后一行\n"

    func testResolvesLineColumnWhenRangeNotFound() {
        let position = CursorPosition(line: 2, column: 7)
        XCTAssertEqual(CursorPosition.resolvedNSRange(for: position, in: sample), NSRange(location: 12, length: 0))
    }

    func testFallsBackToLineColumnWhenRangeOutOfBounds() {
        let position = CursorPosition(range: NSRange(location: 9999, length: 50))
        // init(range:) sets start to (-1, -1), so an unresolvable position returns nil rather than crashing.
        XCTAssertNil(CursorPosition.resolvedNSRange(for: position, in: sample))

        let withValidStart = CursorPosition(
            range: NSRange(location: 9999, length: 50),
            start: .init(line: 2, column: 3),
            end: nil
        )
        XCTAssertEqual(
            CursorPosition.resolvedNSRange(for: withValidStart, in: sample),
            NSRange(location: 8, length: 0)
        )
    }

    func testClampsColumnBeyondLineLengthWithoutCrossingNewline() {
        let position = CursorPosition(line: 1, column: 999)
        XCTAssertEqual(CursorPosition.resolvedNSRange(for: position, in: sample), NSRange(location: 5, length: 0))

        let pastLastLine = CursorPosition(line: 99, column: 3)
        XCTAssertEqual(
            CursorPosition.resolvedNSRange(for: pastLastLine, in: sample),
            NSRange(location: (sample as NSString).length, length: 0)
        )
    }

    func testRejectsNonPositiveLineOrColumn() {
        XCTAssertNil(CursorPosition.resolvedNSRange(for: CursorPosition(line: 0, column: 1), in: sample))
        XCTAssertNil(CursorPosition.resolvedNSRange(for: CursorPosition(line: 1, column: 0), in: sample))
    }

    func testCRLFLineBoundsExcludeCarriageReturn() {
        let crlf = "ab\r\ncd\r\n"
        let p = CursorPosition(line: 1, column: 50)
        XCTAssertEqual(CursorPosition.resolvedNSRange(for: p, in: crlf), NSRange(location: 2, length: 0))
        let line2 = CursorPosition(line: 2, column: 2)
        XCTAssertEqual(CursorPosition.resolvedNSRange(for: line2, in: crlf), NSRange(location: 5, length: 0))
    }

    func testResolvedCursorPositionPopulatesRangeAndLineColumn() {
        let position = CursorPosition(line: 2, column: 3)
        let resolved = CursorPosition.resolvedCursorPosition(position, in: sample)
        XCTAssertEqual(resolved?.range, NSRange(location: 8, length: 0))
        XCTAssertEqual(resolved?.start, .init(line: 2, column: 3))
        XCTAssertNil(resolved?.end)
    }

    func testPositionsMatchComparesSemanticallyAcrossRepresentations() {
        let byLine = [CursorPosition(line: 2, column: 3)]
        let byRange = [CursorPosition(range: NSRange(location: 8, length: 0))]
        XCTAssertTrue(CursorPosition.positionsMatch(byLine, byRange, in: sample))
        XCTAssertFalse(
            CursorPosition.positionsMatch(byLine, [CursorPosition(line: 2, column: 4)], in: sample)
        )
        XCTAssertTrue(CursorPosition.positionsMatch([], [], in: sample))
    }

    func testWordRangeFindsIdentifiersUnderscoresAndDollars() {
        let text = "let foo_bar = $baz"
        XCTAssertEqual(CursorPosition.wordRange(at: 6, in: text), NSRange(location: 4, length: 7))
        // Caret right after identifier end still resolves the identifier to its left.
        XCTAssertEqual(CursorPosition.wordRange(at: 11, in: text), NSRange(location: 4, length: 7))
        XCTAssertEqual(CursorPosition.wordRange(at: 14, in: text), NSRange(location: 14, length: 4))
    }

    func testWordRangeReturnsCollapsedRangeOutsideWordsAndClampsLocation() {
        let text = "a + b"
        XCTAssertEqual(CursorPosition.wordRange(at: 2, in: text), NSRange(location: 2, length: 0))
        XCTAssertEqual(CursorPosition.wordRange(at: -50, in: text), NSRange(location: 0, length: 1))
        XCTAssertEqual(CursorPosition.wordRange(at: 999, in: text), NSRange(location: 4, length: 1))
        XCTAssertEqual(CursorPosition.wordRange(at: 0, in: ""), NSRange(location: 0, length: 0))
    }

    func testSurrogatePairsUseUTF16Offsets() {
        // "😀" is 2 UTF-16 code units; line 2 starts after "😀\n" at UTF-16 offset 3.
        let text = "😀\nx"
        let p = CursorPosition(line: 2, column: 1)
        XCTAssertEqual(CursorPosition.resolvedNSRange(for: p, in: text), NSRange(location: 3, length: 0))
    }
}
