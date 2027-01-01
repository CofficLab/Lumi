//
//  FindPanelViewModel.swift
//  EditorSource
//
//  Created by Austin Condiff on 3/12/25.
//

import SwiftUI
import Combine
import EditorTextView

class FindPanelViewModel: ObservableObject {
    enum Notifications {
        static let textDidChange = Notification.Name("FindPanelViewModel.textDidChange")
        static let replaceTextDidChange = Notification.Name("FindPanelViewModel.replaceTextDidChange")
        static let didToggle = Notification.Name("FindPanelViewModel.didToggle")
    }

    weak var target: FindPanelTarget?
    var dismiss: (() -> Void)?

    @Published var findMatches: [NSRange] = []
    @Published var currentFindMatchIndex: Int?
    @Published var isShowingFindPanel: Bool = false

    @Published var findText: String = ""
    @Published var replaceText: String = ""
    @Published var mode: FindPanelMode = .find {
        didSet {
            self.target?.findPanelModeDidChange(to: mode)
        }
    }

    @Published var findMethod: FindMethod = .contains {
        didSet {
            if isShowingFindPanel, !findText.isEmpty {
                find()
            }
        }
    }

    /// 正则缓存键：查找词、查找方式与大小写任一变化才重新编译 `NSRegularExpression`。
    struct FindRegexCacheKey: Equatable {
        let findText: String
        let findMethod: FindMethod
        let matchCase: Bool
    }

    var cachedRegexKey: FindRegexCacheKey?
    var cachedRegex: NSRegularExpression?

    @Published var isFocused: Bool = false

    @Published var matchCase: Bool = false
    @Published var wrapAround: Bool = true

    /// The height of the find panel.
    var panelHeight: CGFloat {
        return mode == .replace ? 54 : 28
    }

    /// The number of current find matches.
    var matchCount: Int {
        findMatches.count
    }

    var matchesEmpty: Bool {
        matchCount == 0
    }

    var isTargetFirstResponder: Bool {
        target?.findPanelTargetView.window?.firstResponder === target?.findPanelTargetView
    }

    func validCurrentFindMatchIndex() -> Int? {
        guard let currentFindMatchIndex else { return nil }
        guard findMatches.indices.contains(currentFindMatchIndex) else {
            self.currentFindMatchIndex = nil
            return nil
        }
        return currentFindMatchIndex
    }

    init(target: FindPanelTarget) {
        self.target = target

        // Add notification observer for text changes
        if let textViewController = target as? TextViewController {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(textDidChange),
                name: TextView.textDidChangeNotification,
                object: textViewController.textView
            )
        }
    }

    // MARK: - Text Listeners

    /// Find target's text content changed, we need to re-search the contents and emphasize results.
    @objc private func textDidChange() {
        // 查找面板关闭时保留 findText 供下次打开使用，但打字不应触发全文正则扫描。
        guard isShowingFindPanel, !findText.isEmpty else { return }
        find()
    }

    /// The contents of the find search field changed, trigger related events.
    func findTextDidChange() {
        // Check if this update was triggered by a return key without shift
        if let currentEvent = NSApp.currentEvent,
           currentEvent.type == .keyDown,
           currentEvent.keyCode == 36, // Return key
           !currentEvent.modifierFlags.contains(.shift) {
            return // Skip find for regular return key
        }

        // If the textview is first responder, exit fast
        if target?.findPanelTargetView.window?.firstResponder === target?.findPanelTargetView {
            // If the text view has focus, just clear visual emphases but keep our find matches
            target?.textView.emphasisManager?.removeEmphases(for: EmphasisGroup.find)
            return
        }

        // Clear existing emphases before performing new find
        target?.textView.emphasisManager?.removeEmphases(for: EmphasisGroup.find)
        find()

        NotificationCenter.default.post(name: Self.Notifications.textDidChange, object: target)
    }

    func replaceTextDidChange() {
        NotificationCenter.default.post(name: Self.Notifications.replaceTextDidChange, object: target)
    }
}
