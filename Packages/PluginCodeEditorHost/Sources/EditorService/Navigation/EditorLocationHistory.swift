import Combine
import EditorSource
import Foundation

@MainActor
public final class EditorLocationHistory: ObservableObject {
    public struct Entry: Equatable, Sendable {
        public let url: URL?
        public let position: CursorPosition

        public init(url: URL?, position: CursorPosition) {
            self.url = url?.standardizedFileURL
            self.position = position
        }

        public static func == (lhs: Entry, rhs: Entry) -> Bool {
            if lhs.url?.standardizedFileURL != rhs.url?.standardizedFileURL { return false }
            if lhs.position.start.line > 0, rhs.position.start.line > 0 {
                return lhs.position.start.line == rhs.position.start.line
                    && lhs.position.start.column == rhs.position.start.column
            }
            return lhs.position.range.location == rhs.position.range.location
        }
    }

    @Published public private(set) var canGoBack = false
    @Published public private(set) var canGoForward = false

    private var backStack: [Entry] = []
    private var forwardStack: [Entry] = []
    private let capacity: Int

    public init(capacity: Int = 500) {
        self.capacity = max(1, capacity)
    }

    public func record(origin: Entry) {
        pushBack(origin)
        forwardStack.removeAll()
        updateFlags()
    }

    public func goBack(current: Entry) -> Entry? {
        guard let target = backStack.popLast() else { return nil }
        pushForward(current)
        updateFlags()
        return target
    }

    public func goForward(current: Entry) -> Entry? {
        guard let target = forwardStack.popLast() else { return nil }
        pushBack(current)
        updateFlags()
        return target
    }

    public func clear() {
        backStack.removeAll()
        forwardStack.removeAll()
        updateFlags()
    }

    private func pushBack(_ entry: Entry) {
        if backStack.last != entry {
            backStack.append(entry)
        }
        if backStack.count > capacity {
            backStack.removeFirst(backStack.count - capacity)
        }
    }

    private func pushForward(_ entry: Entry) {
        if forwardStack.last != entry {
            forwardStack.append(entry)
        }
        if forwardStack.count > capacity {
            forwardStack.removeFirst(forwardStack.count - capacity)
        }
    }

    private func updateFlags() {
        canGoBack = !backStack.isEmpty
        canGoForward = !forwardStack.isEmpty
    }
}

extension EditorLocationHistory {
    var backStackEntriesForTesting: [Entry] { backStack }
    var forwardStackEntriesForTesting: [Entry] { forwardStack }
}
