//
//  JumpToDefinitionModel.swift
//  EditorSource
//
//  Created by Khan Winter on 7/23/25.
//

import AppKit
import EditorTextView

/// Manages two things:
/// - Finding a range to hover when pressing `cmd` using tree-sitter.
/// - Utilizing the `JumpToDefinitionDelegate` object to perform a jump, providing it with ranges and
///   strings as necessary.
/// - Presenting a popover when multiple options exist to jump to.
@MainActor
final class JumpToDefinitionModel {
    static let emphasisId = "jumpToDefinition"

    weak var delegate: JumpToDefinitionDelegate?
    weak var treeSitterClient: TreeSitterClient?

    private weak var controller: TextViewController?

    private(set) public var hoveredRange: NSRange?

    private var hoverRequestTask: Task<Void, Never>?
    private var jumpRequestTask: Task<Void, Never>?

    private var currentLinks: [JumpToDefinitionLink]?

    private var textView: TextView? {
        controller?.textView
    }

    init(controller: TextViewController, treeSitterClient: TreeSitterClient?, delegate: JumpToDefinitionDelegate?) {
        self.controller = controller
        self.treeSitterClient = treeSitterClient
        self.delegate = delegate
    }

    // MARK: - Tree Sitter

    /// Query the tree-sitter client for a valid range to query for definitions.
    /// - Parameter location: The current cursor location.
    /// - Returns: A range that contains a potential identifier to look up.
    private func findDefinitionRange(at location: Int) async -> NSRange? {
        if let nodes = try? await treeSitterClient?.nodesAt(location: location),
           let node = nodes.first(where: { $0.node.nodeType?.contains("identifier") == true }),
           !Task.isCancelled {
            return node.node.range
        }
        guard !Task.isCancelled, let string = textView?.string else { return nil }
        let wordRange = CursorPosition.wordRange(at: location, in: string)
        return wordRange.length > 0 ? wordRange : nil
    }

    // MARK: - Jump Action

    /// Performs the jump action.
    /// - Parameter location: The location to query the delegate for.
    func performJump(at location: NSRange) {
        guard location != .notFound, location.location >= 0,
              let textLength = textView?.textStorage?.length,
              location.location <= textLength,
              location.length <= textLength - location.location else {
            return
        }
        jumpRequestTask?.cancel()
        jumpRequestTask = Task { [weak self] in
            guard let self else { return }
            self.currentLinks = nil
            guard let controller = self.controller else { return }
            let delegate = self.delegate
            guard let links = await delegate?.queryLinks(forRange: location, textView: controller),
                  !Task.isCancelled,
                  !links.isEmpty else {
                guard !Task.isCancelled else { return }
                NSSound.beep()
                if let textView = self.textView {
                    BezelNotification.show(symbolName: "questionmark", over: textView)
                }
                return
            }
            guard !Task.isCancelled else { return }
            if links.count == 1 {
                let link = links[0]
                if link.url != nil {
                    delegate?.openLink(link: link)
                } else if delegate?.openLocalLink(link: link, textView: controller) != true {
                    self.openLocalLink(link: link)
                }
            } else {
                self.presentLinkPopover(on: location, links: links)
            }

            self.cancelHover()
        }
    }

    // MARK: - Link Popover

    private func presentLinkPopover(on range: NSRange, links: [JumpToDefinitionLink]) {
        let halfway = range.location + (range.length / 2)
        let range = NSRange(location: halfway, length: 0)
        guard let controller,
              let position = controller.resolveCursorPosition(CursorPosition(range: range)) else {
            return
        }
        currentLinks = links
        SuggestionController.shared.showCompletions(
            textView: controller,
            delegate: self,
            cursorPosition: position,
            asPopover: true
        )
    }

    // MARK: - Local Link

    private func openLocalLink(link: JumpToDefinitionLink) {
        guard let controller = controller, let textView = controller.textView else { return }
        let text = textView.textStorage?.string ?? ""
        guard let range = CursorPosition.resolvedNSRange(for: link.targetRange, in: text) else { return }
        textView.selectionManager.setSelectedRanges([range])
        textView.scrollSelectionToVisible()
    }

    // MARK: - Range Resolution

    /// Resolves the identifier range for a mouse click, falling back to the word under the pointer
    /// even when hover emphasis has not produced `hoveredRange` yet.
    func rangeForClick(windowCoordinates: CGPoint) -> NSRange? {
        guard let textView else { return nil }
        let textViewCoords = textView.convert(windowCoordinates, from: nil)
        guard let location = textView.layoutManager.textOffsetAtPoint(textViewCoords) else {
            return nil
        }
        return rangeForOffset(location)
    }

    /// Resolves the identifier range for keyboard-driven jumps from the primary cursor selection.
    func currentCursorOrWordRange() -> NSRange? {
        guard let controller, let textView else { return nil }
        let string = textView.textStorage?.string ?? ""
        let selection = textView.selectionManager.textSelections.first?.range
            ?? cursorPositionRange(in: controller, string: string)
        guard let selection else { return nil }
        let location = min(max(selection.location, 0), (string as NSString).length)
        let wordRange = CursorPosition.wordRange(at: location, in: string)
        return wordRange.length > 0 ? wordRange : NSRange(location: location, length: 0)
    }

    private func cursorPositionRange(in controller: TextViewController, string: String) -> NSRange? {
        guard let position = controller.cursorPositions.first else { return nil }
        return CursorPosition.resolvedNSRange(for: position, in: string)
    }

    private func rangeForOffset(_ location: Int) -> NSRange? {
        guard let textView else { return nil }
        let string = textView.textStorage?.string ?? ""
        let length = (string as NSString).length
        guard location >= 0, location <= length else { return nil }
        if let hoveredRange,
           hoveredRange.location >= 0,
           hoveredRange.max <= length,
           hoveredRange.contains(location) || (location == hoveredRange.max && hoveredRange.length > 0) {
            return hoveredRange
        }
        let wordRange = CursorPosition.wordRange(at: location, in: string)
        return wordRange.length > 0 ? wordRange : NSRange(location: location, length: 0)
    }

    // MARK: - Mouse Interaction

    func mouseHovered(windowCoordinates: CGPoint) {
        guard delegate != nil,
              let textViewCoords = textView?.convert(windowCoordinates, from: nil),
              let location = textView?.layoutManager.textOffsetAtPoint(textViewCoords),
              location < textView?.textStorage.length ?? 0 else {
            cancelHover()
            return
        }

        if hoveredRange?.contains(location) == false {
            cancelHover()
        }

        hoverRequestTask?.cancel()
        hoverRequestTask = Task {
            guard let newRange = await findDefinitionRange(at: location) else { return }
            updateHoveredRange(to: newRange)
        }
    }

    func cancelHover() {
        if (textView as? SourceEditorTextView)?.additionalCursorRects.isEmpty != true {
            (textView as? SourceEditorTextView)?.additionalCursorRects = []
            textView?.resetCursorRects()
        }
        guard hoveredRange != nil else { return }
        hoveredRange = nil
        hoverRequestTask?.cancel()
        textView?.emphasisManager?.removeEmphases(for: Self.emphasisId)
    }

    private func updateHoveredRange(to newRange: NSRange) {
        let rects = textView?.layoutManager.rectsFor(range: newRange).map { ($0, NSCursor.pointingHand) } ?? []
        (textView as? SourceEditorTextView)?.additionalCursorRects = rects
        textView?.resetCursorRects()

        hoveredRange = newRange

        textView?.emphasisManager?.removeEmphases(for: Self.emphasisId)
        let color = textView?.selectionManager.selectionBackgroundColor ?? .selectedTextBackgroundColor
        textView?.emphasisManager?.addEmphasis(
            Emphasis(range: newRange, style: .outline( color: color, fill: true)),
            for: Self.emphasisId
        )
    }
}

extension JumpToDefinitionModel: CodeSuggestionDelegate {
    func completionSuggestionsRequested(
        textView: TextViewController,
        cursorPosition: CursorPosition
    ) async -> (windowPosition: CursorPosition, items: [CodeSuggestionEntry])? {
        guard let links = currentLinks else { return nil }
        defer { self.currentLinks = nil }
        return (cursorPosition, links)
    }

    func completionOnCursorMove(
        textView: TextViewController,
        cursorPosition: CursorPosition
    ) -> [CodeSuggestionEntry]? {
        nil
    }

    func completionWindowApplyCompletion(
        item: CodeSuggestionEntry,
        textView: TextViewController,
        cursorPosition: CursorPosition?
    ) {
        guard let link = item as? JumpToDefinitionLink else { return }
        if link.url != nil {
            delegate?.openLink(link: link)
        } else if delegate?.openLocalLink(link: link, textView: textView) != true {
            openLocalLink(link: link)
        }
    }
}
