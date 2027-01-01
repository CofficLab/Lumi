//
//  FindPanelViewModel+Find.swift
//  EditorSource
//
//  Created by Khan Winter on 4/18/25.
//

import Foundation

extension FindPanelViewModel {
    // MARK: - Find

    /// Performs a find operation on the find target and updates both the ``findMatches`` array and the emphasis
    /// manager's emphases.
    func find() {
        // Don't find if target isn't ready or the query is empty
        guard let target = target, !findText.isEmpty else {
            if !findMatches.isEmpty { self.findMatches = [] }
            return
        }

        guard let regex = compiledFindRegex() else {
            if !findMatches.isEmpty { self.findMatches = [] }
            self.currentFindMatchIndex = nil
            return
        }

        let text = target.textView.string
        let range = target.textView.documentRange
        let matches = regex.matches(in: text, range: range).filter { !$0.range.isEmpty }

        self.findMatches = matches.map(\.range)

        // Find the nearest match to the current cursor position
        currentFindMatchIndex = getNearestEmphasisIndex(matchRanges: findMatches)

        // Only add emphasis layers if the find panel is focused
        if isFocused {
            addMatchEmphases(flashCurrent: false)
        }
    }

    /// 按 `(findText, findMethod, matchCase)` 复用已编译正则，避免连续输入或光标移动反复编译。
    private func compiledFindRegex() -> NSRegularExpression? {
        let key = FindRegexCacheKey(findText: findText, findMethod: findMethod, matchCase: matchCase)
        if cachedRegexKey == key {
            return cachedRegex
        }

        var findOptions: NSRegularExpression.Options = matchCase ? [] : [.caseInsensitive]
        if findMethod == .regularExpression {
            findOptions.insert(.dotMatchesLineSeparators)
            findOptions.insert(.anchorsMatchLines)
        }

        let pattern: String
        switch findMethod {
        case .contains:
            pattern = NSRegularExpression.escapedPattern(for: findText)
        case .matchesWord:
            pattern = "\\b" + NSRegularExpression.escapedPattern(for: findText) + "\\b"
        case .startsWith:
            pattern = "(?:^|\\b)" + NSRegularExpression.escapedPattern(for: findText)
        case .endsWith:
            pattern = NSRegularExpression.escapedPattern(for: findText) + "(?:$|\\b)"
        case .regularExpression:
            pattern = findText
        }

        let regex = try? NSRegularExpression(pattern: pattern, options: findOptions)
        cachedRegexKey = key
        cachedRegex = regex
        return regex
    }

    // MARK: - Get Nearest Emphasis Index

    private func getNearestEmphasisIndex(matchRanges: [NSRange]) -> Int? {
        // order the array as follows
        // Found: 1 -> 2 -> 3 -> 4
        // Cursor:       |
        // Result: 3 -> 4 -> 1 -> 2
        guard let cursorPosition = target?.cursorPositions.first else { return nil }
        let start = cursorPosition.range.location

        var left = 0
        var right = matchRanges.count - 1
        var bestIndex = -1
        var bestDiff = Int.max  // Stores the closest difference

        while left <= right {
            let mid = left + (right - left) / 2
            let midStart = matchRanges[mid].location
            let diff = abs(midStart - start)

            // If it's an exact match, return immediately
            if diff == 0 {
                return mid
            }

            // If this is the closest so far, update the best index
            if diff < bestDiff {
                bestDiff = diff
                bestIndex = mid
            }

            // Move left or right based on the cursor position
            if midStart < start {
                left = mid + 1
            } else {
                right = mid - 1
            }
        }

        return bestIndex >= 0 ? bestIndex : nil
    }

}
