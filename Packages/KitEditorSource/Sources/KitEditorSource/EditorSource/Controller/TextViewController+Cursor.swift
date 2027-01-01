//
//  TextViewController+Cursor.swift
//  EditorSource
//
//  Created by Elias Wahl on 15.03.23.
//

import Foundation
import AppKit

extension TextViewController {
    /// Sets new cursor positions.
    /// - Parameter positions: The positions to set. Lines and columns are 1-indexed.
    public func setCursorPositions(_ positions: [CursorPosition], scrollToVisible: Bool = false) {
        if isPostingCursorNotification { return }
        guard let textView else { return }
        let text = textView.textStorage?.string ?? ""
        var newSelectedRanges: [NSRange] = []
        for position in positions {
            if let resolved = CursorPosition.resolvedNSRange(for: position, in: text) {
                newSelectedRanges.append(resolved)
            }
        }
        textView.selectionManager.setSelectedRanges(newSelectedRanges)
        let selectedRanges = textView.selectionManager.textSelections.map(\.range)
        if cursorPositions.map(\.range) != selectedRanges {
            updateCursorPosition()
        }

        if scrollToVisible {
            textView.scrollSelectionToVisible()
        }
    }

    /// Update the ``TextViewController/cursorPositions`` variable with new text selections from the text view.
    func updateCursorPosition() {
        var positions: [CursorPosition] = []
        for selectedRange in textView.selectionManager.textSelections {
            guard let linePosition = textView.layoutManager.textLineForOffset(selectedRange.range.location) else {
                continue
            }
            let start = CursorPosition.Position(
                line: linePosition.index + 1,
                column: (selectedRange.range.location - linePosition.range.location) + 1
            )
            let end = if !selectedRange.range.isEmpty,
                         let endPosition = textView.layoutManager.textLineForOffset(selectedRange.range.max) {
                CursorPosition.Position(
                    line: endPosition.index + 1,
                    column: selectedRange.range.max - endPosition.range.location + 1
                )
            } else {
                CursorPosition.Position?.none
            }
            positions.append(CursorPosition(range: selectedRange.range, start: start, end: end))
        }

        isPostingCursorNotification = true
        cursorPositions = positions.sorted(by: { $0.range.location < $1.range.location })
        NotificationCenter.default.post(name: Self.cursorPositionUpdatedNotification, object: self)
        for coordinator in self.textCoordinators.values() {
            coordinator.textViewDidChangeSelection(controller: self, newPositions: cursorPositions)
        }
        isPostingCursorNotification = false

        if let position = cursorPositions.first {
            suggestionTriggerModel.selectionUpdated(position)
        }
    }

    /// Fills out all properties on the given cursor position if it's missing either the range or line/column
    /// information.
    public func resolveCursorPosition(_ position: CursorPosition) -> CursorPosition? {
        var range = position.range
        if range == .notFound {
            guard position.start.line > 0, position.start.column > 0,
                    let linePosition = textView.layoutManager.textLineForIndex(position.start.line - 1) else {
                return nil
            }
            // 列号从 1 开始；clamp 到该行长度内（旧实现把绝对偏移当 length，会产生越界范围）
            let startColumn = min(
                position.start.column - 1,
                linePosition.range.max - linePosition.range.location
            )
            if let end = position.end,
               let endLine = textView.layoutManager.textLineForIndex(end.line - 1) {
                let endColumn = min(
                    end.column - 1,
                    endLine.range.max - endLine.range.location
                )
                range = NSRange(
                    start: linePosition.range.location + startColumn,
                    end: endLine.range.location + endColumn
                )
            } else {
                range = NSRange(location: linePosition.range.location + startColumn, length: 0)
            }
        }

        var start: CursorPosition.Position
        var end: CursorPosition.Position?

        guard let startLinePosition = textView.layoutManager.textLineForOffset(range.location) else {
            return nil
        }

        start = CursorPosition.Position(
            line: startLinePosition.index + 1,
            column: (range.location - startLinePosition.range.location) + 1
        )

        if !range.isEmpty {
            guard let endLinePosition = textView.layoutManager.textLineForOffset(range.max) else { return nil }
            end = CursorPosition.Position(
                line: endLinePosition.index + 1,
                column: (range.max - endLinePosition.range.location) + 1
            )
        }

        return CursorPosition(range: range, start: start, end: end)
    }
}
