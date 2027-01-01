import AppKit
import Foundation
import LumiUI
import SwiftUI
import Testing

@testable import PluginProjectFileTree

private final class StubFileIconContributor: LumiFileIconThemeContributor {
    let id: String
    let displayName: String
    private let fileSymbol: String

    init(id: String, fileSymbol: String) {
        self.id = id
        self.displayName = id
        self.fileSymbol = fileSymbol
    }

    func icon(for context: LumiFileIconContext) -> LumiFileIcon? {
        context.isDirectory ? defaultFolderIcon(isExpanded: context.isExpanded) : .systemImage(fileSymbol)
    }

    func defaultFileIcon() -> LumiFileIcon {
        .systemImage(fileSymbol)
    }

    func defaultFolderIcon(isExpanded: Bool) -> LumiFileIcon {
        .systemImage(isExpanded ? "folder.fill" : "folder")
    }
}

@MainActor
@Test("NodeRowView 根据共享文件图标注册表的选中主题渲染对应图标")
func nodeRowViewUsesSharedFileIconRegistry() throws {
    let suite = "FileIconNodeRowTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }

    let registry = LumiFileIconThemeRegistry(userDefaults: defaults, storageKey: "icons")
    registry.register(StubFileIconContributor(id: "star-theme", fileSymbol: "star.fill"), autoSelectIfUnchosen: true)
    #expect(registry.selectedThemeID == "star-theme")

    let palette = FileTreeRowPalette(
        theme: LumiFallbackChromeTheme(),
        uiTheme: LumiDefaultTheme(),
        appearance: try #require(NSAppearance(named: .aqua))
    )

    func bitmap() -> NSBitmapImageRep {
        let row = NodeRowView(
            item: FileTreeNodeItem(
                url: URL(fileURLWithPath: "/tmp/note.customext"),
                depth: 0,
                isDirectory: false,
                isExpanded: false,
                projectRootPath: "/tmp"
            ),
            isSelected: false,
            isHovered: false,
            gitStatus: nil,
            palette: palette,
            colorScheme: .light,
            appearanceID: "icon-test-\(UUID().uuidString)",
            fileIconRegistry: registry
        )
        .frame(width: 200, height: 28)
        let hostingView = NSHostingView(rootView: row)
        hostingView.frame = NSRect(x: 0, y: 0, width: 200, height: 28)
        hostingView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        hostingView.layoutSubtreeIfNeeded()
        defer { hostingView.removeFromSuperview() }

        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 200,
            pixelsHigh: 28,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = NSSize(width: 200, height: 28)
        hostingView.cacheDisplay(in: NSRect(x: 0, y: 0, width: 200, height: 28), to: rep)
        return rep
    }

    let starRep = bitmap()
    registry.select(themeID: LumiFileIconThemeRegistry.defaultThemeID)
    let defaultRep = bitmap()

    var differingIconPixels = 0
    for y in 0..<28 {
        for x in 14..<36 {
            let a = starRep.colorAt(x: x, y: y)
            let b = defaultRep.colorAt(x: x, y: y)
            if abs((a?.alphaComponent ?? 0) - (b?.alphaComponent ?? 0)) > 0.2 {
                differingIconPixels += 1
            }
        }
    }
    #expect(differingIconPixels > 5, "切换图标主题后 NodeRowView 图标区域应发生像素变化")
}
