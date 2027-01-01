import Foundation
import SwiftUI
import Testing
@testable import ProviderEditor

@MainActor
private final class StubSurfaceProvider: EditorFileSurfaceProviding {
    let tag: String
    init(tag: String) { self.tag = tag }
    func makeView(for fileURL: URL) -> AnyView { AnyView(Text(tag)) }
}

@MainActor
@Test func fileSurfaceRegistryNormalizesExtensionsAndResolvesByExtension() {
    let registry = EditorFileSurfaceRegistry()
    let provider = StubSurfaceProvider(tag: "db")
    let token = registry.register(pluginID: "test.db", fileExtensions: [".SQLite", "sqlite3", " DB "], provider: provider)
    #expect(token != nil)
    #expect(registry.handles(URL(fileURLWithPath: "/tmp/a.SQLITE")))
    #expect(registry.handles(URL(fileURLWithPath: "/tmp/b.sqlite3")))
    #expect(registry.handles(URL(fileURLWithPath: "/tmp/c.db")))
    #expect(!registry.handles(URL(fileURLWithPath: "/tmp/d.txt")))
    #expect(!registry.handles(URL(fileURLWithPath: "/tmp/noextension")))
    #expect(registry.provider(for: URL(fileURLWithPath: "/tmp/a.sqlite")) === provider)

    registry.unregister(token: token!)
    #expect(!registry.handles(URL(fileURLWithPath: "/tmp/a.sqlite")))
}

@MainActor
@Test func fileSurfaceRegistrySamePluginOverlapReplacesAndPriorityWins() {
    let registry = EditorFileSurfaceRegistry()
    let first = StubSurfaceProvider(tag: "first")
    let second = StubSurfaceProvider(tag: "second")
    let highPriority = StubSurfaceProvider(tag: "high")
    let url = URL(fileURLWithPath: "/tmp/sample.sqlite")

    registry.register(pluginID: "plugin.a", fileExtensions: ["sqlite"], provider: first)
    let keptToken = registry.register(pluginID: "plugin.a", fileExtensions: ["sqlite", "sqlite3"], provider: second)
    #expect(registry.provider(for: url) === second)
    #expect(registry.handles(URL(fileURLWithPath: "/tmp/sample.sqlite3")))

    registry.register(pluginID: "plugin.b", fileExtensions: ["sqlite"], priority: 10, provider: highPriority)
    #expect(registry.provider(for: url) === highPriority)

    registry.unregister(token: keptToken!)
    #expect(registry.provider(for: url) === highPriority)
    registry.unregister(pluginID: "plugin.b")
    #expect(!registry.handles(url))

    #expect(registry.register(pluginID: "empty", fileExtensions: ["", " . "], provider: first) == nil)
}
