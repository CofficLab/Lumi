import Foundation
import KernelCore
import LumiUI
import PluginIconMaterial
import Testing
@testable import Lumi

@MainActor
struct FileIconMaterialAssemblyTests {
    @Test("Lumi 默认插件目录包含 Material 文件图标插件，默认启用且可在插件管理中配置")
    func defaultCatalogIncludesMaterialIconPlugin() throws {
        let plugins = LumiPluginCatalog().makePlugins()
        let plugin = try #require(plugins.first { $0.id == "com.coffic.lumi.plugin.icon-material" })
        #expect(plugin is IconMaterialPlugin)
        #expect(plugin.metadata.policy == .enabledByDefault)
        #expect(plugin.metadata.policy.isConfigurable)
        #expect(plugin.metadata.policy.enabledByDefault)
    }

    @Test("Material 图标插件注册后文件树获得彩色资源图标，禁用后回退内置默认图标")
    func materialPluginLifecycleUpdatesSharedIconRegistry() async throws {
        let suite = "FileIconMaterialAssemblyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let registry = LumiFileIconThemeRegistry(userDefaults: defaults, storageKey: "icons")
        let plugin = IconMaterialPlugin(registry: registry)
        let kernel = KernelCoreContainer()

        try plugin.onBoot(kernel: kernel)
        #expect(registry.selectedThemeID == MaterialFileIconContributor.defaultThemeID)

        let fileContext = LumiFileIconContext(
            url: URL(fileURLWithPath: "/tmp/main.swift"),
            fileName: "main.swift",
            fileExtension: "swift",
            isDirectory: false,
            isExpanded: false,
            projectRootPath: "/tmp"
        )
        if case .assetImage(let name, let bundle) = registry.icon(for: fileContext) {
            #expect(name == "swift")
            #expect(bundle != nil)
        } else {
            Issue.record("Expected Material asset icon after plugin boot")
        }

        try await plugin.onDisable(kernel: kernel)
        #expect(registry.selectedThemeID == LumiFileIconThemeRegistry.defaultThemeID)
        #expect(!registry.themes.contains(where: { $0.id == MaterialFileIconContributor.defaultThemeID }))
    }
}
