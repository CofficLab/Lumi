import Foundation
import KernelCore
import KitDatabaseViewer
import ProviderEditor
import SwiftUI

/// Registers a read-only SQLite database viewer into the shared per-file editor surface registry.
///
/// Only touches `EditorFileSurfaceRegistry`: never registers into `ExternalFileOpening` or
/// content-view providers, so host database tools (e.g. Lode / Lumi's DatabaseManager) keep
/// their own external-open flows untouched.
@MainActor
public final class DatabasePreviewPlugin: SuperPlugin {
    public static let pluginID = "com.coffic.lumi.plugin.database-preview"

    public static let supportedExtensions = ["sqlite", "sqlite3", "db"]

    public let id = DatabasePreviewPlugin.pluginID
    public let order = 84
    public let dependencies: [String] = []
    public let metadata: PluginMetadata

    private let registry: EditorFileSurfaceRegistry
    private var registrationToken: UUID?

    var registrationTokenForTesting: UUID? { registrationToken }

    public init(registry: EditorFileSurfaceRegistry = .shared) {
        self.registry = registry
        self.metadata = PluginMetadata(
            id: Self.pluginID,
            name: DatabasePreviewLocalization.string("Database Preview"),
            description: DatabasePreviewLocalization.string("Browse SQLite databases as read-only tables with schema details and a SQL console."),
            version: "1.0.0",
            category: .editor,
            stage: .preview,
            policy: .enabledByDefault
        )
    }

    /// Intentionally not overriding `onRegister`: it runs even for disabled plugins and must not attach surfaces.
    public func onBoot(kernel: KernelCoreContainer) throws {
        attachIfNeeded()
    }

    public func onShutdown(kernel: KernelCoreContainer) throws {
        detach()
    }

    public func onEnable(kernel: KernelCoreContainer) async throws {
        attachIfNeeded()
    }

    public func onDisable(kernel: KernelCoreContainer) async throws {
        detach()
    }

    private func attachIfNeeded() {
        guard registrationToken == nil else { return }
        registrationToken = registry.register(
            pluginID: id,
            fileExtensions: Self.supportedExtensions,
            priority: 0,
            provider: DatabaseFileSurfaceProvider()
        )
    }

    private func detach() {
        if let token = registrationToken {
            registry.unregister(token: token)
            registrationToken = nil
        }
        registry.unregister(pluginID: id)
    }
}

@MainActor
private final class DatabaseFileSurfaceProvider: EditorFileSurfaceProviding {
    func makeView(for fileURL: URL) -> AnyView {
        AnyView(DatabaseViewerView(fileURL: fileURL))
    }
}
