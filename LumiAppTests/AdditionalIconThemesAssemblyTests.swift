import Foundation
import KernelCore
import LumiUI
import PluginIconCatppuccin
import PluginIconMaterial
import PluginIconSeti
import PluginIconTabler
import Testing
@testable import Lumi

@MainActor
struct AdditionalIconThemesAssemblyTests {
    @Test("Lumi 默认插件目录包含 Catppuccin、Seti、Tabler 三个文件图标插件，默认启用且可在插件管理中配置")
    func defaultCatalogIncludesAdditionalIconPlugins() throws {
        let plugins = LumiPluginCatalog().makePlugins()
        let expected: [(String, (Any) -> Bool)] = [
            ("com.coffic.lumi.plugin.icon-catppuccin", { $0 is IconCatppuccinPlugin }),
            ("com.coffic.lumi.plugin.icon-seti", { $0 is IconSetiPlugin }),
            ("com.coffic.lumi.plugin.icon-tabler", { $0 is IconTablerPlugin }),
        ]
        for (id, matches) in expected {
            let plugin = try #require(plugins.first { $0.id == id }, "Missing plugin \(id)")
            #expect(matches(plugin))
            #expect(plugin.metadata.policy == .enabledByDefault)
            #expect(plugin.metadata.policy.isConfigurable)
            #expect(plugin.metadata.policy.enabledByDefault)
        }
    }

    @Test("四个图标插件共存时不抢占 Material 默认选中，切换与禁用回退符合共享注册表契约")
    func iconPluginsCoexistSwitchAndFallbackCleanly() async throws {
        let suite = "AdditionalIconThemesAssemblyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let registry = LumiFileIconThemeRegistry(userDefaults: defaults, storageKey: "icons")
        let kernel = KernelCoreContainer()
        let material = IconMaterialPlugin(registry: registry)
        let catppuccin = IconCatppuccinPlugin(registry: registry)
        let seti = IconSetiPlugin(registry: registry)
        let tabler = IconTablerPlugin(registry: registry)

        try material.onBoot(kernel: kernel)
        try catppuccin.onBoot(kernel: kernel)
        try seti.onBoot(kernel: kernel)
        try tabler.onBoot(kernel: kernel)
        defer {
            try? tabler.onShutdown(kernel: kernel)
            try? seti.onShutdown(kernel: kernel)
            try? catppuccin.onShutdown(kernel: kernel)
            try? material.onShutdown(kernel: kernel)
        }

        #expect(registry.themes.count == 5)
        #expect(registry.selectedThemeID == MaterialFileIconContributor.defaultThemeID)
        #expect(!registry.hasExplicitSelection)

        let fileContext = LumiFileIconContext(
            url: URL(fileURLWithPath: "/tmp/main.swift"),
            fileName: "main.swift",
            fileExtension: "swift",
            isDirectory: false,
            isExpanded: false,
            projectRootPath: "/tmp"
        )

        let cases: [(SuperPlugin, String)] = [
            (catppuccin, CatppuccinFileIconContributor.defaultThemeID),
            (seti, SetiFileIconContributor.defaultThemeID),
            (tabler, TablerFileIconContributor.defaultThemeID),
        ]
        for (plugin, themeID) in cases {
            registry.select(themeID: themeID)
            #expect(registry.selectedThemeID == themeID)
            #expect(registry.hasExplicitSelection)

            guard case .assetImage(let name, let bundle) = registry.icon(for: fileContext) else {
                Issue.record("Expected asset icon for \(themeID)")
                continue
            }
            #expect(!name.isEmpty)
            #expect(bundle != nil)

            if let cat = plugin as? IconCatppuccinPlugin {
                try await cat.onDisable(kernel: kernel)
            } else if let set = plugin as? IconSetiPlugin {
                try await set.onDisable(kernel: kernel)
            } else if let tab = plugin as? IconTablerPlugin {
                try await tab.onDisable(kernel: kernel)
            }

            #expect(!registry.themes.contains(where: { $0.id == themeID }))
            #expect(registry.selectedThemeID == LumiFileIconThemeRegistry.defaultThemeID)
            #expect(!registry.hasExplicitSelection)
            if case .systemImage = registry.icon(for: fileContext) {
            } else {
                Issue.record("Expected built-in system image fallback after disabling \(themeID)")
            }

            if let cat = plugin as? IconCatppuccinPlugin {
                try await cat.onEnable(kernel: kernel)
            } else if let set = plugin as? IconSetiPlugin {
                try await set.onEnable(kernel: kernel)
            } else if let tab = plugin as? IconTablerPlugin {
                try await tab.onEnable(kernel: kernel)
            }
            #expect(registry.themes.contains(where: { $0.id == themeID }))
            #expect(registry.selectedThemeID == LumiFileIconThemeRegistry.defaultThemeID)
        }
    }
}
