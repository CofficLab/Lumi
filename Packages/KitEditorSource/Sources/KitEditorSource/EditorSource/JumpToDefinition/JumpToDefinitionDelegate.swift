//
//  JumpToDefinitionDelegate.swift
//  EditorSource
//
//  Created by Khan Winter on 7/23/25.
//

import Foundation

public enum JumpToNavigationShortcut: Sendable {
    case goToImplementation
    case goBack
    case goForward
}

public protocol JumpToDefinitionDelegate: AnyObject {
    func queryLinks(forRange range: NSRange, textView: TextViewController) async -> [JumpToDefinitionLink]?
    func openLink(link: JumpToDefinitionLink)
    /// Handles a same-document jump link. Return `true` if handled; return `false` to fall back to default selection.
    @MainActor func openLocalLink(link: JumpToDefinitionLink, textView: TextViewController) -> Bool
    /// Handles non-definition navigation keys (⌘F12 implementation, Ctrl+- / Ctrl+Shift+- history).
    /// Return `true` if the key event was consumed.
    @MainActor func handleNavigationShortcut(_ shortcut: JumpToNavigationShortcut, textView: TextViewController) -> Bool
}

public extension JumpToDefinitionDelegate {
    @MainActor func openLocalLink(link: JumpToDefinitionLink, textView: TextViewController) -> Bool {
        false
    }

    @MainActor func handleNavigationShortcut(_ shortcut: JumpToNavigationShortcut, textView: TextViewController) -> Bool {
        false
    }
}
