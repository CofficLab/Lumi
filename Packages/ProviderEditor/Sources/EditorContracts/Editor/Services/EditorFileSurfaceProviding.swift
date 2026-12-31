import Combine
import Foundation
import SwiftUI

/// Builds a custom editor-area view for files matching a plugin's registered extensions
/// (for example `.sqlite` database browsing). Registered through `EditorFileSurfaceRegistry`
/// so workspace/editor hosts do not depend on contributing plugin packages.
@MainActor
public protocol EditorFileSurfaceProviding: AnyObject {
    func makeView(for fileURL: URL) -> AnyView
}

/// Shared registry for per-file custom editor surfaces.
///
/// Hosts observe this object (via `@ObservedObject`) so enabling or disabling a
/// contributing plugin immediately swaps the editor surface in or out.
@MainActor
public final class EditorFileSurfaceRegistry: ObservableObject {
    public static let shared = EditorFileSurfaceRegistry()

    /// Monotonic change counter for non-SwiftUI callers that need to observe updates.
    @Published public private(set) var revision: Int = 0

    private struct Entry {
        let id: UUID
        let pluginID: String
        let fileExtensions: Set<String>
        let priority: Int
        let sequence: Int
        let provider: any EditorFileSurfaceProviding
    }

    private var entries: [Entry] = []
    private var nextSequence = 0

    public init() {}

    /// Normalizes extensions by stripping a leading dot and lowercasing (`".SQLite"` → `"sqlite"`).
    public static func normalizeExtension(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while value.hasPrefix(".") {
            value.removeFirst()
        }
        return value
    }

    public static func normalizedExtensions(_ raw: [String]) -> Set<String> {
        Set(raw.map(normalizeExtension).filter { !$0.isEmpty })
    }

    /// Registers a file surface and returns a token used to unregister that exact contribution.
    ///
    /// If the same `pluginID` previously registered overlapping extensions, the new
    /// registration replaces those extensions for that plugin so re-enabling a plugin
    /// never stacks duplicate handlers.
    @discardableResult
    public func register(
        pluginID: String,
        fileExtensions: [String],
        priority: Int = 0,
        provider: any EditorFileSurfaceProviding
    ) -> UUID? {
        let normalized = Self.normalizedExtensions(fileExtensions)
        guard !normalized.isEmpty else { return nil }

        let overlapping = entries.contains { $0.pluginID == pluginID && !$0.fileExtensions.isDisjoint(with: normalized) }
        if overlapping {
            entries.removeAll { $0.pluginID == pluginID && !$0.fileExtensions.isDisjoint(with: normalized) }
        }

        nextSequence &+= 1
        let token = UUID()
        entries.append(Entry(
            id: token,
            pluginID: pluginID,
            fileExtensions: normalized,
            priority: priority,
            sequence: nextSequence,
            provider: provider
        ))
        revision &+= 1
        return token
    }

    public func unregister(token: UUID) {
        let before = entries.count
        entries.removeAll { $0.id == token }
        if entries.count != before {
            revision &+= 1
        }
    }

    public func unregister(pluginID: String) {
        let before = entries.count
        entries.removeAll { $0.pluginID == pluginID }
        if entries.count != before {
            revision &+= 1
        }
    }

    public func provider(for fileURL: URL) -> (any EditorFileSurfaceProviding)? {
        let ext = fileURL.pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }
        return entries
            .filter { $0.fileExtensions.contains(ext) }
            .max { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority < rhs.priority }
                return lhs.sequence < rhs.sequence
            }?
            .provider
    }

    public func handles(_ fileURL: URL) -> Bool {
        provider(for: fileURL) != nil
    }
}
