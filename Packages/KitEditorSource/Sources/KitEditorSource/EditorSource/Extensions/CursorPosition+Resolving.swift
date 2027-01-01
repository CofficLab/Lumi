import Foundation

public extension CursorPosition {
    /// Resolves a cursor position to an `NSRange` that is guaranteed to lie within `text`'s UTF-16 bounds.
    ///
    /// Falls back to 1-indexed `start`/`end` line and column when `range` is `.notFound` or stale.
    static func resolvedNSRange(for position: CursorPosition, in text: String) -> NSRange? {
        let nsText = text as NSString
        let length = nsText.length

        if position.range != .notFound,
           position.range.location != NSNotFound,
           position.range.location >= 0,
           position.range.length >= 0,
           position.range.location <= length,
           position.range.length <= length - position.range.location {
            return position.range
        }

        guard position.start.line > 0, position.start.column > 0 else {
            return nil
        }

        let startBounds = lineBounds(forLine: position.start.line, in: nsText)
        let startOffset = startBounds.lowerBound + min(
            position.start.column - 1,
            max(startBounds.upperBound - startBounds.lowerBound, 0)
        )

        if let end = position.end, end.line > 0, end.column > 0 {
            let endBounds = lineBounds(forLine: end.line, in: nsText)
            let endOffset = endBounds.lowerBound + min(
                end.column - 1,
                max(endBounds.upperBound - endBounds.lowerBound, 0)
            )
            return NSRange(
                location: min(startOffset, endOffset),
                length: abs(endOffset - startOffset)
            )
        }

        return NSRange(location: startOffset, length: 0)
    }

    /// Returns a fully populated `CursorPosition` (both `range` and 1-indexed line/column) resolved against `text`.
    static func resolvedCursorPosition(_ position: CursorPosition, in text: String) -> CursorPosition? {
        guard let range = resolvedNSRange(for: position, in: text) else { return nil }
        let start = lineColumnPosition(atUTF16Offset: range.location, in: text)
        let end: Position? = range.length > 0
            ? lineColumnPosition(atUTF16Offset: range.max, in: text)
            : nil
        return CursorPosition(range: range, start: start, end: end)
    }

    /// Semantic comparison of two cursor position arrays that resolves `.notFound` ranges against `text`.
    static func positionsMatch(_ lhs: [CursorPosition], _ rhs: [CursorPosition], in text: String) -> Bool {
        guard lhs.count == rhs.count else { return false }
        if lhs.isEmpty { return true }

        for (left, right) in zip(lhs, rhs) {
            if let leftRange = resolvedNSRange(for: left, in: text),
               let rightRange = resolvedNSRange(for: right, in: text) {
                if leftRange != rightRange { return false }
            } else if left.start.line != right.start.line || left.start.column != right.start.column {
                return false
            }
        }
        return true
    }

    /// Finds the identifier word surrounding (or immediately before) a UTF-16 offset, or a collapsed range at the offset.
    static func wordRange(at location: Int, in text: String) -> NSRange {
        let nsText = text as NSString
        let length = nsText.length
        guard length > 0 else { return NSRange(location: 0, length: 0) }

        let clamped = min(max(location, 0), length)
        var characterSet = CharacterSet.alphanumerics
        characterSet.insert(charactersIn: "_$")

        func isWordCharacter(at offset: Int) -> Bool {
            guard offset >= 0, offset < length,
                  let scalar = UnicodeScalar(nsText.character(at: offset)) else { return false }
            return characterSet.contains(scalar)
        }

        var anchor = clamped
        if anchor == length || !isWordCharacter(at: anchor) {
            guard anchor > 0, isWordCharacter(at: anchor - 1) else {
                return NSRange(location: clamped, length: 0)
            }
            anchor -= 1
        }

        var lower = anchor
        while lower > 0, isWordCharacter(at: lower - 1) {
            lower -= 1
        }
        var upper = anchor + 1
        while upper < length, isWordCharacter(at: upper) {
            upper += 1
        }
        return NSRange(location: lower, length: upper - lower)
    }

    private static func lineBounds(forLine oneBasedLine: Int, in nsText: NSString) -> Range<Int> {
        let length = nsText.length
        let targetLineIndex = max(oneBasedLine - 1, 0)
        var lineIndex = 0
        var lineStart = 0

        while lineIndex < targetLineIndex, lineStart < length {
            let searchRange = NSRange(location: lineStart, length: length - lineStart)
            let newline = nsText.range(of: "\n", options: [], range: searchRange)
            if newline.location == NSNotFound {
                lineStart = length
                break
            }
            lineIndex += 1
            lineStart = newline.location + 1
        }

        var lineEnd = length
        if lineStart < length {
            let nextNewline = nsText.range(
                of: "\n",
                options: [],
                range: NSRange(location: lineStart, length: length - lineStart)
            )
            if nextNewline.location != NSNotFound {
                lineEnd = nextNewline.location
            }
        }

        if lineEnd > lineStart, lineEnd <= length, nsText.character(at: lineEnd - 1) == 0x0D {
            lineEnd -= 1
        }
        return lineStart..<max(lineEnd, lineStart)
    }

    private static func lineColumnPosition(atUTF16Offset offset: Int, in text: String) -> Position {
        let nsText = text as NSString
        let clamped = min(max(offset, 0), nsText.length)
        var line = 1
        var lineStart = 0
        var cursor = 0
        while cursor < clamped {
            let newline = nsText.range(
                of: "\n",
                options: [],
                range: NSRange(location: cursor, length: clamped - cursor)
            )
            if newline.location == NSNotFound || newline.location >= clamped {
                break
            }
            line += 1
            lineStart = newline.location + 1
            cursor = lineStart
        }
        return Position(line: line, column: clamped - lineStart + 1)
    }
}
