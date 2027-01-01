import AppKit
import EditorKernel
import EditorSource
import Foundation

@MainActor
public final class EditorLocationNavigationCoordinator {
    public var pollIntervalNanoseconds: UInt64 = 40_000_000
    public var loadTimeoutNanoseconds: UInt64 = 5_000_000_000
    public var settleDelayNanoseconds: UInt64 = 120_000_000
    public var openExternalURLHandler: (@MainActor (URL) -> Void)?

    private let generation = RequestGeneration()

    public init() {}

    public func currentEntry(in state: EditorState) -> EditorLocationHistory.Entry {
        let url = state.currentFileURL?.standardizedFileURL
        if let text = state.content?.string {
            if let textView = state.focusedTextView,
               let selection = textView.selectionManager.textSelections.first?.range,
               selection.location != NSNotFound,
               let resolved = CursorPosition.resolvedCursorPosition(
                   CursorPosition(range: NSRange(location: selection.location, length: 0)),
                   in: text
               ) {
                return EditorLocationHistory.Entry(url: url, position: resolved)
            }
            if let first = state.editorState.cursorPositions?.first,
               let resolved = CursorPosition.resolvedCursorPosition(first, in: text) {
                return EditorLocationHistory.Entry(url: url, position: resolved)
            }
            if let fallback = positionFromLineColumn(in: state, text: text) {
                return EditorLocationHistory.Entry(url: url, position: fallback)
            }
        }
        return EditorLocationHistory.Entry(
            url: url,
            position: CursorPosition(line: max(state.cursorLine, 1), column: max(state.cursorColumn, 1))
        )
    }

    @discardableResult
    public func startJump(
        url: URL?,
        position: CursorPosition,
        recordHistory: Bool = true,
        in state: EditorState
    ) -> Bool {
        if let url, !url.isFileURL {
            openExternalURL(url)
            return true
        }
        guard Self.isValidTargetPosition(position) else { return false }

        state.locationNavigationTask?.cancel()
        let task = Task { @MainActor [weak self, weak state] in
            guard let self, let state else { return }
            _ = await self.performJumpCore(
                url: url,
                position: position,
                recordHistory: recordHistory,
                in: state
            )
        }
        state.locationNavigationTask = task
        return true
    }

    @discardableResult
    public func jumpAndWait(
        url: URL?,
        position: CursorPosition,
        recordHistory: Bool = true,
        in state: EditorState
    ) async -> Bool {
        state.locationNavigationTask?.cancel()
        state.locationNavigationTask = nil
        return await performJumpCore(
            url: url,
            position: position,
            recordHistory: recordHistory,
            in: state
        )
    }

    public func startGoBack(in state: EditorState) {
        state.locationNavigationTask?.cancel()
        let task = Task { @MainActor [weak self, weak state] in
            guard let self, let state else { return }
            await self.goBackAndWait(in: state)
        }
        state.locationNavigationTask = task
    }

    public func startGoForward(in state: EditorState) {
        state.locationNavigationTask?.cancel()
        let task = Task { @MainActor [weak self, weak state] in
            guard let self, let state else { return }
            await self.goForwardAndWait(in: state)
        }
        state.locationNavigationTask = task
    }

    public func goBackAndWait(in state: EditorState) async {
        let current = currentEntry(in: state)
        guard let target = state.locationHistory.goBack(current: current) else { return }
        _ = await performJumpCore(
            url: target.url,
            position: target.position,
            recordHistory: false,
            in: state
        )
    }

    public func goForwardAndWait(in state: EditorState) async {
        let current = currentEntry(in: state)
        guard let target = state.locationHistory.goForward(current: current) else { return }
        _ = await performJumpCore(
            url: target.url,
            position: target.position,
            recordHistory: false,
            in: state
        )
    }

    private func performJumpCore(
        url: URL?,
        position: CursorPosition,
        recordHistory: Bool,
        in state: EditorState
    ) async -> Bool {
        if let url, !url.isFileURL {
            guard !Task.isCancelled else { return false }
            openExternalURL(url)
            return true
        }

        guard !Task.isCancelled, Self.isValidTargetPosition(position) else { return false }
        let targetURL = url?.standardizedFileURL
        let gen = generation.next()

        state.dismissPeek()
        state.dismissInlineRename()
        state.dismissCodeActionPanel()

        if recordHistory {
            state.locationHistory.record(origin: currentEntry(in: state))
        }

        let isSameFile = targetURL == nil || targetURL == state.currentFileURL?.standardizedFileURL
        if isSameFile, state.content != nil {
            guard isActive(gen: gen) else { return false }
            applyCaret(position: position, in: state)
            return true
        }

        guard let targetURL, targetURL.isFileURL else { return false }

        state.openExternalFileHandler?(targetURL)
        guard isActive(gen: gen) else { return false }
        if let internalLocationFileOpener = state.internalLocationFileOpener {
            internalLocationFileOpener(targetURL)
        } else {
            state.loadFile(from: targetURL)
        }

        let startNs = DispatchTime.now().uptimeNanoseconds
        while true {
            guard isActive(gen: gen) else { return false }
            if state.currentFileURL?.standardizedFileURL == targetURL,
               state.content != nil,
               !state.isFileLoadInProgress {
                break
            }
            if DispatchTime.now().uptimeNanoseconds - startNs >= loadTimeoutNanoseconds {
                return false
            }
            try? await Task.sleep(nanoseconds: max(pollIntervalNanoseconds, 1))
        }

        guard isActive(gen: gen) else { return false }
        applyCaret(position: position, in: state)

        let settlePasses = settleDelayNanoseconds > 0 ? 2 : 1
        for _ in 0..<settlePasses {
            if settleDelayNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: settleDelayNanoseconds)
            }
            guard isActive(gen: gen),
                  state.currentFileURL?.standardizedFileURL == targetURL else {
                return false
            }
            applyCaret(position: position, in: state)
        }
        return true
    }

    private func isActive(gen: UInt64) -> Bool {
        !Task.isCancelled && generation.isCurrent(gen)
    }

    private func openExternalURL(_ url: URL) {
        if let openExternalURLHandler {
            openExternalURLHandler(url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func applyCaret(position: CursorPosition, in state: EditorState) {
        guard let text = state.content?.string else { return }
        let maxOffset = (text as NSString).length
        guard let resolvedRange = CursorPosition.resolvedNSRange(for: position, in: text) else { return }
        let offset = min(max(resolvedRange.location, 0), maxOffset)
        let caretRange = NSRange(location: offset, length: 0)
        let resolvedPosition = CursorPosition.resolvedCursorPosition(
            CursorPosition(range: caretRange),
            in: text
        ) ?? CursorPosition(range: caretRange)

        state.navigateToCursorPositions([resolvedPosition])

        if let textView = state.focusedTextView, textView.string == text {
            textView.selectionManager.setSelectedRanges([caretRange])
            textView.scrollSelectionToVisible()
        }
        state.syncActiveSessionState()
    }

    private func positionFromLineColumn(in state: EditorState, text: String) -> CursorPosition? {
        let lineIndex = state.cursorLine - 1
        guard lineIndex >= 0 else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lineIndex < lines.count else { return nil }
        let line = lines[lineIndex]
        let column = min(max(state.cursorColumn - 1, 0), line.utf16.count)
        return CursorPosition.resolvedCursorPosition(
            CursorPosition(line: lineIndex + 1, column: column + 1),
            in: text
        )
    }

    private static func isValidTargetPosition(_ position: CursorPosition) -> Bool {
        if position.range != .notFound, position.range.location != NSNotFound, position.range.location >= 0 {
            return true
        }
        return position.start.line > 0 && position.start.column > 0
    }
}
