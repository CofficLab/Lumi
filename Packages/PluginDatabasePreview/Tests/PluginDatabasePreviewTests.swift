import AppKit
import Foundation
import KernelCore
import ProviderEditor
import SQLite3
import SwiftUI
import Testing
@testable import PluginDatabasePreview

@MainActor
@Suite("DatabasePreviewPlugin", .serialized)
struct PluginDatabasePreviewTests {
    private func makeFixtureSQLite() throws -> (dir: URL, fileURL: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PluginDatabasePreviewTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("sample.sqlite")
        var db: OpaquePointer?
        guard sqlite3_open(fileURL.path, &db) == SQLITE_OK, let db else {
            throw NSError(domain: "PluginDatabasePreviewTests", code: 1)
        }
        defer { sqlite3_close(db) }
        var err: UnsafeMutablePointer<CChar>?
        let sql = """
        CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT NOT NULL, role TEXT);
        INSERT INTO users (name, role) VALUES ('张三', 'admin'), ('李四', 'editor'), ('Alice', 'viewer');
        """
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let msg = err.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(err)
            throw NSError(domain: "PluginDatabasePreviewTests", code: 2, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return (dir, fileURL)
    }

    @Test func metadataIsEnabledByDefaultAndEditorCategory() {
        let plugin = DatabasePreviewPlugin(registry: EditorFileSurfaceRegistry())
        #expect(plugin.id == "com.coffic.lumi.plugin.database-preview")
        #expect(plugin.id == DatabasePreviewPlugin.pluginID)
        #expect(plugin.order == 84)
        #expect(plugin.dependencies.isEmpty)
        #expect(plugin.metadata.policy == .enabledByDefault)
        #expect(plugin.metadata.policy.isConfigurable)
        #expect(plugin.metadata.category == .editor)
        #expect(!plugin.metadata.name.isEmpty)
        #expect(!plugin.metadata.description.isEmpty)
        #expect(DatabasePreviewPlugin.supportedExtensions == ["sqlite", "sqlite3", "db"])
    }

    @Test func onRegisterDoesNotAttachSurfaceWhileBootEnableDisableLifecycleDoes() async throws {
        let registry = EditorFileSurfaceRegistry()
        let kernel = KernelCoreContainer()
        let plugin = DatabasePreviewPlugin(registry: registry)

        let dbURL = URL(fileURLWithPath: "/tmp/example.sqlite")
        let sqlite3URL = URL(fileURLWithPath: "/tmp/example.sqlite3")
        let upperURL = URL(fileURLWithPath: "/tmp/example.SQLITE")
        let db3URL = URL(fileURLWithPath: "/tmp/example.db")
        let textURL = URL(fileURLWithPath: "/tmp/example.txt")
        let mdURL = URL(fileURLWithPath: "/tmp/example.md")

        try plugin.onRegister(kernel: kernel)
        #expect(!registry.handles(dbURL), "onRegister runs even for disabled plugins and must never attach surfaces")
        #expect(plugin.registrationTokenForTesting == nil)

        try plugin.onBoot(kernel: kernel)
        #expect(registry.handles(dbURL))
        #expect(registry.handles(sqlite3URL))
        #expect(registry.handles(upperURL))
        #expect(registry.handles(db3URL))
        #expect(!registry.handles(textURL))
        #expect(!registry.handles(mdURL))

        let revisionAfterBoot = registry.revision
        try plugin.onBoot(kernel: kernel)
        try await plugin.onEnable(kernel: kernel)
        #expect(registry.revision == revisionAfterBoot, "Repeated boot/enable must be idempotent and not bump revision")

        try await plugin.onDisable(kernel: kernel)
        #expect(!registry.handles(dbURL))
        #expect(!registry.handles(sqlite3URL))
        #expect(!registry.handles(db3URL))
        #expect(plugin.registrationTokenForTesting == nil)

        try await plugin.onEnable(kernel: kernel)
        #expect(registry.handles(dbURL))

        try plugin.onShutdown(kernel: kernel)
        #expect(!registry.handles(dbURL))
        #expect(!registry.handles(db3URL))
    }

    @Test func providedSurfaceRendersDatabaseContentOffscreen() async throws {
        let (dir, fileURL) = try makeFixtureSQLite()
        defer { try? FileManager.default.removeItem(at: dir) }

        let registry = EditorFileSurfaceRegistry()
        let kernel = KernelCoreContainer()
        let plugin = DatabasePreviewPlugin(registry: registry)
        try plugin.onBoot(kernel: kernel)
        defer { try? plugin.onShutdown(kernel: kernel) }

        let provider = try #require(registry.provider(for: fileURL))
        let surfaceView = provider.makeView(for: fileURL)

        let width = 960
        let height = 560
        let hostingView = NSHostingView(rootView: surfaceView.frame(width: CGFloat(width), height: CGFloat(height)))
        hostingView.frame = NSRect(x: 0, y: 0, width: width, height: height)
        hostingView.layoutSubtreeIfNeeded()

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            Issue.record("Failed to allocate bitmap")
            return
        }
        rep.size = NSSize(width: width, height: height)

        var distinctColors = 0
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 150_000_000)
            hostingView.layoutSubtreeIfNeeded()
            hostingView.cacheDisplay(in: NSRect(x: 0, y: 0, width: width, height: height), to: rep)
            distinctColors = colorSampleCount(in: rep, rect: NSRect(x: 0, y: 0, width: width, height: height))
            if distinctColors >= 6 {
                break
            }
        }
        hostingView.removeFromSuperview()

        #expect(distinctColors >= 4, "Database surface should render sidebar, header, and data rows with varied pixels; got \(distinctColors) distinct sampled colors")
    }

    private func colorSampleCount(in rep: NSBitmapImageRep, rect: NSRect) -> Int {
        var colors = Set<UInt32>()
        let step = 6
        var y = 8
        while y < Int(rect.height) - 8 {
            var x = 8
            while x < Int(rect.width) - 8 {
                if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    let r = UInt32(max(0, min(255, Int((c.redComponent * 255).rounded()))))
                    let g = UInt32(max(0, min(255, Int((c.greenComponent * 255).rounded()))))
                    let b = UInt32(max(0, min(255, Int((c.blueComponent * 255).rounded()))))
                    colors.insert((r << 16) | (g << 8) | b)
                }
                x += step
            }
            y += step
        }
        return colors.count
    }
}

