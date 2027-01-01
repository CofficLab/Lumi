import EditorKernel
import EditorSource
import EditorTextView
import Foundation

extension EditorState {
    func configureJumpDelegate() {
        guard let jumpDelegate else { return }
        jumpDelegate.lspClient = lspClient
        jumpDelegate.lspClientProvider = { [weak self] in
            self?.lspClient
        }
        jumpDelegate.textStorageProvider = { [weak self] in
            self?.content
        }
        jumpDelegate.currentFileURLProvider = { [weak self] in
            self?.currentFileURL
        }
        jumpDelegate.semanticCapabilityProvider = { [weak self] in
            self?.semanticCapability
        }
        jumpDelegate.onLocationJump = { [weak self] url, position in
            self?.jumpToLocation(url: url, position: position, recordHistory: true) ?? false
        }
        jumpDelegate.onNavigationShortcut = { [weak self] shortcut in
            guard let self else { return false }
            return self.handleEditorNavigationShortcut(shortcut)
        }
        if let content {
            jumpDelegate.textStorage = content
        }
    }

    @discardableResult
    public func jumpToLocation(
        url: URL?,
        position: CursorPosition,
        recordHistory: Bool = true
    ) -> Bool {
        locationNavigationCoordinator.startJump(
            url: url,
            position: position,
            recordHistory: recordHistory,
            in: self
        )
    }

    @discardableResult
    public func jumpToLocationAsync(
        url: URL?,
        position: CursorPosition,
        recordHistory: Bool = true
    ) async -> Bool {
        await locationNavigationCoordinator.jumpAndWait(
            url: url,
            position: position,
            recordHistory: recordHistory,
            in: self
        )
    }

    public func goBackInEditorNavigation() {
        locationNavigationCoordinator.startGoBack(in: self)
    }

    public func goForwardInEditorNavigation() {
        locationNavigationCoordinator.startGoForward(in: self)
    }

    public func goBackInEditorNavigationAsync() async {
        await locationNavigationCoordinator.goBackAndWait(in: self)
    }

    public func goForwardInEditorNavigationAsync() async {
        await locationNavigationCoordinator.goForwardAndWait(in: self)
    }

    public func goToDefinitionAtCursor() async {
        guard let range = navigationQueryRange() else { return }
        await goToDefinition(for: range)
    }

    public func goToDeclarationAtCursor() async {
        guard let range = navigationQueryRange() else { return }
        await goToDeclaration(for: range)
    }

    public func goToTypeDefinitionAtCursor() async {
        guard let range = navigationQueryRange() else { return }
        await goToTypeDefinition(for: range)
    }

    public func goToImplementationAtCursor() async {
        guard let range = navigationQueryRange() else { return }
        await goToImplementation(for: range)
    }

    func handleEditorNavigationShortcut(_ shortcut: JumpToNavigationShortcut) -> Bool {
        switch shortcut {
        case .goBack:
            guard locationHistory.canGoBack else { return false }
            goBackInEditorNavigation()
            return true
        case .goForward:
            guard locationHistory.canGoForward else { return false }
            goForwardInEditorNavigation()
            return true
        case .goToImplementation:
            guard content != nil else { return false }
            Task { @MainActor [weak self] in
                await self?.goToImplementationAtCursor()
            }
            return true
        }
    }

    func performEditorNavigationCommand(id: String) -> Bool {
        switch id {
        case EditorNavigationCommands.goBack:
            guard locationHistory.canGoBack else { return false }
            goBackInEditorNavigation()
            return true
        case EditorNavigationCommands.goForward:
            guard locationHistory.canGoForward else { return false }
            goForwardInEditorNavigation()
            return true
        case EditorNavigationCommands.goToDefinition:
            guard content != nil else { return false }
            Task { @MainActor [weak self] in
                await self?.goToDefinitionAtCursor()
            }
            return true
        case EditorNavigationCommands.goToDeclaration:
            guard content != nil else { return false }
            Task { @MainActor [weak self] in
                await self?.goToDeclarationAtCursor()
            }
            return true
        case EditorNavigationCommands.goToTypeDefinition:
            guard content != nil else { return false }
            Task { @MainActor [weak self] in
                await self?.goToTypeDefinitionAtCursor()
            }
            return true
        case EditorNavigationCommands.goToImplementation:
            guard content != nil else { return false }
            Task { @MainActor [weak self] in
                await self?.goToImplementationAtCursor()
            }
            return true
        default:
            return false
        }
    }

    func navigationContextMenuItem(
        for descriptor: EditorNavigationCommands.Descriptor,
        textView: TextView?
    ) -> EditorContextMenuItemSuggestion {
        let enabled: Bool
        switch descriptor.id {
        case EditorNavigationCommands.goBack:
            enabled = locationHistory.canGoBack
        case EditorNavigationCommands.goForward:
            enabled = locationHistory.canGoForward
        default:
            enabled = content != nil
        }

        return EditorContextMenuItemSuggestion(
            id: descriptor.id,
            title: descriptor.title,
            systemImage: descriptor.icon,
            category: EditorCommandCategory.navigation.rawValue,
            shortcut: descriptor.binding?.resolveKernelShortcut(for: descriptor.id),
            order: descriptor.order,
            isEnabled: enabled,
            metadata: EditorContributionMetadata(dedupeKey: descriptor.id),
            action: { [weak self] in
                _ = self?.performEditorNavigationCommand(id: descriptor.id)
            }
        )
    }

    private func navigationQueryRange() -> NSRange? {
        guard let text = content?.string ?? focusedTextView?.string else { return nil }
        let length = (text as NSString).length

        if let selection = focusedTextView?.selectionManager.textSelections.first?.range,
           selection.location != NSNotFound,
           selection.location >= 0,
           selection.location <= length {
            return wordOrCaretRange(at: selection.location, in: text)
        }

        if let first = editorState.cursorPositions?.first,
           let resolved = CursorPosition.resolvedNSRange(for: first, in: text) {
            return wordOrCaretRange(at: resolved.location, in: text)
        }

        let lineIndex = cursorLine - 1
        guard lineIndex >= 0 else { return nil }
        let lines = text.components(separatedBy: "\n")
        guard lineIndex < lines.count else { return nil }
        var lineStart = 0
        for index in 0..<lineIndex {
            lineStart += (lines[index] as NSString).length + 1
        }
        let lineLength = (lines[lineIndex] as NSString).length
        let location = min(lineStart + max(cursorColumn - 1, 0), lineStart + lineLength)
        return wordOrCaretRange(at: location, in: text)
    }

    private func wordOrCaretRange(at location: Int, in text: String) -> NSRange {
        let wordRange = CursorPosition.wordRange(at: location, in: text)
        return wordRange.length > 0 ? wordRange : NSRange(location: location, length: 0)
    }
}
